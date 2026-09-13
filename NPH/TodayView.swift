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

    @State private var selectedDay = Calendar.current.startOfDay(for: .now)
    @State private var showOnboarding = false
    @State private var showAddClass = false
    @State private var claimTarget: ClassInstance?
    @State private var showUnmarked = false
    @State private var computed: AggregateAttendanceResult?
    @State private var dayClasses: [ClassInstance] = []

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
            .toolbar {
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
            .sheet(isPresented: $showOnboarding) {
                OnboardingWizardView()
            }
            .sheet(isPresented: $showAddClass) {
                if let semester = daySemester {
                    AddClassSheet(
                        subjects: semester.subjectList.sorted { $0.name < $1.name },
                        initialStart: selectedDay,
                        onDone: { refresh() }
                    )
                }
            }
            .sheet(item: $claimTarget) { instance in
                FileClaimView(instance: instance)
                    .onDisappear { refresh() }
            }
            .navigationDestination(isPresented: $showUnmarked) {
                if let semester = daySemester {
                    UnmarkedBacklogView(semester: semester, onChanged: { refresh() })
                }
            }
            .onAppear { refresh() }
            .onChange(of: selectedDay) { _, _ in refresh() }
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
                VStack(alignment: .leading, spacing: 8) {
                    Text("Attendance")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if let aggregate = computed, aggregate.hasData, let attendance = aggregate.attendance {
                        Text("\(AttendanceEngine.displayPercent(attendance), specifier: "%.1f")%")
                            .font(.largeTitle.weight(.semibold))
                            .fontDesign(.rounded)
                            .monospacedDigit()
                            .accessibilityLabel(
                                "Semester aggregate attendance \(AttendanceEngine.displayPercent(attendance), specifier: "%.1f") percent"
                            )
                        if let binding = aggregate.binding,
                           let slack = aggregate.classesOfSlack,
                           let threshold = aggregate.bindingThreshold {
                            Text("\(binding.displayName) \(Int(threshold))% · \(slack) left")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("—")
                            .font(.largeTitle.weight(.semibold))
                            .fontDesign(.rounded)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("No attendance data yet")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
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

            Section(isSelectedToday ? "Today's classes" : "Classes") {
                if dayClasses.isEmpty {
                    Text(dayAlreadyBlackedOut ? "Blacked out" : "Nothing scheduled")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(dayClasses) { instance in
                        TodayClassRow(
                            instance: instance,
                            onClaim: { claimTarget = instance },
                            onChanged: { refresh() }
                        )
                    }
                }
            }

            Section {
                if dayAlreadyBlackedOut {
                    Button(role: .destructive) {
                        guard let semester = daySemester else { return }
                        _ = ClassGenerator.cancelNoClassesDay(
                            semester: semester,
                            day: selectedDay,
                            in: modelContext
                        )
                        let all = (try? modelContext.fetch(FetchDescriptor<ClassInstance>())) ?? []
                        NotificationScheduler.shared.reschedule(classes: all)
                        refresh()
                    } label: {
                        Label("Cancel no classes", systemImage: "calendar.badge.plus")
                    }
                } else {
                    Button {
                        _ = ClassGenerator.applyNoClassesDay(
                            semester: semester,
                            day: selectedDay,
                            in: modelContext
                        )
                        let all = (try? modelContext.fetch(FetchDescriptor<ClassInstance>())) ?? []
                        NotificationScheduler.shared.reschedule(classes: all)
                        refresh()
                    } label: {
                        Label("No classes today", systemImage: "calendar.badge.minus")
                    }
                }
            }
        }
    }

    private func refresh() {
        guard let semester = daySemester else {
            computed = nil
            dayClasses = []
            return
        }

        let subjects = semester.subjectList.sorted { $0.name < $1.name }
        computed = AttendanceEngine.computeAggregate(
            subjects: subjects.map { $0.asAttendanceInput() },
            aggregateMinPercent: semester.aggregateMinPercent
        )

        dayClasses = allClasses.filter { instance in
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
    var onClaim: () -> Void
    var onChanged: () -> Void = {}

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(instance.subject?.name ?? "Class")
                    .font(.headline)
                Text(instance.start..<instance.end, format: .interval.hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            AttendanceStatusControl(instance: instance, onChanged: onChanged)
        }
        .attendanceSwipe(
            instance: instance,
            onClaim: onClaim,
            onDelete: {
                modelContext.delete(instance)
                try? modelContext.save()
                rescheduleNotifications()
                onChanged()
            },
            onChanged: onChanged
        )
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
