//
//  EligibilityLine.swift
//  NPH
//
//  One factual line under the Today aggregate: standing vs the semester's ESE minimum.
//

import SwiftUI

struct EligibilityLine: View {
    let aggregate: AggregateAttendanceResult
    /// Semester aggregate minimum (e.g. 85).
    let minPercent: Double

    var body: some View {
        if aggregate.hasData, let copy = AttendanceEngine.eseEligibilityText(
            aggregate: aggregate,
            minPercent: minPercent
        ) {
            VStack(alignment: .leading, spacing: 4) {
                Text(copy.primary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                if let medical = copy.medicalSecondary {
                    Text(medical)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
