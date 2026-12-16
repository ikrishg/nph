//
//  ContentView.swift
//  NPH
//

import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase

    @State private var todayDay = Calendar.current.component(.day, from: .now)
    @State private var selectedTab: AppTab = Self.launchTab

    private enum AppTab: Hashable {
        case today, subjects, claims
    }

    private static var launchTab: AppTab {
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "-screenshotTab"), args.indices.contains(idx + 1) {
            switch args[idx + 1] {
            case "subjects": return .subjects
            case "claims": return .claims
            default: return .today
            }
        }
        return .today
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Today", systemImage: "\(todayDay).calendar", value: .today) {
                TodayView()
            }
            Tab("Subjects", systemImage: "books.vertical", value: .subjects) {
                SubjectsView()
            }
            Tab("Claims", systemImage: "paperclip", value: .claims) {
                ClaimsView(onGoToToday: { selectedTab = .today })
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            refreshTodayTabIcon()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshTodayTabIcon()
            }
        }
    }

    private func refreshTodayTabIcon() {
        todayDay = Calendar.current.component(.day, from: .now)
    }
}

#Preview {
    ContentView()
        .previewContainer()
}
