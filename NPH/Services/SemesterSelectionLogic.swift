//
//  SemesterSelectionLogic.swift
//  NPH
//
//  Pure selection rules (Foundation only) for unit tests and SemesterSelection.
//

import Foundation

/// Date-bounded semester identity used for selection without SwiftData.
struct SemesterSelectionCandidate: Equatable {
    var number: Int
    var startDate: Date
    var endDate: Date

    func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        let day = calendar.startOfDay(for: date)
        let start = calendar.startOfDay(for: startDate)
        let end = calendar.startOfDay(for: endDate)
        return start <= day && day <= end
    }
}

enum SemesterSelectionLogic {
    /// Default: preferred number when valid, else semester containing `now`, else highest number.
    static func resolve(
        from semesters: [SemesterSelectionCandidate],
        now: Date = .now,
        preferredNumber: Int?
    ) -> SemesterSelectionCandidate? {
        guard !semesters.isEmpty else { return nil }

        if let preferredNumber,
           let preferred = semesters.first(where: { $0.number == preferredNumber }) {
            return preferred
        }

        if let containing = semesters.first(where: { $0.contains(now) }) {
            return containing
        }

        return semesters.max(by: { $0.number < $1.number })
    }

    /// `0` or a missing number means no explicit preference.
    static func preferredNumber(fromStored stored: Int, among semesters: [SemesterSelectionCandidate]) -> Int? {
        guard stored != 0 else { return nil }
        guard semesters.contains(where: { $0.number == stored }) else { return nil }
        return stored
    }

    /// Reconcile UserDefaults with the store after deletes or number edits.
    static func reconcileStoredNumber(
        _ stored: Int,
        semesters: [SemesterSelectionCandidate],
        now: Date = .now
    ) -> (resolved: SemesterSelectionCandidate?, storedNumber: Int) {
        let preferred = preferredNumber(fromStored: stored, among: semesters)
        let resolved = resolve(from: semesters, now: now, preferredNumber: preferred)
        let storedNumber = resolved?.number ?? 0
        return (resolved, storedNumber)
    }

    static func semesterContaining(
        _ date: Date,
        among semesters: [SemesterSelectionCandidate],
        calendar: Calendar = .current
    ) -> SemesterSelectionCandidate? {
        semesters.first { $0.contains(date, calendar: calendar) }
    }
}
