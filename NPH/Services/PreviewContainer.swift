//
//  PreviewContainer.swift
//  NPH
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

    @MainActor
    static func seed(into context: ModelContext) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        guard let start = calendar.date(byAdding: .weekOfYear, value: -4, to: today),
              let end = calendar.date(byAdding: .weekOfYear, value: 8, to: today)
        else { return }

        let semester = Semester(
            name: "Sem 1",
            number: 1,
            startDate: start,
            endDate: end,
            status: .active,
            aggregateMinPercent: 85
        )
        context.insert(semester)

        let maths = Subject(
            name: "Mathematics",
            code: "MA101",
            credits: 4,
            gradingType: .graded,
            minPercentWithClaims: 75,
            minPercentWithoutClaims: 85,
            expectedHours: 60,
            semester: semester
        )
        let physics = Subject(
            name: "Physics",
            code: "PH101",
            credits: 3,
            gradingType: .graded,
            minPercentWithClaims: 75,
            expectedHours: 45,
            semester: semester
        )
        context.insert(maths)
        context.insert(physics)

        let slots: [(Subject, Int, Int)] = [
            (maths, 2, 9),
            (maths, 4, 11),
            (physics, 3, 10),
            (physics, 5, 14),
        ]
        for (subject, weekday, hour) in slots {
            context.insert(
                TimetableSlot(
                    weekday: weekday,
                    hour: hour,
                    minute: 0,
                    subject: subject,
                    semester: semester
                )
            )
        }

        seedClasses(for: maths, weekday: 2, hour: 9, from: start, weeks: 6, in: context, calendar: calendar)
        seedClasses(for: maths, weekday: 4, hour: 11, from: start, weeks: 6, in: context, calendar: calendar)
        seedClasses(for: physics, weekday: 3, hour: 10, from: start, weeks: 6, in: context, calendar: calendar)
        seedClasses(for: physics, weekday: 5, hour: 14, from: start, weeks: 6, in: context, calendar: calendar)

        // Partial marks — CIA scaled into internals contribution; attendance auto from %
        context.insert(Assessment(name: "CIA 1", maxMarks: 50, scaledToMarks: 30, weightPercent: 30, scoredMarks: 42, gradedOn: .now, subject: maths))
        context.insert(Assessment(name: "Attendance", maxMarks: 5, scaledToMarks: 5, weightPercent: 5, kind: .attendance, subject: maths))
        context.insert(Assessment(name: "ESE", maxMarks: 100, scaledToMarks: 70, weightPercent: 70, scoredMarks: nil, subject: maths))
        context.insert(Assessment(name: "CIA 1", maxMarks: 50, scaledToMarks: 40, weightPercent: 40, scoredMarks: 35, gradedOn: .now, subject: physics))
        context.insert(Assessment(name: "ESE", maxMarks: 100, scaledToMarks: 60, weightPercent: 60, scoredMarks: nil, subject: physics))

        try? context.save()
    }

    @MainActor
    private static func seedClasses(
        for subject: Subject,
        weekday: Int,
        hour: Int,
        from start: Date,
        weeks: Int,
        in context: ModelContext,
        calendar: Calendar
    ) {
        let batch = UUID()
        var day = calendar.startOfDay(for: start)
        guard let rangeEnd = calendar.date(byAdding: .weekOfYear, value: weeks, to: start) else { return }
        var index = 0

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
                        switch index % 5 {
                        case 0: status = .absent
                        case 1: status = .unmarked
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

                    if status == .absent, index % 5 == 0 {
                        let claim = Claim(
                            type: index % 10 == 0 ? .medical : .extracurricular,
                            status: index % 10 == 0 ? .submitted : .credited,
                            filedOn: classStart,
                            note: "Preview claim",
                            classInstance: instance
                        )
                        context.insert(claim)
                        instance.claim = claim
                    }
                    index += 1
                }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
    }
}

extension View {
    func previewContainer() -> some View {
        modelContainer(PreviewContainer.make())
    }
}
