//
//  AttendanceEngine.swift
//  NPH
//
//  Pure attendance calculations over value types.
//  No SwiftData / SwiftUI imports.
//

import Foundation

// MARK: - Medical band constants

/// TODO: Confirm MEDICAL_BAND_* values and scope against the department handbook.
enum AttendanceConstants {
    static let medicalBandLower = 75.0
    static let medicalBandUpper = 85.0
    /// Flip to `.aggregate` if medical is evaluated on semester standing.
    static let medicalBandScope: BandScope = .perSubject
}

// MARK: - Inputs

struct ClaimInput: Equatable, Sendable {
    var type: ClaimType
    var status: ClaimStatus
}

struct AttendanceClassInput: Equatable, Sendable {
    var start: Date
    var status: AttendanceStatus
    var claim: ClaimInput?

    init(start: Date, status: AttendanceStatus, claim: ClaimInput? = nil) {
        self.start = start
        self.status = status
        self.claim = claim
    }
}

struct AttendanceSubjectInput: Equatable, Sendable {
    var expectedHours: Int
    var minPercentWithClaims: Double
    var minPercentWithoutClaims: Double?
    var classes: [AttendanceClassInput]

    init(
        expectedHours: Int,
        minPercentWithClaims: Double,
        minPercentWithoutClaims: Double? = nil,
        classes: [AttendanceClassInput]
    ) {
        self.expectedHours = expectedHours
        self.minPercentWithClaims = minPercentWithClaims
        self.minPercentWithoutClaims = minPercentWithoutClaims
        self.classes = classes
    }
}

// MARK: - Outputs

struct SkipBudget: Equatable, Sendable {
    /// Classes that may still be missed under the binding constraint.
    var remaining: Int
    var binding: BindingConstraint
    var bindingThreshold: Double
    var allowedAbsences: Int
    var absencesCounted: Int
}

struct SubjectAttendanceResult: Equatable, Sendable {
    /// False when every marked class is unmarked / no present+absent rows.
    var hasData: Bool

    var presentCount: Int
    var absentCount: Int
    /// present + absent (unmarked excluded).
    var total: Int
    var unmarkedInPastCount: Int

    /// present / total
    var withoutClaims: Double?
    /// Big standing: (present + credited) / total
    var attendance: Double?
    /// (present + credited + submitted) / total
    var withSubmitted: Double?
    /// (present + credited + submitted + planned) / total
    var withPlanned: Double?
    /// Alias of `withPlanned` for older call sites.
    var effective: Double? { withPlanned }

    var creditedAbsenceCount: Int
    var submittedAbsenceCount: Int
    var plannedAbsenceCount: Int
    /// credited + submitted + planned that count after medical rules
    var pendingAbsenceCount: Int { submittedAbsenceCount + plannedAbsenceCount }
    /// Hours that count present when including planned claims (after medical rules).
    var presentWithPlannedCount: Int
    /// Subject has a without-claims minimum — standing / needed use that floor.
    var tracksWithoutClaimsMinimum: Bool

    var skipBudget: SkipBudget?
    /// When below the standing minimum: consecutive future presents needed (ceiling).
    /// Uses `(N+n)/(T+n)` so the denominator grows with each future class.
    var classesNeededToReachMinimum: Int?
    /// True when one more absence drops below the standing minimum.
    var isOnTheEdge: Bool

    /// Numerator for the subject's standing message (without-claims or planned).
    var standingPresentCount: Int {
        tracksWithoutClaimsMinimum ? presentCount : presentWithPlannedCount
    }

    /// Attendance after skipping `skips` future classes: `N / (T + skips)`.
    func percentAfterSkipping(_ skips: Int) -> Double? {
        guard hasData, total > 0, skips >= 0 else { return nil }
        return AttendanceEngine.percentAfterSkipping(
            standingPresent: standingPresentCount,
            total: total,
            skips: skips
        )
    }
}

struct AggregateAttendanceResult: Equatable, Sendable {
    var hasData: Bool
    var presentCount: Int
    var total: Int
    var unmarkedInPastCount: Int
    var withoutClaims: Double?
    var attendance: Double?
    var withSubmitted: Double?
    var withPlanned: Double?
    var effective: Double? { withPlanned }
    var creditedAbsenceCount: Int
    var submittedAbsenceCount: Int
    var plannedAbsenceCount: Int
    var presentWithPlannedCount: Int
    var subjectResults: [SubjectAttendanceResult]
    var binding: BindingConstraint?
    var classesOfSlack: Int?
    var bindingThreshold: Double?
}

// MARK: - Engine

enum AttendanceEngine {

    // MARK: Subject

    static func computeSubject(
        _ subject: AttendanceSubjectInput,
        aggregateMinPercent: Double,
        aggregateAttendance: Double?,
        now: Date = .now,
        medicalScope: BandScope = AttendanceConstants.medicalBandScope
    ) -> SubjectAttendanceResult {
        let marked = subject.classes.filter { $0.status == .present || $0.status == .absent }
        let presentCount = marked.filter { $0.status == .present }.count
        let absentCount = marked.filter { $0.status == .absent }.count
        let total = presentCount + absentCount
        let unmarkedInPastCount = subject.classes.filter {
            $0.status == .unmarked && $0.start <= now
        }.count

        guard total > 0 else {
            return SubjectAttendanceResult(
                hasData: false,
                presentCount: 0,
                absentCount: 0,
                total: 0,
                unmarkedInPastCount: unmarkedInPastCount,
                withoutClaims: nil,
                attendance: nil,
                withSubmitted: nil,
                withPlanned: nil,
                creditedAbsenceCount: 0,
                submittedAbsenceCount: 0,
                plannedAbsenceCount: 0,
                presentWithPlannedCount: 0,
                tracksWithoutClaimsMinimum: subject.minPercentWithoutClaims != nil,
                skipBudget: nil,
                classesNeededToReachMinimum: nil,
                isOnTheEdge: false
            )
        }

        let absences = marked.filter { $0.status == .absent }

        func countAbsences(
            status: ClaimStatus,
            medical: Bool
        ) -> Int {
            absences.filter { absence in
                guard let claim = absence.claim, claim.status == status else { return false }
                let isMedical = claim.type == .medical
                return medical ? isMedical : !isMedical
            }.count
        }

        let creditedNonMedical = countAbsences(status: .credited, medical: false)
        let creditedMedical = countAbsences(status: .credited, medical: true)
        let submittedNonMedical = countAbsences(status: .submitted, medical: false)
        let submittedMedical = countAbsences(status: .submitted, medical: true)
        let plannedNonMedical = countAbsences(status: .planned, medical: false)
        let plannedMedical = countAbsences(status: .planned, medical: true)

        let withoutClaims = Double(presentCount) / Double(total)

        // Medical band evaluated on base excluding medical (and optionally on aggregate).
        let baseNumerator = presentCount + creditedNonMedical
        let basePercent = Double(baseNumerator) / Double(total) * 100.0

        let bandReference: Double
        switch medicalScope {
        case .perSubject:
            bandReference = basePercent
        case .aggregate:
            bandReference = (aggregateAttendance.map { $0 * 100.0 }) ?? basePercent
        }

        let medicalApplies =
            bandReference > AttendanceConstants.medicalBandLower
            && bandReference < AttendanceConstants.medicalBandUpper

        let creditedMedicalApplied = medicalApplies ? creditedMedical : 0
        let submittedMedicalApplied = medicalApplies ? submittedMedical : 0
        let plannedMedicalApplied = medicalApplies ? plannedMedical : 0

        let creditedTotal = creditedNonMedical + creditedMedicalApplied
        let submittedTotal = submittedNonMedical + submittedMedicalApplied
        let plannedTotal = plannedNonMedical + plannedMedicalApplied

        let attendance = Double(presentCount + creditedTotal) / Double(total)
        let withSubmitted = Double(presentCount + creditedTotal + submittedTotal) / Double(total)
        let withPlanned = Double(presentCount + creditedTotal + submittedTotal + plannedTotal) / Double(total)

        let presentWithPlannedCount = presentCount + creditedTotal + submittedTotal + plannedTotal

        let absencesAgainstWithoutClaims = absentCount
        let absencesAgainstPlanned = absentCount - creditedTotal - submittedTotal - plannedTotal

        let budgetWithout = subject.minPercentWithoutClaims.map {
            skipBudgetRemaining(
                expectedHours: subject.expectedHours,
                minPercent: $0,
                absencesCounted: absencesAgainstWithoutClaims,
                binding: .withoutClaims
            )
        }

        let budgetWith = skipBudgetRemaining(
            expectedHours: subject.expectedHours,
            minPercent: subject.minPercentWithClaims,
            absencesCounted: absencesAgainstPlanned,
            binding: .withClaims
        )

        let budgetAggregate = skipBudgetRemaining(
            expectedHours: subject.expectedHours,
            minPercent: aggregateMinPercent,
            absencesCounted: absencesAgainstPlanned,
            binding: .aggregate
        )

        let candidates = [budgetWith, budgetAggregate] + (budgetWithout.map { [$0] } ?? [])
        let bindingBudget = candidates.min(by: { $0.remaining < $1.remaining })!

        // Needed / edge use without-claims floor when that requirement exists; else planned claims.
        // Future presents raise both numerator and denominator: (N+n)/(T+n).
        let tracksWithoutClaims = subject.minPercentWithoutClaims != nil
        let standingNumerator: Int
        let standingPercent: Double
        let standingThreshold: Double
        if let withoutMin = subject.minPercentWithoutClaims {
            standingNumerator = presentCount
            standingPercent = withoutClaims * 100.0
            standingThreshold = withoutMin
        } else {
            standingNumerator = presentWithPlannedCount
            standingPercent = withPlanned * 100.0
            standingThreshold = subject.minPercentWithClaims
        }

        let classesNeeded: Int?
        if standingPercent < standingThreshold {
            classesNeeded = classesNeededToReach(
                presentPlusCredited: standingNumerator,
                total: total,
                minPercent: standingThreshold
            )
        } else {
            classesNeeded = nil
        }

        let afterMiss = Double(standingNumerator) / Double(total + 1) * 100.0
        let isOnTheEdge = standingPercent >= standingThreshold && afterMiss < standingThreshold

        return SubjectAttendanceResult(
            hasData: true,
            presentCount: presentCount,
            absentCount: absentCount,
            total: total,
            unmarkedInPastCount: unmarkedInPastCount,
            withoutClaims: withoutClaims,
            attendance: attendance,
            withSubmitted: withSubmitted,
            withPlanned: withPlanned,
            creditedAbsenceCount: creditedTotal,
            submittedAbsenceCount: submittedTotal,
            plannedAbsenceCount: plannedTotal,
            presentWithPlannedCount: presentWithPlannedCount,
            tracksWithoutClaimsMinimum: tracksWithoutClaims,
            skipBudget: bindingBudget,
            classesNeededToReachMinimum: classesNeeded,
            isOnTheEdge: isOnTheEdge
        )
    }

    // MARK: Aggregate

    static func computeAggregate(
        subjects: [AttendanceSubjectInput],
        aggregateMinPercent: Double,
        now: Date = .now,
        medicalScope: BandScope = AttendanceConstants.medicalBandScope
    ) -> AggregateAttendanceResult {
        switch medicalScope {
        case .perSubject:
            let results = subjects.map {
                computeSubject(
                    $0,
                    aggregateMinPercent: aggregateMinPercent,
                    aggregateAttendance: nil,
                    now: now,
                    medicalScope: .perSubject
                )
            }
            return buildAggregate(from: results, subjects: subjects, aggregateMinPercent: aggregateMinPercent)

        case .aggregate:
            let pass1 = subjects.map {
                computeSubject(
                    $0,
                    aggregateMinPercent: aggregateMinPercent,
                    aggregateAttendance: 0,
                    now: now,
                    medicalScope: .aggregate
                )
            }
            let preliminary = buildAggregate(
                from: pass1,
                subjects: subjects,
                aggregateMinPercent: aggregateMinPercent
            )
            let aggregateFraction = preliminary.attendance

            let pass2 = subjects.map {
                computeSubject(
                    $0,
                    aggregateMinPercent: aggregateMinPercent,
                    aggregateAttendance: aggregateFraction,
                    now: now,
                    medicalScope: .aggregate
                )
            }
            return buildAggregate(from: pass2, subjects: subjects, aggregateMinPercent: aggregateMinPercent)
        }
    }

    // MARK: Helpers

    private static func buildAggregate(
        from results: [SubjectAttendanceResult],
        subjects: [AttendanceSubjectInput],
        aggregateMinPercent: Double
    ) -> AggregateAttendanceResult {
        let present = results.reduce(0) { $0 + $1.presentCount }
        let total = results.reduce(0) { $0 + $1.total }
        let unmarked = results.reduce(0) { $0 + $1.unmarkedInPastCount }

        guard total > 0 else {
            return AggregateAttendanceResult(
                hasData: false,
                presentCount: 0,
                total: 0,
                unmarkedInPastCount: unmarked,
                withoutClaims: nil,
                attendance: nil,
                withSubmitted: nil,
                withPlanned: nil,
                creditedAbsenceCount: 0,
                submittedAbsenceCount: 0,
                plannedAbsenceCount: 0,
                presentWithPlannedCount: 0,
                subjectResults: results,
                binding: nil,
                classesOfSlack: nil,
                bindingThreshold: nil
            )
        }

        let credited = results.reduce(0) { $0 + $1.creditedAbsenceCount }
        let submitted = results.reduce(0) { $0 + $1.submittedAbsenceCount }
        let planned = results.reduce(0) { $0 + $1.plannedAbsenceCount }
        let presentWithPlanned = results.reduce(0) { $0 + $1.presentWithPlannedCount }
        let without = Double(present) / Double(total)
        let attendance = Double(present + credited) / Double(total)
        let withSubmitted = Double(present + credited + submitted) / Double(total)
        let withPlanned = Double(present + credited + submitted + planned) / Double(total)

        let totalExpected = subjects.reduce(0) { $0 + $1.expectedHours }
        let absencesAgainst = total - presentWithPlanned
        let semesterBudget = skipBudgetRemaining(
            expectedHours: totalExpected,
            minPercent: aggregateMinPercent,
            absencesCounted: absencesAgainst,
            binding: .aggregate
        )

        let subjectTightest = results.compactMap(\.skipBudget).min(by: { $0.remaining < $1.remaining })
        let binding: SkipBudget
        if let subjectTightest, subjectTightest.remaining < semesterBudget.remaining {
            binding = subjectTightest
        } else {
            binding = semesterBudget
        }

        return AggregateAttendanceResult(
            hasData: true,
            presentCount: present,
            total: total,
            unmarkedInPastCount: unmarked,
            withoutClaims: without,
            attendance: attendance,
            withSubmitted: withSubmitted,
            withPlanned: withPlanned,
            creditedAbsenceCount: credited,
            submittedAbsenceCount: submitted,
            plannedAbsenceCount: planned,
            presentWithPlannedCount: presentWithPlanned,
            subjectResults: results,
            binding: binding.binding,
            classesOfSlack: binding.remaining,
            bindingThreshold: binding.bindingThreshold
        )
    }

    static func skipBudgetRemaining(
        expectedHours: Int,
        minPercent: Double,
        absencesCounted: Int,
        binding: BindingConstraint
    ) -> SkipBudget {
        let allowed = Int(floor(Double(expectedHours) * (1.0 - minPercent / 100.0)))
        let remaining = allowed - absencesCounted
        return SkipBudget(
            remaining: remaining,
            binding: binding,
            bindingThreshold: minPercent,
            allowedAbsences: allowed,
            absencesCounted: absencesCounted
        )
    }

    /// Consecutive future presents needed so (P+n)/(T+n) >= minPercent/100.
    static func classesNeededToReach(
        presentPlusCredited: Int,
        total: Int,
        minPercent: Double
    ) -> Int {
        let m = minPercent / 100.0
        guard m < 1.0 else {
            if presentPlusCredited >= total, total > 0, Double(presentPlusCredited) / Double(total) >= 1.0 {
                return 0
            }
            return Int.max
        }
        let p = Double(presentPlusCredited)
        let t = Double(total)
        let current = p / t * 100.0
        if current >= minPercent { return 0 }

        let numerator = m * t - p
        let denominator = 1.0 - m
        let raw = numerator / denominator
        return Int(ceil(raw - 1e-12))
    }

    /// Projected standing after skipping future classes — numerator fixed, denominator grows.
    static func percentAfterSkipping(
        standingPresent: Int,
        total: Int,
        skips: Int
    ) -> Double {
        let denominator = total + max(0, skips)
        guard denominator > 0 else { return 0 }
        return Double(standingPresent) / Double(denominator)
    }

    /// Truncate toward zero for display — never round in the user's favour.
    static func displayPercent(_ fraction: Double, decimals: Int = 1) -> Double {
        let factor = pow(10.0, Double(decimals))
        return floor(fraction * 100.0 * factor) / factor
    }
}
