//
//  SemesterSelection.swift
//  NPH
//

import Foundation
import SwiftData

enum SemesterSelection {
    static let storageKey = "selectedSemesterNumber"

    private static func candidates(from semesters: [Semester]) -> [SemesterSelectionCandidate] {
        semesters.map { $0.selectionCandidate }
    }

    private static func semester(
        matching candidate: SemesterSelectionCandidate,
        in semesters: [Semester],
        now: Date = .now
    ) -> Semester? {
        let matches = semesters.filter { $0.selectionCandidate == candidate }
        if let exact = matches.first { return exact }
        let byNumber = semesters.filter { $0.number == candidate.number }
        guard let disambiguated = SemesterSelectionLogic.disambiguate(
            byNumber.map(\.selectionCandidate),
            now: now
        ) else {
            return semesters.first { $0.number == candidate.number }
        }
        return semesters.first { $0.selectionCandidate == disambiguated }
    }

    /// Default: semester containing today, else highest number. Returns nil if none.
    static func resolve(from semesters: [Semester], now: Date = .now, preferredNumber: Int?) -> Semester? {
        let resolved = SemesterSelectionLogic.resolve(
            from: candidates(from: semesters),
            now: now,
            preferredNumber: preferredNumber
        )
        guard let resolved else { return nil }
        return semester(matching: resolved, in: semesters, now: now)
    }

    static func resolveStored(
        from semesters: [Semester],
        storedNumber: Int,
        now: Date = .now
    ) -> Semester? {
        let preferred = SemesterSelectionLogic.preferredNumber(
            fromStored: storedNumber,
            among: candidates(from: semesters)
        )
        return resolve(from: semesters, now: now, preferredNumber: preferred)
    }

    /// Updates stored number when the selection is missing or stale; returns the active semester.
    static func syncStoredNumber(
        _ storedNumber: inout Int,
        semesters: [Semester],
        now: Date = .now
    ) -> Semester? {
        let (resolvedCandidate, reconciled) = SemesterSelectionLogic.reconcileStoredNumber(
            storedNumber,
            semesters: candidates(from: semesters),
            now: now
        )
        if storedNumber != reconciled {
            storedNumber = reconciled
        }
        guard let resolvedCandidate else { return nil }
        return semester(matching: resolvedCandidate, in: semesters, now: now)
    }

    /// Calendar semester for a day (used when jumping the date picker, not for toolbar selection).
    static func semesterContaining(
        _ date: Date,
        from semesters: [Semester],
        calendar: Calendar = .current
    ) -> Semester? {
        let match = SemesterSelectionLogic.semesterContaining(
            date,
            among: candidates(from: semesters),
            calendar: calendar
        )
        guard let match else { return nil }
        return semester(matching: match, in: semesters)
    }
}

extension Semester {
    var selectionCandidate: SemesterSelectionCandidate {
        SemesterSelectionCandidate(number: number, startDate: startDate, endDate: endDate)
    }
}
