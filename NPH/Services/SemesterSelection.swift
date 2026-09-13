//
//  SemesterSelection.swift
//  NPH
//

import Foundation
import SwiftData

enum SemesterSelection {
    static let storageKey = "selectedSemesterNumber"

    /// Default: semester containing today, else highest number. Returns nil if none.
    static func resolve(from semesters: [Semester], now: Date = .now, preferredNumber: Int?) -> Semester? {
        guard !semesters.isEmpty else { return nil }

        if let preferredNumber,
           let preferred = semesters.first(where: { $0.number == preferredNumber }) {
            return preferred
        }

        if let containing = semesters.first(where: { $0.startDate <= now && now <= $0.endDate }) {
            return containing
        }

        return semesters.max(by: { $0.number < $1.number })
    }

    /// Today belongs to exactly one semester — never the selected toolbar semester.
    static func semesterForToday(from semesters: [Semester], now: Date = .now) -> Semester? {
        semesters.first { $0.startDate <= now && now <= $0.endDate }
    }
}
