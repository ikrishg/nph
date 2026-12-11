//
//  NPHApp.swift
//  NPH
//

import SwiftUI
import SwiftData

@main
struct NPHApp: App {
    private let sharedModelContainer: ModelContainer

    init() {
        let args = ProcessInfo.processInfo.arguments
        let wantsScreenshots = args.contains("-screenshots")
        let wantsTwoSemesters = args.contains("-uiTestTwoSemesters")
        if wantsTwoSemesters {
            sharedModelContainer = PreviewContainer.makeTwoSemesters()
        } else if wantsScreenshots {
            sharedModelContainer = PreviewContainer.make()
        } else {
            sharedModelContainer = ModelContainerFactory.shared
        }
        NotificationScheduler.shared.configure()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .onAppear {
                    DuplicateCleanup.dedupeClassInstances(in: sharedModelContainer.mainContext)
                    let context = sharedModelContainer.mainContext
                    let semesterDescriptor = FetchDescriptor<Semester>()
                    if let semesters = try? context.fetch(semesterDescriptor), !semesters.isEmpty {
                        NotificationScheduler.shared.requestAuthorizationIfNeeded()
                    }
                    NotificationScheduler.shared.reschedule(in: context)
                }
        }
        .modelContainer(sharedModelContainer)
    }
}
