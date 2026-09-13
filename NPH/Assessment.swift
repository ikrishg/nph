//
//  Assessment.swift
//  NPH
//

import Foundation
import SwiftData

@Model
final class Assessment {
    var name: String = ""
    /// Paper / component is scored out of this (e.g. 50).
    var maxMarks: Double = 0
    /// After scaling, contributes this many marks to the course total (e.g. 30).
    /// When 0, treated as equal to maxMarks.
    var scaledToMarks: Double = 0
    /// Legacy share-of-final in percentage points. Prefer scaledToMarks for new data.
    var weightPercent: Double = 0
    /// Raw score out of maxMarks. nil = not yet graded. Never default to 0.
    /// Ignored when kind is `.attendance` (derived live from attendance %).
    var scoredMarks: Double?
    var gradedOn: Date?
    var kind: AssessmentKind = AssessmentKind.standard

    var subject: Subject?

    /// Effective contribution cap toward the course total.
    var effectiveScaledTo: Double {
        if scaledToMarks > 0 { return scaledToMarks }
        if weightPercent > 0 { return weightPercent }
        return maxMarks
    }

    init(
        name: String,
        maxMarks: Double,
        scaledToMarks: Double? = nil,
        weightPercent: Double = 0,
        scoredMarks: Double? = nil,
        gradedOn: Date? = nil,
        kind: AssessmentKind = .standard,
        subject: Subject? = nil
    ) {
        self.name = name
        self.maxMarks = maxMarks
        self.scaledToMarks = scaledToMarks ?? maxMarks
        self.weightPercent = weightPercent
        self.scoredMarks = scoredMarks
        self.gradedOn = gradedOn
        self.kind = kind
        self.subject = subject
    }
}
