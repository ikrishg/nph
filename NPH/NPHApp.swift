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
        if !wantsScreenshots && !wantsTwoSemesters {
            NotificationScheduler.shared.requestAuthorization()
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .onAppear {
                    DuplicateCleanup.dedupeClassInstances(in: sharedModelContainer.mainContext)
                    let descriptor = FetchDescriptor<ClassInstance>()
                    if let all = try? sharedModelContainer.mainContext.fetch(descriptor) {
                        NotificationScheduler.shared.reschedule(classes: all)
                    }
                }
        }
        .modelContainer(sharedModelContainer)
    }
}
