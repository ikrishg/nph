//
//  PreviewContainer.swift
//  NPH
//
//  In-memory seed for previews and `-screenshots` UI captures.
//  Models a mid-semester BSc Computer Science load (≥12 subjects, ≥300 hours, ≥50 claims).
//

import Foundation
import SwiftData
import SwiftUI

enum PreviewContainer {
    @MainActor
    static func make() -> ModelContainer {
        let container = ModelContainerFactory.make(inMemory: true, cloudKit: false)
        let context = container.mainContext
        seed(into: context)
        return container
    }

    /// Two non-overlapping semesters for semester-switch UI tests.
    @MainActor
    static func makeTwoSemesters() -> ModelContainer {
        let container = ModelContainerFactory.make(inMemory: true, cloudKit: false)
        let context = container.mainContext
        seedTwoSemesters(into: context)
        return container
    }

    @MainActor
    static func seedTwoSemesters(into context: ModelContext) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)

        let pastStart = calendar.date(byAdding: .month, value: -8, to: today)!
        let pastEnd = calendar.date(byAdding: .month, value: -2, to: today)!
        let past = Semester(
            name: "Alpha Semester",
            number: 1,
            startDate: pastStart,
            endDate: pastEnd,
            instructionEndDate: pastEnd,
            aggregateMinPercent: 85
        )
        context.insert(past)

        let currentStart = calendar.date(byAdding: .month, value: -1, to: today)!
        let currentEnd = calendar.date(byAdding: .month, value: 5, to: today)!
        let current = Semester(
            name: "Beta Semester",
            number: 2,
            startDate: currentStart,
            endDate: currentEnd,
            instructionEndDate: currentEnd,
            aggregateMinPercent: 85
        )
        context.insert(current)

        ModelContextSave.save(context, operation: "PreviewContainer.seed")
    }

    /// Varied event names per claim type so seeded claims never repeat one note.
    static let eventNotes: [ClaimType: [String]] = [
        .extracurricular: [
            "Inter-collegiate football tournament", "State-level athletics meet",
            "Hackathon finals", "Community service camp", "Cultural fest duty",
        ],
        .medical: [
            "Clinic visit — fever", "Dental surgery follow-up", "Eye check-up",
            "Physio appointment", "Migraine consultation",
        ],
        .cpcg: [
            "Placement — internship selection process", "Industry placement drive",
            "Final-year placement briefing",
        ],
    ]

    /// Compact, arithmetically coherent seed for marketing captures (`-screenshots`).
    /// Three subjects with distinct standings; every "needed" count is reachable
    /// within the remaining expected hours, and CSC232 sits above its floor
    /// with a true skip-slack line. Three claim rows (one grouped pair) end
    /// above the floating tab bar.
    @MainActor
    static func makeScreenshots() -> ModelContainer {
        let container = ModelContainerFactory.make(inMemory: true, cloudKit: false)
        let context = container.mainContext
        seedScreenshots(into: context)
        return container
    }

    @MainActor
    static func seedScreenshots(into context: ModelContext) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        guard let start = calendar.date(byAdding: .day, value: -70, to: today),
              let instructionEnd = calendar.date(byAdding: .day, value: 28, to: today),
              let end = calendar.date(byAdding: .day, value: 42, to: today)
        else { return }

        let semester = Semester(
            name: "BSc CS · Sem 3",
            number: 3,
            startDate: start,
            endDate: end,
            instructionEndDate: instructionEnd,
            aggregateMinPercent: 85
        )
        context.insert(semester)

        // Screenshot day: today, or the most recent Mon–Sat when today is Sunday
        // (mirrors TodayView's screenshot selection so the list shows these).
        var shotDay = today
        while calendar.component(.weekday, from: shotDay) == 1 {
            guard let prev = calendar.date(byAdding: .day, value: -1, to: shotDay) else { break }
            shotDay = prev
        }

        func nonSundayDaysAgo(_ daysAgo: Int) -> Int {
            var value = daysAgo
            while let date = calendar.date(byAdding: .day, value: -value, to: today),
                  calendar.component(.weekday, from: date) == 1 {
                value += 1
            }
            return value
        }
        func date(daysAgo: Int, hour: Int) -> Date? {
            guard let day = calendar.date(byAdding: .day, value: -daysAgo, to: today) else { return nil }
            var comps = calendar.dateComponents([.year, .month, .day], from: day)
            comps.hour = hour
            comps.minute = 0
            return calendar.date(from: comps)
        }

        struct ClaimSpec {
            var type: ClaimType, status: ClaimStatus, note: String, daysAgo: Int, hour: Int
        }
        struct ShotCourse {
            var code: String
            var expected: Int
            var minWith: Double
            var minWithout: Double?
            var present: Int
            var plainAbsent: Int
            var claims: [ClaimSpec]
        }
        // Athletics pair shares its Sunday adjustment so the two classes stay
        // consecutive days (23h apart) and group into one continuous row.
        let athleticsOlder = nonSundayDaysAgo(9)
        let courses: [ShotCourse] = [
            .init(code: "CSC233", expected: 45, minWith: 75, minWithout: nil, present: 14, plainAbsent: 7, claims: [
                .init(type: .extracurricular, status: .planned, note: "State-level athletics meet", daysAgo: athleticsOlder, hour: 11),
                .init(type: .extracurricular, status: .planned, note: "State-level athletics meet", daysAgo: athleticsOlder - 1, hour: 11),
                .init(type: .cpcg, status: .credited, note: "Placement — internship selection process", daysAgo: nonSundayDaysAgo(6), hour: 14),
            ]),
            .init(code: "CSC232", expected: 60, minWith: 75, minWithout: 75, present: 22, plainAbsent: 5, claims: [
                .init(type: .medical, status: .planned, note: "Dental surgery follow-up", daysAgo: nonSundayDaysAgo(11), hour: 10),
            ]),
            .init(code: "STA231", expected: 45, minWith: 75, minWithout: 75, present: 15, plainAbsent: 7, claims: []),
        ]

        var usedSlots = Set<String>()
        var subjectsByCode: [String: Subject] = [:]
        for course in courses {
            let subject = Subject(
                name: course.code,
                code: course.code,
                credits: 0,
                minPercentWithClaims: course.minWith,
                minPercentWithoutClaims: course.minWithout,
                expectedHours: course.expected,
                semester: semester
            )
            context.insert(subject)
            subjectsByCode[course.code] = subject
        }

        func insertClass(_ subject: Subject, start: Date, status: AttendanceStatus, claim: Claim? = nil) {
            guard let endDate = calendar.date(byAdding: .hour, value: 1, to: start) else { return }
            let instance = ClassInstance(start: start, end: endDate, status: status, origin: .generated, subject: subject)
            context.insert(instance)
            if let claim {
                claim.classInstance = instance
                instance.claim = claim
                context.insert(claim)
            }
        }

        // Claims first, at their fixed offsets, so filler classes never collide.
        for course in courses {
            guard let subject = subjectsByCode[course.code] else { continue }
            for spec in course.claims {
                guard let classStart = date(daysAgo: spec.daysAgo, hour: spec.hour) else { continue }
                usedSlots.insert("\(spec.daysAgo)-\(spec.hour)")
                let claim = Claim(type: spec.type, status: spec.status, filedOn: classStart, note: spec.note)
                insertClass(subject, start: classStart, status: .absent, claim: claim)
            }
        }

        // Present / plain-absent fillers spread evenly over the past weeks.
        let fillerHours = [9, 10, 11, 14, 15, 16]
        for course in courses {
            guard let subject = subjectsByCode[course.code] else { continue }
            let total = course.present + course.plainAbsent
            guard total > 0 else { continue }
            var placed = 0
            var hourCursor = 0
            var daysAgo = 69
            while placed < total, daysAgo >= 1 {
                let day = calendar.date(byAdding: .day, value: -daysAgo, to: today)
                if let day, calendar.component(.weekday, from: day) != 1 {
                    var placedToday = false
                    for _ in 0..<fillerHours.count where placed < total {
                        let hour = fillerHours[hourCursor % fillerHours.count]
                        hourCursor += 1
                        let key = "\(daysAgo)-\(hour)"
                        if usedSlots.contains(key) { continue }
                        // One filler per subject per day keeps a believable load.
                        if placedToday { break }
                        guard let classStart = date(daysAgo: daysAgo, hour: hour) else { continue }
                        usedSlots.insert(key)
                        let isPresent = (placed + 1) * course.present / total > placed * course.present / total
                        insertClass(subject, start: classStart, status: isPresent ? .present : .absent)
                        placed += 1
                        placedToday = true
                    }
                }
                daysAgo -= 1
            }
        }

        // Shot-day classes stay unmarked, so no count depends on capture time
        // and no future class can render as Present.
        let shotWeekday = calendar.component(.weekday, from: shotDay)
        for (code, hour) in [("CSC233", 9), ("CSC232", 11), ("STA231", 14)] {
            guard let subject = subjectsByCode[code] else { continue }
            context.insert(TimetableSlot(weekday: shotWeekday, hour: hour, minute: 0, subject: subject, semester: semester))
            var comps = calendar.dateComponents([.year, .month, .day], from: shotDay)
            comps.hour = hour
            comps.minute = 0
            if let classStart = calendar.date(from: comps) {
                insertClass(subject, start: classStart, status: .unmarked)
            }
        }

        ModelContextSave.save(context, operation: "PreviewContainer.seedScreenshots")
    }

    @MainActor
    static func seed(into context: ModelContext) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        guard let start = calendar.date(byAdding: .weekOfYear, value: -14, to: today),
              let instructionEnd = calendar.date(byAdding: .weekOfYear, value: 4, to: today),
              let end = calendar.date(byAdding: .weekOfYear, value: 6, to: today)
        else { return }

        let semester = Semester(
            name: "BSc CS · Sem 3",
            number: 3,
            startDate: start,
            endDate: end,
            instructionEndDate: instructionEnd,
            aggregateMinPercent: 85
        )
        context.insert(semester)

        // CHRIST-style BSc Computer Science papers (codes shown in UI).
        struct CourseSpec {
            var code: String
            var expectedHours: Int
            var minWith: Double
            var minWithout: Double?
            /// (weekday 1=Sun…7=Sat, hour 6–17)
            var slots: [(weekday: Int, hour: Int)]
            /// Per-course absence rhythm so standings differ per subject
            /// (a past class in each slot stream is absent when index % every == phase).
            var absentEvery: Int = 5
            var absentPhase: Int = 1
        }

        let courses: [CourseSpec] = [
            .init(code: "CSC231", expectedHours: 60, minWith: 75, minWithout: 85, slots: [(2, 9), (4, 9), (6, 10)], absentEvery: 5, absentPhase: 1),
            .init(code: "CSC232", expectedHours: 60, minWith: 75, minWithout: nil, slots: [(2, 10), (5, 9)], absentEvery: 4, absentPhase: 2),
            .init(code: "CSC233", expectedHours: 45, minWith: 75, minWithout: nil, slots: [(3, 9), (5, 11)], absentEvery: 6, absentPhase: 0),
            .init(code: "CSC234", expectedHours: 60, minWith: 75, minWithout: 85, slots: [(3, 10), (6, 11)], absentEvery: 5, absentPhase: 3),
            .init(code: "CSC235", expectedHours: 45, minWith: 75, minWithout: nil, slots: [(4, 11), (6, 9)], absentEvery: 7, absentPhase: 2),
            .init(code: "MAT231", expectedHours: 60, minWith: 75, minWithout: nil, slots: [(2, 11), (4, 10)], absentEvery: 4, absentPhase: 1),
            .init(code: "STA231", expectedHours: 45, minWith: 75, minWithout: nil, slots: [(3, 11), (5, 10)], absentEvery: 6, absentPhase: 4),
            .init(code: "ENG231", expectedHours: 30, minWith: 75, minWithout: nil, slots: [(2, 14)], absentEvery: 8, absentPhase: 3),
            .init(code: "CSC331", expectedHours: 60, minWith: 75, minWithout: 85, slots: [(3, 14), (5, 14)], absentEvery: 5, absentPhase: 0),
            .init(code: "CSC332", expectedHours: 45, minWith: 75, minWithout: nil, slots: [(4, 14), (6, 14)], absentEvery: 7, absentPhase: 5),
            .init(code: "CSC333", expectedHours: 45, minWith: 75, minWithout: nil, slots: [(2, 15), (5, 15)], absentEvery: 4, absentPhase: 3),
            .init(code: "CSC334", expectedHours: 45, minWith: 75, minWithout: nil, slots: [(3, 15), (4, 15)], absentEvery: 6, absentPhase: 2),
            .init(code: "AEC231", expectedHours: 30, minWith: 75, minWithout: nil, slots: [(6, 15)], absentEvery: 9, absentPhase: 4),
        ]

        var subjects: [Subject] = []
        for course in courses {
            let subject = Subject(
                name: course.code,
                code: course.code,
                credits: 0,
                minPercentWithClaims: course.minWith,
                minPercentWithoutClaims: course.minWithout,
                expectedHours: course.expectedHours,
                semester: semester
            )
            context.insert(subject)
            subjects.append(subject)
            for slot in course.slots {
                context.insert(
                    TimetableSlot(
                        weekday: slot.weekday,
                        hour: slot.hour,
                        minute: 0,
                        subject: subject,
                        semester: semester
                    )
                )
            }
        }

        var claimCount = 0
        for (courseIndex, course) in courses.enumerated() {
            let subject = subjects[courseIndex]
            var subjectClaimCounter = courseIndex * 7
            for slot in course.slots {
                claimCount += seedClasses(
                    for: subject,
                    weekday: slot.weekday,
                    hour: slot.hour,
                    from: start,
                    through: today,
                    futureWeeks: 3,
                    absentEvery: course.absentEvery,
                    absentPhase: course.absentPhase,
                    claimCounter: &subjectClaimCounter,
                    in: context,
                    calendar: calendar
                )
            }
        }

        // Guarantee ≥50 claims if the pattern under-produced.
        if claimCount < 50 {
            let extrasNeeded = 50 - claimCount
            let candidates = subjects.flatMap(\.classList).filter {
                $0.status == .absent && $0.claim == nil && $0.start <= .now
            }
            for (offset, instance) in candidates.prefix(extrasNeeded).enumerated() {
                let types: [ClaimType] = [.extracurricular, .medical, .cpcg]
                let statuses: [ClaimStatus] = [.credited, .submitted, .planned, .rejected]
                let type = types[offset % types.count]
                let note = eventNotes[type]?[offset % (eventNotes[type]?.count ?? 1)] ?? ""
                let claim = Claim(
                    type: type,
                    status: statuses[offset % statuses.count],
                    filedOn: instance.start,
                    note: note,
                    classInstance: instance
                )
                context.insert(claim)
                instance.claim = claim
            }
        }

        ModelContextSave.save(context, operation: "PreviewContainer.seed")
    }

    /// Returns number of claims inserted.
    @MainActor
    @discardableResult
    private static func seedClasses(
        for subject: Subject,
        weekday: Int,
        hour: Int,
        from start: Date,
        through today: Date,
        futureWeeks: Int,
        absentEvery: Int,
        absentPhase: Int,
        claimCounter: inout Int,
        in context: ModelContext,
        calendar: Calendar
    ) -> Int {
        let batch = UUID()
        var day = calendar.startOfDay(for: start)
        guard let rangeEnd = calendar.date(byAdding: .weekOfYear, value: futureWeeks, to: today)
        else { return 0 }
        var index = 0
        var claims = 0

        while day <= rangeEnd {
            if calendar.component(.weekday, from: day) == weekday {
                var comps = calendar.dateComponents([.year, .month, .day], from: day)
                comps.hour = hour
                comps.minute = 0
                if let classStart = calendar.date(from: comps),
                   let classEnd = calendar.date(byAdding: .hour, value: 1, to: classStart) {
                    let status: AttendanceStatus
                    if classStart > .now {
                        status = .unmarked
                    } else if index % max(2, absentEvery) == absentPhase % max(2, absentEvery) {
                        status = .absent
                    } else {
                        status = .present
                    }
                    let instance = ClassInstance(
                        start: classStart,
                        end: classEnd,
                        status: status,
                        origin: .generated,
                        generationBatchID: batch,
                        subject: subject
                    )
                    context.insert(instance)

                    if status == .absent {
                        // Three of every four absences carry a claim; the rest stay plain.
                        let n = claimCounter
                        claimCounter += 1
                        if n % 4 != 3 {
                            let types: [ClaimType] = [.extracurricular, .medical, .cpcg]
                            let type = types[n % types.count]
                            let claimStatus: ClaimStatus
                            switch n % 11 {
                            case 0: claimStatus = .rejected
                            case 1, 2: claimStatus = .planned
                            case 3, 4: claimStatus = .submitted
                            default: claimStatus = .credited
                            }
                            let pool = eventNotes[type] ?? []
                            let claim = Claim(
                                type: type,
                                status: claimStatus,
                                filedOn: classStart,
                                note: pool.isEmpty ? "" : pool[n % pool.count],
                                classInstance: instance
                            )
                            context.insert(claim)
                            instance.claim = claim
                            claims += 1
                        }
                    }
                    index += 1
                }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return claims
    }
}

extension View {
    func previewContainer() -> some View {
        modelContainer(PreviewContainer.make())
    }
}
