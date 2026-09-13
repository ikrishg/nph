//
//  ChristAssessmentTemplate.swift
//  NPH
//
//  Default theory CIA/ESE breakup from Christite Handbook Assessment Rules
//  (50% CIA + 50% ESE). Programme weightages can vary — edit after applying.
//

import Foundation
import SwiftData

enum ChristAssessmentTemplate {
    /// CIA I 10 + CIA II 25 (MSE /50→25) + CIA III 10 + Attendance 5 + ESE 50.
    static func insertStandardTheory(into subject: Subject, in context: ModelContext) {
        let rows: [(String, AssessmentKind, Double, Double)] = [
            ("CIA I", .standard, 10, 10),
            ("CIA II (MSE)", .standard, 50, 25),
            ("CIA III", .standard, 10, 10),
            ("Attendance", .attendance, AttendanceMarksScale.maxMarks, AttendanceMarksScale.maxMarks),
            ("ESE", .standard, 100, 50),
        ]
        for (name, kind, max, scaled) in rows {
            let assessment = Assessment(
                name: name,
                maxMarks: max,
                scaledToMarks: scaled,
                weightPercent: scaled,
                kind: kind,
                subject: subject
            )
            context.insert(assessment)
        }
    }
}
