//
//  Subject.swift
//  NPH
//

import Foundation
import SwiftData

@Model
final class Subject {
    var name: String = ""
    var code: String = ""
    var credits: Int = 0
    /// Value-added courses are ignored by the aggregate (department rule).
    var isValueAdded: Bool = false
    var minPercentWithClaims: Double = 75
    var minPercentWithoutClaims: Double?
    var expectedHours: Int = 0
    var firstClassDate: Date?
    var lastClassDate: Date?

    var semester: Semester?

    /// CloudKit requires every relationship to be optional (including to-many).
    @Relationship(deleteRule: .cascade, inverse: \ClassInstance.subject)
    var classes: [ClassInstance]? = []

    @Relationship(deleteRule: .nullify, inverse: \TimetableSlot.subject)
    var timetableSlots: [TimetableSlot]? = []

    var classList: [ClassInstance] { classes ?? [] }
    var timetableSlotList: [TimetableSlot] { timetableSlots ?? [] }

    init(
        name: String,
        code: String,
        credits: Int,
        isValueAdded: Bool = false,
        minPercentWithClaims: Double = 75,
        minPercentWithoutClaims: Double? = nil,
        expectedHours: Int,
        firstClassDate: Date? = nil,
        lastClassDate: Date? = nil,
        semester: Semester? = nil
    ) {
        self.name = name
        self.code = code
        self.credits = credits
        self.isValueAdded = isValueAdded
        self.minPercentWithClaims = minPercentWithClaims
        self.minPercentWithoutClaims = minPercentWithoutClaims
        self.expectedHours = expectedHours
        self.firstClassDate = firstClassDate
        self.lastClassDate = lastClassDate
        self.semester = semester
        self.classes = []
        self.timetableSlots = []
    }
}
