//
//  ClassGenerator.swift
//  NPH
//
//  Weekly pattern is stored as TimetableSlot (and WeeklySlot for pure APIs).
//  Default generate is future-only. Past backfill is an explicit opt-in path
//  for mid-semester catch-up — it still skips existing (subject, start) pairs.
//  Blackout calendar days never produce generated rows.
//

import Foundation
import SwiftData

struct WeeklySlot: Equatable, Sendable {
    /// Calendar weekday: 1 = Sunday … 7 = Saturday (Calendar convention).
    var weekday: Int
    var hour: Int
    var minute: Int
    var durationMinutes: Int
}

enum ClassTimeFilter: Sendable {
    /// Only `start > now` — default for regenerate; never resurrects deleted past rows.
    case futureOnly
    /// Only `start <= now` — explicit mid-semester backfill.
    case pastOnly
    /// Entire range (past + future) — typical when first adding a subject mid-semester.
    case entireRange
}

/// User-initiated class deletion. Marked or claimed classes are never removed.
enum ClassDeletion {
    static func isDeletable(_ instance: ClassInstance) -> Bool {
        instance.status == .unmarked && instance.claim == nil
    }

    /// Deletes only unmarked, claim-less rows. Returns how many were removed and how many were kept.
    @MainActor
    @discardableResult
    static func delete(
        _ instances: [ClassInstance],
        in context: ModelContext
    ) -> (deleted: Int, kept: Int) {
        var deleted = 0
        var kept = 0
        for instance in instances {
            if isDeletable(instance) {
                context.delete(instance)
                deleted += 1
            } else {
                kept += 1
            }
        }
        if deleted > 0 {
            ModelContextSave.save(context, operation: "ClassDeletion.delete")
        }
        return (deleted, kept)
    }
}

enum ClassGenerator {
    /// Inclusive blackout ranges as calendar day bounds.
    struct BlackoutRange: Equatable, Sendable {
        var start: Date
        var end: Date
    }

    static func blackoutRanges(from semester: Semester) -> [BlackoutRange] {
        semester.blackoutList.map {
            BlackoutRange(start: $0.startDate, end: $0.endDate)
        }
    }

    static func dayIsBlackedOut(
        _ day: Date,
        blackouts: [BlackoutRange],
        calendar: Calendar = .current
    ) -> Bool {
        let startOfDay = calendar.startOfDay(for: day)
        return blackouts.contains { range in
            let start = calendar.startOfDay(for: range.start)
            let end = calendar.startOfDay(for: range.end)
            return startOfDay >= start && startOfDay <= end
        }
    }

    /// Proposed class starts for a pattern. Pure — does not write.
    static func proposedStarts(
        slots: [WeeklySlot],
        rangeStart: Date,
        rangeEnd: Date,
        filter: ClassTimeFilter = .futureOnly,
        blackouts: [BlackoutRange] = [],
        now: Date = .now,
        calendar: Calendar = .current
    ) -> [(start: Date, end: Date)] {
        var results: [(Date, Date)] = []
        guard rangeStart <= rangeEnd else { return results }

        var day = calendar.startOfDay(for: rangeStart)
        let endDay = calendar.startOfDay(for: rangeEnd)

        while day <= endDay {
            if !dayIsBlackedOut(day, blackouts: blackouts, calendar: calendar) {
                let weekday = calendar.component(.weekday, from: day)
                // Sundays never generate, whatever a legacy/synced slot claims.
                for slot in slots where weekday != 1 && slot.weekday == weekday {
                    // Class hours are 06:00-18:00 with fixed 60-minute classes:
                    // valid starts are 06:00...17:00. Stored values outside that
                    // (legacy/synced rows) are skipped, never clamped into existence.
                    let startMinutes = slot.hour * 60 + slot.minute
                    guard (6 * 60)...(17 * 60) ~= startMinutes else { continue }
                    var comps = calendar.dateComponents([.year, .month, .day], from: day)
                    comps.hour = slot.hour
                    comps.minute = slot.minute
                    comps.second = 0
                    guard let start = calendar.date(from: comps) else { continue }
                    switch filter {
                    case .futureOnly:
                        guard start > now else { continue }
                    case .pastOnly:
                        guard start <= now else { continue }
                    case .entireRange:
                        break
                    }
                    // Every class is exactly 60 minutes, regardless of the stored slot duration.
                    guard let end = calendar.date(byAdding: .minute, value: ClassDuration.minutes, to: start)
                    else { continue }
                    // Include the last calendar day even when `rangeEnd` is start-of-day.
                    // Duplicate slots (CloudKit-merged dup rows) must not emit
                    // duplicate proposals — dedupe here, not just in generate().
                    if calendar.startOfDay(for: start) <= endDay,
                       !results.contains(where: { $0.0 == start }) {
                        results.append((start, end))
                    }
                }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return results
    }

    /// Inserts unmarked generated rows, skipping any existing (subject, start) pair.
    @MainActor
    @discardableResult
    static func generate(
        for subject: Subject,
        slots: [WeeklySlot],
        rangeStart: Date,
        rangeEnd: Date,
        filter: ClassTimeFilter = .futureOnly,
        blackouts: [BlackoutRange] = [],
        in context: ModelContext,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> (inserted: Int, batchID: UUID) {
        let resolvedBlackouts: [BlackoutRange]
        if blackouts.isEmpty, let semester = subject.semester {
            resolvedBlackouts = blackoutRanges(from: semester)
        } else {
            resolvedBlackouts = blackouts
        }

        let batchID = UUID()
        var existingStarts = Set(subject.classList.map(\.start.timeIntervalSince1970))
        let proposed = proposedStarts(
            slots: slots,
            rangeStart: rangeStart,
            rangeEnd: rangeEnd,
            filter: filter,
            blackouts: resolvedBlackouts,
            now: now,
            calendar: calendar
        )

        var inserted = 0
        for (start, end) in proposed {
            if existingStarts.contains(start.timeIntervalSince1970) { continue }
            let row = ClassInstance(
                start: start,
                end: end,
                status: .unmarked,
                origin: .generated,
                generationBatchID: batchID,
                subject: subject
            )
            context.insert(row)
            existingStarts.insert(start.timeIntervalSince1970)
            inserted += 1
        }

        ModelContextSave.save(context, operation: "generate")
        return (inserted, batchID)
    }

    private static func isDeletableFutureGenerated(_ instance: ClassInstance, now: Date) -> Bool {
        guard instance.origin == .generated else { return false }
        guard instance.start > now else { return false }
        guard instance.status == .unmarked else { return false }
        guard instance.claim == nil else { return false }
        return true
    }

    /// Generation window for a subject: semester span clamped by optional course dates.
    static func generationWindow(
        for subject: Subject,
        semester: Semester,
        calendar: Calendar = .current
    ) -> (start: Date, end: Date)? {
        let semesterStart = calendar.startOfDay(for: semester.startDate)
        let semesterEnd = calendar.startOfDay(for: semester.classGenerationEndDate)
        var start = semesterStart
        var end = semesterEnd
        if let courseStart = subject.firstClassDate {
            start = max(start, calendar.startOfDay(for: courseStart))
        }
        if let courseEnd = subject.lastClassDate {
            end = min(end, calendar.startOfDay(for: courseEnd))
        }
        guard start <= end else { return nil }
        return (start, end)
    }

    /// Inserts missing timetable classes for a single calendar day (⋯ → Fill from timetable).
    @MainActor
    @discardableResult
    static func fillDayFromTimetable(
        semester: Semester,
        day: Date,
        in context: ModelContext,
        calendar: Calendar = .current
    ) -> Int {
        let dayStart = calendar.startOfDay(for: day)
        guard !dayIsBlackedOut(dayStart, blackouts: blackoutRanges(from: semester), calendar: calendar)
        else { return 0 }

        let blackouts = blackoutRanges(from: semester)
        var total = 0
        let grouped = Dictionary(grouping: semester.timetableSlotList) { slot in
            slot.subject?.persistentModelID
        }
        for (_, slots) in grouped {
            guard let subject = slots.first?.subject else { continue }
            guard let window = generationWindow(for: subject, semester: semester, calendar: calendar),
                  dayStart >= window.start, dayStart <= window.end
            else { continue }
            let weekly = slots.map(\.asWeeklySlot)
            let result = generate(
                for: subject,
                slots: weekly,
                rangeStart: dayStart,
                rangeEnd: dayStart,
                filter: .entireRange,
                blackouts: blackouts,
                in: context,
                calendar: calendar
            )
            total += result.inserted
        }
        return total
    }

    /// Generate from every filled semester timetable slot (grouped by subject).
    /// Default is future-only — past backfill is opt-in via `.pastOnly` / `.entireRange`.
    @MainActor
    @discardableResult
    static func generateFromTimetable(
        semester: Semester,
        filter: ClassTimeFilter = .futureOnly,
        in context: ModelContext,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> Int {
        let blackouts = blackoutRanges(from: semester)
        var total = 0
        let grouped = Dictionary(grouping: semester.timetableSlotList) { slot in
            slot.subject?.persistentModelID
        }
        for (_, slots) in grouped {
            guard let subject = slots.first?.subject else { continue }
            guard let window = generationWindow(for: subject, semester: semester, calendar: calendar)
            else { continue }
            let weekly = slots.map(\.asWeeklySlot)
            let result = generate(
                for: subject,
                slots: weekly,
                rangeStart: window.start,
                rangeEnd: window.end,
                filter: filter,
                blackouts: blackouts,
                in: context,
                now: now,
                calendar: calendar
            )
            total += result.inserted
        }
        return total
    }

    /// Drops only future generated rows that are unmarked, claim-less, and absent from the current timetable window.
    @MainActor
    @discardableResult
    static func reconcileFuture(
        semester: Semester,
        in context: ModelContext,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> (deleted: Int, inserted: Int) {
        let blackouts = blackoutRanges(from: semester)
        let grouped = Dictionary(grouping: semester.timetableSlotList) { slot in
            slot.subject?.persistentModelID
        }
        var deleted = 0
        var inserted = 0

        for subject in semester.subjectList {
            let weekly = grouped[subject.persistentModelID]?.map(\.asWeeklySlot) ?? []
            // Safety: a subject with no slots (yet) or no generation window is
            // left completely alone. Treating "no proposals" as "delete every
            // future row" would wipe a subject whose slots simply have not
            // synced from CloudKit yet (reconcile runs semester-wide from
            // single-subject edits). Orphaned rows stay deletable by hand.
            guard !weekly.isEmpty,
                  let window = generationWindow(for: subject, semester: semester, calendar: calendar)
            else { continue }

            let proposedKeys = Set(
                proposedStarts(
                    slots: weekly,
                    rangeStart: window.start,
                    rangeEnd: window.end,
                    filter: .futureOnly,
                    blackouts: blackouts,
                    now: now,
                    calendar: calendar
                ).map(\.start.timeIntervalSince1970)
            )

            let stale = subject.classList.filter { instance in
                guard isDeletableFutureGenerated(instance, now: now) else { return false }
                return !proposedKeys.contains(instance.start.timeIntervalSince1970)
            }
            for instance in stale {
                context.delete(instance)
                deleted += 1
            }

            let result = generate(
                for: subject,
                slots: weekly,
                rangeStart: window.start,
                rangeEnd: window.end,
                filter: .futureOnly,
                blackouts: blackouts,
                in: context,
                now: now,
                calendar: calendar
            )
            inserted += result.inserted
        }

        ModelContextSave.save(context, operation: "reconcileFuture")
        return (deleted, inserted)
    }

    /// Future-only delete of generated classes. Manual rows are never swept.
    @MainActor
    @discardableResult
    static func deleteFutureGenerated(
        for subject: Subject,
        batchID: UUID? = nil,
        from startInclusive: Date? = nil,
        to endInclusive: Date? = nil,
        in context: ModelContext,
        now: Date = .now
    ) -> Int {
        var deleted = 0
        let targets = subject.classList.filter { instance in
            guard isDeletableFutureGenerated(instance, now: now) else { return false }
            if let batchID, instance.generationBatchID != batchID { return false }
            if let startInclusive, instance.start < startInclusive { return false }
            if let endInclusive, instance.start > endInclusive { return false }
            return true
        }
        for instance in targets {
            context.delete(instance)
            deleted += 1
        }
        ModelContextSave.save(context, operation: "deleteFutureGenerated")
        return deleted
    }

    /// Deletes unmarked generated rows that fall on calendar days in `range`.
    /// Preserves marked rows and all manual rows. When `futureOnly` is set, rows
    /// starting at or before `now` are kept (bulk-delete paths must not rewrite
    /// the markable past; the single-day "No classes today" action passes false).
    @MainActor
    @discardableResult
    static func deleteUnmarkedGenerated(
        in semester: Semester,
        from startDay: Date,
        to endDay: Date,
        in context: ModelContext,
        calendar: Calendar = .current,
        futureOnly: Bool = false,
        now: Date = .now
    ) -> Int {
        let start = calendar.startOfDay(for: startDay)
        let end = calendar.startOfDay(for: endDay)
        var deleted = 0
        for subject in semester.subjectList {
            let targets = subject.classList.filter { instance in
                guard instance.origin == .generated else { return false }
                guard instance.status == .unmarked else { return false }
                guard instance.claim == nil else { return false }
                if futureOnly, instance.start <= now { return false }
                let day = calendar.startOfDay(for: instance.start)
                return day >= start && day <= end
            }
            for instance in targets {
                context.delete(instance)
                deleted += 1
            }
        }
        ModelContextSave.save(context, operation: "deleteUnmarkedGenerated")
        return deleted
    }

    /// One-day blackout for “No classes today”: upsert Blackout + clear unmarked generated.
    @MainActor
    @discardableResult
    static func applyNoClassesDay(
        semester: Semester,
        day: Date,
        note: String,
        in context: ModelContext,
        calendar: Calendar = .current
    ) -> Blackout {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let dayStart = calendar.startOfDay(for: day)
        if let existing = semester.blackoutList.first(where: {
            calendar.isDate($0.startDate, inSameDayAs: dayStart)
                && calendar.isDate($0.endDate, inSameDayAs: dayStart)
        }) {
            existing.note = trimmed
            _ = deleteUnmarkedGenerated(
                in: semester,
                from: dayStart,
                to: dayStart,
                in: context,
                calendar: calendar
            )
            ModelContextSave.save(context, operation: "applyNoClassesDay:update")
            return existing
        }
        // A covering multi-day blackout must not gain a second overlapping
        // exact-day row: trim/split it around the day first, then insert.
        for covering in semester.blackoutList.filter({ $0.contains(dayStart, calendar: calendar) }) {
            trimBlackoutAroundDay(covering, dayStart: dayStart, semester: semester, in: context, calendar: calendar)
        }
        let blackout = Blackout(
            startDate: dayStart,
            endDate: dayStart,
            note: trimmed,
            semester: semester
        )
        context.insert(blackout)
        _ = deleteUnmarkedGenerated(
            in: semester,
            from: dayStart,
            to: dayStart,
            in: context,
            calendar: calendar
        )
        ModelContextSave.save(context, operation: "applyNoClassesDay")
        return blackout
    }

    /// Uncovers `day` only: exact-day blackouts are deleted; a multi-day blackout
    /// covering the day is trimmed/split around it, never deleted whole.
    /// Regenerates classes from the timetable afterwards.
    @MainActor
    @discardableResult
    static func cancelNoClassesDay(
        semester: Semester,
        day: Date,
        in context: ModelContext,
        calendar: Calendar = .current
    ) -> Bool {
        let dayStart = calendar.startOfDay(for: day)
        let covering = semester.blackoutList.filter { $0.contains(dayStart, calendar: calendar) }
        guard !covering.isEmpty else { return false }
        for blackout in covering {
            let start = calendar.startOfDay(for: blackout.startDate)
            let end = calendar.startOfDay(for: blackout.endDate)
            let isExactDay = start == dayStart && end == dayStart
            if isExactDay {
                context.delete(blackout)
                continue
            }
            trimBlackoutAroundDay(blackout, dayStart: dayStart, semester: semester, in: context, calendar: calendar)
        }
        ModelContextSave.save(context, operation: "cancelNoClassesDay")
        regenerateAfterBlackoutChange(semester: semester, in: context)
        return true
    }

    /// Trims a blackout covering `dayStart` so the day itself is uncovered,
    /// keeping the parts before/after it (reusing the row for the first part,
    /// inserting a row for the second). Exact-day blackouts are untouched —
    /// callers delete or keep those explicitly.
    private static func trimBlackoutAroundDay(
        _ blackout: Blackout,
        dayStart: Date,
        semester: Semester,
        in context: ModelContext,
        calendar: Calendar
    ) {
        let start = calendar.startOfDay(for: blackout.startDate)
        let end = calendar.startOfDay(for: blackout.endDate)
        guard !(start == dayStart && end == dayStart) else { return }
        let beforeEnd = calendar.date(byAdding: .day, value: -1, to: dayStart)
        let afterStart = calendar.date(byAdding: .day, value: 1, to: dayStart)
        var reused = false
        if let beforeEnd, start <= beforeEnd {
            blackout.endDate = beforeEnd
            reused = true
        }
        if let afterStart, afterStart <= end {
            if reused {
                context.insert(Blackout(
                    startDate: afterStart,
                    endDate: end,
                    note: blackout.note,
                    semester: semester
                ))
            } else {
                blackout.startDate = afterStart
                blackout.endDate = end
            }
        }
    }

    /// After blackout add/remove/edit, reconcile future generated rows with the timetable.
    @MainActor
    static func regenerateAfterBlackoutChange(
        semester: Semester,
        in context: ModelContext
    ) {
        _ = reconcileFuture(semester: semester, in: context)
    }

    @MainActor
    static func addManual(
        for subject: Subject,
        start: Date,
        end: Date,
        in context: ModelContext
    ) -> ClassInstance {
        // Never create a phantom duplicate hour on an existing (subject, start):
        // the engine would double-count it and launch dedupe would drop one.
        if let existing = subject.classList.first(where: { $0.start == start }) {
            return existing
        }
        let row = ClassInstance(
            start: start,
            end: end,
            status: .unmarked,
            origin: .manual,
            generationBatchID: nil,
            subject: subject
        )
        context.insert(row)
        ModelContextSave.save(context, operation: "addManual")
        return row
    }

    /// Adds `periodCount` consecutive 60-minute manual blocks starting at `start`.
    @MainActor
    @discardableResult
    static func addManualPeriods(
        for subject: Subject,
        start: Date,
        periodCount: Int,
        in context: ModelContext,
        calendar: Calendar = .current
    ) -> [ClassInstance] {
        let count = max(1, periodCount)
        var rows: [ClassInstance] = []
        var cursor = ClassDayHours.clampClassStart(start, calendar: calendar)
        for _ in 0..<count {
            let end = calendar.date(
                byAdding: .minute,
                value: ClassDuration.minutes,
                to: cursor
            ) ?? cursor
            rows.append(addManual(for: subject, start: cursor, end: end, in: context))
            guard let next = calendar.date(byAdding: .minute, value: ClassDuration.minutes, to: cursor)
            else { break }
            let nextClamped = ClassDayHours.clampClassStart(next, calendar: calendar)
            if nextClamped <= cursor { break }
            cursor = nextClamped
        }
        return rows
    }

    /// Creates untimed standing hours: `presentHours` present + remaining absent.
    /// Hidden from day lists (`ClassOrigin.summary`); still counted by AttendanceEngine.
    @MainActor
    @discardableResult
    static func addSummaryStanding(
        for subject: Subject,
        presentHours: Int,
        totalHours: Int,
        anchorDay: Date,
        in context: ModelContext,
        calendar: Calendar = .current
    ) -> Int {
        let total = max(0, totalHours)
        let present = min(max(0, presentHours), total)
        // Hard cap: an uncapped total (e.g. 999999999 typed into the sheet)
        // would insert billions of rows and hang/OOM the device + CloudKit.
        guard total <= 5000 else { return 0 }

        // Replacing standing is one transaction: clear + insert in a single
        // save below (total == 0 therefore clears existing standing hours).
        for existing in subject.classList where existing.origin == .summary {
            context.delete(existing)
        }

        var dayStart = calendar.startOfDay(for: anchorDay)
        // Sundays are skipped entirely — summary rows anchor on Monday instead.
        if calendar.component(.weekday, from: dayStart) == 1 {
            dayStart = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
        }
        var inserted = 0
        for index in 0..<total {
            guard let start = calendar.date(byAdding: .minute, value: index, to: dayStart) else { continue }
            let end = calendar.date(
                byAdding: .minute,
                value: ClassDuration.minutes,
                to: start
            ) ?? start
            let status: AttendanceStatus = index < present ? .present : .absent
            let row = ClassInstance(
                start: start,
                end: end,
                status: status,
                origin: .summary,
                generationBatchID: nil,
                subject: subject
            )
            context.insert(row)
            inserted += 1
        }
        ModelContextSave.save(context, operation: "addSummaryStanding")
        return inserted
    }
}
