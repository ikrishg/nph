//
//  ClassGeneratorTests.swift
//  NPHTests
//

import Foundation
import SwiftData
import Testing
@testable import NPH

struct ClassGeneratorTests {
    private let calendar = Calendar(identifier: .gregorian)

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d))!
    }

    @Test func proposedStartsSkipsBlackoutDays() {
        let slots = [WeeklySlot(weekday: 2, hour: 9, minute: 0, durationMinutes: 60)] // Mondays
        let rangeStart = day(2026, 1, 5) // Monday
        let rangeEnd = day(2026, 1, 26)
        let blackouts = [
            ClassGenerator.BlackoutRange(start: day(2026, 1, 12), end: day(2026, 1, 12))
        ]

        let proposed = ClassGenerator.proposedStarts(
            slots: slots,
            rangeStart: rangeStart,
            rangeEnd: rangeEnd,
            filter: .entireRange,
            blackouts: blackouts,
            now: day(2026, 1, 1),
            calendar: calendar
        )

        let mondays = proposed.map { calendar.startOfDay(for: $0.start) }
        #expect(!mondays.contains(day(2026, 1, 12)))
        #expect(mondays.contains(day(2026, 1, 5)))
        #expect(mondays.contains(day(2026, 1, 19)))
        #expect(mondays.contains(day(2026, 1, 26)))
    }

    @Test func dayIsBlackedOutInclusive() {
        let range = ClassGenerator.BlackoutRange(
            start: day(2026, 3, 10),
            end: day(2026, 3, 12)
        )
        #expect(ClassGenerator.dayIsBlackedOut(day(2026, 3, 10), blackouts: [range], calendar: calendar))
        #expect(ClassGenerator.dayIsBlackedOut(day(2026, 3, 11), blackouts: [range], calendar: calendar))
        #expect(ClassGenerator.dayIsBlackedOut(day(2026, 3, 12), blackouts: [range], calendar: calendar))
        #expect(!ClassGenerator.dayIsBlackedOut(day(2026, 3, 13), blackouts: [range], calendar: calendar))
    }

    @Test func proposedStartsSkipsSundaysEvenWithSundaySlot() {
        // 2026-01-04 is a Sunday; a legacy/synced slot must never generate on it.
        let slots = [WeeklySlot(weekday: 1, hour: 9, minute: 0, durationMinutes: 60)]
        let proposed = ClassGenerator.proposedStarts(
            slots: slots,
            rangeStart: day(2026, 1, 4),
            rangeEnd: day(2026, 1, 11),
            filter: .entireRange,
            blackouts: [],
            now: day(2026, 1, 1),
            calendar: calendar
        )
        #expect(proposed.isEmpty)
    }

    @Test func proposedStartsRejectsOutOfHoursSlotsAndForcesSixtyMinutes() {
        let late = [WeeklySlot(weekday: 2, hour: 18, minute: 0, durationMinutes: 60)]
        let early = [WeeklySlot(weekday: 2, hour: 5, minute: 45, durationMinutes: 60)]
        for slots in [late, early] {
            let proposed = ClassGenerator.proposedStarts(
                slots: slots,
                rangeStart: day(2026, 1, 5),
                rangeEnd: day(2026, 1, 5),
                filter: .entireRange,
                blackouts: [],
                now: day(2026, 1, 1),
                calendar: calendar
            )
            #expect(proposed.isEmpty)
        }

        let long = [WeeklySlot(weekday: 2, hour: 9, minute: 0, durationMinutes: 90)]
        let proposed = ClassGenerator.proposedStarts(
            slots: long,
            rangeStart: day(2026, 1, 5),
            rangeEnd: day(2026, 1, 5),
            filter: .entireRange,
            blackouts: [],
            now: day(2026, 1, 1),
            calendar: calendar
        )
        #expect(proposed.count == 1)
        #expect(proposed.first?.end.timeIntervalSince(proposed.first!.start) == 3600)
    }

    @Test func proposedStartsDedupesDuplicateSlots() {
        let slot = WeeklySlot(weekday: 2, hour: 9, minute: 0, durationMinutes: 60)
        let proposed = ClassGenerator.proposedStarts(
            slots: [slot, slot],
            rangeStart: day(2026, 1, 5),
            rangeEnd: day(2026, 1, 12),
            filter: .entireRange,
            blackouts: [],
            now: day(2026, 1, 1),
            calendar: calendar
        )
        #expect(proposed.count == 2) // two Mondays, one proposal each
    }
}

@MainActor
struct ClassGeneratorReconcileTests {
    private let calendar = Calendar(identifier: .gregorian)

    private func day(_ y: Int, _ m: Int, _ d: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!
    }

    private func makeContainer() -> ModelContainer {
        ModelContainerFactory.make(inMemory: true, cloudKit: false)
        }

    @Test func markedFutureRowWithClaimSurvivesTimetableReconcile() throws {
        let container = makeContainer() // retained: mainContext alone releases the container
        let context = container.mainContext
        let now = day(2026, 1, 5, hour: 8)
        let semester = Semester(
            name: "Sem 1",
            number: 1,
            startDate: day(2026, 1, 5),
            endDate: day(2026, 2, 28),
            instructionEndDate: day(2026, 2, 28)
        )
        let subject = Subject(
            name: "MAT",
            code: "MAT",
            credits: 2,
            expectedHours: 60,
            semester: semester
        )
        context.insert(semester)
        context.insert(subject)

        let start = day(2026, 1, 12, hour: 9)
        let end = calendar.date(byAdding: .minute, value: 60, to: start)!
        let instance = ClassInstance(
            start: start,
            end: end,
            status: .absent,
            origin: .generated,
            generationBatchID: UUID(),
            subject: subject
        )
        let claim = Claim(type: .medical, status: .planned, classInstance: instance)
        context.insert(instance)
        context.insert(claim)

        let tuesdaySlot = TimetableSlot(
            weekday: 3,
            hour: 10,
            minute: 0,
            subject: subject,
            semester: semester
        )
        context.insert(tuesdaySlot)
        try context.save()

        // Capture after save: temporary persistent IDs change on save.
        let claimRowID = instance.persistentModelID

        _ = ClassGenerator.reconcileFuture(
            semester: semester,
            in: context,
            now: now,
            calendar: calendar
        )

        let fetched = try context.fetch(FetchDescriptor<ClassInstance>())
        #expect(fetched.contains { $0.persistentModelID == claimRowID })
        #expect(fetched.first(where: { $0.persistentModelID == claimRowID })?.claim != nil)
    }

    @Test func reconcileKeepsIdentityForUnchangedFutureRows() throws {
        let container = makeContainer() // retained: mainContext alone releases the container
        let context = container.mainContext
        let now = day(2026, 1, 5, hour: 8)
        let semester = Semester(
            name: "Sem 1",
            number: 1,
            startDate: day(2026, 1, 5),
            endDate: day(2026, 2, 28),
            instructionEndDate: day(2026, 2, 28)
        )
        let subject = Subject(
            name: "MAT",
            code: "MAT",
            credits: 2,
            expectedHours: 60,
            semester: semester
        )
        context.insert(semester)
        context.insert(subject)
        let mondaySlot = TimetableSlot(
            weekday: 2,
            hour: 9,
            minute: 0,
            subject: subject,
            semester: semester
        )
        context.insert(mondaySlot)
        try context.save()

        _ = ClassGenerator.generateFromTimetable(
            semester: semester,
            filter: .futureOnly,
            in: context,
            now: now,
            calendar: calendar
        )
        let beforeIDs = Set(subject.classList.map(\.persistentModelID))
        #expect(!beforeIDs.isEmpty)

        _ = ClassGenerator.reconcileFuture(
            semester: semester,
            in: context,
            now: now,
            calendar: calendar
        )

        let afterIDs = Set(subject.classList.map(\.persistentModelID))
        #expect(beforeIDs.isSubset(of: afterIDs))
    }

    @Test func reconcileAfterRenameOnlyInsertsNothing() throws {
        let container = makeContainer() // retained: mainContext alone releases the container
        let context = container.mainContext
        let now = day(2026, 1, 5, hour: 8)
        let semester = Semester(
            name: "Old name",
            number: 1,
            startDate: day(2026, 1, 5),
            endDate: day(2026, 2, 28),
            instructionEndDate: day(2026, 2, 28)
        )
        let subject = Subject(
            name: "MAT",
            code: "MAT",
            credits: 2,
            expectedHours: 60,
            semester: semester
        )
        context.insert(semester)
        context.insert(subject)
        context.insert(
            TimetableSlot(weekday: 2, hour: 9, minute: 0, subject: subject, semester: semester)
        )
        try context.save()

        _ = ClassGenerator.generateFromTimetable(
            semester: semester,
            filter: .futureOnly,
            in: context,
            now: now,
            calendar: calendar
        )
        let countBefore = subject.classList.count
        #expect(countBefore > 0)
        semester.name = "Renamed"
        let result = ClassGenerator.reconcileFuture(
            semester: semester,
            in: context,
            now: now,
            calendar: calendar
        )

        #expect(result.inserted == 0)
        #expect(result.deleted == 0)
        #expect(subject.classList.count == countBefore)
    }
}

@MainActor
struct ClassDeletionTests {
    @Test func deleteKeepsMarkedAndClaimedClasses() throws {
        let container = ModelContainerFactory.make(inMemory: true)
        let context = container.mainContext
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        func row(_ offset: Double, _ status: AttendanceStatus) -> ClassInstance {
            let r = ClassInstance(
                start: base.addingTimeInterval(offset * 3600),
                end: base.addingTimeInterval(offset * 3600 + 3600),
                status: status
            )
            context.insert(r)
            return r
        }
        let unmarked = row(0, .unmarked)
        let present = row(1, .present)
        let claimed = row(2, .absent)
        let claim = Claim(type: .medical, classInstance: claimed)
        context.insert(claim)
        claimed.claim = claim

        let result = ClassDeletion.delete([unmarked, present, claimed], in: context)
        #expect(result.deleted == 1)
        #expect(result.kept == 2)
        #expect(ClassDeletion.isDeletable(present) == false)
        #expect(ClassDeletion.isDeletable(claimed) == false)
    }
}

@MainActor
struct ClassGeneratorFaultFixTests {
    private let calendar = Calendar(identifier: .gregorian)

    private func day(_ y: Int, _ m: Int, _ d: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!
    }

    private func makeContainer() -> ModelContainer {
        ModelContainerFactory.make(inMemory: true, cloudKit: false)
        }

    private func makeSubject(in context: ModelContext) -> Subject {
        let semester = Semester(
            name: "Sem 1",
            number: 1,
            startDate: day(2026, 1, 5),
            endDate: day(2026, 2, 28),
            instructionEndDate: day(2026, 2, 28)
        )
        let subject = Subject(
            name: "MAT",
            code: "MAT",
            credits: 2,
            expectedHours: 60,
            semester: semester
        )
        context.insert(semester)
        context.insert(subject)
        return subject
    }

    @Test func generateSkipsIntraBatchDuplicates() throws {
        let container = makeContainer() // retained: mainContext alone releases the container
        let context = container.mainContext
        let subject = makeSubject(in: context)
        let duplicateSlots = [
            WeeklySlot(weekday: 2, hour: 9, minute: 0, durationMinutes: 60),
            WeeklySlot(weekday: 2, hour: 9, minute: 0, durationMinutes: 60),
        ]
        _ = ClassGenerator.generate(
            for: subject,
            slots: duplicateSlots,
            rangeStart: day(2026, 1, 5),
            rangeEnd: day(2026, 1, 12),
            filter: .futureOnly,
            blackouts: [],
            in: context,
            now: day(2026, 1, 1),
            calendar: calendar
        )
        // Two Mondays in range, one row each — not two rows per Monday.
        #expect(subject.classList.count == 2)
    }

    @Test func cancelNoClassesDaySplitsMultiDayBlackout() throws {
        let container = makeContainer() // retained: mainContext alone releases the container
        let context = container.mainContext
        let subject = makeSubject(in: context)
        guard let semester = subject.semester else {
            Issue.record("fixture semester missing")
            return
        }
        let blackout = Blackout(
            startDate: day(2026, 1, 10),
            endDate: day(2026, 1, 12),
            note: "Exam week",
            semester: semester
        )
        context.insert(blackout)
        try context.save()

        let cancelled = ClassGenerator.cancelNoClassesDay(
            semester: semester,
            day: day(2026, 1, 11),
            in: context,
            calendar: calendar
        )

        #expect(cancelled)
        let remaining = semester.blackoutList
        #expect(remaining.count == 2)
        #expect(!remaining.contains { $0.contains(day(2026, 1, 11), calendar: calendar) })
        #expect(remaining.contains { $0.contains(day(2026, 1, 10), calendar: calendar) })
        #expect(remaining.contains { $0.contains(day(2026, 1, 12), calendar: calendar) })
    }

    @Test func reconcileSkipsSubjectWithNoSlots() throws {
        let container = makeContainer()
        let context = container.mainContext
        let subject = makeSubject(in: context)
        guard let semester = subject.semester else {
            Issue.record("fixture semester missing")
            return
        }
        // Future unmarked generated rows but NO timetable slots: reconcile must
        // leave them alone (slots may simply not have synced from CloudKit yet).
        let future = ClassInstance(
            start: day(2026, 1, 20, hour: 9),
            end: day(2026, 1, 20, hour: 10),
            status: .unmarked,
            origin: .generated,
            subject: subject
        )
        context.insert(future)
        try context.save()

        let result = ClassGenerator.reconcileFuture(
            semester: semester,
            in: context,
            now: day(2026, 1, 15),
            calendar: calendar
        )

        #expect(result.deleted == 0)
        #expect(subject.classList.contains { $0.persistentModelID == future.persistentModelID })
    }

    @Test func addManualDoesNotDuplicateExistingStart() throws {
        let container = makeContainer()
        let context = container.mainContext
        let subject = makeSubject(in: context)
        let start = day(2026, 1, 12, hour: 9)
        let end = day(2026, 1, 12, hour: 10)

        let first = ClassGenerator.addManual(for: subject, start: start, end: end, in: context)
        let second = ClassGenerator.addManual(for: subject, start: start, end: end, in: context)

        #expect(second.persistentModelID == first.persistentModelID)
        #expect(subject.classList.count == 1)
    }

    @Test func applyNoClassesDaySplitsCoveringMultiDayBlackout() throws {
        let container = makeContainer()
        let context = container.mainContext
        let subject = makeSubject(in: context)
        guard let semester = subject.semester else {
            Issue.record("fixture semester missing")
            return
        }
        let covering = Blackout(
            startDate: day(2026, 1, 10),
            endDate: day(2026, 1, 12),
            note: "Exam week",
            semester: semester
        )
        context.insert(covering)
        try context.save()

        _ = ClassGenerator.applyNoClassesDay(
            semester: semester,
            day: day(2026, 1, 11),
            note: "Holiday",
            in: context,
            calendar: calendar
        )

        let ranges = semester.blackoutList
            .map { (start: calendar.startOfDay(for: $0.startDate), end: calendar.startOfDay(for: $0.endDate)) }
            .sorted { $0.start < $1.start }
        #expect(ranges.count == 3)
        #expect(ranges[0].start == day(2026, 1, 10) && ranges[0].end == day(2026, 1, 10))
        #expect(ranges[1].start == day(2026, 1, 11) && ranges[1].end == day(2026, 1, 11))
        #expect(ranges[2].start == day(2026, 1, 12) && ranges[2].end == day(2026, 1, 12))
    }

    @Test func summaryStandingCapRejectsAbsurdTotals() throws {
        let container = makeContainer()
        let context = container.mainContext
        let subject = makeSubject(in: context)
        _ = ClassGenerator.addSummaryStanding(
            for: subject,
            presentHours: 40,
            totalHours: 50,
            anchorDay: day(2026, 1, 5),
            in: context,
            calendar: calendar
        )
        #expect(subject.classList.filter { $0.origin == .summary }.count == 50)

        let inserted = ClassGenerator.addSummaryStanding(
            for: subject,
            presentHours: 999_999,
            totalHours: 999_999,
            anchorDay: day(2026, 1, 5),
            in: context,
            calendar: calendar
        )
        // Rejected before touching existing standing rows.
        #expect(inserted == 0)
        #expect(subject.classList.filter { $0.origin == .summary }.count == 50)
    }

    @Test func summaryStandingCreatesDistinctHourlessRows() throws {
        let container = makeContainer()
        let context = container.mainContext
        let subject = makeSubject(in: context)

        let inserted = ClassGenerator.addSummaryStanding(
            for: subject,
            presentHours: 2,
            totalHours: 4,
            anchorDay: day(2026, 1, 5),
            in: context,
            calendar: calendar
        )

        #expect(inserted == 4)
        let rows = subject.classList.filter { $0.origin == .summary }
        #expect(rows.count == 4)
        #expect(rows.filter { $0.status == .present }.count == 2)
        #expect(rows.filter { $0.status == .absent }.count == 2)
        // Distinct starts: launch dedupe keys on (subject, start).
        #expect(Set(rows.map(\.start)).count == 4)
        let counts = StandingHoursSummary.counts(for: subject)
        #expect(counts.present == 2 && counts.total == 4)
    }

    @Test func deleteUnmarkedGeneratedFutureOnlyKeepsPastRows() throws {
        let container = makeContainer() // retained: mainContext alone releases the container
        let context = container.mainContext
        let subject = makeSubject(in: context)
        guard let semester = subject.semester else {
            Issue.record("fixture semester missing")
            return
        }
        let past = ClassInstance(
            start: day(2026, 1, 6, hour: 9),
            end: day(2026, 1, 6, hour: 10),
            status: .unmarked,
            origin: .generated,
            subject: subject
        )
        let future = ClassInstance(
            start: day(2026, 1, 20, hour: 9),
            end: day(2026, 1, 20, hour: 10),
            status: .unmarked,
            origin: .generated,
            subject: subject
        )
        context.insert(past)
        context.insert(future)
        try context.save()

        let deleted = ClassGenerator.deleteUnmarkedGenerated(
            in: semester,
            from: day(2026, 1, 1),
            to: day(2026, 1, 31),
            in: context,
            calendar: calendar,
            futureOnly: true,
            now: day(2026, 1, 15)
        )

        #expect(deleted == 1)
        #expect(subject.classList.contains { $0.persistentModelID == past.persistentModelID })
    }
}
