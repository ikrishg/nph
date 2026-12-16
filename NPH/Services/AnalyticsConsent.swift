//
//  AnalyticsConsent.swift
//  NPH
//
//  Opt-in gate for Firebase Analytics: collection stays OFF (and opted-out
//  state persists) until the user explicitly accepts from the in-app
//  Privacy & Support surface. Declining/withdrawing never affects any
//  feature — marking, claims, and sync all work identically.
//

import FirebaseAnalytics
import Foundation

enum AnalyticsConsent {
    static let storageKey = "analyticsConsent"
    private static let accepted = "accepted"
    private static let declined = "declined"

    static func isEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.string(forKey: storageKey) == accepted
    }

    static func setEnabled(_ enabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(enabled ? accepted : declined, forKey: storageKey)
        Analytics.setAnalyticsCollectionEnabled(enabled)
    }

    /// Applies the stored choice at launch (never defaults to enabled).
    static func applyStoredConsent(defaults: UserDefaults = .standard) {
        Analytics.setAnalyticsCollectionEnabled(isEnabled(defaults: defaults))
    }
}
