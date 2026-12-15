//
//  SemesterSelectionTests.swift
//  NPHTests
//

import Foundation
import XCTest
@testable import NPH

final class SemesterSelectionTests: XCTestCase {
    private let calendar = Calendar(identifier: .gregorian)

    private func candidate(
        number: Int,
        start: DateComponents,
        end: DateComponents
    ) -> SemesterSelectionCandidate {
        let startDate = calendar.date(from: start)!
        let endDate = calendar.date(from: end)!
        return SemesterSelectionCandidate(number: number, startDate: startDate, endDate: endDate)
    }

    func testResolvePrefersStoredNumber() {
        let sem1 = candidate(number: 1, start: DateComponents(year: 2025, month: 1, day: 1), end: DateComponents(year: 2025, month: 6, day: 30))
        let sem2 = candidate(number: 2, start: DateComponents(year: 2025, month: 7, day: 1), end: DateComponents(year: 2025, month: 12, day: 31))
        let now = calendar.date(from: DateComponents(year: 2025, month: 8, day: 1))!

        let resolved = SemesterSelectionLogic.resolve(from: [sem1, sem2], now: now, preferredNumber: 1)
        XCTAssertEqual(resolved?.number, 1)
    }

    func testResolveFallsBackToContainingSemesterWhenNoPreference() {
        let sem1 = candidate(number: 1, start: DateComponents(year: 2025, month: 1, day: 1), end: DateComponents(year: 2025, month: 6, day: 30))
        let sem2 = candidate(number: 2, start: DateComponents(year: 2025, month: 7, day: 1), end: DateComponents(year: 2025, month: 12, day: 31))
        let now = calendar.date(from: DateComponents(year: 2025, month: 8, day: 1))!

        let resolved = SemesterSelectionLogic.resolve(from: [sem1, sem2], now: now, preferredNumber: nil)
        XCTAssertEqual(resolved?.number, 2)
    }

    func testReconcileClearsStaleStoredNumberAfterDelete() {
        let sem2 = candidate(number: 2, start: DateComponents(year: 2025, month: 7, day: 1), end: DateComponents(year: 2025, month: 12, day: 31))
        let now = calendar.date(from: DateComponents(year: 2025, month: 8, day: 1))!

        let (resolved, stored) = SemesterSelectionLogic.reconcileStoredNumber(1, semesters: [sem2], now: now)
        XCTAssertEqual(resolved?.number, 2)
        XCTAssertEqual(stored, 2)
    }

    func testPreferredNumberNilWhenStoredSemesterMissing() {
        let sem2 = candidate(number: 2, start: DateComponents(year: 2025, month: 7, day: 1), end: DateComponents(year: 2025, month: 12, day: 31))
        XCTAssertNil(SemesterSelectionLogic.preferredNumber(fromStored: 1, among: [sem2]))
    }

    func testDisambiguateDuplicateNumbersPrefersContainingToday() {
        let duplicateA = candidate(
            number: 1,
            start: DateComponents(year: 2025, month: 1, day: 1),
            end: DateComponents(year: 2025, month: 6, day: 30)
        )
        let duplicateB = candidate(
            number: 1,
            start: DateComponents(year: 2025, month: 7, day: 1),
            end: DateComponents(year: 2025, month: 12, day: 31)
        )
        let now = calendar.date(from: DateComponents(year: 2025, month: 8, day: 1))!

        let resolved = SemesterSelectionLogic.resolve(
            from: [duplicateA, duplicateB],
            now: now,
            preferredNumber: 1
        )
        XCTAssertEqual(resolved?.startDate, duplicateB.startDate)
    }

    func testNextSemesterDefaultsIncrement() {
        let sem1 = candidate(number: 1, start: DateComponents(year: 2025, month: 1, day: 1), end: DateComponents(year: 2025, month: 6, day: 30))
        let sem3 = candidate(number: 3, start: DateComponents(year: 2025, month: 7, day: 1), end: DateComponents(year: 2025, month: 12, day: 31))
        let defaults = SemesterSelectionLogic.nextSemesterNumberDefaults(among: [sem1, sem3])
        XCTAssertEqual(defaults.number, 4)
        XCTAssertEqual(defaults.name, "Sem 4")
    }

    func testDataIsolationUsesDistinctSemesterNumbers() {
        let sem1 = candidate(number: 1, start: DateComponents(year: 2024, month: 1, day: 1), end: DateComponents(year: 2024, month: 6, day: 30))
        let sem2 = candidate(number: 2, start: DateComponents(year: 2024, month: 7, day: 1), end: DateComponents(year: 2024, month: 12, day: 31))
        let pickFirst = SemesterSelectionLogic.resolve(from: [sem1, sem2], now: .now, preferredNumber: 1)
        let pickSecond = SemesterSelectionLogic.resolve(from: [sem1, sem2], now: .now, preferredNumber: 2)
        XCTAssertEqual(pickFirst?.number, 1)
        XCTAssertEqual(pickSecond?.number, 2)
        XCTAssertNotEqual(pickFirst, pickSecond)
    }

    func testOverlapsInclusiveBoundaries() {
        let calendar = Calendar(identifier: .gregorian)
        let a = candidate(number: 1, start: DateComponents(year: 2026, month: 1, day: 1), end: DateComponents(year: 2026, month: 6, day: 30))
        let touching = candidate(number: 2, start: DateComponents(year: 2026, month: 6, day: 30), end: DateComponents(year: 2026, month: 12, day: 31))
        let adjacent = candidate(number: 3, start: DateComponents(year: 2026, month: 7, day: 1), end: DateComponents(year: 2026, month: 12, day: 31))
        XCTAssertTrue(a.overlaps(touching, calendar: calendar))
        XCTAssertTrue(touching.overlaps(a, calendar: calendar))
        XCTAssertFalse(a.overlaps(adjacent, calendar: calendar))
    }
}
