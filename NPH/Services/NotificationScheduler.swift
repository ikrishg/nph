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

@MainActor
final class NotificationScheduler: NSObject {
    static let shared = NotificationScheduler()

    private let center = UNUserNotificationCenter.current()
    private let maxPending = 64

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

    /// Cancels all class notifications and schedules the next ≤64 unmarked future classes by end time.
    func reschedule(classes: [ClassInstance], now: Date = .now) {
        center.removeAllPendingNotificationRequests()

        let upcoming = classes
            .filter { $0.origin != .summary && $0.status == .unmarked && $0.end > now }
            .sorted { $0.end < $1.end }
            .prefix(maxPending)

        for instance in upcoming {
            let content = UNMutableNotificationContent()
            let subjectName = instance.subject?.displayCode ?? "Class"
            content.title = subjectName
            content.body = "Mark attendance"
            content.categoryIdentifier = NotificationActions.categoryID
            content.userInfo = [
                "classPersistentID": String(describing: instance.persistentModelID),
                "classStart": instance.start.timeIntervalSince1970,
                "subjectCode": instance.subject?.code ?? "",
            ]
            content.sound = .default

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

    func cancel(for instance: ClassInstance) {
        center.removePendingNotificationRequests(withIdentifiers: [notificationID(for: instance)])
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

        // Resolve via the shared container — never ModelContainerFactory.make() here
        // (a second make() used to wipe the store when CloudKit init failed).
        let container = ModelContainerFactory.shared
        let context = container.mainContext
        let targetStart = Date(timeIntervalSince1970: start)

        let descriptor = FetchDescriptor<ClassInstance>()
        guard let all = try? context.fetch(descriptor) else { return }
        guard let instance = all.first(where: {
            abs($0.start.timeIntervalSince1970 - targetStart.timeIntervalSince1970) < 1
                && ($0.subject?.code == code || code.isEmpty)
        }) else { return }

        instance.status = action == NotificationActions.present ? .present : .absent
        NotificationScheduler.shared.cancel(for: instance)
        try? context.save()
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
        // Reschedule remaining window
        let descriptor = FetchDescriptor<ClassInstance>()
        if let all = try? context.fetch(descriptor) {
            NotificationScheduler.shared.reschedule(classes: all)
        }
    }
}
