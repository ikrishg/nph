//
//  TodayView.swift
//  NPH
//

import SwiftUI
import SwiftData

struct TodayView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Semester.number) private var semesters: [Semester]
    @Query(sort: \ClassInstance.start) private var allClasses: [ClassInstance]

    @AppStorage(SemesterSelection.storageKey) private var selectedSemesterNumber = 0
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

    private var calendar: Calendar { .current }

    private var activeSemester: Semester? {
        SemesterSelection.resolveStored(from: semesters, storedNumber: selectedSemesterNumber)
    }

    private func syncSemesterSelection() {
        _ = SemesterSelection.syncStoredNumber(&selectedSemesterNumber, semesters: semesters)
    }

    private var isSelectedToday: Bool {
        calendar.isDateInToday(selectedDay)
    }

    private var navigationTitleText: String {
        if isSelectedToday { return "Today" }
        return selectedDay.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    private var dayAlreadyBlackedOut: Bool {
        activeSemester?.isBlackedOut(selectedDay) == true
    }

    private var selectedDayInActiveSemester: Bool {
        guard let semester = activeSemester else { return false }
        return semester.selectionCandidate.contains(selectedDay, calendar: calendar)
    }

    private var selectedInstances: [ClassInstance] {
        dayClasses.filter { selectedIDs.contains($0.persistentModelID) }
    }

    private var dayHeading: String {
        selectedDay.formatted(.dateTime.weekday(.wide).month(.wide).day())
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
                } else if let semester = activeSemester {
                    dayContent(semester: semester)
                }
            }
            .navigationTitle(navigationTitleText)
            .toolbar { toolbarContent }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bulkSelectionInset
            }
            .sheet(isPresented: $showOnboarding) {
                OnboardingWizardView()
            }
            .sheet(isPresented: $showAddClass) {
                if let semester = activeSemester {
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
                if let semester = activeSemester {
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
            .alert("No classes today", isPresented: $showNoClassesReason) {
                TextField("Reason", text: $noClassesReason)
                Button("Cancel", role: .cancel) {
                    noClassesReason = ""
                }
                Button("Confirm") {
                    guard let semester = activeSemester else { return }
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
                "Delete \(selectedIDs.count) class\(selectedIDs.count == 1 ? "" : "es")?",
                isPresented: $confirmBulkDelete,
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    bulkDelete()
                }
                Button("Cancel", role: .cancel) {}
            }
            .navigationDestination(isPresented: $showUnmarked) {
                if let semester = activeSemester {
                    UnmarkedBacklogView(semester: semester, onChanged: { refresh() })
                }
            }
            .onAppear {
                syncSemesterSelection()
                refresh()
            }
            .onChange(of: selectedDay) { _, _ in
                exitSelection()
                refresh()
            }
            .onChange(of: selectedSemesterNumber) { _, _ in
                exitSelection()
                refresh()
            }
            .onChange(of: allClasses.count) { _, _ in refresh() }
            .onChange(of: semesters.count) { _, _ in
                syncSemesterSelection()
                refresh()
            }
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
            HStack(spacing: 8) {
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
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if isSelecting {
                Button("Done") { exitSelection() }
            } else {
                if !semesters.isEmpty {
                    SemesterSwitcherMenu(
                        semesters: semesters,
                        selectedSemesterNumber: $selectedSemesterNumber,
                        onSelected: { refresh() },
                        onNewSemester: { showOnboarding = true }
                    )
                }
                if !isSelectedToday {
                    Button("Today") {
                        selectedDay = Self.skippingSunday(calendar.startOfDay(for: .now), calendar: calendar)
                    }
                }
                Button {
                    shiftDay(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .accessibilityLabel("Next day")
                if activeSemester != nil {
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
                    onFileClaims: { showBulkClaim = true },
                    onDelete: { confirmBulkDelete = true }
                )
            }
        }
    }

    private func jumpToTodayOrActiveSemester() {
        let today = Self.skippingSunday(calendar.startOfDay(for: .now), calendar: calendar)
        if let semester = activeSemester {
            if semester.selectionCandidate.contains(today, calendar: calendar) {
                selectedDay = today
            } else {
                selectedDay = Self.skippingSunday(
                    calendar.startOfDay(for: semester.startDate),
                    calendar: calendar
                )
            }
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
            }

            Section {
                Text(dayHeading)
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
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
        }
    }

    private var classesHeader: some View {
        HStack {
            Text(isSelectedToday ? "Today's classes" : "Classes")
            Spacer()
            if !dayClasses.isEmpty || selectedDayInActiveSemester {
                Menu {
                    if dayAlreadyBlackedOut {
                        Button("Cancel no classes", role: .destructive) {
                            guard let semester = activeSemester else { return }
                            _ = ClassGenerator.cancelNoClassesDay(
                                semester: semester,
                                day: selectedDay,
                                in: modelContext
                            )
                            rescheduleNotifications()
                            refresh()
                        }
                    } else {
                        Button("No classes today") {
                            noClassesReason = ""
                            showNoClassesReason = true
                        }
                        if selectedDayInActiveSemester {
                            Button("Fill from timetable") {
                                fillFromTimetable()
                            }
                        }
                    }
                    if selectedDayInActiveSemester {
                        Button("Manage blackouts", systemImage: "calendar.badge.minus") {
                            showBlackouts = true
                        }
                    }
                    Divider()
                    if !dayClasses.isEmpty {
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
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("Classes actions")
            }
        }
        .textCase(nil)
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
        guard let semester = activeSemester else { return }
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

    private func bulkDelete() {
        for instance in selectedInstances {
            modelContext.delete(instance)
        }
        try? modelContext.save()
        rescheduleNotifications()
        exitSelection()
        refresh()
    }

    private func rescheduleNotifications() {
        let all = (try? modelContext.fetch(FetchDescriptor<ClassInstance>())) ?? []
        NotificationScheduler.shared.reschedule(classes: all)
    }

    private func refresh() {
        guard let semester = activeSemester else {
            computed = nil
            dayClasses = []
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

    var body: some View {
        HStack {
            if isSelecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .onTapGesture(perform: onToggleSelect)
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
        .attendanceSwipe(
            instance: instance,
            onClaim: isSelecting ? nil : onClaim,
            onDelete: isSelecting ? nil : {
                modelContext.delete(instance)
                try? modelContext.save()
                rescheduleNotifications()
                onChanged()
            },
            onChanged: onChanged
        )
    }

    private var timeLabel: String {
        let start = instance.start.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
        let end = instance.end.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
        return "\(start)–\(end)"
    }

    private func rescheduleNotifications() {
        let all = (try? modelContext.fetch(FetchDescriptor<ClassInstance>())) ?? []
        NotificationScheduler.shared.reschedule(classes: all)
    }
}

#Preview {
    TodayView()
        .previewContainer()
}
