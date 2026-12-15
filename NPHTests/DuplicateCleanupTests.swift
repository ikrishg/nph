//
//  DuplicateCleanupTests.swift
//  NPHTests
//

import Foundation
import SwiftData
import Testing
@testable import NPH

@MainActor
struct DuplicateCleanupTests {
    private func makeContainer() -> ModelContainer {
        ModelContainerFactory.make(inMemory: true, cloudKit: false)
        }

    private func makeSubject(in context: ModelContext) -> Subject {
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 5))!
        let semester = Semester(
            name: "Sem 1",
            number: 1,
            startDate: start,
            endDate: calendar.date(byAdding: .month, value: 2, to: start)!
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

    private func row(
        subject: Subject,
        start: Date,
        status: AttendanceStatus,
        in context: ModelContext
    ) -> ClassInstance {
        let instance = ClassInstance(
            start: start,
            end: start.addingTimeInterval(3600),
            status: status,
            origin: .generated,
            subject: subject
        )
        context.insert(instance)
        return instance
    }

    @Test func claimedDuplicateWinsOverClaimlessPresent() throws {
        let container = makeContainer() // retained: mainContext alone releases the container
        let context = container.mainContext
        let subject = makeSubject(in: context)
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 12, hour: 9))!

        let present = row(subject: subject, start: start, status: .present, in: context)
        let absentClaimed = row(subject: subject, start: start, status: .absent, in: context)
        let claim = Claim(type: .medical, status: .submitted, note: "clinic", classInstance: absentClaimed)
        context.insert(claim)
        absentClaimed.claim = claim
        try context.save()

        DuplicateCleanup.dedupeClassInstances(in: context)

        let remaining = subject.classList
        #expect(remaining.count == 1)
        #expect(remaining.first?.persistentModelID == absentClaimed.persistentModelID)
        #expect(remaining.first?.persistentModelID != present.persistentModelID)
        #expect(remaining.first?.status == .absent)
        #expect(remaining.first?.claim?.note == "clinic")
    }

    @Test func tieBreakIsDeterministicAbsentBeatsPresent() throws {
        let container = makeContainer()
        let context = container.mainContext
        let subject = makeSubject(in: context)
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 12, hour: 9))!

        // Present inserted first: fetch-order luck must not decide the keeper.
        let present = row(subject: subject, start: start, status: .present, in: context)
        let absent = row(subject: subject, start: start, status: .absent, in: context)
        try context.save()

        DuplicateCleanup.dedupeClassInstances(in: context)

        #expect(subject.classList.count == 1)
        #expect(subject.classList.first?.persistentModelID == absent.persistentModelID)
        #expect(subject.classList.first?.persistentModelID != present.persistentModelID)
    }

    @Test func creditedClaimBeatsPlannedClaimRegardlessOfOrder() throws {
        let container = makeContainer()
        let context = container.mainContext
        let subject = makeSubject(in: context)
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 12, hour: 9))!

        let plannedRow = row(subject: subject, start: start, status: .absent, in: context)
        let creditedRow = row(subject: subject, start: start, status: .absent, in: context)
        let planned = Claim(type: .extracurricular, status: .planned, note: "planned note", classInstance: plannedRow)
        let credited = Claim(type: .medical, status: .credited, note: "credited note", classInstance: creditedRow)
        context.insert(planned)
        context.insert(credited)
        plannedRow.claim = planned
        creditedRow.claim = credited
        try context.save()

        DuplicateCleanup.dedupeClassInstances(in: context)

        #expect(subject.classList.count == 1)
        #expect(subject.classList.first?.claim?.status == ClaimStatus.credited)
        #expect(subject.classList.first?.claim?.persistentModelID == credited.persistentModelID)
    }

    @Test func presentMarkIsNotAdoptedOntoClaimedKeeper() throws {
        let container = makeContainer() // retained: mainContext alone releases the container
        let context = container.mainContext
        let subject = makeSubject(in: context)
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 12, hour: 9))!

        let claimed = row(subject: subject, start: start, status: .unmarked, in: context)
        let present = row(subject: subject, start: start, status: .present, in: context)
        let claim = Claim(type: .medical, status: .planned, note: "clinic", classInstance: claimed)
        context.insert(claim)
        claimed.claim = claim
        try context.save()

        DuplicateCleanup.dedupeClassInstances(in: context)

        // No present+claim zombie: keeper stays unmarked with its claim intact.
        #expect(subject.classList.count == 1)
        #expect(subject.classList.first?.status == .unmarked)
        #expect(subject.classList.first?.claim?.note == "clinic")
        #expect(subject.classList.first?.persistentModelID == claimed.persistentModelID)
        #expect(subject.classList.first?.persistentModelID != present.persistentModelID)
    }

    @Test func twoClaimsForOneSlotFoldNotesIntoKeeper() throws {
        let container = makeContainer() // retained: mainContext alone releases the container
        let context = container.mainContext
        let subject = makeSubject(in: context)
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 12, hour: 9))!

        let first = row(subject: subject, start: start, status: .absent, in: context)
        let second = row(subject: subject, start: start, status: .absent, in: context)
        let firstClaim = Claim(type: .medical, status: .planned, note: "first", classInstance: first)
        let secondClaim = Claim(type: .extracurricular, status: .planned, note: "second note", classInstance: second)
        context.insert(firstClaim)
        context.insert(secondClaim)
        first.claim = firstClaim
        second.claim = secondClaim
        try context.save()

        DuplicateCleanup.dedupeClassInstances(in: context)

        #expect(subject.classList.count == 1)
        let keptNote = subject.classList.first?.claim?.note ?? ""
        #expect(keptNote.contains("first"))
        #expect(keptNote.contains("second note"))
    }
}
