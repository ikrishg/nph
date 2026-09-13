//
//  TimetableSlot.swift
//  NPH
//

import Foundation
import SwiftData

@Model
final class TimetableSlot {
    /// Calendar weekday: 1 = Sunday … 7 = Saturday.
    var weekday: Int = 2
    var hour: Int = 9
    var minute: Int = 0
    var durationMinutes: Int = ClassDuration.minutes

    var subject: Subject?
    var semester: Semester?

    init(
        weekday: Int,
        hour: Int,
        minute: Int,
        durationMinutes: Int = ClassDuration.minutes,
        subject: Subject? = nil,
        semester: Semester? = nil
    ) {
        self.weekday = weekday
        self.hour = hour
        self.minute = minute
        self.durationMinutes = durationMinutes
        self.subject = subject
        self.semester = semester
    }

    var asWeeklySlot: WeeklySlot {
        WeeklySlot(
            weekday: weekday,
            hour: hour,
            minute: minute,
            durationMinutes: durationMinutes
        )
    }
}
