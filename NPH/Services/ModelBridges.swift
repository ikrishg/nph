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
            classes: classList.map { $0.asAttendanceInput() }
        )
    }

    func asGradeInput(attendanceFraction: Double? = nil) -> SubjectGradeInput {
        SubjectGradeInput(
            credits: credits,
            gradingType: gradingType,
            countsTowardCGPA: countsTowardCGPA,
            officialFinalPercent: officialFinalGrade,
            attendanceFraction: attendanceFraction,
            assessments: assessmentList.map {
                AssessmentInput(
                    name: $0.name,
                    kind: $0.kind,
                    maxMarks: $0.kind == .attendance
                        ? ($0.maxMarks > 0 ? $0.maxMarks : AttendanceMarksScale.maxMarks)
                        : $0.maxMarks,
                    scaledToMarks: $0.effectiveScaledTo,
                    scoredMarks: $0.scoredMarks
                )
            }
        )
    }
}

extension Semester {
    func asGradeInput() -> SemesterGradeInput {
        SemesterGradeInput(
            status: status,
            officialSemesterPercent: officialSGPA,
            officialCreditsEarned: officialCreditsEarned,
            subjects: subjectList.map { subject in
                let attendance = AttendanceEngine.computeSubject(
                    subject.asAttendanceInput(),
                    aggregateMinPercent: aggregateMinPercent,
                    aggregateAttendance: nil
                )
                return subject.asGradeInput(attendanceFraction: attendance.attendance)
            }
        )
    }

    func aggregateAttendance(now: Date = .now) -> AggregateAttendanceResult {
        AttendanceEngine.computeAggregate(
            subjects: subjectList.map { $0.asAttendanceInput() },
            aggregateMinPercent: aggregateMinPercent,
            now: now
        )
    }
}
