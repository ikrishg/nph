//
//  AttendanceDisplay.swift
//  NPH
//
//  Shared attendance percent colors and claim status styling.
//

import SwiftUI

enum AttendanceStandingColor {
    /// Big standing % band colors (attendance grading bands).
    static func forPercent(_ percent: Double) -> Color {
        if percent > 85 { return .green }
        if percent > 80 { return .orange }
        if percent > 75 { return .yellow }
        return .red
    }

    static func forFraction(_ fraction: Double) -> Color {
        forPercent(fraction * 100.0)
    }
}

enum ClaimDisplayColor {
    static func forStatus(_ status: ClaimStatus) -> Color {
        switch status {
        case .credited: return .green
        case .submitted: return .orange
        case .planned: return .yellow
        case .rejected: return .red
        }
    }

    /// Absent row tint when a claim is attached.
    static func absentTint(for claim: Claim?) -> Color {
        guard let claim else { return .red }
        if claim.status == .rejected { return .red }
        switch claim.type {
        case .extracurricular: return .yellow
        case .medical: return .blue
        case .cpcg: return .pink
        }
    }
}

enum ClassDayHours {
    static let earliestHour = 6
    static let latestHour = 18

    /// Clamp a class start so the 60-minute session stays inside 06:00–18:00.
    static func clampClassStart(_ date: Date, calendar: Calendar = .current) -> Date {
        var comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let minutes = (comps.hour ?? earliestHour) * 60 + (comps.minute ?? 0)
        let minMinutes = earliestHour * 60
        let maxStartMinutes = latestHour * 60 - ClassDuration.minutes
        let clamped = min(max(minutes, minMinutes), maxStartMinutes)
        comps.hour = clamped / 60
        comps.minute = clamped % 60
        comps.second = 0
        return calendar.date(from: comps) ?? date
    }

    /// Combine a calendar day with the time-of-day from another date, then clamp.
    static func combine(day: Date, timeFrom: Date, calendar: Calendar = .current) -> Date {
        let dayParts = calendar.dateComponents([.year, .month, .day], from: day)
        let timeParts = calendar.dateComponents([.hour, .minute], from: timeFrom)
        var comps = DateComponents()
        comps.year = dayParts.year
        comps.month = dayParts.month
        comps.day = dayParts.day
        comps.hour = timeParts.hour
        comps.minute = timeParts.minute
        let merged = calendar.date(from: comps) ?? day
        return clampClassStart(merged, calendar: calendar)
    }

    /// How many consecutive 60-minute periods fit from `start` before 18:00.
    static func maxPeriods(from start: Date, calendar: Calendar = .current) -> Int {
        let clamped = clampClassStart(start, calendar: calendar)
        let comps = calendar.dateComponents([.hour, .minute], from: clamped)
        let startMinutes = (comps.hour ?? earliestHour) * 60 + (comps.minute ?? 0)
        let dayEndMinutes = latestHour * 60
        let available = dayEndMinutes - startMinutes
        return max(1, available / ClassDuration.minutes)
    }
}

enum AttendanceBigMode {
    case credited
    case planned
    case withoutClaims
}

struct AttendanceBreakdownLines: View {
    var credited: Double?
    var withSubmitted: Double?
    var withPlanned: Double?
    var withoutClaims: Double?
    var bigMode: AttendanceBigMode = .credited
    /// Hide claim lines (subjects that track a without-claims floor).
    var hideClaimLines: Bool = false
    /// Hide the credited line (Subjects list / subject detail).
    var hideCreditedLine: Bool = false
    var presentWithPlannedHours: Int? = nil
    var hoursConducted: Int? = nil

    private var bigFraction: Double? {
        switch bigMode {
        case .credited: return credited
        case .planned: return withPlanned
        case .withoutClaims: return withoutClaims
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Attendance")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let big = bigFraction {
                    Text(percentText(big))
                        .font(.largeTitle.weight(.semibold))
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .foregroundStyle(AttendanceStandingColor.forFraction(big))
                } else {
                    Text("—")
                        .font(.largeTitle.weight(.semibold))
                        .fontDesign(.rounded)
                        .foregroundStyle(.secondary)
                }

                if let present = presentWithPlannedHours, let conducted = hoursConducted, conducted > 0 {
                    Text("(\(present)/\(conducted))")
                        .font(.title3.weight(.medium))
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }
            }

            if !hideClaimLines {
                VStack(alignment: .leading, spacing: 4) {
                    if !hideCreditedLine, bigMode != .credited, let credited {
                        Text("Credited: \(percentText(credited))")
                    }
                    if bigMode == .credited {
                        line(submitted: withSubmitted, planned: withPlanned)
                    } else if bigMode == .planned {
                        if let submitted = withSubmitted {
                            Text("Submitted Claims: \(percentText(submitted))")
                        }
                        if let withoutClaims {
                            Text("Without claims: \(percentText(withoutClaims))")
                        }
                    }
                    if bigMode == .credited, let withoutClaims {
                        Text("Without claims: \(percentText(withoutClaims))")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func percentText(_ fraction: Double) -> String {
        String(format: "%.1f%%", AttendanceEngine.displayPercent(fraction))
    }

    @ViewBuilder
    private func line(submitted: Double?, planned: Double?) -> some View {
        let submittedText = submitted.map { "Submitted Claims: \(percentText($0))" }
        let plannedText = planned.map { "Planned claims: \(percentText($0))" }
        switch (submittedText, plannedText) {
        case let (s?, p?):
            Text("\(s) • \(p)")
        case let (s?, nil):
            Text(s)
        case let (nil, p?):
            Text(p)
        case (nil, nil):
            EmptyView()
        }
    }
}

struct SubjectMissMessage: View {
    let attendance: SubjectAttendanceResult

    var body: some View {
        if let needed = attendance.classesNeededToReachMinimum, needed > 0 {
            Text(needed == Int.max
                ? "Attendance is below the minimum"
                : "\(needed) needed for minimum %")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.red)
        } else if let remaining = attendance.skipBudget?.remaining, remaining > 0,
                  let projected = attendance.percentAfterSkipping(remaining) {
            Text(
                "Skipping the next \(remaining) class\(remaining == 1 ? "" : "es"), puts you at \(percentText(projected))"
            )
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.green)
        } else {
            Text("Missing another class will lead to attendance shortage")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.yellow)
        }
    }

    private func percentText(_ fraction: Double) -> String {
        String(format: "%.1f%%", AttendanceEngine.displayPercent(fraction))
    }
}

extension Subject {
    /// Prefer course code for all UI labels (falls back to name for older rows).
    var displayCode: String {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return name
    }
}

/// Actions for multi-select. Uses safeAreaInset — not `.bottomBar` — so it sits above the tab bar.
struct BulkSelectionBar: View {
    var selectedCount: Int
    var onFileClaims: () -> Void
    var onDelete: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            Button("File claims", action: onFileClaims)
                .disabled(selectedCount == 0)
            Spacer(minLength: 0)
            Button("Delete", role: .destructive, action: onDelete)
                .disabled(selectedCount == 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .top) {
            Divider()
        }
        .accessibilityElement(children: .contain)
    }
}
