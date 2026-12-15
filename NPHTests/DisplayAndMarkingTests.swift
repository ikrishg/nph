//
//  DisplayAndMarkingTests.swift
//  NPHTests
//

import Foundation
import SwiftData
import Testing
@testable import NPH

struct DisplayTests {
    private func date(hour: Int, minute: Int, day: Int = 11, month: Int = 9, year: Int = 2026) -> Date {
        Calendar.current.date(
            from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        )!
    }

    @Test func classTimeFormatIs24HourEnGB() {
        #expect(ClassTimeFormat.time(date(hour: 9, minute: 5)) == "09:05")
        #expect(ClassTimeFormat.time(date(hour: 0, minute: 0)) == "00:00")
        #expect(ClassTimeFormat.time(date(hour: 12, minute: 0)) == "12:00")
        #expect(ClassTimeFormat.time(date(hour: 13, minute: 0)) == "13:00")
        #expect(ClassTimeFormat.time(date(hour: 23, minute: 59)) == "23:59")
    }

    @Test func classTimeFormatRangeAndDay() {
        let start = date(hour: 9, minute: 0)
        let end = date(hour: 10, minute: 0)
        #expect(ClassTimeFormat.range(start: start, end: end) == "09:00–10:00")
        // 11 Sep 2026 is a Friday.
        #expect(ClassTimeFormat.day(start) == "Fri 11 Sep")
        #expect(ClassTimeFormat.dayAndTime(start) == "Fri 11 Sep 09:00")
    }

    @Test func standingBandBoundaries() {
        #expect(StandingBand.band(forPercent: 100) == .green)
        #expect(StandingBand.band(forPercent: 85.1) == .green)
        #expect(StandingBand.band(forPercent: 85) == .orange)
        #expect(StandingBand.band(forPercent: 80.1) == .orange)
        #expect(StandingBand.band(forPercent: 80) == .amber)
        #expect(StandingBand.band(forPercent: 75.1) == .amber)
        #expect(StandingBand.band(forPercent: 75) == .red)
        #expect(StandingBand.band(forPercent: 0) == .red)
    }
}

@MainActor
struct MarkAllTests {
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
        hour: Int,
        status: AttendanceStatus,
        in context: ModelContext
    ) -> ClassInstance {
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 12, hour: hour))!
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

    @Test func markAllMarksUnmarkedRows() throws {
        let container = makeContainer() // retained: mainContext alone releases the container
        let context = container.mainContext
        let subject = makeSubject(in: context)
        let first = row(subject: subject, hour: 9, status: .unmarked, in: context)
        let second = row(subject: subject, hour: 10, status: .unmarked, in: context)
        try context.save()

        AttendanceMarking.markAll([first, second], status: .present, in: context)

        #expect(first.status == .present)
        #expect(second.status == .present)
    }

    @Test func markAllAbsentKeepsClaimPresentRemovesIt() throws {
        let container = makeContainer() // retained: mainContext alone releases the container
        let context = container.mainContext
        let subject = makeSubject(in: context)
        let claimed = row(subject: subject, hour: 9, status: .absent, in: context)
        let claim = Claim(type: .medical, classInstance: claimed)
        context.insert(claim)
        claimed.claim = claim
        try context.save()

        AttendanceMarking.markAll([claimed], status: .absent, in: context)
        #expect(claimed.claim != nil)

        AttendanceMarking.markAll([claimed], status: .present, in: context)
        #expect(claimed.status == .present)
        #expect(claimed.claim == nil)
    }
}
