//
//  AnalyticsEvents.swift
//  NPH
//
//  Firebase Analytics events — tracked for decisions, not vanity:
//  onboarding completion (activation), marking (core loop), claims
//  (the product's second job). No PII, no subject codes, no free text.
//  FirebaseAnalyticsWithoutAdIdSupport: no advertising identifier.

import FirebaseAnalytics

enum AnalyticsEvents {
    /// Defense in depth: the SDK is also disabled until opt-in, but no event
    /// is even queued while consent is off.
    private static var isEnabled: Bool { AnalyticsConsent.isEnabled() }

    static func onboardingCompleted() {
        guard isEnabled else { return }
        Analytics.logEvent("onboarding_completed", parameters: nil)
    }

    static func attendanceMarked(status: AttendanceStatus, count: Int) {
        guard isEnabled else { return }
        Analytics.logEvent("attendance_marked", parameters: [
            "status": status.rawValue,
            "count": count,
        ])
    }

    static func claimPlanned(type: ClaimType, status: ClaimStatus) {
        guard isEnabled else { return }
        Analytics.logEvent("claim_filed", parameters: [
            "type": type.rawValue,
            "status": status.rawValue,
        ])
    }
}
