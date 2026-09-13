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
        let wantsScreenshots = ProcessInfo.processInfo.arguments.contains("-screenshots")
        if wantsScreenshots {
            sharedModelContainer = PreviewContainer.make()
        } else {
            sharedModelContainer = ModelContainerFactory.shared
        }
        NotificationScheduler.shared.configure()
        if !wantsScreenshots {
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
