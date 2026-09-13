//
//  AttendanceMarksScale.swift
//  NPH
//
//  Attendance component of CIA — 5 marks from attendance %.
//  Source: Christite Handbook / Assessment Rules (theory programmes).
//  Note: 1 mark starts at 76%, not 75%. Below 76% → 0.
//

import Foundation

enum AttendanceMarksScale {
    static let maxMarks = 5.0

    /// Attendance fraction or percent (0…1 or 0…100) → marks out of 5.
    static func marks(forAttendance attendance: Double) -> Double {
        let percent = attendance <= 1.0 ? attendance * 100.0 : attendance
        if percent >= 95 { return 5 }
        if percent >= 90 { return 4 }
        if percent >= 85 { return 3 }
        if percent >= 80 { return 2 }
        if percent >= 76 { return 1 }
        return 0
    }

    static func bandLabel(forAttendance attendance: Double) -> String {
        let marks = marks(forAttendance: attendance)
        switch marks {
        case 5: return "95–100% → 5"
        case 4: return "90–94% → 4"
        case 3: return "85–89% → 3"
        case 2: return "80–84% → 2"
        case 1: return "76–79% → 1"
        default: return "<76% → 0"
        }
    }

    /// Short help for forms (Christite Handbook).
    static let handbookHelp =
        "76–79% → 1 · 80–84% → 2 · 85–89% → 3 · 90–94% → 4 · 95–100% → 5 · below 76% → 0"
}
