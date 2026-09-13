//
//  Blackout.swift
//  NPH
//

import Foundation
import SwiftData

@Model
final class Blackout {
    var startDate: Date = Date.distantPast
    var endDate: Date = Date.distantFuture
    var note: String = ""

    var semester: Semester?

    init(
        startDate: Date,
        endDate: Date,
        note: String = "",
        semester: Semester? = nil
    ) {
        self.startDate = startDate
        self.endDate = endDate
        self.note = note
        self.semester = semester
    }

    /// Inclusive calendar-day containment.
    func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        let day = calendar.startOfDay(for: date)
        let start = calendar.startOfDay(for: startDate)
        let end = calendar.startOfDay(for: endDate)
        return day >= start && day <= end
    }
}
