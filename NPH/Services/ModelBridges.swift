//
//  ModelBridges.swift
//  NPH
//
//  Map SwiftData models → engine value types. Keep engines free of SwiftData.
//

import Foundation

extension ClassInstance {
    func asAttendanceInput() -> AttendanceClassInput {
        AttendanceClassInput(
            start: start,
            status: status,
            claim: claim.map { ClaimInput(type: $0.type, status: $0.status) }
        )
    }
}

extension Subject {
    func asAttendanceInput() -> AttendanceSubjectInput {
        AttendanceSubjectInput(
            expectedHours: expectedHours,
            minPercentWithClaims: minPercentWithClaims,
            minPercentWithoutClaims: minPercentWithoutClaims,
            isValueAdded: isValueAdded,
            classes: classList.map { $0.asAttendanceInput() }
        )
    }
}

extension Semester {
    func aggregateAttendance(now: Date = .now) -> AggregateAttendanceResult {
        AttendanceEngine.computeAggregate(
            subjects: subjectList.map { $0.asAttendanceInput() },
            aggregateMinPercent: aggregateMinPercent,
            now: now
        )
    }
}
