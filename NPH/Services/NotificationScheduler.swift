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

    /// Debounced reschedule: fetches only upcoming unmarked classes from the store.
    /// A fetch failure leaves existing pending notifications untouched — it must
    /// never masquerade as "no upcoming classes" and wipe every reminder.
    func reschedule(in context: ModelContext, now: Date = .now) {
        rescheduleTask?.cancel()
        rescheduleTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            // A recovery swap may have replaced the container during the
            // debounce; never schedule from a stale/ephemeral context.
            guard ModelContainerFactory.openState == .ready else { return }
            guard let fetched = fetchUpcomingUnmarked(in: context, now: now) else { return }
            scheduleNotifications(for: fetched)
        }
    }

    func cancel(for instance: ClassInstance) {
        center.removePendingNotificationRequests(withIdentifiers: [notificationID(for: instance)])
    }

    /// Unmarked, non-summary classes ending after `now`, soonest first (≤64).
    /// Returns nil when the fetch itself fails, so callers can keep prior state.
    private func fetchUpcomingUnmarked(in context: ModelContext, now: Date) -> [ClassInstance]? {
        let anchor = now
        // Enum cases cannot be expressed in a SwiftData predicate, so the
        // status/origin filtering happens here in Swift. Fetching every
        // upcoming class (app-scale data) avoids the old limit-before-filter
        // starvation where summary/marked rows consumed all 256 slots.
        let descriptor = FetchDescriptor<ClassInstance>(
            predicate: #Predicate<ClassInstance> { instance in
                instance.end > anchor
            },
            sortBy: [SortDescriptor(\.end)]
        )
        guard let raw = try? context.fetch(descriptor) else { return nil }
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
                "semesterNumber": instance.subject?.semester?.number ?? -1,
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
        "class-\(instance.start.timeIntervalSince1970)-\(instance.subject?.code ?? "x")-\(instance.subject?.semester?.number ?? -1)"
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
        // Never mark into the ephemeral container shown during store recovery.
        guard ModelContainerFactory.openState == .ready else { return }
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
        let semesterNumber = userInfo["semesterNumber"] as? Int ?? -1
        // Match the exact class this notification was scheduled for: same start,
        // subject code and semester, and still unmarked. Anything else (already
        // marked in-app, wrong semester's same-code class) is ignored. A
        // notification carrying neither discriminator (pre-semesterNumber
        // legacy) cannot identify its class and is refused entirely.
        guard !code.isEmpty || semesterNumber >= 0 else { return }
        guard let instance = matches.first(where: { candidate in
            candidate.status == .unmarked
                && (candidate.subject?.code == code || code.isEmpty)
                && (semesterNumber < 0 || candidate.subject?.semester?.number == semesterNumber)
                && (candidate.subject?.code == code || candidate.subject?.semester?.number == semesterNumber)
        }) else { return }

        // Present-over-claim deletes the claim in-app only after confirmation;
        // a notification action cannot confirm, so refuse it here.
        if action == NotificationActions.present, instance.claim != nil { return }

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
        // Never write into the ephemeral container during store recovery.
        guard ModelContainerFactory.openState == .ready else { return }
        for instance in instances {
            instance.status = status
            if status != .absent, let claim = instance.claim {
                context.delete(claim)
                instance.claim = nil
            }
        }
        if ModelContextSave.save(context, operation: "markAll") {
            AnalyticsEvents.attendanceMarked(status: status, count: instances.count)
        }
        NotificationScheduler.shared.reschedule(in: context)
    }

    @MainActor
    static func mark(_ instance: ClassInstance, status: AttendanceStatus, in context: ModelContext) {
        guard ModelContainerFactory.openState == .ready else { return }
        instance.status = status
        if status != .absent {
            if let claim = instance.claim {
                context.delete(claim)
                instance.claim = nil
            }
        }
        NotificationScheduler.shared.cancel(for: instance)
        if ModelContextSave.save(context, operation: "AttendanceMarking.mark") {
            AnalyticsEvents.attendanceMarked(status: status, count: 1)
        }
        NotificationScheduler.shared.reschedule(in: context)
    }
}
