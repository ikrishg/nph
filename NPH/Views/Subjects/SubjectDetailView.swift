//
//  SubjectDetailView.swift
//  NPH
//

import SwiftUI
import SwiftData

struct SubjectDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var subject: Subject

    @State private var attendance: SubjectAttendanceResult?
    @State private var showAddClass = false
    @State private var showEditTimetable = false
    @State private var showBlackouts = false
    @State private var showEdit = false
    @State private var showEditSemester = false
    @State private var newClassStart = Date()
    @State private var newClassPeriods = 1

    private var tracksWithout: Bool {
        subject.minPercentWithoutClaims != nil
    }

    private var maxNewClassPeriods: Int {
        ClassDayHours.maxPeriods(from: newClassStart)
    }

    var body: some View {
        List {
            Section {
                AttendanceBreakdownLines(
                    credited: attendance?.attendance,
                    withSubmitted: attendance?.withSubmitted,
                    withPlanned: attendance?.withPlanned,
                    withoutClaims: attendance?.withoutClaims,
                    bigMode: tracksWithout ? .withoutClaims : .planned,
                    hideClaimLines: tracksWithout,
                    hideCreditedLine: true,
                    presentWithPlannedHours: attendance?.presentWithPlannedCount,
                    hoursConducted: attendance?.total
                )
                .padding(.vertical, 4)
                if let attendance, attendance.hasData {
                    SubjectMissMessage(attendance: attendance)
                }
            }

            Section {
                Text(subject.displayCode)
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
            }

            Section {
                NavigationLink {
                    SubjectClassesView(subject: subject, onChanged: { refresh() })
                } label: {
                    LabeledContent("Classes", value: "\(subject.classList.count)")
                }
            }
        }
        .navigationTitle(subject.displayCode)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Add class", systemImage: "plus") { showAddClass = true }
                    if subject.semester != nil {
                        Button("Edit timetable", systemImage: "calendar") {
                            showEditTimetable = true
                        }
                        Button("Edit semester", systemImage: "calendar.badge.clock") {
                            showEditSemester = true
                        }
                        Button("Manage blackouts", systemImage: "calendar.badge.minus") {
                            showBlackouts = true
                        }
                    }
                    Button("Edit subject", systemImage: "pencil") { showEdit = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("Subject actions")
            }
        }
        .onAppear { refresh() }
        .sheet(isPresented: $showAddClass) { addClassSheet }
        .sheet(isPresented: $showEditTimetable) {
            if let semester = subject.semester {
                EditTimetableView(semester: semester) { refresh() }
            }
        }
        .sheet(isPresented: $showEditSemester) {
            if let semester = subject.semester {
                EditSemesterView(semester: semester) { refresh() }
            }
        }
        .sheet(isPresented: $showBlackouts) {
            if let semester = subject.semester {
                NavigationStack {
                    BlackoutsView(semester: semester)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { showBlackouts = false }
                            }
                        }
                }
            }
        }
        .sheet(isPresented: $showEdit) {
            EditSubjectView(subject: subject, onDone: { refresh() })
        }
    }

    private var addClassSheet: some View {
        NavigationStack {
            Form {
                DatePicker(
                    "Start",
                    selection: $newClassStart,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .environment(\.locale, Locale(identifier: "en_GB"))
                Stepper(
                    "Periods: \(newClassPeriods)",
                    value: $newClassPeriods,
                    in: 1...max(1, maxNewClassPeriods)
                )
                Text(
                    newClassPeriods == 1
                        ? "One \(ClassDuration.minutes)-minute class."
                        : "\(newClassPeriods) separate \(ClassDuration.minutes)-minute blocks back to back."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                Text("Classes run between 06:00 and 18:00.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .navigationTitle("Add Class")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showAddClass = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let start = ClassDayHours.clampClassStart(newClassStart)
                        _ = ClassGenerator.addManualPeriods(
                            for: subject,
                            start: start,
                            periodCount: newClassPeriods,
                            in: modelContext
                        )
                        let all = (try? modelContext.fetch(FetchDescriptor<ClassInstance>())) ?? []
                        NotificationScheduler.shared.reschedule(classes: all)
                        showAddClass = false
                        refresh()
                    }
                }
            }
            .onAppear {
                let last = subject.classList
                    .filter { $0.origin != .summary }
                    .sorted { $0.start < $1.start }
                    .last
                if let last {
                    newClassStart = ClassDayHours.clampClassStart(last.end)
                } else {
                    newClassStart = ClassDayHours.clampClassStart(.now)
                }
                newClassPeriods = 1
            }
            .onChange(of: newClassStart) { _, value in
                let clamped = ClassDayHours.clampClassStart(value)
                if clamped != value { newClassStart = clamped }
                newClassPeriods = min(newClassPeriods, max(1, ClassDayHours.maxPeriods(from: clamped)))
            }
        }
    }

    private func refresh() {
        let aggregateMin = subject.semester?.aggregateMinPercent ?? 85
        attendance = AttendanceEngine.computeSubject(
            subject.asAttendanceInput(),
            aggregateMinPercent: aggregateMin,
            aggregateAttendance: nil
        )
    }
}

struct EditSubjectView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    let subject: Subject
    var onDone: () -> Void

    @State private var code = ""
    @State private var minWithClaims: Double = 75
    @State private var hasWithoutClaims = false
    @State private var minWithoutClaims: Double = 85
    @State private var expectedHoursText = ""
    @State private var hasCourseDates = false
    @State private var courseStart = Date()
    @State private var courseEnd = Date()

    var body: some View {
        NavigationStack {
            Form {
                Section("Subject") {
                    TextField("Course code", text: $code)
                    LabeledContent("Expected hours") {
                        TextField("Hours", text: $expectedHoursText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                }
                Section {
                    Stepper(
                        "Minimum with claims: \(Int(minWithClaims))%",
                        value: $minWithClaims,
                        in: 50...100
                    )
                    Toggle("Also track stricter no-claim minimum", isOn: $hasWithoutClaims)
                    if hasWithoutClaims {
                        Stepper(
                            "Minimum without claims: \(Int(minWithoutClaims))%",
                            value: $minWithoutClaims,
                            in: 50...100
                        )
                    }
                } header: {
                    Text("Attendance floor")
                } footer: {
                    Text("Usually ~75% per subject with claims. Without-claims floors show that standing first.")
                }
                Section {
                    Toggle("Course has its own dates", isOn: $hasCourseDates)
                    if hasCourseDates {
                        DatePicker("Starts", selection: $courseStart, displayedComponents: .date)
                        DatePicker("Ends", selection: $courseEnd, displayedComponents: .date)
                    }
                } header: {
                    Text("Course dates")
                } footer: {
                    Text("When set, timetable fill only creates classes inside this window.")
                }
            }
            .navigationTitle("Edit Subject")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
                        let calendar = Calendar.current
                        subject.code = trimmed
                        subject.name = trimmed
                        subject.credits = 0
                        subject.minPercentWithClaims = minWithClaims
                        subject.minPercentWithoutClaims = hasWithoutClaims ? minWithoutClaims : nil
                        if let hours = Int(expectedHoursText), hours >= 0 {
                            subject.expectedHours = hours
                        }
                        if hasCourseDates {
                            subject.firstClassDate = calendar.startOfDay(for: courseStart)
                            subject.lastClassDate = calendar.startOfDay(for: courseEnd)
                        } else {
                            subject.firstClassDate = nil
                            subject.lastClassDate = nil
                        }
                        try? modelContext.save()
                        onDone()
                        dismiss()
                    }
                    .disabled(
                        code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || (hasCourseDates && courseEnd < courseStart)
                    )
                }
            }
            .onAppear {
                code = subject.displayCode
                minWithClaims = subject.minPercentWithClaims
                hasWithoutClaims = subject.minPercentWithoutClaims != nil
                minWithoutClaims = subject.minPercentWithoutClaims ?? 85
                expectedHoursText = "\(subject.expectedHours)"
                hasCourseDates = subject.firstClassDate != nil || subject.lastClassDate != nil
                courseStart = subject.firstClassDate
                    ?? subject.semester?.startDate
                    ?? .now
                courseEnd = subject.lastClassDate
                    ?? subject.semester?.classGenerationEndDate
                    ?? .now
            }
        }
    }
}

#Preview {
    NavigationStack {
        SubjectDetailView(subject: Subject(name: "MAT", code: "MAT", credits: 0, expectedHours: 60))
    }
    .previewContainer()
}
