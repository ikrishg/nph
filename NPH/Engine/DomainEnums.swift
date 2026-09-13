//
//  DomainEnums.swift
//  NPH
//
//  Shared String-backed enums used by engines and SwiftData models.
//  No SwiftData / SwiftUI imports.
//

import Foundation

enum SemesterStatus: String, Codable, CaseIterable, Sendable {
    case active
    case completed
}

enum GradingType: String, Codable, CaseIterable, Sendable {
    case graded
    case passFail
    case notGraded
}

enum AssessmentKind: String, Codable, CaseIterable, Sendable {
    /// Manual score entry.
    case standard
    /// Marks derived from subject attendance % (typically /5).
    case attendance
}

enum AttendanceStatus: String, Codable, CaseIterable, Sendable {
    case unmarked
    case present
    case absent
}

enum ClassOrigin: String, Codable, CaseIterable, Sendable {
    case generated
    case manual
    /// Untimed standing hours (present/total catch-up) — counted in attendance, hidden from day lists.
    case summary
}

enum ClaimType: String, Codable, CaseIterable, Sendable {
    case extracurricular
    case medical
    case cpcg

    var displayName: String {
        switch self {
        case .extracurricular: return "Extracurricular"
        case .medical: return "Medical"
        case .cpcg: return "CPCG"
        }
    }
}

enum ClaimStatus: String, Codable, CaseIterable, Sendable {
    case planned
    case submitted
    case credited
    case rejected

    var displayName: String {
        rawValue.capitalized
    }
}

/// Where the medical 75–85 band is evaluated.
/// TODO: Confirm with department whether medical claims are scoped per-subject or to the semester aggregate.
enum BandScope: String, Codable, Sendable {
    case perSubject
    case aggregate
}

enum BindingConstraint: String, Codable, Sendable, CaseIterable {
    case withClaims
    case withoutClaims
    case aggregate

    var displayName: String {
        switch self {
        case .withClaims: return "With claims"
        case .withoutClaims: return "Without claims"
        case .aggregate: return "Aggregate"
        }
    }
}
