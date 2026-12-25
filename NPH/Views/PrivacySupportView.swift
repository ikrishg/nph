//
//  PrivacySupportView.swift
//  NPH
//
//  Permanent in-app home for privacy choices: policy + support links and
//  the analytics opt-in/withdrawal toggle. Presented from the semester
//  menu (Subjects/Claims toolbars) — deliberately not on Today.
//

import SwiftUI

struct PrivacySupportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var analyticsOn = AnalyticsConsent.isEnabled()

    private static let privacyURL = URL(string: "https://ikrishg.github.io/nph/privacy/")!
    private static let supportURL = URL(string: "https://ikrishg.github.io/nph/support/")!
    private static let supportEmail = URL(string: "mailto:i@krishg.com")!

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button("Privacy Policy") { openURL(PrivacySupportView.privacyURL) }
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("How attendance data stays on your device and in your private iCloud.")
                }

                Section {
                    Button("Support") { openURL(PrivacySupportView.supportURL) }
                    Button("Email i@krishg.com") { openURL(PrivacySupportView.supportEmail) }
                } header: {
                    Text("Support")
                }

                Section {
                    Toggle("Share usage analytics", isOn: $analyticsOn)
                } header: {
                    Text("Analytics")
                } footer: {
                    Text("Off by default. When on, NPH sends usage events to Google Analytics: setup completed, classes marked (present or absent, and how many), and a claim planned (its type and status). Never your percentages, subjects, notes, or name. Turning this off stops collection immediately and doesn't affect any feature.")
                }
            }
            .navigationTitle("Privacy & Support")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onChange(of: analyticsOn) { _, newValue in
                AnalyticsConsent.setEnabled(newValue)
            }
        }
    }
}
