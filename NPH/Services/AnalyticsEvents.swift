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
    static func onboardingCompleted() {
        Analytics.logEvent("onboarding_completed", parameters: nil)
    }

    static func attendanceMarked(status: AttendanceStatus, count: Int) {
        Analytics.logEvent("attendance_marked", parameters: [
            "status": status.rawValue,
            "count": count,
        ])
    }

    static func claimFiled(type: ClaimType, status: ClaimStatus) {
        Analytics.logEvent("claim_filed", parameters: [
            "type": type.rawValue,
            "status": status.rawValue,
        ])
    }
}
