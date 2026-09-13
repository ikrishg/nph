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
    /// Official standing: (present + credited-after-medical-rule) / total
    var attendance: Double?
    /// Projection if pending claims land: (present + credited + pending) / total
    var effective: Double?

    var creditedAbsenceCount: Int
    var pendingAbsenceCount: Int

    var skipBudget: SkipBudget?
    /// When below the binding minimum: consecutive future presents needed (ceiling).
    var classesNeededToReachMinimum: Int?
    /// True when one more absence drops below the binding minimum.
    var isOnTheEdge: Bool
}

struct AggregateAttendanceResult: Equatable, Sendable {
    var hasData: Bool
    var presentCount: Int
    var total: Int
    var unmarkedInPastCount: Int
    var withoutClaims: Double?
    var attendance: Double?
    var effective: Double?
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
                effective: nil,
                creditedAbsenceCount: 0,
                pendingAbsenceCount: 0,
                skipBudget: nil,
                classesNeededToReachMinimum: nil,
                isOnTheEdge: false
            )
        }

        let absences = marked.filter { $0.status == .absent }

        // Credited / pending by type, excluding rejected.
        let creditedNonMedical = absences.filter {
            guard let claim = $0.claim, claim.status == .credited else { return false }
            return claim.type != .medical
        }.count

        let creditedMedical = absences.filter {
            guard let claim = $0.claim else { return false }
            return claim.status == .credited && claim.type == .medical
        }.count

        let pendingNonMedical = absences.filter {
            guard let claim = $0.claim else { return false }
            return (claim.status == .planned || claim.status == .submitted) && claim.type != .medical
        }.count

        let pendingMedical = absences.filter {
            guard let claim = $0.claim else { return false }
            return (claim.status == .planned || claim.status == .submitted) && claim.type == .medical
        }.count

        let withoutClaims = Double(presentCount) / Double(total)

        // Medical band evaluated on base excluding medical (and optionally on aggregate).
        let baseNumerator = presentCount + creditedNonMedical
        let basePercent = Double(baseNumerator) / Double(total) * 100.0

        let bandReference: Double
        switch medicalScope {
        case .perSubject:
            bandReference = basePercent
        case .aggregate:
            // Fall back to subject base when aggregate is unknown.
            bandReference = (aggregateAttendance.map { $0 * 100.0 }) ?? basePercent
        }

        let medicalApplies =
            bandReference > AttendanceConstants.medicalBandLower
            && bandReference < AttendanceConstants.medicalBandUpper

        let creditedMedicalApplied = medicalApplies ? creditedMedical : 0
        let pendingMedicalApplied = medicalApplies ? pendingMedical : 0

        let creditedTotal = creditedNonMedical + creditedMedicalApplied
        let pendingTotal = pendingNonMedical + pendingMedicalApplied

        let attendance = Double(presentCount + creditedTotal) / Double(total)
        let effective = Double(presentCount + creditedTotal + pendingTotal) / Double(total)

        // Absences that still count against each rule.
        let absencesAgainstWithoutClaims = absentCount
        let absencesAgainstWithClaims = absentCount - creditedTotal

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
            absencesCounted: absencesAgainstWithClaims,
            binding: .withClaims
        )

        // Aggregate constraint uses the same absences-against-with-claims at subject level
        // for remaining-classes math on this subject's expectedHours; binding is named aggregate.
        let budgetAggregate = skipBudgetRemaining(
            expectedHours: subject.expectedHours,
            minPercent: aggregateMinPercent,
            absencesCounted: absencesAgainstWithClaims,
            binding: .aggregate
        )

        let candidates = [budgetWith, budgetAggregate] + (budgetWithout.map { [$0] } ?? [])
        let bindingBudget = candidates.min(by: { $0.remaining < $1.remaining })!

        let bindingThreshold = bindingBudget.bindingThreshold
        let officialPercent = attendance * 100.0

        let classesNeeded: Int?
        if officialPercent < bindingThreshold {
            classesNeeded = classesNeededToReach(
                presentPlusCredited: presentCount + creditedTotal,
                total: total,
                minPercent: bindingThreshold
            )
        } else {
            classesNeeded = nil
        }

        // Missing the next class → one more absence, no new credit.
        let afterMiss = Double(presentCount + creditedTotal) / Double(total + 1) * 100.0
        let isOnTheEdge = officialPercent >= bindingThreshold && afterMiss < bindingThreshold

        return SubjectAttendanceResult(
            hasData: true,
            presentCount: presentCount,
            absentCount: absentCount,
            total: total,
            unmarkedInPastCount: unmarkedInPastCount,
            withoutClaims: withoutClaims,
            attendance: attendance,
            effective: effective,
            creditedAbsenceCount: creditedTotal,
            pendingAbsenceCount: pendingTotal,
            skipBudget: bindingBudget,
            classesNeededToReachMinimum: classesNeeded,
            isOnTheEdge: isOnTheEdge
        )
    }

    // MARK: Aggregate

    /// Computes per-subject results and semester aggregate percentages.
    /// Medical band uses a two-pass when scope is `.aggregate`: first pass without medical,
    /// then recompute subjects with the aggregate base.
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
            // Pass 1: force medical off by using a sentinel aggregate outside the band.
            let pass1 = subjects.map {
                computeSubject(
                    $0,
                    aggregateMinPercent: aggregateMinPercent,
                    aggregateAttendance: 0, // below band → medical off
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
                effective: nil,
                subjectResults: results,
                binding: nil,
                classesOfSlack: nil,
                bindingThreshold: nil
            )
        }

        // Aggregate official = sum(present + credited) / sum(total)
        let credited = results.reduce(0) { $0 + $1.creditedAbsenceCount }
        let pending = results.reduce(0) { $0 + $1.pendingAbsenceCount }
        let without = Double(present) / Double(total)
        let attendance = Double(present + credited) / Double(total)
        let effective = Double(present + credited + pending) / Double(total)

        // Binding slack: tightest subject skip-budget remaining under aggregate rule,
        // or semester-level budget using total expected hours.
        let totalExpected = subjects.reduce(0) { $0 + $1.expectedHours }
        let absencesAgainst = total - present - credited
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
            effective: effective,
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
    /// Uses ceiling; never rounds in the user's favour.
    static func classesNeededToReach(
        presentPlusCredited: Int,
        total: Int,
        minPercent: Double
    ) -> Int {
        let m = minPercent / 100.0
        guard m < 1.0 else {
            // 100% minimum: need every future class forever if not already perfect.
            if presentPlusCredited >= total, total > 0, Double(presentPlusCredited) / Double(total) >= 1.0 {
                return 0
            }
            return Int.max
        }
        let p = Double(presentPlusCredited)
        let t = Double(total)
        let current = p / t * 100.0
        if current >= minPercent { return 0 }

        // n >= (m*T - P) / (1 - m)
        let numerator = m * t - p
        let denominator = 1.0 - m
        let raw = numerator / denominator
        return Int(ceil(raw - 1e-12)) // tiny epsilon avoids floating edge favouring user
    }

    /// Truncate toward zero for display — never round in the user's favour.
    static func displayPercent(_ fraction: Double, decimals: Int = 1) -> Double {
        let factor = pow(10.0, Double(decimals))
        return floor(fraction * 100.0 * factor) / factor
    }
}
