//
//  ClassGeneratorTests.swift
//  NPHTests
//

import Foundation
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
}
