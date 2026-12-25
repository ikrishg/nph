//
//  AttendanceEngine.swift
//  NPH
//
//  Pure attendance calculations over value types.
//  No SwiftData / SwiftUI imports.
//

import Foundation

// MARK: - Medical band constants

/// Medical-leave band (department rule, user-confirmed 2026-12-16; the public
/// handbook itself states no numeric band): medical claims are considered only
/// when the semester AGGREGATE — present + credited co-curricular/extracurricular
/// claims over total conducted, i.e. Total % = Present/Conducted × 100 with
/// co-curricular claims added — is strictly between 74.50% and 84.50%
/// (84.49% at two decimals), and medical credit can raise that aggregate only
/// up to 84.49% (applied credit is trimmed at the cap; see medicalTrims).
/// Evaluated on the current aggregate, which is the end-of-semester aggregate
/// as the semester completes.
enum AttendanceConstants {
    static let medicalBandLower = 74.5
    static let medicalBandUpper = 84.5
    /// Medical credit can raise the aggregate to this and no further.
    static let medicalCapPercent = 84.49
    static let medicalBandScope: BandScope = .aggregate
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
    /// Value-added courses are ignored by the aggregate (department rule);
    /// their own standing still computes, against the non-value-added aggregate.
    var isValueAdded: Bool = false
    var classes: [AttendanceClassInput]

    init(
        expectedHours: Int,
        minPercentWithClaims: Double,
        minPercentWithoutClaims: Double? = nil,
        isValueAdded: Bool = false,
        classes: [AttendanceClassInput]
    ) {
        self.expectedHours = expectedHours
        self.minPercentWithClaims = minPercentWithClaims
        self.minPercentWithoutClaims = minPercentWithoutClaims
        self.isValueAdded = isValueAdded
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
    /// Credited medical portion of creditedAbsenceCount (after band + cap rules).
    var creditedMedicalAppliedCount: Int = 0
    var submittedAbsenceCount: Int
    var submittedMedicalAppliedCount: Int = 0
    var plannedAbsenceCount: Int
    var plannedMedicalAppliedCount: Int = 0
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

    /// Hours left to conduct before reaching `expectedHours`.
    var remainingHours: Int
    /// Standing if every remaining hour is attended: `(N + rem) / (T + rem)`.
    var bestPossibleFraction: Double?
    /// Whether `classesNeededToReachMinimum` can still be met within `remainingHours`.
    var minimumReachable: Bool
    /// Medical claims (any non-rejected status) not counted: aggregate outside the medical band, or over the cap.
    var medicalExcludedCount: Int
    /// Skips before `N/(T+x)` drops below the binding standing threshold (capped).
    var consistentSkipsRemaining: Int
    /// Threshold percent used for standing / skip / needed (subject min or without-claims floor).
    var standingThresholdPercent: Double?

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
    /// Credited medical portion of creditedAbsenceCount (after band + cap rules).
    var creditedMedicalAppliedCount: Int = 0
    var submittedAbsenceCount: Int
    var plannedAbsenceCount: Int
    var presentWithPlannedCount: Int
    var subjectResults: [SubjectAttendanceResult]
    var binding: BindingConstraint?
    var classesOfSlack: Int?
    var bindingThreshold: Double?
    /// Sum of per-subject `remainingHours`.
    var remainingHours: Int
    var bestPossibleFraction: Double?
    var medicalExcludedCount: Int
    /// Skips before aggregate `N/(T+x)` drops below `aggregateMinPercent` (capped).
    var consistentSkipsRemaining: Int
}

// MARK: - Engine

enum AttendanceEngine {

    /// Medical hours that do not count because the aggregate is at the cap.
    struct MedicalTrim: Equatable, Sendable {
        var credited = 0
        var submitted = 0
        var planned = 0
    }

    // MARK: Subject

    static func computeSubject(
        _ subject: AttendanceSubjectInput,
        aggregateMinPercent: Double,
        aggregateAttendance: Double?,
        now: Date = .now,
        medicalScope: BandScope = AttendanceConstants.medicalBandScope,
        medicalTrim: MedicalTrim = MedicalTrim()
    ) -> SubjectAttendanceResult {
        let marked = subject.classes.filter { $0.status == .present || $0.status == .absent }
        let presentCount = marked.filter { $0.status == .present }.count
        let absentCount = marked.filter { $0.status == .absent }.count
        let total = presentCount + absentCount
        let unmarkedInPastCount = subject.classes.filter {
            $0.status == .unmarked && $0.start <= now
        }.count

        let remainingHours = max(0, subject.expectedHours - total)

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
                isOnTheEdge: false,
                remainingHours: remainingHours,
                bestPossibleFraction: nil,
                minimumReachable: true,
                medicalExcludedCount: 0,
                consistentSkipsRemaining: 0,
                standingThresholdPercent: nil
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

        let creditedMedicalApplied = medicalApplies ? max(0, creditedMedical - medicalTrim.credited) : 0
        let submittedMedicalApplied = medicalApplies ? max(0, submittedMedical - medicalTrim.submitted) : 0
        let plannedMedicalApplied = medicalApplies ? max(0, plannedMedical - medicalTrim.planned) : 0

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

        // Both floors must hold: without-claims (present only) AND with-claims
        // (present+planned). The with-floor still binds even when a lower
        // without-claims floor is configured — needed is the max of both gaps.
        var neededCandidates: [Int] = []
        if standingPercent < standingThreshold - 1e-9 {
            neededCandidates.append(classesNeededToReach(
                presentPlusCredited: standingNumerator,
                total: total,
                minPercent: standingThreshold
            ))
        }
        if let withoutMin = subject.minPercentWithoutClaims, withoutMin < subject.minPercentWithClaims {
            let withPercent = withPlanned * 100.0
            if withPercent < subject.minPercentWithClaims - 1e-9 {
                neededCandidates.append(classesNeededToReach(
                    presentPlusCredited: presentWithPlannedCount,
                    total: total,
                    minPercent: subject.minPercentWithClaims
                ))
            }
        }
        let classesNeeded: Int? = neededCandidates.isEmpty ? nil : neededCandidates.max()

        let afterMiss = Double(standingNumerator) / Double(total + 1) * 100.0
        let afterMissWith = Double(presentWithPlannedCount) / Double(total + 1) * 100.0
        let onEdgePrimary = standingPercent >= standingThreshold - 1e-9 && afterMiss < standingThreshold - 1e-9
        let onEdgeWithFloor = (subject.minPercentWithoutClaims ?? .greatestFiniteMagnitude) < subject.minPercentWithClaims
            && withPlanned * 100.0 >= subject.minPercentWithClaims - 1e-9
            && afterMissWith < subject.minPercentWithClaims - 1e-9
        let isOnTheEdge = onEdgePrimary || onEdgeWithFloor

        let medicalExcludedCount = (creditedMedical + submittedMedical + plannedMedical)
            - (creditedMedicalApplied + submittedMedicalApplied + plannedMedicalApplied)

        let conductedRemaining = max(0, subject.expectedHours - total)
        let bestPossibleFraction: Double?
        if conductedRemaining > 0 {
            bestPossibleFraction = Double(standingNumerator + conductedRemaining)
                / Double(total + conductedRemaining)
        } else {
            bestPossibleFraction = Double(standingNumerator) / Double(total)
        }

        let minimumReachable: Bool
        if classesNeeded == Int.max {
            // Needed==Int.max means the floor is mathematically unreachable
            // (e.g. a 100% floor with any absence) — never report reachable.
            minimumReachable = false
        } else if let needed = classesNeeded, needed > 0 {
            minimumReachable = needed <= conductedRemaining
                && (bestPossibleFraction.map { $0 * 100.0 + 1e-9 >= standingThreshold } ?? false)
        } else {
            minimumReachable = true
        }

        let expectedBudgetCap = max(0, bindingBudget.remaining)
        var consistentSkips = maxConsistentSkips(
            standingPresent: standingNumerator,
            total: total,
            minPercent: standingThreshold,
            expectedHoursBudget: expectedBudgetCap,
            remainingHours: conductedRemaining
        )
        if tracksWithoutClaims {
            // The with-claims floor still binds when a without-claims floor exists.
            consistentSkips = min(consistentSkips, maxConsistentSkips(
                standingPresent: presentWithPlannedCount,
                total: total,
                minPercent: subject.minPercentWithClaims,
                expectedHoursBudget: expectedBudgetCap,
                remainingHours: conductedRemaining
            ))
        }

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
            creditedMedicalAppliedCount: creditedMedicalApplied,
            submittedAbsenceCount: submittedTotal,
            submittedMedicalAppliedCount: submittedMedicalApplied,
            plannedAbsenceCount: plannedTotal,
            plannedMedicalAppliedCount: plannedMedicalApplied,
            presentWithPlannedCount: presentWithPlannedCount,
            tracksWithoutClaimsMinimum: tracksWithoutClaims,
            skipBudget: bindingBudget,
            classesNeededToReachMinimum: classesNeeded,
            isOnTheEdge: isOnTheEdge,
            remainingHours: conductedRemaining,
            bestPossibleFraction: bestPossibleFraction,
            minimumReachable: minimumReachable,
            medicalExcludedCount: medicalExcludedCount,
            consistentSkipsRemaining: consistentSkips,
            standingThresholdPercent: standingThreshold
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
            // Value-added subjects are excluded from the aggregate entirely;
            // their results are computed afterwards (against the included
            // aggregate for the medical band) and re-inserted at their
            // original positions so subjectResults stays aligned with inputs.
            let includedIndices = subjects.indices.filter { !subjects[$0].isValueAdded }
            let included = includedIndices.map { subjects[$0] }

            let pass1 = included.map {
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
                subjects: included,
                aggregateMinPercent: aggregateMinPercent
            )
            let aggregateFraction = preliminary.attendance

            var pass2 = included.map {
                computeSubject(
                    $0,
                    aggregateMinPercent: aggregateMinPercent,
                    aggregateAttendance: aggregateFraction,
                    now: now,
                    medicalScope: .aggregate
                )
            }
            // Recompute trimmed subjects so advice (needed, skips, budget)
            // matches the capped percentages.
            for (index, trim) in medicalTrims(pass2).enumerated() where trim != MedicalTrim() {
                pass2[index] = computeSubject(
                    included[index],
                    aggregateMinPercent: aggregateMinPercent,
                    aggregateAttendance: aggregateFraction,
                    now: now,
                    medicalScope: .aggregate,
                    medicalTrim: trim
                )
            }
            var aggregate = buildAggregate(from: pass2, subjects: included, aggregateMinPercent: aggregateMinPercent)

            if included.count != subjects.count {
                var includedResults = pass2
                var fullResults: [SubjectAttendanceResult] = []
                fullResults.reserveCapacity(subjects.count)
                for (index, subject) in subjects.enumerated() {
                    if subject.isValueAdded {
                        fullResults.append(computeSubject(
                            subject,
                            aggregateMinPercent: aggregateMinPercent,
                            aggregateAttendance: aggregate.attendance,
                            now: now,
                            medicalScope: .aggregate
                        ))
                    } else if !includedResults.isEmpty {
                        fullResults.append(includedResults.removeFirst())
                    }
                }
                aggregate.subjectResults = fullResults
            }
            return aggregate
        }
    }

    // MARK: Helpers

    /// Highest numerator medical credit may reach for `total` conducted hours.
    private static func medicalCapNumerator(total: Int) -> Int {
        Int(floor(AttendanceConstants.medicalCapPercent / 100.0 * Double(total) + 1e-9))
    }

    /// Medical credit can raise the aggregate only up to 84.49% (department
    /// rule). The cap applies to each line in turn — credited, then submitted,
    /// then planned — and trims last-subject-first. Attendance and
    /// co-curricular claims above the cap are untouched.
    private static func medicalTrims(_ results: [SubjectAttendanceResult]) -> [MedicalTrim] {
        var trims = Array(repeating: MedicalTrim(), count: results.count)
        let cap = medicalCapNumerator(total: results.reduce(0) { $0 + $1.total })
        var counted = results.reduce(0) { $0 + $1.presentCount }

        func trimLine(
            counts: KeyPath<SubjectAttendanceResult, Int>,
            medical: KeyPath<SubjectAttendanceResult, Int>,
            into field: WritableKeyPath<MedicalTrim, Int>
        ) {
            counted += results.reduce(0) { $0 + $1[keyPath: counts] }
            for index in results.indices.reversed() where counted > cap {
                let trim = min(results[index][keyPath: medical], counted - cap)
                trims[index][keyPath: field] = trim
                counted -= trim
            }
        }

        trimLine(counts: \.creditedAbsenceCount, medical: \.creditedMedicalAppliedCount, into: \.credited)
        trimLine(counts: \.submittedAbsenceCount, medical: \.submittedMedicalAppliedCount, into: \.submitted)
        trimLine(counts: \.plannedAbsenceCount, medical: \.plannedMedicalAppliedCount, into: \.planned)
        return trims
    }

    private static func buildAggregate(
        from results: [SubjectAttendanceResult],
        subjects: [AttendanceSubjectInput],
        aggregateMinPercent: Double
    ) -> AggregateAttendanceResult {
        let present = results.reduce(0) { $0 + $1.presentCount }
        let total = results.reduce(0) { $0 + $1.total }
        let unmarked = results.reduce(0) { $0 + $1.unmarkedInPastCount }

        guard total > 0 else {
            let remainingSum = results.reduce(0) { $0 + $1.remainingHours }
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
                bindingThreshold: nil,
                remainingHours: remainingSum,
                bestPossibleFraction: nil,
                medicalExcludedCount: 0,
                consistentSkipsRemaining: 0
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

        let remainingHours = results.reduce(0) { $0 + $1.remainingHours }
        let medicalExcluded = results.reduce(0) { $0 + $1.medicalExcludedCount }
        let creditedMedical = results.reduce(0) { $0 + $1.creditedMedicalAppliedCount }
        let standingPresent = present + credited
        // Attend every remaining hour, then add only the medical credit that
        // still fits under the cap at that larger total.
        let bestTotal = total + remainingHours
        let bestAttended = standingPresent - creditedMedical + remainingHours
        let medicalRoom = max(0, medicalCapNumerator(total: bestTotal) - bestAttended)
        let bestPossibleFraction = Double(bestAttended + min(creditedMedical, medicalRoom))
            / Double(bestTotal)
        let consistentSkips = maxConsistentSkips(
            standingPresent: standingPresent,
            total: total,
            minPercent: aggregateMinPercent,
            expectedHoursBudget: max(0, binding.remaining),
            remainingHours: remainingHours
        )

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
            creditedMedicalAppliedCount: creditedMedical,
            submittedAbsenceCount: submitted,
            plannedAbsenceCount: planned,
            presentWithPlannedCount: presentWithPlanned,
            subjectResults: results,
            binding: binding.binding,
            classesOfSlack: binding.remaining,
            bindingThreshold: binding.bindingThreshold,
            remainingHours: remainingHours,
            bestPossibleFraction: bestPossibleFraction,
            medicalExcludedCount: medicalExcluded,
            consistentSkipsRemaining: consistentSkips
        )
    }

    static func skipBudgetRemaining(
        expectedHours: Int,
        minPercent: Double,
        absencesCounted: Int,
        binding: BindingConstraint
    ) -> SkipBudget {
        // Epsilon: exact-integer allowances must not floor one low from FP
        // error (100 × (1−0.8) = 19.999999999999996 → 19 instead of 20).
        let clampedMin = minPercent.isFinite ? min(max(minPercent, 0), 100) : 100
        let raw = Double(max(0, expectedHours)) * (1.0 - clampedMin / 100.0)
        let allowed = Int(floor(raw + 1e-9))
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
        guard total > 0, minPercent.isFinite else { return 0 }
        let m = minPercent / 100.0
        guard m < 1.0 else {
            if presentPlusCredited >= total, Double(presentPlusCredited) / Double(total) >= 1.0 {
                return 0
            }
            return Int.max
        }
        let p = Double(presentPlusCredited)
        let t = Double(total)
        let current = p / t * 100.0
        if current + 1e-9 >= minPercent { return 0 }

        let numerator = m * t - p
        let denominator = 1.0 - m
        let raw = numerator / denominator
        guard raw.isFinite else { return Int.max }
        if raw > 1e15 { return Int.max }
        // Relative epsilon: exact-integer raw values must not ceil one high
        // from FP error that grows with magnitude (3609.0000000000014 → 3609).
        return Int(ceil(raw - 1e-9 * max(1.0, abs(raw))))
    }

    /// Projected standing after skipping future classes — numerator fixed, denominator grows.
    static func percentAfterSkipping(
        standingPresent: Int,
        total: Int,
        skips: Int
    ) -> Double {
        let added = max(0, skips)
        guard total <= Int.max - added else { return 0 }
        let denominator = total + added
        guard denominator > 0 else { return 0 }
        return Double(standingPresent) / Double(denominator)
    }

    /// Truncate toward zero for display — never round in the user's favour.
    static func displayPercent(_ fraction: Double, decimals: Int = 1) -> Double {
        guard fraction.isFinite else { return 0 }
        let clampedDecimals = min(max(decimals, 0), 10)
        let factor = pow(10.0, Double(clampedDecimals))
        // Epsilon: exact-tenth ratios (29/100 → 289.99999999999994 scaled)
        // must display 29.0, not 28.9. Still never rounds up beyond FP noise.
        return floor(fraction * 100.0 * factor + 1e-9) / factor
    }

    /// Max skips while `N/(T+x)` stays at or above `minPercent`, capped by budget and remaining hours.
    static func maxConsistentSkips(
        standingPresent: Int,
        total: Int,
        minPercent: Double,
        expectedHoursBudget: Int,
        remainingHours: Int
    ) -> Int {
        guard total > 0, minPercent > 0, minPercent < 100, minPercent.isFinite else { return 0 }
        let m = minPercent / 100.0
        let raw = Double(standingPresent) / m - Double(total)
        guard raw.isFinite else { return 0 }
        var x = max(0, Int(floor(raw + 1e-9)))
        x = min(x, max(0, expectedHoursBudget), max(0, remainingHours))
        return x
    }

    // MARK: ESE eligibility (Today aggregate)

    struct ESEEligibilityText: Equatable, Sendable {
        var primary: String
        var medicalSecondary: String?
    }

    /// Factual ESE line(s) for the Today aggregate (present+credited standing).
    static func eseEligibilityText(
        aggregate: AggregateAttendanceResult,
        minPercent: Double
    ) -> ESEEligibilityText? {
        guard aggregate.hasData else { return nil }
        // A minimum above the medical cap has to be reached without medical credit.
        let medicalCounts = minPercent <= AttendanceConstants.medicalCapPercent
        let standingPresent = aggregate.presentCount + aggregate.creditedAbsenceCount
            - (medicalCounts ? 0 : aggregate.creditedMedicalAppliedCount)
        let total = aggregate.total
        let standingPercent = (aggregate.attendance ?? 0) * 100.0
        let remaining = aggregate.remainingHours
        let best = aggregate.bestPossibleFraction

        let medicalSecondary: String?
        if aggregate.medicalExcludedCount > 0 {
            let n = aggregate.medicalExcludedCount
            medicalSecondary = medicalExcludedText(count: n)
        } else {
            medicalSecondary = nil
        }

        if standingPercent + 1e-9 < minPercent {
            let needed = classesNeededToReach(
                presentPlusCredited: standingPresent,
                total: total,
                minPercent: minPercent
            )
            let reachable = needed <= remaining
                && needed != Int.max
                && (best.map { $0 * 100.0 + 1e-9 >= minPercent } ?? false)
            if !reachable {
                let bestDisplay = formatDisplayPercent(best ?? 0)
                return ESEEligibilityText(
                    primary: "ESE \(Int(minPercent))%: can't reach - best possible \(bestDisplay)%",
                    medicalSecondary: medicalSecondary
                )
            }
            return ESEEligibilityText(
                primary: "ESE \(Int(minPercent))%: attend \(needed) more to reach it",
                medicalSecondary: medicalSecondary
            )
        }

        let skips = aggregate.consistentSkipsRemaining
        return ESEEligibilityText(
            primary: "ESE \(Int(minPercent))%: can miss \(skips) more",
            medicalSecondary: medicalSecondary
        )
    }

    static func medicalExcludedText(count: Int) -> String {
        let lower = String(format: "%.2f", AttendanceConstants.medicalBandLower)
        // Upper bound is exclusive at 84.50%, i.e. 84.49% at two decimals.
        let upper = String(format: "%.2f", AttendanceConstants.medicalBandUpper - 0.01)
        return "\(count) medical claim\(count == 1 ? "" : "s") not counted: medical counts only within \(lower)–\(upper)%."
    }

    static func formatDisplayPercent(_ fraction: Double) -> String {
        String(format: "%.1f", displayPercent(fraction))
    }

    /// Accessibility-oriented band description for a standing fraction.
    static func standingBandAccessibilityLabel(fraction: Double, minimumPercent: Double?) -> String {
        let displayed = formatDisplayPercent(fraction)
        let percent = fraction * 100.0
        if let minimumPercent, percent < minimumPercent {
            return "\(displayed) percent, below \(Int(minimumPercent)) percent minimum"
        }
        if percent > 85 { return "\(displayed) percent, above 85 percent" }
        if percent > 80 { return "\(displayed) percent, above 80 percent" }
        if percent > 75 { return "\(displayed) percent, above 75 percent" }
        return "\(displayed) percent, below 75 percent"
    }
}
