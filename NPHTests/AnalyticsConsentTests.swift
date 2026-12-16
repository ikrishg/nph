//
//  AnalyticsConsentTests.swift
//  NPHTests
//

import Foundation
import Testing
@testable import NPH

struct AnalyticsConsentTests {
    private func tempDefaults() -> UserDefaults {
        let suite = "NPHConsentTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func collectionIsOptInOnly() {
        let defaults = tempDefaults()
        // Nothing stored -> off (never defaults to enabled).
        #expect(AnalyticsConsent.isEnabled(defaults: defaults) == false)

        AnalyticsConsent.setEnabled(true, defaults: defaults)
        #expect(AnalyticsConsent.isEnabled(defaults: defaults) == true)

        AnalyticsConsent.setEnabled(false, defaults: defaults)
        #expect(AnalyticsConsent.isEnabled(defaults: defaults) == false)

        // Persisted choice survives across reads (new defaults handle, same suite).
        AnalyticsConsent.setEnabled(true, defaults: defaults)
        #expect(AnalyticsConsent.isEnabled(defaults: defaults) == true)
    }
}
