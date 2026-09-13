//
//  OnboardingWizardView.swift
//  NPH
//
//  Semester → subjects → Mon–Sat timetable → optional past standing.
//  Timetable generation is future-only unless the user opts into backfill.
//

import SwiftUI
import SwiftData

struct OnboardingWizardView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SemesterSelection.storageKey) private var selectedSemesterNumber = 0

    enum Step: Int {
        case semester = 0
        case subjects = 1
        case timetable = 2
        case standing = 3
    }

    @State private var step: Step = .semester

    // Semester
    @State private var name = "Sem 1"
    @State private var number = 1
    @State private var startDate = Date()
    @State private var instructionEndDate = SemesterDateDefaults.instructionEnd(from: Date())
    @State private var endDate = SemesterDateDefaults.semesterEnd(from: Date())
    @State private var aggregateMin: Double = 85
    @State private var semester: Semester?

    // Subjects draft before/while creating
    @State private var draftSubjects: [DraftSubject] = []
    @State private var showAddSubject = false

    // Timetable
    @State private var blocks: [TimetableBlockDraft] = []

    // Past standing (opt-in)
    @State private var backfillFromTimetable = false
    @State private var standingRows: [SubjectStandingDraft] = []

    private var filledBlockCount: Int {
        TimetablePersistence.filledBlockCount(blocks)
    }

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case .semester:
                    semesterForm
                case .subjects:
                    subjectsForm
                case .timetable:
                    timetableForm
                case .standing:
                    standingForm
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    primaryToolbarButton
                }
            }
            .sheet(isPresented: $showAddSubject) {
                if let semester {
                    WizardAddSubjectSheet(semester: semester) { subject in
                        draftSubjects.append(
                            DraftSubject(
                                id: subject.persistentModelID,
                                code: subject.displayCode
                            )
                        )
                    }
                }
            }
        }
    }

    private var title: String {
        switch step {
        case .semester: return "Semester"
        case .subjects: return "Subjects"
        case .timetable: return "Timetable"
        case .standing: return "Past attendance"
        }
    }

    @ViewBuilder
    private var primaryToolbarButton: some View {
        switch step {
        case .semester:
            Button("Next") { createSemesterAndAdvance() }
                .disabled(
                    name.trimmingCharacters(in: .whitespaces).isEmpty
                        || instructionEndDate < startDate
                        || endDate < instructionEndDate
                )
        case .subjects:
            Button("Next: Timetable") { step = .timetable }
                .disabled(draftSubjects.isEmpty)
        case .timetable:
            Button("Next") { prepareStandingAndAdvance() }
                .disabled(filledBlockCount == 0)
        case .standing:
            Button("Finish") { finish() }
        }
    }

    private var semesterForm: some View {
        Form {
            Section {
                LabeledContent("Semester name") {
                    TextField("Name", text: $name)
                        .multilineTextAlignment(.trailing)
                }
                Stepper("Semester number: \(number)", value: $number, in: 1...20)
            }
            Section {
                DatePicker("Starts", selection: $startDate, displayedComponents: .date)
                DatePicker("Last day of classes", selection: $instructionEndDate, displayedComponents: .date)
                DatePicker("Semester ends", selection: $endDate, displayedComponents: .date)
            } header: {
                Text("Dates")
            } footer: {
                Text("Example: classes 8 Jun–26 Sep, semester ends 18 Oct for exams.")
            }
            Section {
                Stepper(
                    "Aggregate minimum: \(Int(aggregateMin))%",
                    value: $aggregateMin,
                    in: 50...100,
                    step: 1
                )
            } header: {
                Text("ESE eligibility")
            } footer: {
                Text("Christite Handbook: at least 85% aggregate attendance for ESE admission.")
            }
        }
    }

    private var subjectsForm: some View {
        List {
            Section {
                ForEach(draftSubjects) { draft in
                    Text(draft.code)
                        .font(.headline)
                }
                .onDelete(perform: deleteSubjects)
            } footer: {
                Text("Add every subject for this semester. You’ll place hours on the next step.")
            }

            Section {
                Button("Add another subject") { showAddSubject = true }
            }
        }
    }

    private var timetableForm: some View {
        Form {
            if let semester {
                TimetableDayEditor(
                    subjects: semester.subjectList.sorted { $0.displayCode < $1.displayCode },
                    blocks: $blocks
                )
            }
            Section {
                EmptyView()
            } footer: {
                Text("Days can differ. Example: Mon 9:45–13:45 and 14:45–15:45. Each hour is \(ClassDuration.minutes) minutes. Past classes are not generated unless you opt in on the next step.")
            }
        }
    }

    private var standingForm: some View {
        Form {
            Section {
                Toggle("Backfill past classes from timetable", isOn: $backfillFromTimetable)
            } footer: {
                Text("Off by default. Turn on only if you want every past timetable hour as a row to mark. Otherwise only future classes are created.")
            }

            Section {
                ForEach($standingRows) { $row in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(row.code)
                            .font(.headline)
                        HStack {
                            LabeledContent("Hours present") {
                                TextField("0", text: $row.presentText)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 64)
                            }
                        }
                        HStack {
                            LabeledContent("Hours total") {
                                TextField("0", text: $row.totalText)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 64)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("Or enter standing so far")
            } footer: {
                Text("Skip day-by-day entry: set present / total hours per subject. Creates standing blocks with no time slots. Leave blank to start from zero and mark going forward.")
            }
        }
    }

    private func createSemesterAndAdvance() {
        let calendar = Calendar.current
        let created = Semester(
            name: name.trimmingCharacters(in: .whitespaces),
            number: number,
            startDate: calendar.startOfDay(for: startDate),
            endDate: calendar.startOfDay(for: endDate),
            instructionEndDate: calendar.startOfDay(for: instructionEndDate),
            aggregateMinPercent: aggregateMin
        )
        modelContext.insert(created)
        try? modelContext.save()
        selectedSemesterNumber = number
        semester = created
        step = .subjects
        showAddSubject = true
    }

    private func prepareStandingAndAdvance() {
        guard let semester else { return }
        standingRows = semester.subjectList
            .sorted { $0.displayCode < $1.displayCode }
            .map {
                SubjectStandingDraft(
                    id: $0.persistentModelID,
                    code: $0.displayCode
                )
            }
        step = .standing
    }

    private func deleteSubjects(at offsets: IndexSet) {
        guard let semester else { return }
        for index in offsets {
            let draft = draftSubjects[index]
            if let subject = semester.subjectList.first(where: { $0.persistentModelID == draft.id }) {
                modelContext.delete(subject)
            }
        }
        draftSubjects.remove(atOffsets: offsets)
        try? modelContext.save()
    }

    private func finish() {
        guard let semester else { return }
        let subjects = semester.subjectList
        TimetablePersistence.replaceSlots(
            semester: semester,
            blocks: blocks,
            subjects: subjects,
            in: modelContext
        )

        // Future classes always; past timetable rows only if opted in.
        _ = ClassGenerator.generateFromTimetable(
            semester: semester,
            filter: .futureOnly,
            in: modelContext
        )
        if backfillFromTimetable {
            _ = ClassGenerator.generateFromTimetable(
                semester: semester,
                filter: .pastOnly,
                in: modelContext
            )
        }

        let anchor = semester.startDate
        for row in standingRows {
            guard let subject = subjects.first(where: { $0.persistentModelID == row.id }) else { continue }
            guard let total = Int(row.totalText.trimmingCharacters(in: .whitespacesAndNewlines)),
                  total > 0
            else { continue }
            let present = Int(row.presentText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            _ = ClassGenerator.addSummaryStanding(
                for: subject,
                presentHours: present,
                totalHours: total,
                anchorDay: anchor,
                in: modelContext
            )
        }

        try? modelContext.save()
        let all = (try? modelContext.fetch(FetchDescriptor<ClassInstance>())) ?? []
        NotificationScheduler.shared.reschedule(classes: all)
        dismiss()
    }
}

private struct DraftSubject: Identifiable {
    var id: PersistentIdentifier
    var code: String
}

private struct SubjectStandingDraft: Identifiable {
    var id: PersistentIdentifier
    var code: String
    var presentText: String = ""
    var totalText: String = ""
}

private struct WizardAddSubjectSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    let semester: Semester
    var onCreated: (Subject) -> Void

    @State private var code = ""
    @State private var expectedHoursText = "60"
    @State private var minWithClaims: Double = 75
    @State private var hasCourseDates = false
    @State private var courseStart = Date()
    @State private var courseEnd = Date()

    private var expectedHours: Int {
        max(0, Int(expectedHoursText) ?? 60)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Course code", text: $code)
                    LabeledContent("Expected hours") {
                        TextField("Hours", text: $expectedHoursText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    Stepper(
                        "Minimum with claims: \(Int(minWithClaims))%",
                        value: $minWithClaims,
                        in: 50...100
                    )
                } footer: {
                    Text("Without-claims minimum stays off. Place this subject on the timetable next. Past standing is optional after the timetable.")
                }
                Section {
                    Toggle("Course has its own dates", isOn: $hasCourseDates)
                    if hasCourseDates {
                        DatePicker("Starts", selection: $courseStart, displayedComponents: .date)
                        DatePicker("Ends", selection: $courseEnd, displayedComponents: .date)
                    }
                } header: {
                    Text("Course dates")
                }
            }
            .navigationTitle("Add Subject")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { save() }
                        .disabled(
                            code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || (hasCourseDates && courseEnd < courseStart)
                        )
                }
            }
            .onAppear {
                courseStart = semester.startDate
                courseEnd = semester.classGenerationEndDate
            }
        }
    }

    private func save() {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let calendar = Calendar.current
        let subject = Subject(
            name: trimmed,
            code: trimmed,
            credits: 0,
            gradingType: .notGraded,
            countsTowardCGPA: false,
            minPercentWithClaims: minWithClaims,
            minPercentWithoutClaims: nil,
            expectedHours: expectedHours,
            firstClassDate: hasCourseDates ? calendar.startOfDay(for: courseStart) : nil,
            lastClassDate: hasCourseDates ? calendar.startOfDay(for: courseEnd) : nil,
            semester: semester
        )
        modelContext.insert(subject)
        try? modelContext.save()
        onCreated(subject)
        dismiss()
    }
}
