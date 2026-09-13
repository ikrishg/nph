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

    var body: some View {
        List {
            Section {
                AttendanceBreakdownLines(
                    credited: attendance?.attendance,
                    withSubmitted: attendance?.withSubmitted,
                    withPlanned: attendance?.withPlanned,
                    withoutClaims: attendance?.withoutClaims,
                    bigIsPlanned: true
                )
                .padding(.vertical, 4)
                if let attendance, attendance.hasData {
                    SubjectMissMessage(attendance: attendance)
                }
            }

            Section {
                NavigationLink {
                    SubjectClassesView(subject: subject, onChanged: { refresh() })
                } label: {
                    LabeledContent("Classes", value: "\(subject.classList.count)")
                }
            }
        }
        .navigationTitle(subject.name)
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
                Text("Classes run between 06:00 and 18:00. Duration is \(ClassDuration.minutes) minutes.")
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
                        let end = Calendar.current.date(
                            byAdding: .minute,
                            value: ClassDuration.minutes,
                            to: start
                        ) ?? start
                        _ = ClassGenerator.addManual(
                            for: subject,
                            start: start,
                            end: end,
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
                let last = subject.classList.sorted { $0.start < $1.start }.last
                if let last {
                    newClassStart = ClassDayHours.clampClassStart(last.end)
                } else {
                    newClassStart = ClassDayHours.clampClassStart(.now)
                }
            }
            .onChange(of: newClassStart) { _, value in
                let clamped = ClassDayHours.clampClassStart(value)
                if clamped != value { newClassStart = clamped }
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

    @State private var name = ""
    @State private var code = ""
    @State private var credits = 2
    @State private var minWithClaims: Double = 75
    @State private var hasWithoutClaims = false
    @State private var minWithoutClaims: Double = 85
    @State private var expectedHoursText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Subject") {
                    TextField("Subject name", text: $name)
                    TextField("Course code", text: $code)
                    Stepper("Credits: \(credits)", value: $credits, in: 0...10)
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
                    Text("Usually ~75% per subject with credited claims.")
                }
            }
            .navigationTitle("Edit Subject")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        subject.name = name
                        subject.code = code
                        subject.credits = credits
                        subject.minPercentWithClaims = minWithClaims
                        subject.minPercentWithoutClaims = hasWithoutClaims ? minWithoutClaims : nil
                        if let hours = Int(expectedHoursText), hours >= 0 {
                            subject.expectedHours = hours
                        }
                        try? modelContext.save()
                        onDone()
                        dismiss()
                    }
                }
            }
            .onAppear {
                name = subject.name
                code = subject.code
                credits = subject.credits
                minWithClaims = subject.minPercentWithClaims
                hasWithoutClaims = subject.minPercentWithoutClaims != nil
                minWithoutClaims = subject.minPercentWithoutClaims ?? 85
                expectedHoursText = "\(subject.expectedHours)"
            }
        }
    }
}

#Preview {
    NavigationStack {
        SubjectDetailView(subject: Subject(name: "Maths", code: "MAT", credits: 4, expectedHours: 60))
    }
    .previewContainer()
}
