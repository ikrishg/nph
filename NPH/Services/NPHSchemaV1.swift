//
//  NPHSchemaV1.swift
//  NPH
//
//  FROZEN V1 schema snapshot. These nested models mirror the stored shape of
//  the live models as first shipped — never edit them. Future model changes
//  go in NPHSchemaV2 with a MigrationStage from V1 (see ticket #12).
//  Known partial freeze: snapshots reuse the live DomainEnums types, so
//  adding/removing an enum case is also a V2 migration, not a free edit.
//  Editing a live model no longer mutates V1's hash; without this freeze the
//  next property edit would change the V1 hash, fail both open attempts, and
//  the fallback path would back up (effectively wipe) the user's store.
//

import Foundation
import SwiftData

enum NPHSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [
            Semester.self,
            Subject.self,
            ClassInstance.self,
            Claim.self,
            Assessment.self,
            TimetableSlot.self,
            Blackout.self,
        ]
    }

    @Model
    final class Semester {
        var name: String = ""
        var number: Int = 0
        var startDate: Date = Date.distantPast
        var endDate: Date = Date.distantFuture
        var instructionEndDate: Date?
        var status: SemesterStatus = SemesterStatus.active
        var officialSGPA: Double?
        var officialCreditsEarned: Int?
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
        var gradingType: GradingType = GradingType.graded
        var countsTowardCGPA: Bool = true
        var minPercentWithClaims: Double = 75
        var minPercentWithoutClaims: Double?
        var expectedHours: Int = 0
        var firstClassDate: Date?
        var lastClassDate: Date?
        var officialFinalGrade: Double?

        var semester: Semester?

        @Relationship(deleteRule: .cascade, inverse: \ClassInstance.subject)
        var classes: [ClassInstance]? = []

        @Relationship(deleteRule: .cascade, inverse: \Assessment.subject)
        var assessments: [Assessment]? = []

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
    final class Assessment {
        var name: String = ""
        var maxMarks: Double = 0
        var scaledToMarks: Double = 0
        var weightPercent: Double = 0
        var scoredMarks: Double?
        var gradedOn: Date?
        var kind: AssessmentKind = AssessmentKind.standard

        var subject: Subject?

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
