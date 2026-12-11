//
//  ClaimsGroupingTests.swift
//  NPHTests
//

import Foundation
import SwiftData
import Testing
@testable import NPH

struct ClaimsGroupingTests {
    private let calendar = Calendar(identifier: .gregorian)

    private func date(year: Int = 2026, month: Int = 3, day: Int = 10, hour: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: 0))!
    }

    @Test func normalizedEventNameIgnoresCaseAndWhitespace() {
        #expect(ClaimsView.normalizedEventName("  Tech  Fest  ") == "tech fest")
        #expect(ClaimsView.normalizedEventName("Tech fest") == ClaimsView.normalizedEventName("TECH FEST"))
    }

    @Test @MainActor func mergesContinuousSameEventWithin24h() throws {
        let container = ModelContainerFactory.make(inMemory: true)
        let context = container.mainContext

        let c1 = makeClaim(
            context: context,
            start: date(hour: 9),
            end: date(hour: 10),
            note: "Tech Fest",
            status: .planned,
            type: .extracurricular
        )
        let c2 = makeClaim(
            context: context,
            start: date(hour: 10),
            end: date(hour: 11),
            note: "tech fest",
            status: .planned,
            type: .extracurricular
        )
        try context.save()

        let groups = ClaimsView.groupedContinuousClaims([c1, c2])
        #expect(groups.count == 1)
        #expect(groups[0].claims.count == 2)
    }

    @Test @MainActor func doesNotMergeDifferentStatusOrType() throws {
        let container = ModelContainerFactory.make(inMemory: true)
        let context = container.mainContext

        let base = date(hour: 9)
        let c1 = makeClaim(context: context, start: base, end: date(hour: 10), note: "Event", status: .planned, type: .extracurricular)
        let c2 = makeClaim(context: context, start: date(hour: 10), end: date(hour: 11), note: "Event", status: .submitted, type: .extracurricular)
        let c3 = makeClaim(context: context, start: date(hour: 11), end: date(hour: 12), note: "Event", status: .planned, type: .medical)
        try context.save()

        let groups = ClaimsView.groupedContinuousClaims([c1, c2, c3])
        #expect(groups.count == 3)
    }

    @Test @MainActor func doesNotMergeDifferentEventNames() throws {
        let container = ModelContainerFactory.make(inMemory: true)
        let context = container.mainContext

        let c1 = makeClaim(context: context, start: date(hour: 9), end: date(hour: 10), note: "Fest A", status: .planned, type: .extracurricular)
        let c2 = makeClaim(context: context, start: date(hour: 10), end: date(hour: 11), note: "Fest B", status: .planned, type: .extracurricular)
        try context.save()

        let groups = ClaimsView.groupedContinuousClaims([c1, c2])
        #expect(groups.count == 2)
    }

    @MainActor
    private func makeClaim(
        context: ModelContext,
        start: Date,
        end: Date,
        note: String,
        status: ClaimStatus,
        type: ClaimType
    ) -> Claim {
        let instance = ClassInstance(start: start, end: end, status: .absent)
        context.insert(instance)
        let claim = Claim(type: type, status: status, filedOn: start, note: note, classInstance: instance)
        context.insert(claim)
        instance.claim = claim
        return claim
    }
}
