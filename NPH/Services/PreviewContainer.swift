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
            status: .active,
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
        }

        let courses: [CourseSpec] = [
            .init(code: "CSC231", expectedHours: 60, minWith: 75, minWithout: 85, slots: [(2, 9), (4, 9), (6, 10)]),
            .init(code: "CSC232", expectedHours: 60, minWith: 75, minWithout: nil, slots: [(2, 10), (5, 9)]),
            .init(code: "CSC233", expectedHours: 45, minWith: 75, minWithout: nil, slots: [(3, 9), (5, 11)]),
            .init(code: "CSC234", expectedHours: 60, minWith: 75, minWithout: 85, slots: [(3, 10), (6, 11)]),
            .init(code: "CSC235", expectedHours: 45, minWith: 75, minWithout: nil, slots: [(4, 11), (6, 9)]),
            .init(code: "MAT231", expectedHours: 60, minWith: 75, minWithout: nil, slots: [(2, 11), (4, 10)]),
            .init(code: "STA231", expectedHours: 45, minWith: 75, minWithout: nil, slots: [(3, 11), (5, 10)]),
            .init(code: "ENG231", expectedHours: 30, minWith: 75, minWithout: nil, slots: [(2, 14)]),
            .init(code: "CSC331", expectedHours: 60, minWith: 75, minWithout: 85, slots: [(3, 14), (5, 14)]),
            .init(code: "CSC332", expectedHours: 45, minWith: 75, minWithout: nil, slots: [(4, 14), (6, 14)]),
            .init(code: "CSC333", expectedHours: 45, minWith: 75, minWithout: nil, slots: [(2, 15), (5, 15)]),
            .init(code: "CSC334", expectedHours: 45, minWith: 75, minWithout: nil, slots: [(3, 15), (4, 15)]),
            .init(code: "AEC231", expectedHours: 30, minWith: 75, minWithout: nil, slots: [(6, 15)]),
        ]

        var subjects: [Subject] = []
        for course in courses {
            let subject = Subject(
                name: course.code,
                code: course.code,
                credits: 0,
                gradingType: .notGraded,
                countsTowardCGPA: false,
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
            for slot in course.slots {
                claimCount += seedClasses(
                    for: subject,
                    weekday: slot.weekday,
                    hour: slot.hour,
                    from: start,
                    through: today,
                    futureWeeks: 3,
                    claimSalt: courseIndex * 17 + slot.hour,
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
                let claim = Claim(
                    type: types[offset % types.count],
                    status: statuses[offset % statuses.count],
                    filedOn: instance.start,
                    note: offset % 4 == 0 ? "Cultural fest duty" : "",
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
        claimSalt: Int,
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
                    } else {
                        // ~72% present, rest absent for a realistic mid-semester standing.
                        switch (index + claimSalt) % 7 {
                        case 0, 1: status = .absent
                        default: status = .present
                        }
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
                        let roll = (index + claimSalt) % 5
                        if roll != 0 {
                            let type: ClaimType
                            switch (index + claimSalt) % 3 {
                            case 0: type = .extracurricular
                            case 1: type = .medical
                            default: type = .cpcg
                            }
                            let claimStatus: ClaimStatus
                            switch (index + claimSalt) % 11 {
                            case 0: claimStatus = .rejected
                            case 1, 2: claimStatus = .planned
                            case 3, 4: claimStatus = .submitted
                            default: claimStatus = .credited
                            }
                            let claim = Claim(
                                type: type,
                                status: claimStatus,
                                filedOn: classStart,
                                note: type == .medical ? "Clinic visit" : "",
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
