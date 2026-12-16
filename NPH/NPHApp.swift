//
//  NPHApp.swift
//  NPH
//

import SwiftUI
import SwiftData
import FirebaseCore
import FirebaseAnalytics

@main
struct NPHApp: App {
    @State private var sharedModelContainer: ModelContainer
    @State private var needsRecovery: Bool
    @State private var recoveryBackupURL: URL?

    init() {
        FirebaseApp.configure()
        // Opt-in only: collection stays off until the user accepts in
        // Privacy & Support (persisted choice applied at every launch).
        AnalyticsConsent.applyStoredConsent()
        let args = ProcessInfo.processInfo.arguments
        let wantsScreenshots = args.contains("-screenshots")
        let wantsTwoSemesters = args.contains("-uiTestTwoSemesters")
        let container: ModelContainer
        if wantsTwoSemesters {
            container = PreviewContainer.makeTwoSemesters()
        } else if wantsScreenshots {
            container = PreviewContainer.makeScreenshots()
        } else {
            container = ModelContainerFactory.shared
        }
        _sharedModelContainer = State(initialValue: container)
        // Preview/screenshot containers are in-memory by design, never recovery.
        let inRecovery = !wantsScreenshots && !wantsTwoSemesters
            && ModelContainerFactory.openState != .ready
        _needsRecovery = State(initialValue: inRecovery)
        if inRecovery, case .recoveryRequired(let backupURL) = ModelContainerFactory.openState {
            _recoveryBackupURL = State(initialValue: backupURL)
        } else {
            _recoveryBackupURL = State(initialValue: nil)
        }
        NotificationScheduler.shared.configure()
    }

    var body: some Scene {
        WindowGroup {
            if needsRecovery {
                StoreRecoveryView(
                    hasBackupCopy: recoveryBackupURL != nil,
                    onRetry: {
                        if let container = ModelContainerFactory.retryOpen() {
                            sharedModelContainer = container
                            needsRecovery = false
                        }
                    },
                    onStartFresh: {
                        if let container = ModelContainerFactory.startFresh() {
                            sharedModelContainer = container
                            needsRecovery = false
                        }
                    }
                )
            } else {
                ContentView()
                    .onAppear {
                        guard ModelContainerFactory.openState == .ready else { return }
                        DuplicateCleanup.dedupeClassInstances(in: sharedModelContainer.mainContext)
                        let context = sharedModelContainer.mainContext
                        let semesterDescriptor = FetchDescriptor<Semester>()
                        if let semesters = try? context.fetch(semesterDescriptor), !semesters.isEmpty {
                            NotificationScheduler.shared.requestAuthorizationIfNeeded()
                        }
                        NotificationScheduler.shared.reschedule(in: context)
                    }
            }
        }
        .modelContainer(sharedModelContainer)
    }
}

/// Shown only when the on-disk store could not be opened. The original store
/// is untouched and a backup copy was made; nothing is discarded unless the
/// user explicitly chooses Start Fresh.
private struct StoreRecoveryView: View {
    var hasBackupCopy: Bool
    var onRetry: () -> Void
    var onStartFresh: () -> Void

    @State private var confirmStartFresh = false

    var body: some View {
        ContentUnavailableView {
            Label("Couldn't Open Your Data", systemImage: "externaldrive.badge.exclamationmark")
        } description: {
            Text(hasBackupCopy
                ? "Your attendance store couldn't be opened. A backup copy was kept, untouched. Try again, or start fresh with an empty semester."
                : "Your attendance store couldn't be opened. Try again, or start fresh with an empty semester.")
        } actions: {
            Button("Try Again", action: onRetry)
                .buttonStyle(.borderedProminent)
            Button("Start Fresh", role: .destructive) {
                confirmStartFresh = true
            }
        }
        .confirmationDialog(
            "Start fresh?",
            isPresented: $confirmStartFresh,
            titleVisibility: .visible
        ) {
            Button("Start Fresh", role: .destructive, action: onStartFresh)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The unopenable store stays on this device as a backup, but the app will begin with an empty semester.")
        }
    }
}
