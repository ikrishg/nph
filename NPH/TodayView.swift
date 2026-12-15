//
//  TodayView.swift
//  NPH
//

import SwiftUI
import SwiftData
import UIKit
import UserNotifications

struct TodayView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Query(sort: \Semester.number) private var semesters: [Semester]
    @Query(sort: \ClassInstance.start) private var allClasses: [ClassInstance]

    @State private var selectedDay = Self.initialSelectedDay()

    /// Prefer a non-Sunday day for screenshots and when “today” is Sunday.
    private static func initialSelectedDay() -> Date {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: .now)
        if ProcessInfo.processInfo.arguments.contains("-screenshots") {
            for offset in 0..<7 {
                guard let candidate = calendar.date(byAdding: .day, value: -offset, to: day) else { continue }
                let weekday = calendar.component(.weekday, from: candidate)
                if (2...6).contains(weekday) { return candidate }
            }
        }
        return skippingSunday(day, calendar: calendar)
    }

    /// Sundays are excluded from day navigation entirely.
    private static func skippingSunday(_ date: Date, calendar: Calendar = .current) -> Date {
        let day = calendar.startOfDay(for: date)
        guard calendar.component(.weekday, from: day) == 1 else { return day }
        return calendar.date(byAdding: .day, value: 1, to: day).map { calendar.startOfDay(for: $0) } ?? day
    }
    @State private var showOnboarding = false
    @State private var showAddClass = false
    @State private var claimTarget: ClassInstance?
    @State private var showUnmarked = false
    @State private var computed: AggregateAttendanceResult?
    @State private var dayClasses: [ClassInstance] = []
    @State private var isSelecting = false
    @State private var selectedIDs: Set<PersistentIdentifier> = []
    @State private var showNoClassesReason = false
    @State private var noClassesReason = ""
    @State private var showBulkClaim = false
    @State private var confirmBulkDelete = false
    @State private var showBlackouts = false
    @State private var notificationAuth: UNAuthorizationStatus = .notDetermined
    @State private var showSemesterHasFutureClasses = false
    @State private var confirmBulkClaimRemoval = false
    @State private var pendingBulkStatus: AttendanceStatus?
    @State private var pendingBulkInstances: [ClassInstance] = []
    @State private var bulkClaimsRemovalCount = 0

    private var calendar: Calendar { .current }

    private var daySemester: Semester? {
        SemesterSelection.semesterContaining(selectedDay, from: semesters, calendar: calendar)
            ?? SemesterSelection.semesterContaining(.now, from: semesters, calendar: calendar)
    }

    private var selectedDayInSemesterSpan: Bool {
        guard let semester = daySemester else { return false }
        return semester.selectionCandidate.contains(selectedDay, calendar: calendar)
    }

    private var isSelectedToday: Bool {
        calendar.isDateInToday(selectedDay)
    }

    private var navigationTitleText: String {
        if isSelectedToday { return "Today" }
        return selectedDay.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    private var dayAlreadyBlackedOut: Bool {
        daySemester?.isBlackedOut(selectedDay) == true
    }

    private var selectedInstances: [ClassInstance] {
        dayClasses.filter { selectedIDs.contains($0.persistentModelID) }
    }

    private var dayHeading: String {
        selectedDay.formatted(.dateTime.weekday(.wide).month(.wide).day())
    }

    private var unmarkedDayClasses: [ClassInstance] {
        dayClasses.filter { $0.status == .unmarked }
    }

    private var noClassesMenuTitle: String {
        isSelectedToday ? "No classes today" : "No classes this day"
    }

    private var noClassesAlertTitle: String {
        isSelectedToday ? "No classes today" : "No classes this day"
    }

    var body: some View {
        NavigationStack {
            Group {
                if semesters.isEmpty {
                    ContentUnavailableView {
                        Label("No Semester", systemImage: "calendar.badge.plus")
                    } description: {
                        Text("Set up your semester, subjects, and timetable.")
                    } actions: {
                        Button("Start") { showOnboarding = true }
                    }
                } else if let semester = daySemester {
                    dayContent(semester: semester)
                } else {
                    ContentUnavailableView {
                        Label("Outside semester", systemImage: "calendar")
                    } description: {
                        Text("This date is outside every semester.")
                    } actions: {
                        Button("Jump to today") {
                            jumpToTodayOrActiveSemester()
                        }
                        Button("Start new semester") { showOnboarding = true }
                    }
                }
            }
            .navigationTitle(navigationTitleText)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bulkSelectionInset
            }
            .sheet(isPresented: $showOnboarding) {
                OnboardingWizardView()
            }
            .sheet(isPresented: $showAddClass) {
                if let semester = daySemester {
                    AddClassSheet(
                        subjects: semester.subjectList.sorted { $0.displayCode < $1.displayCode },
                        day: selectedDay,
                        existingClasses: dayClasses,
                        onDone: { refresh() }
                    )
                }
            }
            .sheet(item: $claimTarget) { instance in
                FileClaimView(instance: instance)
                    .onDisappear { refresh() }
            }
            .sheet(isPresented: $showBulkClaim) {
                BulkFileClaimView(instances: selectedInstances) {
                    exitSelection()
                    refresh()
                }
            }
            .sheet(isPresented: $showBlackouts) {
                if let semester = daySemester {
                    NavigationStack {
                        BlackoutsView(semester: semester)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Done") { showBlackouts = false }
                                }
                            }
                    }
                    .onDisappear { refresh() }
                }
            }
            .alert(noClassesAlertTitle, isPresented: $showNoClassesReason) {
                TextField("Reason", text: $noClassesReason)
                Button("Cancel", role: .cancel) {
                    noClassesReason = ""
                }
                Button("Confirm") {
                    guard let semester = daySemester else { return }
                    let note = noClassesReason.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !note.isEmpty else { return }
                    _ = ClassGenerator.applyNoClassesDay(
                        semester: semester,
                        day: selectedDay,
                        note: note,
                        in: modelContext
                    )
                    noClassesReason = ""
                    rescheduleNotifications()
                    refresh()
                }
                .disabled(noClassesReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } message: {
                Text("Add a reason for this blackout day.")
            }
            .confirmationDialog(
                "Delete \(deletableSelectionCount) class\(deletableSelectionCount == 1 ? "" : "es")?",
                isPresented: $confirmBulkDelete,
                titleVisibility: .visible
            ) {
                if deletableSelectionCount > 0 {
                    Button("Delete", role: .destructive) {
                        bulkDelete()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if keptSelectionCount > 0 {
                    Text("\(keptSelectionCount) marked or claimed class\(keptSelectionCount == 1 ? "" : "es") will be kept. Clear attendance first to delete them.")
                }
            }
            .confirmationDialog(
                "Remove \(bulkClaimsRemovalCount) claim\(bulkClaimsRemovalCount == 1 ? "" : "s")?",
                isPresented: $confirmBulkClaimRemoval,
                titleVisibility: .visible
            ) {
                Button("Remove claims", role: .destructive) {
                    if let pendingBulkStatus {
                        finishBulkMark(instances: pendingBulkInstances, status: pendingBulkStatus)
                    }
                    pendingBulkStatus = nil
                    pendingBulkInstances = []
                }
                Button("Cancel", role: .cancel) {
                    pendingBulkStatus = nil
                    pendingBulkInstances = []
                }
            }
            .navigationDestination(isPresented: $showUnmarked) {
                if let semester = daySemester {
                    UnmarkedBacklogView(semester: semester, onChanged: { refresh() })
                }
            }
            .onAppear { refresh() }
            .onChange(of: selectedDay) { _, _ in
                exitSelection()
                refresh()
            }
            .onChange(of: classChangeToken) { _, _ in refresh() }
            .onChange(of: semesters.count) { _, _ in refresh() }
            .onChange(of: showUnmarked) { _, isShowing in
                if !isShowing { refresh() }
            }
            .onChange(of: showOnboarding) { _, isShowing in
                if !isShowing { refresh() }
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            HStack(spacing: 4) {
                Button {
                    shiftDay(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .accessibilityLabel("Previous day")

                DatePicker(
                    "Day",
                    selection: $selectedDay,
                    displayedComponents: .date
                )
                .labelsHidden()
                .datePickerStyle(.compact)
                .accessibilityLabel("Selected date")
                .onChange(of: selectedDay) { _, newValue in
                    let clamped = Self.skippingSunday(newValue, calendar: calendar)
                    if !calendar.isDate(clamped, inSameDayAs: newValue) {
                        selectedDay = clamped
                    }
                }

                Button {
                    shiftDay(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .accessibilityLabel("Next day")
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if isSelecting {
                Button("Done") { exitSelection() }
            } else {
                Button("Today") {
                    selectedDay = Self.skippingSunday(calendar.startOfDay(for: .now), calendar: calendar)
                }
                .opacity(isSelectedToday ? 0 : 1)
                .disabled(isSelectedToday)
                .accessibilityHidden(isSelectedToday)
                if daySemester != nil {
                    Button {
                        showAddClass = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add class")
                }
            }
        }
    }

    private var bulkSelectionInset: some View {
        Group {
            if isSelecting {
                BulkSelectionBar(
                    selectedCount: selectedIDs.count,
                    onMarkPresent: { startBulkMark(instances: selectedInstances, status: .present) },
                    onMarkAbsent: { startBulkMark(instances: selectedInstances, status: .absent) },
                    onFileClaims: { showBulkClaim = true },
                    onDelete: { confirmBulkDelete = true }
                )
            }
        }
    }

    private func jumpToTodayOrActiveSemester() {
        let today = Self.skippingSunday(calendar.startOfDay(for: .now), calendar: calendar)
        if SemesterSelection.semesterContaining(today, from: semesters, calendar: calendar) != nil {
            selectedDay = today
        } else if let active = SemesterSelection.resolve(from: semesters, preferredNumber: nil) {
            selectedDay = Self.skippingSunday(calendar.startOfDay(for: active.startDate), calendar: calendar)
        } else {
            selectedDay = today
        }
    }

    private func shiftDay(by days: Int) {
        let step = days >= 0 ? 1 : -1
        var cursor = selectedDay
        var remaining = abs(days)
        while remaining > 0 {
            guard let next = calendar.date(byAdding: .day, value: step, to: cursor) else { return }
            cursor = calendar.startOfDay(for: next)
            if calendar.component(.weekday, from: cursor) != 1 {
                remaining -= 1
            }
        }
        selectedDay = cursor
    }

    @ViewBuilder
    private func dayContent(semester: Semester) -> some View {
        List {
            Section {
                AttendanceBreakdownLines(
                    credited: computed?.attendance,
                    withSubmitted: computed?.withSubmitted,
                    withPlanned: computed?.withPlanned,
                    withoutClaims: computed?.withoutClaims,
                    bigMode: .credited,
                    presentWithPlannedHours: computed?.presentWithPlannedCount,
                    hoursConducted: computed?.total
                )
                .padding(.vertical, 8)
                if let aggregate = computed {
                    EligibilityLine(aggregate: aggregate, minPercent: semester.aggregateMinPercent)
                }
            }

            if let aggregate = computed, aggregate.unmarkedInPastCount > 0 {
                Section {
                    Button {
                        showUnmarked = true
                    } label: {
                        Label(
                            "\(aggregate.unmarkedInPastCount) unmarked",
                            systemImage: "circle.badge.exclamationmark"
                        )
                    }
                }
            }

            Section {
                if dayClasses.isEmpty {
                    Text(emptyDayMessage(semester: semester))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(dayClasses) { instance in
                        TodayClassRow(
                            instance: instance,
                            isSelecting: isSelecting,
                            isSelected: selectedIDs.contains(instance.persistentModelID),
                            onToggleSelect: { toggleSelection(instance) },
                            onClaim: { claimTarget = instance },
                            onChanged: { refresh() }
                        )
                    }
                }
            } header: {
                classesHeader
            }

            if notificationAuth == .denied, showSemesterHasFutureClasses {
                Section {
                    HStack {
                        Text("Notifications are off")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                openURL(url)
                            }
                        }
                    }
                    .font(.subheadline)
                }
            }
        }
    }

    private var classesHeader: some View {
        HStack {
            Text(dayHeading)
                .font(.headline)
            Spacer()
            if !dayClasses.isEmpty || selectedDayInSemesterSpan {
                classesMenu
            }
        }
        .textCase(nil)
    }

    @ViewBuilder
    private var classesMenu: some View {
        Menu {
            if dayAlreadyBlackedOut {
                Button("Cancel no classes", role: .destructive) {
                    guard let semester = daySemester else { return }
                    _ = ClassGenerator.cancelNoClassesDay(
                        semester: semester,
                        day: selectedDay,
                        in: modelContext
                    )
                    rescheduleNotifications()
                    refresh()
                }
            } else {
                Button(noClassesMenuTitle) {
                    noClassesReason = ""
                    showNoClassesReason = true
                }
                if selectedDayInSemesterSpan {
                    Button("Fill from timetable") {
                        fillFromTimetable()
                    }
                }
                if !unmarkedDayClasses.isEmpty {
                    Button("Mark all present") {
                        let removals = unmarkedDayClasses.filter {
                            AttendanceMarking.claimWouldBeRemoved($0, newStatus: .present)
                        }
                        if removals.isEmpty {
                            startBulkMark(instances: unmarkedDayClasses, status: .present)
                        } else {
                            pendingBulkInstances = unmarkedDayClasses
                            pendingBulkStatus = .present
                            bulkClaimsRemovalCount = removals.count
                            confirmBulkClaimRemoval = true
                        }
                    }
                }
            }
            if !dayClasses.isEmpty {
                Divider()
                Button(isSelecting ? "Done selecting" : "Select") {
                    if isSelecting {
                        exitSelection()
                    } else {
                        isSelecting = true
                    }
                }
                Button("Select all") {
                    isSelecting = true
                    selectedIDs = Set(dayClasses.map(\.persistentModelID))
                }
            }
            if selectedDayInSemesterSpan {
                Divider()
                Button("Manage blackouts", systemImage: "calendar.badge.minus") {
                    showBlackouts = true
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("Day actions")
    }

    private func emptyDayMessage(semester: Semester) -> String {
        if !semester.selectionCandidate.contains(selectedDay, calendar: calendar) {
            return "This date is outside \(semester.name)."
        }
        if let note = semester.blackout(covering: selectedDay)?.note.trimmingCharacters(in: .whitespacesAndNewlines),
           !note.isEmpty {
            return note
        }
        return "Nothing scheduled"
    }

    private func fillFromTimetable() {
        guard let semester = daySemester else { return }
        _ = ClassGenerator.fillDayFromTimetable(
            semester: semester,
            day: selectedDay,
            in: modelContext
        )
        rescheduleNotifications()
        refresh()
    }

    private func toggleSelection(_ instance: ClassInstance) {
        let id = instance.persistentModelID
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    private func exitSelection() {
        isSelecting = false
        selectedIDs = []
    }

    private func startBulkMark(instances: [ClassInstance], status: AttendanceStatus) {
        guard !instances.isEmpty else { return }
        let removals = instances.filter { AttendanceMarking.claimWouldBeRemoved($0, newStatus: status) }
        if removals.isEmpty {
            finishBulkMark(instances: instances, status: status)
        } else {
            pendingBulkInstances = instances
            pendingBulkStatus = status
            bulkClaimsRemovalCount = removals.count
            confirmBulkClaimRemoval = true
        }
    }

    private func finishBulkMark(instances: [ClassInstance], status: AttendanceStatus) {
        AttendanceMarking.markAll(instances, status: status, in: modelContext)
        exitSelection()
        refresh()
    }

    private var deletableSelectionCount: Int {
        selectedInstances.filter { ClassDeletion.isDeletable($0) }.count
    }

    private var keptSelectionCount: Int {
        selectedInstances.count - deletableSelectionCount
    }

    private func bulkDelete() {
        ClassDeletion.delete(selectedInstances, in: modelContext)
        rescheduleNotifications()
        exitSelection()
        refresh()
    }

    private func rescheduleNotifications() {
        NotificationScheduler.shared.reschedule(in: modelContext)
    }

    /// Changes whenever any class mark/claim changes (not just on count changes —
    /// a notification action can flip a status while this screen is visible).
    private var classChangeToken: Int {
        var hasher = Hasher()
        hasher.combine(allClasses.count)
        for instance in allClasses {
            hasher.combine(instance.status.rawValue)
            hasher.combine(instance.claim?.status.rawValue ?? "")
            hasher.combine(instance.claim?.type.rawValue ?? "")
        }
        return hasher.finalize()
    }

    private func refresh() {
        guard let semester = daySemester else {
            computed = nil
            dayClasses = []
            showSemesterHasFutureClasses = false
            return
        }

        let subjects = semester.subjectList.sorted { $0.displayCode < $1.displayCode }
        computed = AttendanceEngine.computeAggregate(
            subjects: subjects.map { $0.asAttendanceInput() },
            aggregateMinPercent: semester.aggregateMinPercent
        )

        dayClasses = allClasses.filter { instance in
            guard instance.origin != .summary else { return false }
            guard instance.subject?.semester?.persistentModelID == semester.persistentModelID else {
                return false
            }
            return calendar.isDate(instance.start, inSameDayAs: selectedDay)
        }
        .sorted { $0.start < $1.start }

        let now = Date.now
        showSemesterHasFutureClasses = allClasses.contains { instance in
            instance.origin != .summary
                && instance.subject?.semester?.persistentModelID == semester.persistentModelID
                && instance.end > now
        }

        Task {
            let status = await NotificationScheduler.shared.authorizationStatus()
            await MainActor.run {
                notificationAuth = status
            }
        }
    }
}

struct TodayClassRow: View {
    @Environment(\.modelContext) private var modelContext
    let instance: ClassInstance
    var isSelecting: Bool = false
    var isSelected: Bool = false
    var onToggleSelect: () -> Void = {}
    var onClaim: () -> Void
    var onChanged: () -> Void = {}

    private var rowAccessibilityLabel: String {
        let code = instance.subject?.displayCode ?? "Class"
        return "\(code), \(timeLabel)"
    }

    var body: some View {
        HStack {
            if isSelecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading) {
                Text(instance.subject?.displayCode ?? "Class")
                    .font(.headline)
                Text(timeLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !isSelecting {
                AttendanceStatusControl(instance: instance, onChanged: onChanged)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if isSelecting { onToggleSelect() }
        }
        .accessibilityElement(children: isSelecting ? .combine : .contain)
        .accessibilityAddTraits(isSelecting ? [.isButton] : [])
        .accessibilityAddTraits(isSelecting && isSelected ? .isSelected : [])
        .accessibilityLabel(isSelecting ? rowAccessibilityLabel : rowAccessibilityLabel)
        .accessibilityHint(isSelecting ? "Double tap to select" : "")
        .attendanceSwipe(
            instance: instance,
            onClaim: isSelecting ? nil : onClaim,
            onDelete: (isSelecting || !ClassDeletion.isDeletable(instance)) ? nil : {
                ClassDeletion.delete([instance], in: modelContext)
                rescheduleNotifications()
                onChanged()
            },
            onChanged: onChanged
        )
    }

    private var timeLabel: String {
        ClassTimeFormat.range(start: instance.start, end: instance.end)
    }

    private func rescheduleNotifications() {
        NotificationScheduler.shared.reschedule(in: modelContext)
    }
}

#Preview {
    TodayView()
        .previewContainer()
}
