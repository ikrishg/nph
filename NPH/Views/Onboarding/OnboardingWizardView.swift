//
//  OnboardingWizardView.swift
//  NPH
//
//  Semester → subjects → Mon–Sat timetable. First-run when no semester exists.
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
                                name: subject.name,
                                code: subject.code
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
            Button("Finish") { finish() }
                .disabled(filledBlockCount == 0)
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
                    VStack(alignment: .leading, spacing: 2) {
                        Text(draft.name)
                            .font(.headline)
                        Text(draft.code)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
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
                    subjects: semester.subjectList.sorted { $0.name < $1.name },
                    blocks: $blocks
                )
            }
            Section {
                EmptyView()
            } footer: {
                Text("Days can differ. Example: Mon 9:45–13:45 and 14:45–15:45. Each hour is \(ClassDuration.minutes) minutes.")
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
        _ = ClassGenerator.generateFromTimetable(
            semester: semester,
            filter: .entireRange,
            in: modelContext
        )
        for subject in subjects where subject.gradingType == .graded && subject.assessmentList.isEmpty {
            ChristAssessmentTemplate.insertStandardTheory(into: subject, in: modelContext)
        }
        try? modelContext.save()
        let all = (try? modelContext.fetch(FetchDescriptor<ClassInstance>())) ?? []
        NotificationScheduler.shared.reschedule(classes: all)
        dismiss()
    }
}

private struct DraftSubject: Identifiable {
    var id: PersistentIdentifier
    var name: String
    var code: String
}

private struct WizardAddSubjectSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    let semester: Semester
    var onCreated: (Subject) -> Void

    @State private var name = ""
    @State private var code = ""
    @State private var credits = 2
    @State private var expectedHoursText = "60"
    @State private var minWithClaims: Double = 75

    private var expectedHours: Int {
        max(0, Int(expectedHoursText) ?? 60)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Subject name", text: $name)
                    TextField("Course code", text: $code)
                    Stepper("Credits: \(credits)", value: $credits, in: 0...10)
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
                    Text("Without-claims minimum stays off. Place this subject on the timetable next.")
                }
            }
            .navigationTitle("Add Subject")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty
                                  || code.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func save() {
        let subject = Subject(
            name: name.trimmingCharacters(in: .whitespaces),
            code: code.trimmingCharacters(in: .whitespaces),
            credits: credits,
            gradingType: .graded,
            countsTowardCGPA: true,
            minPercentWithClaims: minWithClaims,
            minPercentWithoutClaims: nil,
            expectedHours: expectedHours,
            semester: semester
        )
        modelContext.insert(subject)
        try? modelContext.save()
        onCreated(subject)
        dismiss()
    }
}
