//
//  Semester.swift
//  NPH
//

import Foundation
import SwiftData

@Model
final class Semester {
    /// Stable selection identity (SchemaV2): AppStorage selection survives
    /// number edits and CloudKit duplicate numbers.
    var uuid: UUID = UUID()
    var name: String = ""
    var number: Int = 0
    var startDate: Date = Date.distantPast
    /// Official semester end (may include exams after classes stop).
    var endDate: Date = Date.distantFuture
    /// Last day that still has classes. Generation uses this when set; otherwise `endDate`.
    var instructionEndDate: Date?
    var aggregateMinPercent: Double = 85

    /// Inclusive end of class generation (instruction end, else semester end).
    var classGenerationEndDate: Date {
        instructionEndDate ?? endDate
    }

    /// CloudKit requires every relationship to be optional (including to-many).
    @Relationship(deleteRule: .cascade, inverse: \Subject.semester)
    var subjects: [Subject]? = []

    @Relationship(deleteRule: .cascade, inverse: \TimetableSlot.semester)
    var timetableSlots: [TimetableSlot]? = []

    @Relationship(deleteRule: .cascade, inverse: \Blackout.semester)
    var blackouts: [Blackout]? = []

    var subjectList: [Subject] { subjects ?? [] }
    var timetableSlotList: [TimetableSlot] { timetableSlots ?? [] }
    var blackoutList: [Blackout] { blackouts ?? [] }

    init(
        name: String,
        number: Int,
        startDate: Date,
        endDate: Date,
        instructionEndDate: Date? = nil,
        aggregateMinPercent: Double = 85,
        uuid: UUID = UUID()
    ) {
        self.uuid = uuid
        self.name = name
        self.number = number
        self.startDate = startDate
        self.endDate = endDate
        self.instructionEndDate = instructionEndDate
        self.aggregateMinPercent = aggregateMinPercent
        self.subjects = []
        self.timetableSlots = []
        self.blackouts = []
    }

    func isBlackedOut(_ date: Date, calendar: Calendar = .current) -> Bool {
        blackoutList.contains { $0.contains(date, calendar: calendar) }
    }

    func blackout(covering date: Date, calendar: Calendar = .current) -> Blackout? {
        blackoutList.first { $0.contains(date, calendar: calendar) }
    }
}
