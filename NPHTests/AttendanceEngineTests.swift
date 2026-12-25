//
//  AttendanceEngineTests.swift
//  NPHTests
//

import Foundation
import Testing
@testable import NPH

struct AttendanceEngineTests {

    private let calendar = Calendar(identifier: .gregorian)

    private func date(_ dayOffset: Int, hour: Int = 10) -> Date {
        let base = calendar.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: hour))!
        return calendar.date(byAdding: .day, value: dayOffset, to: base)!
    }

    private func classes(
        present: Int,
        absentWithoutClaim: Int = 0,
        credited: [(ClaimType, Int)] = [],
        pending: [(ClaimType, Int)] = [],
        rejected: Int = 0,
        unmarkedPast: Int = 0
    ) -> [AttendanceClassInput] {
        var result: [AttendanceClassInput] = []
        var day = 0
        for _ in 0..<present {
            result.append(.init(start: date(day), status: .present))
            day += 1
        }
        for _ in 0..<absentWithoutClaim {
            result.append(.init(start: date(day), status: .absent))
            day += 1
        }
        for (type, count) in credited {
            for _ in 0..<count {
                result.append(.init(
                    start: date(day),
                    status: .absent,
                    claim: ClaimInput(type: type, status: .credited)
                ))
                day += 1
            }
        }
        for (type, count) in pending {
            for _ in 0..<count {
                result.append(.init(
                    start: date(day),
                    status: .absent,
                    claim: ClaimInput(type: type, status: .submitted)
                ))
                day += 1
            }
        }
        for _ in 0..<rejected {
            result.append(.init(
                start: date(day),
                status: .absent,
                claim: ClaimInput(type: .extracurricular, status: .rejected)
            ))
            day += 1
        }
        for _ in 0..<unmarkedPast {
            result.append(.init(start: date(day), status: .unmarked))
            day += 1
        }
        return result
    }

    // MARK: §4.4 medical band

    @Test func medicalAppliesAt748() {
        // Band is now strictly above 74.50%: 374/500 = 74.8% is inside.
        let subject = AttendanceSubjectInput(
            expectedHours: 500,
            minPercentWithClaims: 75,
            classes: classes(
                present: 374,
                absentWithoutClaim: 123,
                credited: [(.medical, 3)]
            )
        )
        let result = AttendanceEngine.computeSubject(
            subject,
            aggregateMinPercent: 85,
            aggregateAttendance: nil
        )
        #expect(result.hasData)
        #expect(result.creditedAbsenceCount == 3)
        #expect(abs((result.attendance ?? 0) - Double(374 + 3) / 500.0) < 1e-9)
    }

    @Test func medicalDoesNotApplyBelow745() {
        // 372/500 = 74.4% — at/below the 74.50 floor, medical must not rescue.
        let subject = AttendanceSubjectInput(
            expectedHours: 500,
            minPercentWithClaims: 75,
            classes: classes(
                present: 372,
                absentWithoutClaim: 125,
                credited: [(.medical, 3)]
            )
        )
        let result = AttendanceEngine.computeSubject(
            subject,
            aggregateMinPercent: 85,
            aggregateAttendance: nil
        )
        #expect(result.creditedAbsenceCount == 0)
        #expect(abs((result.attendance ?? 0) - Double(372) / 500.0) < 1e-9)
    }

    @Test func medicalDoesNotApplyAt849() {
        // Band ends below 84.50% (84.49 at two decimals): 84.9% is outside.
        let subject = AttendanceSubjectInput(
            expectedHours: 1000,
            minPercentWithClaims: 75,
            classes: classes(
                present: 849,
                absentWithoutClaim: 148,
                credited: [(.medical, 3)]
            )
        )
        let result = AttendanceEngine.computeSubject(
            subject,
            aggregateMinPercent: 85,
            aggregateAttendance: nil
        )
        #expect(result.creditedAbsenceCount == 0)
        #expect(abs((result.attendance ?? 0) - Double(849) / 1000.0) < 1e-9)
    }

    @Test func medicalAppliesAt844() {
        let subject = AttendanceSubjectInput(
            expectedHours: 1000,
            minPercentWithClaims: 75,
            classes: classes(
                present: 844,
                absentWithoutClaim: 153,
                credited: [(.medical, 3)]
            )
        )
        let result = AttendanceEngine.computeSubject(
            subject,
            aggregateMinPercent: 85,
            aggregateAttendance: nil
        )
        #expect(result.creditedAbsenceCount == 3)
        #expect(abs((result.attendance ?? 0) - Double(844 + 3) / 1000.0) < 1e-9)
    }

    @Test func medicalWithMixedClaimsAt76() {
        // 76% base with three medicals and one placement credited
        // 76 present + 24 absent = 100; among absences: 1 placement + 3 medical + 20 plain
        let subject = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 75,
            classes: classes(
                present: 76,
                absentWithoutClaim: 20,
                credited: [(.cpcg, 1), (.medical, 3)]
            )
        )
        let result = AttendanceEngine.computeSubject(
            subject,
            aggregateMinPercent: 85,
            aggregateAttendance: nil
        )
        // base = (76+1)/100 = 77% → in band → medical applies
        #expect(result.creditedAbsenceCount == 4)
        #expect(abs((result.attendance ?? 0) - 0.80) < 1e-9) // 76+4
    }

    @Test func medicalBoundaryExactly745DoesNotApply() {
        // Strictly above 74.50 required: exactly 74.5% does not apply.
        let subject = AttendanceSubjectInput(
            expectedHours: 200,
            minPercentWithClaims: 75,
            classes: classes(
                present: 149,
                absentWithoutClaim: 48,
                credited: [(.medical, 3)]
            )
        )
        let result = AttendanceEngine.computeSubject(
            subject,
            aggregateMinPercent: 85,
            aggregateAttendance: nil
        )
        #expect(result.creditedAbsenceCount == 0)
        #expect(abs((result.attendance ?? 0) - Double(149) / 200.0) < 1e-9)
    }

    @Test func medicalBoundaryExactly845DoesNotApply() {
        // Band ends below 84.50%: exactly 84.5% does not apply.
        let subject = AttendanceSubjectInput(
            expectedHours: 200,
            minPercentWithClaims: 75,
            classes: classes(
                present: 169,
                absentWithoutClaim: 28,
                credited: [(.medical, 3)]
            )
        )
        let result = AttendanceEngine.computeSubject(
            subject,
            aggregateMinPercent: 85,
            aggregateAttendance: nil
        )
        #expect(result.creditedAbsenceCount == 0)
        #expect(abs((result.attendance ?? 0) - Double(169) / 200.0) < 1e-9)
    }

    // MARK: Medical band is aggregate-scoped (department rule)

    @Test func aggregateInBandAppliesMedicalEvenWhenSubjectBelowLower() {
        // Subject A base is 60% (below floor alone), but the aggregate with
        // co-curricular credited is 75% — inside the band, so A's medical counts.
        let a = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 75,
            classes: classes(present: 60, absentWithoutClaim: 37, credited: [(.medical, 3)])
        )
        let b = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 75,
            classes: classes(present: 90, absentWithoutClaim: 10)
        )
        let aggregate = AttendanceEngine.computeAggregate(subjects: [a, b], aggregateMinPercent: 85)
        #expect(aggregate.subjectResults[0].creditedAbsenceCount == 3)
        #expect(aggregate.medicalExcludedCount == 0)
    }

    @Test func aggregateBelowBandBlocksMedicalEvenWhenSubjectInside() {
        // Subject A alone sits at 76% (inside any per-subject band), but the
        // aggregate is 58% — outside, so A's medical claims are excluded.
        let a = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 75,
            classes: classes(present: 76, absentWithoutClaim: 21, credited: [(.medical, 3)])
        )
        let b = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 75,
            classes: classes(present: 40, absentWithoutClaim: 60)
        )
        let aggregate = AttendanceEngine.computeAggregate(subjects: [a, b], aggregateMinPercent: 85)
        #expect(aggregate.subjectResults[0].creditedAbsenceCount == 0)
        #expect(aggregate.medicalExcludedCount == 3)
    }

    @Test func aggregateReferenceIncludesCoCurricularCredited() {
        // Present 70 + placement credited 10 = 80% aggregate reference (in band);
        // without co-curricular the reference would be 70% (below floor).
        let subject = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 75,
            classes: classes(
                present: 70,
                absentWithoutClaim: 17,
                credited: [(.cpcg, 10), (.medical, 3)]
            )
        )
        let aggregate = AttendanceEngine.computeAggregate(subjects: [subject], aggregateMinPercent: 85)
        #expect(aggregate.subjectResults[0].creditedAbsenceCount == 13)
        #expect(abs((aggregate.attendance ?? 0) - 0.83) < 1e-9)
    }

    @Test func allUnmarkedReturnsNoData() {
        let subject = AttendanceSubjectInput(
            expectedHours: 60,
            minPercentWithClaims: 75,
            classes: classes(present: 0, unmarkedPast: 10)
        )
        let now = date(100)
        let result = AttendanceEngine.computeSubject(
            subject,
            aggregateMinPercent: 85,
            aggregateAttendance: nil,
            now: now
        )
        #expect(!result.hasData)
        #expect(result.attendance == nil)
        #expect(result.withoutClaims == nil)
        #expect(result.effective == nil)
        #expect(result.unmarkedInPastCount == 10)
    }

    @Test func rejectedClaimCountsForNothing() {
        let subject = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 75,
            classes: classes(
                present: 80,
                absentWithoutClaim: 10,
                rejected: 10
            )
        )
        let result = AttendanceEngine.computeSubject(
            subject,
            aggregateMinPercent: 85,
            aggregateAttendance: nil
        )
        #expect(result.creditedAbsenceCount == 0)
        #expect(abs((result.attendance ?? 0) - 0.80) < 1e-9)
        #expect(abs((result.withoutClaims ?? 0) - 0.80) < 1e-9)
    }

    @Test func withoutClaimsBindsTighterThanWithClaims() {
        // Many credited absences: with-claims looks fine, without-claims is tight.
        let subject = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 75,
            minPercentWithoutClaims: 85,
            classes: classes(
                present: 80,
                absentWithoutClaim: 5,
                credited: [(.extracurricular, 15)]
            )
        )
        let result = AttendanceEngine.computeSubject(
            subject,
            aggregateMinPercent: 70,
            aggregateAttendance: nil
        )
        #expect(result.skipBudget?.binding == .withoutClaims)
        // withoutClaims absences = 20; allowed at 85% of 100 = floor(15) = 15; remaining = -5
        #expect(result.skipBudget?.remaining == 15 - 20)
    }

    @Test func subjectFineButAggregateBinds() {
        let subject = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 75,
            classes: classes(present: 90, absentWithoutClaim: 10)
        )
        let result = AttendanceEngine.computeSubject(
            subject,
            aggregateMinPercent: 95,
            aggregateAttendance: nil
        )
        #expect(result.skipBudget?.binding == .aggregate)
        // allowed at 95% = floor(5) = 5; absences counted = 10; remaining = -5
        #expect(result.skipBudget?.remaining == -5)
    }

    @Test func classesNeededUsesCeiling() {
        // 7/10 = 70%, need 75%. n >= (0.75*10 - 7)/(1-0.75) = (7.5-7)/0.25 = 2
        // Denominator grows: (7+2)/(10+2) = 9/12 = 75%.
        let n = AttendanceEngine.classesNeededToReach(
            presentPlusCredited: 7,
            total: 10,
            minPercent: 75
        )
        #expect(n == 2)
    }

    @Test func classesNeededUsesPlannedWhenNoWithoutClaimsFloor() {
        // 70 present + 20 planned = 90/100 planned standing, but withClaims min 95 → need presents.
        // Without without-claims floor, standing = planned.
        var rows: [AttendanceClassInput] = []
        for _ in 0..<70 {
            rows.append(.init(start: date(rows.count), status: .present))
        }
        for _ in 0..<10 {
            rows.append(.init(start: date(rows.count), status: .absent))
        }
        for _ in 0..<20 {
            rows.append(.init(
                start: date(rows.count),
                status: .absent,
                claim: ClaimInput(type: .extracurricular, status: .planned)
            ))
        }
        let subject = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 95,
            classes: rows
        )
        let result = AttendanceEngine.computeSubject(
            subject,
            aggregateMinPercent: 50,
            aggregateAttendance: nil
        )
        #expect(abs((result.withPlanned ?? 0) - 0.90) < 1e-9)
        // (90+n)/(100+n) >= 0.95 → n >= (95-90)/(1-0.95) = 100
        #expect(result.classesNeededToReachMinimum == 100)
        #expect(!result.tracksWithoutClaimsMinimum)
    }

    @Test func classesNeededUsesWithoutClaimsWhenFloorExists() {
        // Credited claims inflate planned, but without-claims floor drives needed.
        let subject = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 75,
            minPercentWithoutClaims: 85,
            classes: classes(
                present: 80,
                absentWithoutClaim: 5,
                credited: [(.extracurricular, 15)]
            )
        )
        let result = AttendanceEngine.computeSubject(
            subject,
            aggregateMinPercent: 50,
            aggregateAttendance: nil
        )
        #expect(result.tracksWithoutClaimsMinimum)
        #expect(abs((result.withoutClaims ?? 0) - 0.80) < 1e-9)
        // (80+n)/(100+n) >= 0.85 → n >= (85-80)/0.15 ≈ 33.33 → 34
        #expect(result.classesNeededToReachMinimum == 34)
    }

    @Test func isOnTheEdgeWhenOneMissDropsBelow() {
        // 9/10 = 90% with min 85. Miss next → 9/11 ≈ 81.8% < 85
        let subject = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 85,
            classes: classes(present: 9, absentWithoutClaim: 1)
        )
        let result = AttendanceEngine.computeSubject(
            subject,
            aggregateMinPercent: 50,
            aggregateAttendance: nil
        )
        #expect(result.isOnTheEdge)
    }

    @Test func effectiveIncludesPending() {
        let subject = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 75,
            classes: classes(
                present: 80,
                absentWithoutClaim: 10,
                pending: [(.extracurricular, 10)]
            )
        )
        let result = AttendanceEngine.computeSubject(
            subject,
            aggregateMinPercent: 85,
            aggregateAttendance: nil
        )
        #expect(abs((result.attendance ?? 0) - 0.80) < 1e-9)
        #expect(abs((result.withSubmitted ?? 0) - 0.90) < 1e-9)
        #expect(abs((result.withPlanned ?? 0) - 0.90) < 1e-9)
        #expect(abs((result.effective ?? 0) - 0.90) < 1e-9)
    }

    @Test func submittedAndPlannedSplitSeparately() {
        var rows: [AttendanceClassInput] = []
        for _ in 0..<80 {
            rows.append(.init(start: date(rows.count), status: .present))
        }
        for _ in 0..<5 {
            rows.append(.init(start: date(rows.count), status: .absent))
        }
        for _ in 0..<10 {
            rows.append(.init(
                start: date(rows.count),
                status: .absent,
                claim: ClaimInput(type: .extracurricular, status: .submitted)
            ))
        }
        for _ in 0..<5 {
            rows.append(.init(
                start: date(rows.count),
                status: .absent,
                claim: ClaimInput(type: .extracurricular, status: .planned)
            ))
        }
        let subject = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 75,
            classes: rows
        )
        let result = AttendanceEngine.computeSubject(
            subject,
            aggregateMinPercent: 85,
            aggregateAttendance: nil
        )
        #expect(abs((result.attendance ?? 0) - 0.80) < 1e-9)
        #expect(abs((result.withSubmitted ?? 0) - 0.90) < 1e-9)
        #expect(abs((result.withPlanned ?? 0) - 0.95) < 1e-9)
        #expect(result.submittedAbsenceCount == 10)
        #expect(result.plannedAbsenceCount == 5)
    }

    @Test func displayPercentNeverRoundsUp() {
        // 84.69% should display as 84.6 not 84.7
        let displayed = AttendanceEngine.displayPercent(0.8469, decimals: 1)
        #expect(displayed == 84.6)
    }

    @Test func percentAfterSkippingGrowsDenominator() {
        // 90/100 → skip 5 → 90/105
        let projected = AttendanceEngine.percentAfterSkipping(
            standingPresent: 90,
            total: 100,
            skips: 5
        )
        #expect(abs(projected - (90.0 / 105.0)) < 1e-12)
        #expect(AttendanceEngine.displayPercent(projected) == 85.7)
    }

    // MARK: unreachable minimum & remaining hours

    @Test func minimumNotReachableWhenNeededExceedsRemainingHours() {
        // 30/42 conducted (71.4%), 60 expected → 18 hours left; need 38 presents for 85%.
        let subject = AttendanceSubjectInput(
            expectedHours: 60,
            minPercentWithClaims: 85,
            classes: classes(present: 30, absentWithoutClaim: 12)
        )
        let result = AttendanceEngine.computeSubject(
            subject,
            aggregateMinPercent: 50,
            aggregateAttendance: nil
        )
        #expect(result.remainingHours == 18)
        #expect(result.classesNeededToReachMinimum == 38)
        #expect(!result.minimumReachable)
        #expect(abs((result.bestPossibleFraction ?? 0) - 0.80) < 1e-9) // 48/60
    }

    @Test func minimumReachableWhenEnoughHoursRemain() {
        // 7/10 = 70%, need 2 for 75%, 90 expected → plenty remaining.
        let subject = AttendanceSubjectInput(
            expectedHours: 90,
            minPercentWithClaims: 75,
            classes: classes(present: 7, absentWithoutClaim: 3)
        )
        let result = AttendanceEngine.computeSubject(
            subject,
            aggregateMinPercent: 50,
            aggregateAttendance: nil
        )
        #expect(result.classesNeededToReachMinimum == 2)
        #expect(result.minimumReachable)
        #expect(result.remainingHours == 80)
    }

    // MARK: consistent skip projection

    @Test func maxConsistentSkipsCapsExpectedHoursBudget() {
        // 90/100 at 85% min → math allows 5 skips; budget 3 → cap 3.
        let x = AttendanceEngine.maxConsistentSkips(
            standingPresent: 90,
            total: 100,
            minPercent: 85,
            expectedHoursBudget: 3,
            remainingHours: 50
        )
        #expect(x == 3)
    }

    @Test func consistentSkipsUsesConductedNotExpectedBudgetAlone() {
        // Early semester: 6/7 conducted, 60 expected — budget may be large but projection caps at 1 skip for 75%.
        let subject = AttendanceSubjectInput(
            expectedHours: 60,
            minPercentWithClaims: 75,
            classes: classes(present: 6, absentWithoutClaim: 1)
        )
        let result = AttendanceEngine.computeSubject(
            subject,
            aggregateMinPercent: 50,
            aggregateAttendance: nil
        )
        #expect(result.consistentSkipsRemaining == 1)
        let projected = result.percentAfterSkipping(1)!
        #expect(AttendanceEngine.displayPercent(projected) == 75.0) // 6/8
        #expect(projected * 100.0 >= 75.0)
    }

    @Test func medicalExcludedCountOutsideBand() {
        let subject = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 75,
            classes: classes(
                present: 300,
                absentWithoutClaim: 120,
                credited: [(.medical, 3)],
                pending: [(.medical, 2)]
            )
        )
        let result = AttendanceEngine.computeSubject(
            subject,
            aggregateMinPercent: 85,
            aggregateAttendance: nil
        )
        #expect(result.medicalExcludedCount == 5)
        #expect(result.creditedAbsenceCount == 0)
        #expect(result.submittedAbsenceCount == 0)
    }

    @Test func medicalExcludedZeroInsideBand() {
        let subject = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 75,
            classes: classes(
                present: 76,
                absentWithoutClaim: 20,
                credited: [(.medical, 4)]
            )
        )
        let result = AttendanceEngine.computeSubject(
            subject,
            aggregateMinPercent: 85,
            aggregateAttendance: nil
        )
        #expect(result.medicalExcludedCount == 0)
        #expect(result.creditedAbsenceCount == 4)
    }

    // MARK: ESE eligibility text

    @Test func eseEligibilityCanMissWhenAboveMinimum() {
        let subjects = [
            AttendanceSubjectInput(
                expectedHours: 100,
                minPercentWithClaims: 75,
                classes: classes(present: 90, absentWithoutClaim: 10)
            ),
        ]
        let aggregate = AttendanceEngine.computeAggregate(
            subjects: subjects,
            aggregateMinPercent: 85
        )
        let text = AttendanceEngine.eseEligibilityText(aggregate: aggregate, minPercent: 85)
        #expect(text?.primary == "ESE 85%: can miss \(aggregate.consistentSkipsRemaining) more")
        #expect(text?.primary.contains("attend") == false)
    }

    @Test func eseEligibilityAttendWhenBelowMinimum() {
        // 70/100 conducted = 70% standing; 100 future hours remain, and
        // attending all 100 reaches exactly 85% ((70+100)/(100+100)).
        let subjects = [
            AttendanceSubjectInput(
                expectedHours: 200,
                minPercentWithClaims: 75,
                classes: classes(present: 70, absentWithoutClaim: 30)
            ),
        ]
        let aggregate = AttendanceEngine.computeAggregate(
            subjects: subjects,
            aggregateMinPercent: 85
        )
        let text = AttendanceEngine.eseEligibilityText(aggregate: aggregate, minPercent: 85)
        #expect(text?.primary.hasPrefix("ESE 85%: attend ") == true)
    }

    @Test func eseEligibilityCantReachWhenBestBelowMinimum() {
        let subjects = [
            AttendanceSubjectInput(
                expectedHours: 60,
                minPercentWithClaims: 75,
                classes: classes(present: 30, absentWithoutClaim: 12)
            ),
        ]
        let aggregate = AttendanceEngine.computeAggregate(
            subjects: subjects,
            aggregateMinPercent: 85
        )
        let text = AttendanceEngine.eseEligibilityText(aggregate: aggregate, minPercent: 85)
        #expect(text?.primary.contains("can't reach") == true)
        #expect(text?.primary.contains("80.0%") == true)
    }
}

struct EngineFPAndThresholdTests {
    @Test func skipBudgetExactIntegerAllowances() {
        // floor(100 * 0.20) must be 20, not 19 (FP lands at 19.999...).
        let budget = AttendanceEngine.skipBudgetRemaining(
            expectedHours: 100, minPercent: 80, absencesCounted: 0, binding: .withClaims
        )
        #expect(budget.allowedAbsences == 20)
        #expect(budget.remaining == 20)
        let small = AttendanceEngine.skipBudgetRemaining(
            expectedHours: 10, minPercent: 90, absencesCounted: 0, binding: .withClaims
        )
        #expect(small.allowedAbsences == 1)
    }

    @Test func displayPercentExactTenthsDoNotUnderstate() {
        #expect(AttendanceEngine.displayPercent(0.29) == 29.0)
        #expect(AttendanceEngine.displayPercent(57.0 / 100.0) == 57.0)
        #expect(AttendanceEngine.displayPercent(103.0 / 125.0) == 82.4)
        // Never rounds up a genuine below-tenth value.
        #expect(AttendanceEngine.displayPercent(0.849999) == 84.9)
    }

    @Test func minimumReachableFalseWhenFloorIsUnreachable() {
        // 100% floor with an absence: classesNeeded is Int.max (impossible).
        let ten = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 100,
            classes: (0..<9).map { _ in AttendanceClassInput(start: Date(), status: .present) }
                + [AttendanceClassInput(start: Date(), status: .absent)]
        )
        let result = AttendanceEngine.computeSubject(ten, aggregateMinPercent: 85, aggregateAttendance: nil)
        #expect(result.classesNeededToReachMinimum == Int.max)
        #expect(result.minimumReachable == false)
    }

    @Test func exactThreshold57Passes() {
        let subject = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 57,
            classes: (0..<57).map { _ in AttendanceClassInput(start: Date(), status: .present) }
                + (0..<43).map { _ in AttendanceClassInput(start: Date(), status: .absent) }
        )
        let result = AttendanceEngine.computeSubject(subject, aggregateMinPercent: 85, aggregateAttendance: nil)
        #expect(result.classesNeededToReachMinimum == nil)
    }

    @Test func withClaimsFloorBindsWhenWithoutFloorIsLower() {
        // withoutMin (50) < withMin (75): standing 55% passes the lower floor
        // but violates the 75% with-claims floor → needed must be 80.
        let subject = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 75,
            minPercentWithoutClaims: 50,
            classes: (0..<55).map { _ in AttendanceClassInput(start: Date(), status: .present) }
                + (0..<45).map { _ in AttendanceClassInput(start: Date(), status: .absent) }
        )
        let result = AttendanceEngine.computeSubject(subject, aggregateMinPercent: 85, aggregateAttendance: nil)
        #expect(result.classesNeededToReachMinimum == 80)
    }

    @Test func classesNeededLargeExactInteger() {
        // (0+n)/(401+n) >= 0.90 → n >= 3609 exactly.
        #expect(AttendanceEngine.classesNeededToReach(presentPlusCredited: 0, total: 401, minPercent: 90) == 3609)
    }
}

struct MedicalCapTests {
    @Test func medicalCreditCappedAt8449Aggregate() {
        // Base 80% (in band) + 5 medical = 85% uncapped; cap trims to 84
        // counted hours (floor(0.8449*100)=84), 1 medical excluded.
        let subject = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 75,
            classes: (0..<80).map { _ in AttendanceClassInput(start: Date(), status: .present) }
                + (0..<15).map { _ in AttendanceClassInput(start: Date(), status: .absent) }
                + (0..<5).map { _ in
                    AttendanceClassInput(
                        start: Date(), status: .absent,
                        claim: ClaimInput(type: .medical, status: .credited)
                    )
                }
        )
        let aggregate = AttendanceEngine.computeAggregate(subjects: [subject], aggregateMinPercent: 85)
        #expect(aggregate.subjectResults[0].creditedAbsenceCount == 4)
        #expect(aggregate.subjectResults[0].creditedMedicalAppliedCount == 4)
        #expect(aggregate.medicalExcludedCount == 1)
        #expect(abs((aggregate.attendance ?? 0) - 0.84) < 1e-9)
    }

    @Test func medicalCapTrimsLastSubjectsFirst() {
        func subjectWithMedical() -> AttendanceSubjectInput {
            AttendanceSubjectInput(
                expectedHours: 100,
                minPercentWithClaims: 75,
                classes: (0..<80).map { _ in AttendanceClassInput(start: Date(), status: .present) }
                    + (0..<15).map { _ in AttendanceClassInput(start: Date(), status: .absent) }
                    + (0..<5).map { _ in
                        AttendanceClassInput(
                            start: Date(), status: .absent,
                            claim: ClaimInput(type: .medical, status: .credited)
                        )
                    }
            )
        }
        // Total 200, present 160, medical 10 → uncapped 170/200=85%;
        // cap numerator floor(0.8449*200)=168 → trim 2 from the LAST subject.
        let aggregate = AttendanceEngine.computeAggregate(
            subjects: [subjectWithMedical(), subjectWithMedical()],
            aggregateMinPercent: 85
        )
        #expect(aggregate.subjectResults[0].creditedMedicalAppliedCount == 5)
        #expect(aggregate.subjectResults[1].creditedMedicalAppliedCount == 3)
        #expect(aggregate.medicalExcludedCount == 2)
        #expect(abs((aggregate.attendance ?? 0) - 0.84) < 1e-9)
    }

    @Test func naturalStandingAboveCapIsNotTrimmed() {
        // No medical claims: 90% natural standing stays 90% (cap trims only
        // medical-applied credit).
        let subject = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 75,
            classes: (0..<90).map { _ in AttendanceClassInput(start: Date(), status: .present) }
                + (0..<10).map { _ in AttendanceClassInput(start: Date(), status: .absent) }
        )
        let aggregate = AttendanceEngine.computeAggregate(subjects: [subject], aggregateMinPercent: 85)
        #expect(abs((aggregate.attendance ?? 0) - 0.90) < 1e-9)
        #expect(aggregate.medicalExcludedCount == 0)
    }
}

struct ValueAddedExclusionTests {
    @Test func valueAddedSubjectExcludedFromAggregate() {
        let regular = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 75,
            classes: (0..<80).map { _ in AttendanceClassInput(start: Date(), status: .present) }
                + (0..<20).map { _ in AttendanceClassInput(start: Date(), status: .absent) }
        )
        let valueAdded = AttendanceSubjectInput(
            expectedHours: 100,
            minPercentWithClaims: 75,
            isValueAdded: true,
            classes: (0..<10).map { _ in AttendanceClassInput(start: Date(), status: .present) }
                + (0..<90).map { _ in AttendanceClassInput(start: Date(), status: .absent) }
        )
        let aggregate = AttendanceEngine.computeAggregate(subjects: [regular, valueAdded], aggregateMinPercent: 85)
        // Aggregate counts only the regular subject: 80/100, not 90/200.
        #expect(abs((aggregate.attendance ?? 0) - 0.80) < 1e-9)
        #expect(aggregate.total == 100)
        // Results stay aligned with inputs for UI zipping.
        #expect(aggregate.subjectResults.count == 2)
        #expect(abs((aggregate.subjectResults[1].attendance ?? 0) - 0.10) < 1e-9)
    }
}

/// Medical credit stops at 84.49%, so it can never contribute to the 85% ESE line.
struct MedicalProjectionTests {
    private func subject(
        expected: Int = 200,
        present: Int,
        plainAbsent: Int,
        claims: [(ClaimType, ClaimStatus, Int)] = [],
        withClaims: Double = 75,
        withoutClaims: Double? = nil
    ) -> AttendanceSubjectInput {
        var rows = (0..<present).map { _ in AttendanceClassInput(start: Date(), status: .present) }
        rows += (0..<plainAbsent).map { _ in AttendanceClassInput(start: Date(), status: .absent) }
        for (type, status, count) in claims {
            rows += (0..<count).map { _ in
                AttendanceClassInput(start: Date(), status: .absent, claim: ClaimInput(type: type, status: status))
            }
        }
        return AttendanceSubjectInput(
            expectedHours: expected,
            minPercentWithClaims: withClaims,
            minPercentWithoutClaims: withoutClaims,
            classes: rows
        )
    }

    @Test func eseNeededIgnoresMedicalCredit() {
        // 78 present + 6 medical of 100 = 84%. Attending 7 gives 85 present of
        // 107 (79.4%), and medical tops that up to 84.49% at most: not eligible.
        // Without medical: (78+n)/(100+n) >= 0.85 → n = 47.
        let input = subject(present: 78, plainAbsent: 16, claims: [(.medical, .credited, 6)])
        let aggregate = AttendanceEngine.computeAggregate(subjects: [input], aggregateMinPercent: 85)
        #expect(abs((aggregate.attendance ?? 0) - 0.84) < 1e-9)
        let text = AttendanceEngine.eseEligibilityText(aggregate: aggregate, minPercent: 85)
        #expect(text?.primary == "ESE 85%: attend 47 more to reach it")
    }

    @Test func eseCantReachWhenOnlyMedicalWouldCloseTheGap() {
        // 20 hours left: 98/120 = 81.7% attended; 6 medical would read 86.7%,
        // but the cap holds it at floor(0.8449 × 120) = 101/120 = 84.1%.
        let input = subject(expected: 120, present: 78, plainAbsent: 16, claims: [(.medical, .credited, 6)])
        let aggregate = AttendanceEngine.computeAggregate(subjects: [input], aggregateMinPercent: 85)
        let text = AttendanceEngine.eseEligibilityText(aggregate: aggregate, minPercent: 85)
        #expect(text?.primary == "ESE 85%: can't reach - best possible 84.1%")
    }

    @Test func medicalStillCountsTowardAMinimumBelowTheCap() {
        // An 80% minimum is under the cap: 76 + 2 medical = 78%, n = 10.
        let input = subject(present: 76, plainAbsent: 22, claims: [(.medical, .credited, 2)])
        let aggregate = AttendanceEngine.computeAggregate(subjects: [input], aggregateMinPercent: 80)
        let text = AttendanceEngine.eseEligibilityText(aggregate: aggregate, minPercent: 80)
        #expect(text?.primary == "ESE 80%: attend 10 more to reach it")
    }

    @Test func submittedAndPlannedMedicalAreCappedToo() {
        // 80 present + 10 submitted + 5 planned medical: both lines stop at 84.
        let input = subject(present: 80, plainAbsent: 5, claims: [
            (.medical, .submitted, 10), (.medical, .planned, 5),
        ])
        let aggregate = AttendanceEngine.computeAggregate(subjects: [input], aggregateMinPercent: 85)
        #expect(abs((aggregate.attendance ?? 0) - 0.80) < 1e-9)
        #expect(abs((aggregate.withSubmitted ?? 0) - 0.84) < 1e-9)
        #expect(abs((aggregate.withPlanned ?? 0) - 0.84) < 1e-9)
        #expect(aggregate.presentWithPlannedCount == 84)
        #expect(aggregate.medicalExcludedCount == 11)
    }

    @Test func capNeverTrimsExtracurricularClaims() {
        let input = subject(present: 80, plainAbsent: 5, claims: [
            (.extracurricular, .submitted, 10), (.medical, .planned, 5),
        ])
        let aggregate = AttendanceEngine.computeAggregate(subjects: [input], aggregateMinPercent: 85)
        #expect(abs((aggregate.withSubmitted ?? 0) - 0.90) < 1e-9)
        #expect(abs((aggregate.withPlanned ?? 0) - 0.90) < 1e-9)
        #expect(aggregate.medicalExcludedCount == 5)
    }

    @Test func subjectAdviceIsRecomputedAfterTheCap() {
        // B: 75/100 present + 10 medical. Aggregate base 160/200 = 80%; cap is
        // 168, so 2 of B's 10 are trimmed and B stands at 83/100, not 85/100.
        let a = subject(present: 85, plainAbsent: 15)
        let b = subject(present: 75, plainAbsent: 15, claims: [(.medical, .credited, 10)], withClaims: 85)
        let result = AttendanceEngine.computeAggregate(subjects: [a, b], aggregateMinPercent: 85).subjectResults[1]
        #expect(result.presentWithPlannedCount == 83)
        // (83+n)/(100+n) >= 0.85 → n = 14; before the fix this was nil.
        #expect(result.classesNeededToReachMinimum == 14)
        #expect(result.skipBudget?.absencesCounted == 17)
    }

    @Test func skipsRespectBothFloors() {
        // 15/20 = 75% sits exactly on the with-claims floor. The 60% floor
        // alone would allow 5 skips; one skip already breaks 75%.
        let input = subject(present: 15, plainAbsent: 5, withoutClaims: 60)
        let result = AttendanceEngine.computeSubject(input, aggregateMinPercent: 50, aggregateAttendance: nil)
        #expect(result.isOnTheEdge)
        #expect(result.consistentSkipsRemaining == 0)
    }
}
