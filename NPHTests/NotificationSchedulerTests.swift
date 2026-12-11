//
//  NotificationSchedulerTests.swift
//  NPHTests
//

import Foundation
import Testing
@testable import NPH

struct NotificationSchedulerTests {
    private let calendar = Calendar(identifier: .gregorian)

    private func slot(hour: Int, day: Int = 10) -> NotificationContiguousRuns.TimedClass {
        let start = calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: 0))!
        let end = calendar.date(byAdding: .hour, value: 1, to: start)!
        return NotificationContiguousRuns.TimedClass(start: start, end: end)
    }

    @Test func soundOnlyOnLastOfBackToBackRun() {
        let classes = [slot(hour: 9), slot(hour: 10), slot(hour: 11)]
        let flags = NotificationContiguousRuns.soundFlags(for: classes, calendar: calendar)
        #expect(flags == [false, false, true])
    }

    @Test func gapStartsNewRun() {
        let classes = [slot(hour: 9), slot(hour: 11)]
        let flags = NotificationContiguousRuns.soundFlags(for: classes, calendar: calendar)
        #expect(flags == [true, true])
    }

    @Test func singleClassPlaysSound() {
        let flags = NotificationContiguousRuns.soundFlags(for: [slot(hour: 9)], calendar: calendar)
        #expect(flags == [true])
    }

    @Test func dayThreadIdentifierStablePerDay() {
        let morning = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 9))!
        let afternoon = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 15))!
        let nextDay = calendar.date(from: DateComponents(year: 2026, month: 3, day: 11, hour: 9))!
        #expect(
            NotificationContiguousRuns.dayThreadIdentifier(for: morning, calendar: calendar)
                == NotificationContiguousRuns.dayThreadIdentifier(for: afternoon, calendar: calendar)
        )
        #expect(
            NotificationContiguousRuns.dayThreadIdentifier(for: morning, calendar: calendar)
                != NotificationContiguousRuns.dayThreadIdentifier(for: nextDay, calendar: calendar)
        )
    }
}
