//
//  GradeEngine.swift
//  NPH
//
//  Pure grade calculations over value types — percentages only.
//  Assessments: score out of maxMarks, linearly scaled into scaledToMarks.
//  Attendance-kind components derive marks from attendance % bands.
//

import Foundation

enum GradeTargets {
    static let milestones: [Double] = [40, 50, 60, 70, 80, 90]
}

// MARK: - Inputs

struct AssessmentInput: Equatable, Sendable {
    var name: String
    var kind: AssessmentKind
    /// Raw paper maximum (e.g. 50).
    var maxMarks: Double
    /// Contribution after scaling (e.g. 30). If 0, equals maxMarks.
    var scaledToMarks: Double
    /// Raw score out of maxMarks. nil = not graded (unless attendance kind).
    var scoredMarks: Double?

    var effectiveScaledTo: Double {
        scaledToMarks > 0 ? scaledToMarks : maxMarks
    }

    init(
        name: String,
        kind: AssessmentKind = .standard,
        maxMarks: Double,
        scaledToMarks: Double,
        scoredMarks: Double? = nil
    ) {
        self.name = name
        self.kind = kind
        self.maxMarks = maxMarks
        self.scaledToMarks = scaledToMarks
        self.scoredMarks = scoredMarks
    }
}

struct SubjectGradeInput: Equatable, Sendable {
    var credits: Int
    var gradingType: GradingType
    var countsTowardCGPA: Bool
    var officialFinalPercent: Double?
    /// Official attendance fraction 0…1 for attendance-linked assessments.
    var attendanceFraction: Double?
    var assessments: [AssessmentInput]
}

struct SemesterGradeInput: Equatable, Sendable {
    var status: SemesterStatus
    var officialSemesterPercent: Double?
    var officialCreditsEarned: Int?
    var subjects: [SubjectGradeInput]
}

// MARK: - Outputs

struct RequiredOnRemainder: Equatable, Sendable {
    var targetPercent: Double
    var requiredPercent: Double?
    var isReachable: Bool
    var alreadySecured: Bool
}

struct AssessmentContribution: Equatable, Sendable {
    var name: String
    var kind: AssessmentKind
    var isGraded: Bool
    var scaledTo: Double
    /// Marks contributed toward course total after scaling.
    var contributed: Double?
    /// For attendance kind: band label.
    var detail: String?
}

struct SubjectGradeResult: Equatable, Sendable {
    var isOfficial: Bool
    var percent: Double?
    var percentageSoFar: Double?
    var weightGraded: Double
    var weightPending: Double
    var weightSum: Double
    var weightSumIsValid: Bool
    var bestCase: Double?
    var worstCase: Double?
    var requiredOnRemainder: [RequiredOnRemainder]
    var contributions: [AssessmentContribution]
    var contributesToAverage: Bool
    var contributesCredits: Bool
    var credits: Int
}

struct GPAResult: Equatable, Sendable {
    var semesterAveragePercent: Double?
    var isSemesterAverageProjection: Bool
    var cumulativeAveragePercent: Double?
    var usedOfficialFigures: Bool
}

// MARK: - Engine

enum GradeEngine {

    static func computeSubject(_ subject: SubjectGradeInput) -> SubjectGradeResult {
        let contributesCredits =
            subject.countsTowardCGPA && subject.gradingType != .notGraded
        let contributesToAverage =
            contributesCredits && subject.gradingType == .graded

        if let official = subject.officialFinalPercent {
            return SubjectGradeResult(
                isOfficial: true,
                percent: official,
                percentageSoFar: nil,
                weightGraded: 0,
                weightPending: 0,
                weightSum: subject.assessments.reduce(0) { $0 + $1.effectiveScaledTo },
                weightSumIsValid: true,
                bestCase: nil,
                worstCase: nil,
                requiredOnRemainder: [],
                contributions: [],
                contributesToAverage: contributesToAverage,
                contributesCredits: contributesCredits,
                credits: subject.credits
            )
        }

        var contributions: [AssessmentContribution] = []
        var gradedScale = 0.0
        var pendingScale = 0.0
        var obtainedOnGraded = 0.0
        var obtainedAbsolute = 0.0

        for assessment in subject.assessments {
            let scale = assessment.effectiveScaledTo
            let resolved = resolveScore(assessment, attendanceFraction: subject.attendanceFraction)

            if let score = resolved.score, assessment.maxMarks > 0, scale > 0 {
                let contributed = (score / assessment.maxMarks) * scale
                obtainedAbsolute += contributed
                obtainedOnGraded += contributed
                gradedScale += scale
                contributions.append(
                    AssessmentContribution(
                        name: assessment.name,
                        kind: assessment.kind,
                        isGraded: true,
                        scaledTo: scale,
                        contributed: contributed,
                        detail: resolved.detail
                    )
                )
            } else if scale > 0 {
                pendingScale += scale
                contributions.append(
                    AssessmentContribution(
                        name: assessment.name,
                        kind: assessment.kind,
                        isGraded: false,
                        scaledTo: scale,
                        contributed: nil,
                        detail: resolved.detail
                    )
                )
            }
        }

        let weightSum = gradedScale + pendingScale
        // No fixed "must sum to 100" when using absolute marks — always valid if sum > 0.
        let weightSumIsValid = weightSum > 0

        let percentageSoFar: Double? = gradedScale > 0
            ? (obtainedOnGraded / gradedScale) * 100.0
            : nil

        let bestCase = weightSum > 0 ? obtainedAbsolute + pendingScale : nil
        let worstCase = weightSum > 0 ? obtainedAbsolute : nil

        let requirements = GradeTargets.milestones.map { target in
            // Express target as marks on the course total scale.
            requiredOnRemainder(
                currentContribution: obtainedAbsolute,
                weightPending: pendingScale,
                targetPercent: target,
                courseTotal: weightSum
            )
        }

        let percent: Double?
        if pendingScale == 0, gradedScale > 0 {
            percent = (obtainedAbsolute / gradedScale) * 100.0
        } else {
            percent = percentageSoFar
        }

        return SubjectGradeResult(
            isOfficial: false,
            percent: percent,
            percentageSoFar: percentageSoFar,
            weightGraded: gradedScale,
            weightPending: pendingScale,
            weightSum: weightSum,
            weightSumIsValid: weightSumIsValid,
            bestCase: bestCase.map { weightSum > 0 ? ($0 / weightSum) * 100.0 : 0 },
            worstCase: worstCase.map { weightSum > 0 ? ($0 / weightSum) * 100.0 : 0 },
            requiredOnRemainder: requirements,
            contributions: contributions,
            contributesToAverage: contributesToAverage,
            contributesCredits: contributesCredits,
            credits: subject.credits
        )
    }

    /// Resolve raw score for an assessment. Attendance kind uses live attendance %.
    static func resolveScore(
        _ assessment: AssessmentInput,
        attendanceFraction: Double?
    ) -> (score: Double?, detail: String?) {
        switch assessment.kind {
        case .attendance:
            guard let fraction = attendanceFraction else {
                return (nil, "Waiting for attendance data")
            }
            let marks = AttendanceMarksScale.marks(forAttendance: fraction)
            let detail = AttendanceMarksScale.bandLabel(forAttendance: fraction)
            return (marks, detail)
        case .standard:
            return (assessment.scoredMarks, nil)
        }
    }

    /// `currentContribution` and `weightPending` are in absolute scaled marks.
    /// `targetPercent` is desired course %.
    static func requiredOnRemainder(
        currentContribution: Double,
        weightPending: Double,
        targetPercent: Double,
        courseTotal: Double
    ) -> RequiredOnRemainder {
        guard courseTotal > 0 else {
            return RequiredOnRemainder(
                targetPercent: targetPercent,
                requiredPercent: nil,
                isReachable: false,
                alreadySecured: false
            )
        }

        let targetMarks = targetPercent / 100.0 * courseTotal

        if weightPending <= 0 {
            let secured = currentContribution >= targetMarks
            return RequiredOnRemainder(
                targetPercent: targetPercent,
                requiredPercent: nil,
                isReachable: secured,
                alreadySecured: secured
            )
        }

        let neededOnPending = (targetMarks - currentContribution) / weightPending * 100.0
        if neededOnPending <= 0 {
            return RequiredOnRemainder(
                targetPercent: targetPercent,
                requiredPercent: 0,
                isReachable: true,
                alreadySecured: true
            )
        }
        if neededOnPending > 100.0 {
            return RequiredOnRemainder(
                targetPercent: targetPercent,
                requiredPercent: nil,
                isReachable: false,
                alreadySecured: false
            )
        }
        return RequiredOnRemainder(
            targetPercent: targetPercent,
            requiredPercent: neededOnPending,
            isReachable: true,
            alreadySecured: false
        )
    }

    // MARK: Averages

    static func computeGPA(semesters: [SemesterGradeInput]) -> GPAResult {
        var weighted = 0.0
        var credits = 0
        var usedOfficial = false

        let semesterAverage = semesters
            .first(where: { $0.status == .active })
            .flatMap { projectedSemesterAverage(for: $0) }

        for sem in semesters where sem.status == .completed {
            if let official = sem.officialSemesterPercent, let cr = sem.officialCreditsEarned, cr > 0 {
                weighted += official * Double(cr)
                credits += cr
                usedOfficial = true
            } else {
                let (w, cr) = weightedPercentAndCredits(for: sem)
                weighted += w
                credits += cr
            }
        }

        let cumulative: Double? = credits > 0 ? weighted / Double(credits) : nil

        return GPAResult(
            semesterAveragePercent: semesterAverage,
            isSemesterAverageProjection: true,
            cumulativeAveragePercent: cumulative,
            usedOfficialFigures: usedOfficial
        )
    }

    static func projectedSemesterAverage(for semester: SemesterGradeInput) -> Double? {
        let (w, cr) = weightedPercentAndCredits(for: semester)
        guard cr > 0 else { return nil }
        return w / Double(cr)
    }

    private static func weightedPercentAndCredits(for semester: SemesterGradeInput) -> (Double, Int) {
        var weighted = 0.0
        var credits = 0
        for subject in semester.subjects {
            let result = computeSubject(subject)
            guard result.contributesToAverage, let percent = result.percent else { continue }
            weighted += percent * Double(result.credits)
            credits += result.credits
        }
        return (weighted, credits)
    }
}
