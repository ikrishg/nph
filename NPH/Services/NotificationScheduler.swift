//
//  NotificationScheduler.swift
//  NPH
//
//  Primary marking path: local notification at each class end with Present/Absent actions.
//  Hard cap: 64 pending notifications — rolling reschedule only.
//

import Foundation
import UserNotifications
import SwiftData

enum NotificationActions {
    static let categoryID = "CLASS_MARKING"
    static let present = "PRESENT"
    static let absent = "ABSENT"
}

/// Pure helpers for contiguous class runs on a day (unit-testable).
enum NotificationContiguousRuns {
    struct TimedClass: Equatable {
        var start: Date
        var end: Date
    }

    /// `true` at index *i* when this class should play sound (last in each back-to-back run that day).
    static func soundFlags(for classes: [TimedClass], calendar: Calendar = .current) -> [Bool] {
        guard !classes.isEmpty else { return [] }
        return classes.indices.map { isLastInContiguousRun(at: $0, in: classes, calendar: calendar) }
    }

    static func isLastInContiguousRun(
        at index: Int,
        in classes: [TimedClass],
        calendar: Calendar = .current
    ) -> Bool {
        guard index >= 0, index < classes.count else { return true }
        guard index + 1 < classes.count else { return true }
        let current = classes[index]
        let next = classes[index + 1]
        guard calendar.isDate(current.end, inSameDayAs: next.start) else { return true }
        if abs(next.start.timeIntervalSince(current.end)) < 1 {
            return false
        }
        return true
    }

    static func dayThreadIdentifier(for date: Date, calendar: Calendar = .current) -> String {
        let day = calendar.startOfDay(for: date)
        return "class-marking-\(Int(day.timeIntervalSince1970))"
    }
}

@MainActor
final class NotificationScheduler: NSObject {
    static let shared = NotificationScheduler()

    private let center = UNUserNotificationCenter.current()
    private let maxPending = 64
    private var rescheduleTask: Task<Void, Never>?

    func configure() {
        let present = UNNotificationAction(
            identifier: NotificationActions.present,
            title: "Present",
            options: []
        )
        let absent = UNNotificationAction(
            identifier: NotificationActions.absent,
            title: "Absent",
            options: [.destructive]
        )
        let category = UNNotificationCategory(
            identifier: NotificationActions.categoryID,
            actions: [present, absent],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])
        center.delegate = self
    }

    func requestAuthorization() {
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// Prompts only while the user has never been asked.
    func requestAuthorizationIfNeeded() {
        Task {
            let settings = await center.notificationSettings()
            guard settings.authorizationStatus == .notDetermined else { return }
            requestAuthorization()
        }
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    /// Cancels all class notifications and schedules the next ≤64 unmarked future classes by end time.
    func reschedule(classes: [ClassInstance], now: Date = .now) {
        rescheduleTask?.cancel()
        let upcoming = classes
            .filter { $0.origin != .summary && $0.status == .unmarked && $0.end > now }
            .sorted { $0.end < $1.end }
            .prefix(maxPending)
        scheduleNotifications(for: Array(upcoming))
    }

    /// Debounced reschedule: fetches only upcoming unmarked classes from the store.
    func reschedule(in context: ModelContext, now: Date = .now) {
        rescheduleTask?.cancel()
        rescheduleTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            let effectiveNow = Date()
            let fetched = fetchUpcomingUnmarked(in: context, now: effectiveNow)
            scheduleNotifications(for: fetched)
        }
    }

    func cancel(for instance: ClassInstance) {
        center.removePendingNotificationRequests(withIdentifiers: [notificationID(for: instance)])
    }

    private func fetchUpcomingUnmarked(in context: ModelContext, now: Date) -> [ClassInstance] {
        let anchor = now
        var descriptor = FetchDescriptor<ClassInstance>(
            predicate: #Predicate<ClassInstance> { instance in
                instance.end > anchor
            },
            sortBy: [SortDescriptor(\.end)]
        )
        descriptor.fetchLimit = 256
        guard let raw = try? context.fetch(descriptor) else { return [] }
        return raw
            .filter { $0.status == .unmarked && $0.origin != .summary }
            .prefix(maxPending)
            .map { $0 }
    }

    private func scheduleNotifications(for instances: [ClassInstance]) {
        center.removeAllPendingNotificationRequests()

        let timed = instances.map {
            NotificationContiguousRuns.TimedClass(start: $0.start, end: $0.end)
        }
        let soundFlags = NotificationContiguousRuns.soundFlags(for: timed)

        for (index, instance) in instances.enumerated() {
            let content = UNMutableNotificationContent()
            let subjectName = instance.subject?.displayCode ?? "Class"
            content.title = subjectName
            content.body = "\(ClassTimeFormat.range(start: instance.start, end: instance.end)) — Mark attendance"
            content.categoryIdentifier = NotificationActions.categoryID
            content.threadIdentifier = NotificationContiguousRuns.dayThreadIdentifier(for: instance.end)
            content.userInfo = [
                "classPersistentID": String(describing: instance.persistentModelID),
                "classStart": instance.start.timeIntervalSince1970,
                "subjectCode": instance.subject?.code ?? "",
            ]
            if soundFlags.indices.contains(index), soundFlags[index] {
                content.sound = .default
            } else {
                content.sound = nil
                content.interruptionLevel = .passive
            }

            let comps = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute, .second],
                from: instance.end
            )
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let id = notificationID(for: instance)
            let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
            center.add(request)
        }
    }

    private func notificationID(for instance: ClassInstance) -> String {
        "class-\(instance.start.timeIntervalSince1970)-\(instance.subject?.code ?? "x")"
    }
}

extension NotificationScheduler: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let action = response.actionIdentifier
        let info = response.notification.request.content.userInfo
        Task { @MainActor in
            await AttendanceMarking.fromNotification(action: action, userInfo: info)
            completionHandler()
        }
    }
}

enum AttendanceMarking {
    @MainActor
    static func fromNotification(action: String, userInfo: [AnyHashable: Any]) async {
        guard action == NotificationActions.present || action == NotificationActions.absent else { return }
        guard let start = userInfo["classStart"] as? Double else { return }
        let code = userInfo["subjectCode"] as? String ?? ""

        let container = ModelContainerFactory.shared
        let context = container.mainContext
        let targetStart = Date(timeIntervalSince1970: start)
        let lower = targetStart.addingTimeInterval(-0.5)
        let upper = targetStart.addingTimeInterval(0.5)
        let descriptor = FetchDescriptor<ClassInstance>(
            predicate: #Predicate<ClassInstance> { instance in
                instance.start >= lower && instance.start <= upper
            }
        )
        guard let matches = try? context.fetch(descriptor) else { return }
        guard let instance = matches.first(where: {
            $0.subject?.code == code || code.isEmpty
        }) else { return }

        let status: AttendanceStatus = action == NotificationActions.present ? .present : .absent
        mark(instance, status: status, in: context)
    }

    /// True when moving to `newStatus` would delete the instance's claim (anything but Absent).
    static func claimWouldBeRemoved(_ instance: ClassInstance, newStatus: AttendanceStatus) -> Bool {
        instance.claim != nil && newStatus != .absent
    }

    /// Marks many classes with one save and one notification reschedule.
    @MainActor
    static func markAll(_ instances: [ClassInstance], status: AttendanceStatus, in context: ModelContext) {
        for instance in instances {
            instance.status = status
            if status != .absent, let claim = instance.claim {
                context.delete(claim)
                instance.claim = nil
            }
        }
        ModelContextSave.save(context, operation: "markAll")
        NotificationScheduler.shared.reschedule(in: context)
    }

    @MainActor
    static func mark(_ instance: ClassInstance, status: AttendanceStatus, in context: ModelContext) {
        instance.status = status
        if status != .absent {
            if let claim = instance.claim {
                context.delete(claim)
                instance.claim = nil
            }
        }
        NotificationScheduler.shared.cancel(for: instance)
        try? context.save()
        NotificationScheduler.shared.reschedule(in: context)
    }
}
