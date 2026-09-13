//
//  GradeEngineTests.swift
//  NPHTests
//

import Foundation
import Testing
@testable import NPH

struct GradeEngineTests {

    @Test func nilScoresDoNotCountAsZero() {
        // CIA 40/50 scaled to 30 → 24; ESE pending 70. Total course scale 100.
        let subject = SubjectGradeInput(
            credits: 4,
            gradingType: .graded,
            countsTowardCGPA: true,
            officialFinalPercent: nil,
            attendanceFraction: nil,
            assessments: [
                AssessmentInput(name: "CIA 1", maxMarks: 50, scaledToMarks: 30, scoredMarks: 40),
                AssessmentInput(name: "ESE", maxMarks: 100, scaledToMarks: 70, scoredMarks: nil),
            ]
        )
        let result = GradeEngine.computeSubject(subject)
        #expect(result.weightPending == 70)
        #expect(result.weightGraded == 30)
        #expect(abs((result.percentageSoFar ?? 0) - 80) < 1e-9)
        #expect(abs((result.worstCase ?? 0) - 24) < 1e-9)
        #expect(abs((result.bestCase ?? 0) - 94) < 1e-9)
        #expect(abs((result.percent ?? 0) - 80) < 1e-9)
    }

    @Test func scaledMarksConvertRawScore() {
        // 40/50 on a paper scaled to 30 → 24 contributed marks.
        let subject = SubjectGradeInput(
            credits: 3,
            gradingType: .graded,
            countsTowardCGPA: true,
            officialFinalPercent: nil,
            attendanceFraction: nil,
            assessments: [
                AssessmentInput(name: "CIA", maxMarks: 50, scaledToMarks: 30, scoredMarks: 40),
            ]
        )
        let result = GradeEngine.computeSubject(subject)
        #expect(result.contributions.first?.contributed == 24)
        #expect(abs((result.percent ?? 0) - 80) < 1e-9)
        #expect(result.weightSumIsValid)
    }

    @Test func attendanceKindDerivesMarksFromBands() {
        let subject = SubjectGradeInput(
            credits: 3,
            gradingType: .graded,
            countsTowardCGPA: true,
            officialFinalPercent: nil,
            attendanceFraction: 0.82, // 80–84 → 2/5
            assessments: [
                AssessmentInput(
                    name: "Attendance",
                    kind: .attendance,
                    maxMarks: 5,
                    scaledToMarks: 5,
                    scoredMarks: nil
                ),
            ]
        )
        let result = GradeEngine.computeSubject(subject)
        #expect(result.contributions.first?.isGraded == true)
        #expect(result.contributions.first?.contributed == 2)
        #expect(result.contributions.first?.detail == "80–84% → 2")
        #expect(abs((result.percent ?? 0) - 40) < 1e-9)
    }

    @Test func attendanceWaitingWithoutFraction() {
        let subject = SubjectGradeInput(
            credits: 3,
            gradingType: .graded,
            countsTowardCGPA: true,
            officialFinalPercent: nil,
            attendanceFraction: nil,
            assessments: [
                AssessmentInput(
                    name: "Attendance",
                    kind: .attendance,
                    maxMarks: 5,
                    scaledToMarks: 5
                ),
            ]
        )
        let result = GradeEngine.computeSubject(subject)
        #expect(result.weightPending == 5)
        #expect(result.contributions.first?.isGraded == false)
    }

    @Test func officialFinalPercentShortCircuits() {
        let subject = SubjectGradeInput(
            credits: 4,
            gradingType: .graded,
            countsTowardCGPA: true,
            officialFinalPercent: 87.5,
            attendanceFraction: nil,
            assessments: [
                AssessmentInput(name: "CIA", maxMarks: 50, scaledToMarks: 100, scoredMarks: 10),
            ]
        )
        let result = GradeEngine.computeSubject(subject)
        #expect(result.isOfficial)
        #expect(result.percent == 87.5)
        #expect(result.percentageSoFar == nil)
        #expect(result.requiredOnRemainder.isEmpty)
    }

    @Test func requiredOnRemainderMarksUnreachable() {
        let req = GradeEngine.requiredOnRemainder(
            currentContribution: 20,
            weightPending: 20,
            targetPercent: 90,
            courseTotal: 100
        )
        #expect(!req.isReachable)
        #expect(req.requiredPercent == nil)
        #expect(req.targetPercent == 90)
    }

    @Test func requiredOnRemainderComputesNeeded() {
        let req = GradeEngine.requiredOnRemainder(
            currentContribution: 50,
            weightPending: 50,
            targetPercent: 70,
            courseTotal: 100
        )
        #expect(req.isReachable)
        #expect(abs((req.requiredPercent ?? -1) - 40) < 1e-9)
    }

    @Test func passFailExcludedFromAverage() {
        let semester = SemesterGradeInput(
            status: .active,
            subjects: [
                SubjectGradeInput(
                    credits: 4,
                    gradingType: .graded,
                    countsTowardCGPA: true,
                    officialFinalPercent: 80,
                    attendanceFraction: nil,
                    assessments: []
                ),
                SubjectGradeInput(
                    credits: 2,
                    gradingType: .passFail,
                    countsTowardCGPA: true,
                    officialFinalPercent: 100,
                    attendanceFraction: nil,
                    assessments: []
                ),
                SubjectGradeInput(
                    credits: 3,
                    gradingType: .notGraded,
                    countsTowardCGPA: false,
                    officialFinalPercent: nil,
                    attendanceFraction: nil,
                    assessments: []
                ),
            ]
        )
        let avg = GradeEngine.projectedSemesterAverage(for: semester)
        #expect(abs((avg ?? 0) - 80.0) < 1e-9)
    }

    @Test func cumulativePrefersOfficialFigures() {
        let completed = SemesterGradeInput(
            status: .completed,
            officialSemesterPercent: 91.0,
            officialCreditsEarned: 20,
            subjects: [
                SubjectGradeInput(
                    credits: 4,
                    gradingType: .graded,
                    countsTowardCGPA: true,
                    officialFinalPercent: 60,
                    attendanceFraction: nil,
                    assessments: []
                ),
            ]
        )
        let gpa = GradeEngine.computeGPA(semesters: [completed])
        #expect(gpa.usedOfficialFigures)
        #expect(abs((gpa.cumulativeAveragePercent ?? 0) - 91.0) < 1e-9)
    }

    @Test func fullyGradedUsesFinalContribution() {
        let subject = SubjectGradeInput(
            credits: 4,
            gradingType: .graded,
            countsTowardCGPA: true,
            officialFinalPercent: nil,
            attendanceFraction: nil,
            assessments: [
                AssessmentInput(name: "CIA", maxMarks: 50, scaledToMarks: 30, scoredMarks: 40),
                AssessmentInput(name: "ESE", maxMarks: 100, scaledToMarks: 70, scoredMarks: 70),
            ]
        )
        // 0.8*30 + 0.7*70 = 24 + 49 = 73
        let result = GradeEngine.computeSubject(subject)
        #expect(abs((result.percent ?? 0) - 73) < 1e-9)
        #expect(result.weightPending == 0)
    }

    @Test func attendanceMarksScaleBands() {
        #expect(AttendanceMarksScale.marks(forAttendance: 0.75) == 0)
        #expect(AttendanceMarksScale.marks(forAttendance: 0.759) == 0)
        #expect(AttendanceMarksScale.marks(forAttendance: 0.76) == 1)
        #expect(AttendanceMarksScale.marks(forAttendance: 0.79) == 1)
        #expect(AttendanceMarksScale.marks(forAttendance: 0.80) == 2)
        #expect(AttendanceMarksScale.marks(forAttendance: 0.84) == 2)
        #expect(AttendanceMarksScale.marks(forAttendance: 0.85) == 3)
        #expect(AttendanceMarksScale.marks(forAttendance: 0.90) == 4)
        #expect(AttendanceMarksScale.marks(forAttendance: 0.95) == 5)
        #expect(AttendanceMarksScale.marks(forAttendance: 82) == 2) // percent form
    }
}
