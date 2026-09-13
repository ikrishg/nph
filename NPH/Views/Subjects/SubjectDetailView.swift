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
    @State private var grade: SubjectGradeResult?
    @State private var showAddClass = false
    @State private var showEditTimetable = false
    @State private var showBlackouts = false
    @State private var showEdit = false
    @State private var showEditSemester = false
    @State private var showAddAssessment = false
    @State private var editingAssessment: Assessment?
    @State private var newClassStart = Date()

    var body: some View {
        List {
            attendanceSection
            gradesSection
            Section {
                NavigationLink {
                    SubjectClassesView(subject: subject, onChanged: { refresh() })
                } label: {
                    LabeledContent("Classes", value: "\(subject.classList.count)")
                }
            }
            Section {
                TextField(
                    "Official final %",
                    value: Binding(
                        get: { subject.officialFinalGrade },
                        set: {
                            subject.officialFinalGrade = $0
                            try? modelContext.save()
                            refresh()
                        }
                    ),
                    format: .number,
                    prompt: Text("From marksheet")
                )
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
            EditSubjectView(subject: subject) { refresh() }
        }
        .sheet(isPresented: $showAddAssessment) {
            AddAssessmentView(subject: subject) { refresh() }
        }
        .sheet(item: $editingAssessment) { assessment in
            EditAssessmentView(assessment: assessment) { refresh() }
        }
    }

    @ViewBuilder
    private var attendanceSection: some View {
        Section("Attendance") {
            if let attendance, attendance.hasData, let pct = attendance.attendance {
                LabeledContent("Standing") {
                    Text("\(AttendanceEngine.displayPercent(pct), specifier: "%.1f")%")
                }
                if let budget = attendance.skipBudget, budget.remaining >= 0 {
                    LabeledContent("Skips left") {
                        Text("\(budget.remaining)")
                    }
                }
            } else {
                LabeledContent("Standing", value: "—")
            }
        }
    }

    @ViewBuilder
    private var gradesSection: some View {
        Section("Grades") {
            if let grade {
                if grade.isOfficial, let pct = grade.percent {
                    LabeledContent("Official final") {
                        Text("\(pct, format: .number.precision(.fractionLength(1)))%")
                    }
                } else if let soFar = grade.percentageSoFar {
                    LabeledContent("So far") {
                        Text("\(soFar, format: .number.precision(.fractionLength(1)))%")
                    }
                } else {
                    LabeledContent("So far", value: "—")
                }
            }

            ForEach(subject.assessmentList.sorted { $0.name < $1.name }) { assessment in
                Button {
                    editingAssessment = assessment
                } label: {
                    AssessmentSummaryRow(
                        assessment: assessment,
                        attendanceFraction: attendance?.attendance
                    )
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        modelContext.delete(assessment)
                        try? modelContext.save()
                        refresh()
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
                .contextMenu {
                    Button("Edit") { editingAssessment = assessment }
                    Button("Delete", role: .destructive) {
                        modelContext.delete(assessment)
                        try? modelContext.save()
                        refresh()
                    }
                }
            }

            Button("Add assessment") { showAddAssessment = true }
            if subject.assessmentList.isEmpty {
                Button("Use Christ CIA + ESE template") {
                    ChristAssessmentTemplate.insertStandardTheory(into: subject, in: modelContext)
                    try? modelContext.save()
                    refresh()
                }
            }
        }
    }

    private var addClassSheet: some View {
        NavigationStack {
            Form {
                DatePicker("Start", selection: $newClassStart)
                Text("Duration is always \(ClassDuration.minutes) minutes.")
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
                        let end = Calendar.current.date(
                            byAdding: .minute,
                            value: ClassDuration.minutes,
                            to: newClassStart
                        ) ?? newClassStart
                        _ = ClassGenerator.addManual(
                            for: subject,
                            start: newClassStart,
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
        }
    }

    private func refresh() {
        let aggregateMin = subject.semester?.aggregateMinPercent ?? 85
        let attendanceResult = AttendanceEngine.computeSubject(
            subject.asAttendanceInput(),
            aggregateMinPercent: aggregateMin,
            aggregateAttendance: nil
        )
        attendance = attendanceResult
        grade = GradeEngine.computeSubject(
            subject.asGradeInput(attendanceFraction: attendanceResult.attendance)
        )
    }
}

struct AssessmentSummaryRow: View {
    let assessment: Assessment
    var attendanceFraction: Double?

    private var scoreText: String {
        if assessment.kind == .attendance {
            guard let fraction = attendanceFraction else { return "Waiting on attendance" }
            let marks = AttendanceMarksScale.marks(forAttendance: fraction)
            return "\(Int(marks)) / \(Int(assessment.maxMarks))"
        }
        if let scored = assessment.scoredMarks {
            return "\(scored.formatted()) / \(assessment.maxMarks.formatted())"
        }
        return "Not graded"
    }

    private var contribution: Double {
        assessment.scaledToMarks > 0 ? assessment.scaledToMarks : assessment.maxMarks
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(assessment.name.isEmpty ? "Untitled" : assessment.name)
                    .font(.headline)
                Spacer()
                if assessment.kind == .attendance {
                    Text("Attendance")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Text("Score \(scoreText) · contributes \(contribution.formatted())")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

struct EditAssessmentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Bindable var assessment: Assessment
    var onDone: () -> Void

    @State private var name = ""
    @State private var kind: AssessmentKind = .standard
    @State private var maxMarksText = ""
    @State private var scaledToText = ""
    @State private var scoreText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Assessment name", text: $name)
                    Picker("Type", selection: $kind) {
                        Text("Standard (enter score)").tag(AssessmentKind.standard)
                        Text("Attendance (auto from %)").tag(AssessmentKind.attendance)
                    }
                    .onChange(of: kind) { _, newValue in
                        if newValue == .attendance {
                            if name.trimmingCharacters(in: .whitespaces).isEmpty {
                                name = "Attendance"
                            }
                            maxMarksText = "\(Int(AttendanceMarksScale.maxMarks))"
                            if (Double(scaledToText) ?? 0) <= 0 {
                                scaledToText = "\(Int(AttendanceMarksScale.maxMarks))"
                            }
                            scoreText = ""
                        }
                    }
                }

                Section {
                    LabeledContent("Maximum marks") {
                        TextField("Out of", text: $maxMarksText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .disabled(kind == .attendance)
                    }

                    LabeledContent("Scaled down to") {
                        TextField("Course contribution", text: $scaledToText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }

                    if kind == .standard {
                        TextField("Score so far (optional)", text: $scoreText)
                            .keyboardType(.decimalPad)
                    } else {
                        Text(AttendanceMarksScale.handbookHelp)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    Button("Delete assessment", role: .destructive) {
                        modelContext.delete(assessment)
                        try? modelContext.save()
                        onDone()
                        dismiss()
                    }
                }
            }
            .navigationTitle("Edit Assessment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                name = assessment.name
                kind = assessment.kind
                maxMarksText = assessment.maxMarks.formatted()
                let scaled = assessment.scaledToMarks > 0 ? assessment.scaledToMarks : assessment.maxMarks
                scaledToText = scaled.formatted()
                if let scored = assessment.scoredMarks {
                    scoreText = scored.formatted()
                }
            }
        }
    }

    private func save() {
        let maxMarks = Double(maxMarksText) ?? (kind == .attendance ? AttendanceMarksScale.maxMarks : assessment.maxMarks)
        let scaled = Double(scaledToText) ?? maxMarks
        let score = Double(scoreText)

        assessment.name = name.trimmingCharacters(in: .whitespaces)
        assessment.kind = kind
        assessment.maxMarks = maxMarks
        assessment.scaledToMarks = scaled
        assessment.weightPercent = scaled
        if kind == .attendance {
            assessment.scoredMarks = nil
            assessment.gradedOn = nil
        } else {
            assessment.scoredMarks = score
            assessment.gradedOn = score == nil ? nil : .now
        }
        try? modelContext.save()
        onDone()
        dismiss()
    }
}

struct AddAssessmentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    let subject: Subject
    var onDone: () -> Void

    @State private var name = ""
    @State private var kind: AssessmentKind = .standard
    @State private var maxMarksText = "50"
    @State private var scaledToText = "50"
    @State private var scoreText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Assessment name", text: $name)
                    Picker("Type", selection: $kind) {
                        Text("Standard (enter score)").tag(AssessmentKind.standard)
                        Text("Attendance (auto from %)").tag(AssessmentKind.attendance)
                    }
                    .onChange(of: kind) { _, newValue in
                        if newValue == .attendance {
                            name = name.isEmpty ? "Attendance" : name
                            maxMarksText = "\(Int(AttendanceMarksScale.maxMarks))"
                            scaledToText = "\(Int(AttendanceMarksScale.maxMarks))"
                        }
                    }
                }

                Section {
                    LabeledContent("Maximum marks") {
                        TextField("Out of", text: $maxMarksText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .disabled(kind == .attendance)
                    }

                    LabeledContent("Scaled down to") {
                        TextField("Course contribution", text: $scaledToText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }

                    if kind == .standard {
                        TextField("Score so far (optional)", text: $scoreText)
                            .keyboardType(.decimalPad)
                    } else {
                        Text(AttendanceMarksScale.handbookHelp)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Example: MSE scored out of 50, scaled down to 25 toward the course total. Attendance is usually 5 marks.")
                }
            }
            .navigationTitle("Add Assessment")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func save() {
        let maxMarks = Double(maxMarksText) ?? (kind == .attendance ? AttendanceMarksScale.maxMarks : 50)
        let scaled = Double(scaledToText) ?? maxMarks
        let score = Double(scoreText)
        let assessment = Assessment(
            name: name.trimmingCharacters(in: .whitespaces),
            maxMarks: maxMarks,
            scaledToMarks: scaled,
            weightPercent: scaled,
            scoredMarks: kind == .standard ? score : nil,
            gradedOn: (kind == .standard && score != nil) ? .now : nil,
            kind: kind,
            subject: subject
        )
        modelContext.insert(assessment)
        try? modelContext.save()
        onDone()
        dismiss()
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
                } header: {
                    Text("Attendance floor")
                } footer: {
                    Text("Usually ~75% per subject (with approved claims). Semester aggregate for ESE is set on the semester (often 85%).")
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
                expectedHoursText = "\(subject.expectedHours)"
            }
        }
    }
}
