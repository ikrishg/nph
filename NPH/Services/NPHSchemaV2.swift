//
//  NPHSchemaV2.swift
//  NPH
//
//  FROZEN V2 schema snapshot — mirrors the live models as of SchemaV2.
//  Changes from V1: Assessment model removed; Subject gradingType/
//  countsTowardCGPA/officialFinalGrade and Semester status/officialSGPA/
//  officialCreditsEarned removed (all unused); Semester.uuid and
//  Subject.isValueAdded added. Never edit this snapshot or V1's —
//  future changes go in NPHSchemaV3 with a stage from V2.
//

import Foundation
import SwiftData

enum NPHSchemaV2: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [
            Semester.self,
            Subject.self,
            ClassInstance.self,
            Claim.self,
            TimetableSlot.self,
            Blackout.self,
        ]
    }

    @Model
    final class Semester {
        var uuid: UUID = UUID()
        var name: String = ""
        var number: Int = 0
        var startDate: Date = Date.distantPast
        var endDate: Date = Date.distantFuture
        var instructionEndDate: Date?
        var aggregateMinPercent: Double = 85

        @Relationship(deleteRule: .cascade, inverse: \Subject.semester)
        var subjects: [Subject]? = []

        @Relationship(deleteRule: .cascade, inverse: \TimetableSlot.semester)
        var timetableSlots: [TimetableSlot]? = []

        @Relationship(deleteRule: .cascade, inverse: \Blackout.semester)
        var blackouts: [Blackout]? = []

        init() {}
    }

    @Model
    final class Subject {
        var name: String = ""
        var code: String = ""
        var credits: Int = 0
        var isValueAdded: Bool = false
        var minPercentWithClaims: Double = 75
        var minPercentWithoutClaims: Double?
        var expectedHours: Int = 0
        var firstClassDate: Date?
        var lastClassDate: Date?

        var semester: Semester?

        @Relationship(deleteRule: .cascade, inverse: \ClassInstance.subject)
        var classes: [ClassInstance]? = []

        @Relationship(deleteRule: .nullify, inverse: \TimetableSlot.subject)
        var timetableSlots: [TimetableSlot]? = []

        init() {}
    }

    @Model
    final class ClassInstance {
        var start: Date = Date()
        var end: Date = Date()
        var status: AttendanceStatus = AttendanceStatus.unmarked
        var origin: ClassOrigin = ClassOrigin.generated
        var generationBatchID: UUID?

        var subject: Subject?

        @Relationship(deleteRule: .cascade, inverse: \Claim.classInstance)
        var claim: Claim?

        init() {}
    }

    @Model
    final class Claim {
        var type: ClaimType = ClaimType.extracurricular
        var status: ClaimStatus = ClaimStatus.planned
        var filedOn: Date?
        var note: String = ""

        var classInstance: ClassInstance?

        init() {}
    }

    @Model
    final class TimetableSlot {
        var weekday: Int = 2
        var hour: Int = 9
        var minute: Int = 0
        var durationMinutes: Int = 60

        var subject: Subject?
        var semester: Semester?

        init() {}
    }

    @Model
    final class Blackout {
        var startDate: Date = Date.distantPast
        var endDate: Date = Date.distantFuture
        var note: String = ""

        var semester: Semester?

        init() {}
    }
}
