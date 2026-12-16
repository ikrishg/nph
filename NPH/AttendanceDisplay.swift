//
//  AttendanceDisplay.swift
//  NPH
//
//  Shared attendance percent colors and claim status styling.
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Standing color bands: >85 green, >80 orange, >75 amber, else red.
enum StandingBand: Equatable, Sendable {
    case green
    case orange
    case amber
    case red

    static func band(forPercent percent: Double) -> StandingBand {
        if percent > 85 { return .green }
        if percent > 80 { return .orange }
        if percent > 75 { return .amber }
        return .red
    }
}

enum AttendanceStandingColor {
    /// Big standing % band colors (attendance grading bands).
    static func forPercent(_ percent: Double) -> Color {
        switch StandingBand.band(forPercent: percent) {
        case .green: return .green
        case .orange: return .orange
        case .amber: return .yellow
        case .red: return .red
        }
    }

    static func forFraction(_ fraction: Double) -> Color {
        forPercent(fraction * 100.0)
    }

    private static let adaptiveAmber: Color = {
        #if canImport(UIKit)
        return Color(uiColor: UIColor { traits in
            switch traits.userInterfaceStyle {
            case .dark:
                return UIColor(red: 1.0, green: 0.84, blue: 0.35, alpha: 1.0)
            default:
                return UIColor(red: 0.58, green: 0.42, blue: 0.0, alpha: 1.0)
            }
        })
        #else
        return Color(red: 0.58, green: 0.42, blue: 0.0)
        #endif
    }()

    // Text variants: raw system green/orange/red fail WCAG AA on white in
    // light mode (2.2:1 / 2.2:1 / 3.6:1). Light variants are darkened to
    // >=5.5:1 on white; dark mode keeps the bright system colors.
    static let adaptiveGreenText: Color = adaptive(light: UIColor(red: 0x17 / 255.0, green: 0x72 / 255.0, blue: 0x45 / 255.0, alpha: 1), darkSystem: .systemGreen)
    static let adaptiveOrangeText: Color = adaptive(light: UIColor(red: 0x9A / 255.0, green: 0x54 / 255.0, blue: 0x00 / 255.0, alpha: 1), darkSystem: .systemOrange)
    static let adaptiveRedText: Color = adaptive(light: UIColor(red: 0xC8 / 255.0, green: 0x1E / 255.0, blue: 0x1E / 255.0, alpha: 1), darkSystem: .systemRed)
    static let adaptiveBlueText: Color = adaptive(light: UIColor(red: 0x00, green: 0x50 / 255.0, blue: 0xE0 / 255.0, alpha: 1), darkSystem: .systemBlue)
    static let adaptivePlacementText: Color = adaptive(
        light: UIColor(red: 0.80, green: 0.02, blue: 0.42, alpha: 1),
        dark: UIColor(red: 0xFF / 255.0, green: 0x6F / 255.0, blue: 0xA5 / 255.0, alpha: 1)
    )

    private static func adaptive(light: UIColor, darkSystem: UIColor) -> Color {
        #if canImport(UIKit)
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? darkSystem : light
        })
        #else
        return Color(uiColor: light)
        #endif
    }

    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        #if canImport(UIKit)
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
        #else
        return Color(uiColor: light)
        #endif
    }

    /// Contrast-safe variant for text and glyphs (fills may keep `forFraction`).
    static func textColor(forFraction fraction: Double) -> Color {
        switch StandingBand.band(forPercent: fraction * 100.0) {
        case .green: return adaptiveGreenText
        case .orange: return adaptiveOrangeText
        case .amber: return adaptiveAmber
        case .red: return adaptiveRedText
        }
    }
}

enum ClaimDisplayColor {
    /// Used for fills AND foreground tints — contrast-safe in both modes.
    static func forStatus(_ status: ClaimStatus) -> Color {
        switch status {
        case .credited: return AttendanceStandingColor.textColor(forFraction: 0.9)
        case .submitted: return AttendanceStandingColor.textColor(forFraction: 0.81)
        case .planned: return plannedTextAmber
        case .rejected: return AttendanceStandingColor.textColor(forFraction: 0.5)
        }
    }

    private static let plannedTextAmber: Color = AttendanceStandingColor.textColor(forFraction: 0.76)

    /// Contrast-safe variant for status text (fills may keep `forStatus`).
    static func textColor(for status: ClaimStatus) -> Color {
        forStatus(status)
    }

    /// Absent label color when a claim is attached. Used as foreground text,
    /// so variants are contrast-safe in both modes (adaptive per claim type).
    static func absentTint(for claim: Claim?) -> Color {
        guard let claim else { return AttendanceStandingColor.textColor(forFraction: 0.5) }
        if claim.status == .rejected { return AttendanceStandingColor.textColor(forFraction: 0.5) }
        switch claim.type {
        case .extracurricular: return plannedTextAmber
        case .medical: return AttendanceStandingColor.adaptiveBlueText
        case .cpcg: return AttendanceStandingColor.adaptivePlacementText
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
}

enum AttendanceBigMode {
    case credited
    case planned
    case withoutClaims
}

struct MedicalExcludedSecondaryLine: View {
    let count: Int

    var body: some View {
        Text(AttendanceEngine.medicalExcludedText(count: count))
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }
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
    /// Semester or subject minimum for accessibility (optional).
    var minimumPercentForAccessibility: Double? = nil

    private var bigFraction: Double? {
        switch bigMode {
        case .credited: return credited
        case .planned: return withPlanned
        case .withoutClaims: return withoutClaims
        }
    }

    @ViewBuilder
    private var bigPercentText: some View {
        if let big = bigFraction {
            Text(percentText(big))
                .font(.largeTitle.weight(.semibold))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(AttendanceStandingColor.textColor(forFraction: big))
                .accessibilityLabel(
                    AttendanceEngine.standingBandAccessibilityLabel(
                        fraction: big,
                        minimumPercent: minimumPercentForAccessibility
                    )
                )
        } else {
            Text("—")
                .font(.largeTitle.weight(.semibold))
                .fontDesign(.rounded)
                .foregroundStyle(.secondary)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Attendance")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            // At accessibility sizes the side-by-side row would break inside
            // the number ("82.4" / "%"); ViewThatFits stacks instead.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    bigPercentText
                    if let present = presentWithPlannedHours, let conducted = hoursConducted, conducted > 0 {
                        fractionLabel(present: present, conducted: conducted)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    bigPercentText
                    if let present = presentWithPlannedHours, let conducted = hoursConducted, conducted > 0 {
                        fractionLabel(present: present, conducted: conducted)
                    }
                }
            }

            if !hideClaimLines {
                VStack(alignment: .leading, spacing: 4) {
                    if !hideCreditedLine, bigMode != .credited, let credited {
                        Text("Credited: \(percentText(credited))")
                    }
                    if bigMode == .credited {
                        submittedPlannedLines(submitted: withSubmitted, planned: withPlanned)
                    } else if bigMode == .planned {
                        if let submitted = withSubmitted {
                            Text("Submitted claims: \(percentText(submitted))")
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

    @ViewBuilder
    private func fractionLabel(present: Int, conducted: Int) -> some View {
        let full = "(\(present)/\(conducted) incl. planned)"
        let compact = "(\(present)/\(conducted))"
        ViewThatFits(in: .horizontal) {
            Text(full)
                .font(.title3.weight(.medium))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
            VStack(alignment: .leading, spacing: 0) {
                Text(compact)
                    .font(.title3.weight(.medium))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                Text("incl. planned")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(present) of \(conducted) hours including planned claims")
    }

    private func percentText(_ fraction: Double) -> String {
        String(format: "%.1f%%", AttendanceEngine.displayPercent(fraction))
    }

    @ViewBuilder
    private func submittedPlannedLines(submitted: Double?, planned: Double?) -> some View {
        switch (submitted, planned) {
        case let (s?, p?):
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    Text("Submitted claims: \(percentText(s))")
                    Text("•")
                    Text("Planned claims: \(percentText(p))")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Submitted claims: \(percentText(s))")
                    Text("Planned claims: \(percentText(p))")
                }
            }
        case let (s?, nil):
            Text("Submitted claims: \(percentText(s))")
        case let (nil, p?):
            Text("Planned claims: \(percentText(p))")
        case (nil, nil):
            EmptyView()
        }
    }
}

struct SubjectMissMessage: View {
    let attendance: SubjectAttendanceResult

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            primaryLine
            if attendance.medicalExcludedCount > 0 {
                MedicalExcludedSecondaryLine(count: attendance.medicalExcludedCount)
            }
        }
    }

    @ViewBuilder
    private var primaryLine: some View {
        if let needed = attendance.classesNeededToReachMinimum, needed > 0 {
            if needed == Int.max {
                Text("Attendance is below the minimum")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AttendanceStandingColor.adaptiveRedText)
            } else if !attendance.minimumReachable {
                let best = attendance.bestPossibleFraction ?? 0
                Group {
                    if let min = attendance.standingThresholdPercent {
                        Text(
                            "Can't reach \(Int(min))% - best possible \(percentText(best))"
                        )
                    } else {
                        Text("Can't reach minimum - best possible \(percentText(best))")
                    }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AttendanceStandingColor.adaptiveRedText)
            } else if let min = attendance.standingThresholdPercent {
                Text("Attend the next \(needed) classes to reach \(Int(min))%")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AttendanceStandingColor.adaptiveRedText)
            } else {
                Text("Attend the next \(needed) classes to reach minimum %")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AttendanceStandingColor.adaptiveRedText)
            }
        } else {
            let skips = attendance.consistentSkipsRemaining
            let threshold = attendance.standingThresholdPercent ?? 0
            if skips > 0,
               let projected = attendance.percentAfterSkipping(skips),
               projected * 100.0 >= threshold - 1e-9 {
                Text(
                    "Skipping the next \(skips) class\(skips == 1 ? "" : "es"), puts you at \(percentText(projected))"
                )
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AttendanceStandingColor.adaptiveGreenText)
            } else if attendance.isOnTheEdge {
                Text("Missing another class will lead to attendance shortage")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AttendanceStandingColor.textColor(forFraction: 0.76))
            }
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
