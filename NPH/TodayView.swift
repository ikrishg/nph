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

    @State private var selectedDay = Self.initialSelectedDay()

    /// For `-screenshots`, open on the latest weekday that has classes so store shots aren’t empty Sundays.
    private static func initialSelectedDay() -> Date {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        guard ProcessInfo.processInfo.arguments.contains("-screenshots") else { return today }
        for offset in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let weekday = calendar.component(.weekday, from: day)
            // Seed timetable is Mon–Sat with almost no Sat load; prefer Mon–Fri for store shots.
            if (2...6).contains(weekday) { return day }
        }
        return today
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

    private var calendar: Calendar { .current }

    private var daySemester: Semester? {
        SemesterSelection.semesterForToday(from: semesters, now: selectedDay)
            ?? SemesterSelection.semesterForToday(from: semesters)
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
            .alert("No classes today", isPresented: $showNoClassesReason) {
                TextField("Reason", text: $noClassesReason)
                Button("Cancel", role: .cancel) {
                    noClassesReason = ""
                }
                Button("Confirm") {
                    guard let semester = daySemester else { return }
                    let note = noClassesReason.trimmingCharacters(in: .whitespacesAndNewlines)
                    _ = ClassGenerator.applyNoClassesDay(
                        semester: semester,
                        day: selectedDay,
                        note: note.isEmpty ? "No classes" : note,
                        in: modelContext
                    )
                    noClassesReason = ""
                    rescheduleNotifications()
                    refresh()
                }
            } message: {
                Text("Optional note for this blackout day.")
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
                if let semester = daySemester {
                    UnmarkedBacklogView(semester: semester, onChanged: { refresh() })
                }
            }
            .onAppear { refresh() }
            .onChange(of: selectedDay) { _, _ in
                exitSelection()
                refresh()
            }
            .onChange(of: allClasses.count) { _, _ in refresh() }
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
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if isSelecting {
                Button("Done") { exitSelection() }
            } else {
                if !isSelectedToday {
                    Button("Today") {
                        selectedDay = calendar.startOfDay(for: .now)
                    }
                }
                Button {
                    shiftDay(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .accessibilityLabel("Next day")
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
                    onFileClaims: { showBulkClaim = true },
                    onDelete: { confirmBulkDelete = true }
                )
            }
        }
    }

    private func jumpToTodayOrActiveSemester() {
        let today = calendar.startOfDay(for: .now)
        if SemesterSelection.semesterForToday(from: semesters, now: today) != nil {
            selectedDay = today
        } else if let active = SemesterSelection.resolve(from: semesters, preferredNumber: nil) {
            selectedDay = calendar.startOfDay(for: active.startDate)
        } else {
            selectedDay = today
        }
    }

    private func shiftDay(by days: Int) {
        if let next = calendar.date(byAdding: .day, value: days, to: selectedDay) {
            selectedDay = calendar.startOfDay(for: next)
        }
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
                    Text(dayAlreadyBlackedOut ? "Blacked out" : "Nothing scheduled")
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
            if !dayClasses.isEmpty || daySemester != nil {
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
                        Button("No classes today") {
                            noClassesReason = ""
                            showNoClassesReason = true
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
        guard let semester = daySemester else {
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
