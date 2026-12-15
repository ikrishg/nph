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

    /// Inclusive day-range intersection with another semester candidate.
    func overlaps(_ other: SemesterSelectionCandidate, calendar: Calendar = .current) -> Bool {
        let start = calendar.startOfDay(for: startDate)
        let end = calendar.startOfDay(for: endDate)
        let otherStart = calendar.startOfDay(for: other.startDate)
        let otherEnd = calendar.startOfDay(for: other.endDate)
        return start <= otherEnd && otherStart <= end
    }
}

enum SemesterSelectionLogic {
    /// When several semesters share a number, prefer one containing `now`, else latest `startDate`.
    static func disambiguate(
        _ semesters: [SemesterSelectionCandidate],
        now: Date = .now,
        calendar: Calendar = .current
    ) -> SemesterSelectionCandidate? {
        guard !semesters.isEmpty else { return nil }
        if semesters.count == 1 { return semesters[0] }

        let containingToday = semesters.filter { $0.contains(now, calendar: calendar) }
        if !containingToday.isEmpty {
            return containingToday.max(by: { $0.startDate < $1.startDate })
        }

        return semesters.max(by: { left, right in
            if left.startDate != right.startDate {
                return left.startDate < right.startDate
            }
            return left.number < right.number
        })
    }

    static func nextSemesterNumberDefaults(
        among semesters: [SemesterSelectionCandidate]
    ) -> (number: Int, name: String) {
        let next = (semesters.map(\.number).max() ?? 0) + 1
        return (next, "Sem \(next)")
    }

    /// Default: preferred number when valid, else semester containing `now`, else highest number.
    static func resolve(
        from semesters: [SemesterSelectionCandidate],
        now: Date = .now,
        preferredNumber: Int?
    ) -> SemesterSelectionCandidate? {
        guard !semesters.isEmpty else { return nil }

        if let preferredNumber {
            let matches = semesters.filter { $0.number == preferredNumber }
            if let preferred = disambiguate(matches, now: now) {
                return preferred
            }
        }

        let containingToday = semesters.filter { $0.contains(now) }
        if let containing = disambiguate(containingToday, now: now) {
            return containing
        }

        guard let maxNumber = semesters.map(\.number).max() else { return nil }
        let atMax = semesters.filter { $0.number == maxNumber }
        return disambiguate(atMax, now: now)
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
