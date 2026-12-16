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
    @AppStorage(SemesterSelection.storageUUIDKey) private var selectedSemesterUUID = ""
    @Query(sort: \Semester.number) private var existingSemesters: [Semester]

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
    @State private var previousSelectedSemesterNumber = 0
    @State private var confirmDiscard = false

    // Subjects draft before/while creating
    @State private var draftSubjects: [DraftSubject] = []
    @State private var showAddSubject = false

    // Timetable
    @State private var blocks: [TimetableBlockDraft] = []
    @State private var openBlockID: UUID?

    // Past standing (opt-in)
    @State private var backfillFromTimetable = false
    @State private var standingRows: [SubjectStandingDraft] = []

    private var filledBlockCount: Int {
        TimetablePersistence.filledBlockCount(blocks)
    }

    private var hasOverlappingBlocks: Bool {
        !TimetablePersistence.overlappingBlockIDs(blocks, validOnly: true).isEmpty
    }

    private var numberConflict: Bool {
        existingSemesters.contains { other in
            if let semester, other.persistentModelID == semester.persistentModelID {
                return false
            }
            return other.number == number
        }
    }

    private var dateRangeConflict: Bool {
        let candidate = SemesterSelectionCandidate(number: number, startDate: startDate, endDate: endDate)
        return existingSemesters.contains { other in
            if let semester, other.persistentModelID == semester.persistentModelID {
                return false
            }
            return candidate.overlaps(other.selectionCandidate)
        }
    }

    private var hasStandingEntry: Bool {
        standingRows.contains { row in
            !row.presentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !row.totalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private var standingInputValid: Bool {
        for row in standingRows {
            let totalText = row.totalText.trimmingCharacters(in: .whitespacesAndNewlines)
            let presentText = row.presentText.trimmingCharacters(in: .whitespacesAndNewlines)
            if totalText.isEmpty, presentText.isEmpty { continue }
            guard let total = Int(totalText), total > 0 else { return false }
            let present = Int(presentText) ?? 0
            guard present >= 0, present <= total else { return false }
        }
        return true
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Setup is 4 short steps to first standing — progress visible,
                // not a tour: just where you are in the one-time setup.
                ProgressView(value: Double(step.rawValue + 1), total: 4)
                    .progressViewStyle(.linear)
                    .accessibilityLabel("Setup progress")
                    .accessibilityValue("\(step.rawValue + 1) of 4")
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
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if step != .semester {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Back") { goBack() }
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { handleCancel() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    primaryToolbarButton
                }
            }
            .interactiveDismissDisabled(semester != nil)
            .confirmationDialog(
                "Discard this semester?",
                isPresented: $confirmDiscard,
                titleVisibility: .visible
            ) {
                Button("Discard", role: .destructive) { discardWizardSemester() }
                Button("Keep editing", role: .cancel) {}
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
            .onAppear {
                previousSelectedSemesterNumber = selectedSemesterNumber
                applyDefaultSemesterIdentity()
            }
            .onChange(of: existingSemesters.count) { _, _ in
                if semester == nil {
                    applyDefaultSemesterIdentity()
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
                        || numberConflict
                        || dateRangeConflict
                )
        case .subjects:
            Button("Next: Timetable") { step = .timetable }
                .disabled(draftSubjects.isEmpty)
        case .timetable:
            Button("Next") { prepareStandingAndAdvance() }
                .disabled(filledBlockCount == 0 || hasOverlappingBlocks)
        case .standing:
            Button("Finish") { finish() }
                .disabled(!standingInputValid)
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
            } footer: {
                if numberConflict {
                    Text("Semester number \(number) is already used.")
                        .foregroundStyle(.red)
                }
            }
            Section {
                DatePicker("Starts", selection: $startDate, displayedComponents: .date)
                DatePicker("Last day of classes", selection: $instructionEndDate, displayedComponents: .date)
                DatePicker("Semester ends", selection: $endDate, displayedComponents: .date)
            } header: {
                Text("Dates")
            } footer: {
                if dateRangeConflict {
                    Text("These dates overlap another semester.")
                        .foregroundStyle(.red)
                }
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
                    blocks: $blocks,
                    openBlockID: $openBlockID
                )
            }
            Section {
                EmptyView()
            } footer: {
                Text("Days can differ. Example: Mon 09:45–13:45 and 14:45–15:45. Times are in 15-minute steps. Past classes are not generated unless you opt in on the next step.")
            }
        }
        .timetableBlockEditing(
            subjects: semester?.subjectList.sorted { $0.displayCode < $1.displayCode } ?? [],
            blocks: $blocks,
            openBlockID: $openBlockID
        )
    }

    private var standingForm: some View {
        Form {
            Section {
                Toggle("Backfill past classes from timetable", isOn: $backfillFromTimetable)
                    .disabled(hasStandingEntry)
            } footer: {
                if hasStandingEntry {
                    Text("Clear standing hours below to backfill from the timetable.")
                } else {
                    Text("Off by default. On creates past timetable rows to mark. Mutually exclusive with standing hours.")
                }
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
                                    .disabled(backfillFromTimetable)
                            }
                        }
                        HStack {
                            LabeledContent("Hours total") {
                                TextField("0", text: $row.totalText)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 64)
                                    .disabled(backfillFromTimetable)
                            }
                        }
                        if let message = rowValidationMessage(row) {
                            Text(message)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("Or enter standing so far")
            } footer: {
                if backfillFromTimetable {
                    Text("Turn off backfill to enter present / total standing hours per subject.")
                } else {
                    Text("Standing blocks have no time slots. Leave blank to start from zero.")
                }
            }
        }
        .onChange(of: rowPresentOrTotalChanges) { _, _ in
            if hasStandingEntry {
                backfillFromTimetable = false
            }
        }
    }

    private var rowPresentOrTotalChanges: String {
        standingRows.map { "\($0.presentText)|\($0.totalText)" }.joined(separator: ";")
    }

    private func rowValidationMessage(_ row: SubjectStandingDraft) -> String? {
        let totalText = row.totalText.trimmingCharacters(in: .whitespacesAndNewlines)
        let presentText = row.presentText.trimmingCharacters(in: .whitespacesAndNewlines)
        if totalText.isEmpty, presentText.isEmpty { return nil }
        guard let total = Int(totalText), total > 0 else {
            return "Total must be a positive number."
        }
        let present = Int(presentText) ?? 0
        if present < 0 { return "Present cannot be negative." }
        if present > total { return "Present cannot exceed total." }
        return nil
    }

    private func applyDefaultSemesterIdentity() {
        let candidates = existingSemesters.map(\.selectionCandidate)
        let defaults = SemesterSelectionLogic.nextSemesterNumberDefaults(among: candidates)
        number = defaults.number
        name = defaults.name
    }

    private func goBack() {
        switch step {
        case .semester:
            break
        case .subjects:
            step = .semester
        case .timetable:
            step = .subjects
        case .standing:
            step = .timetable
        }
    }

    private func handleCancel() {
        guard semester != nil else {
            dismiss()
            return
        }
        // Always confirm once a semester has been persisted — cancelling
        // deletes it, including when no subjects were added yet.
        confirmDiscard = true
    }

    private func discardWizardSemester() {
        if let semester {
            modelContext.delete(semester)
            ModelContextSave.save(modelContext, operation: "OnboardingWizardView.discard")
        }
        selectedSemesterNumber = previousSelectedSemesterNumber
        dismiss()
    }

    private func createSemesterAndAdvance() {
        let calendar = Calendar.current
        if let existing = semester {
            existing.name = name.trimmingCharacters(in: .whitespaces)
            existing.number = number
            existing.startDate = calendar.startOfDay(for: startDate)
            existing.endDate = calendar.startOfDay(for: endDate)
            existing.instructionEndDate = calendar.startOfDay(for: instructionEndDate)
            existing.aggregateMinPercent = aggregateMin
            guard ModelContextSave.save(modelContext, operation: "OnboardingWizardView.updateSemester") else { return }
            selectedSemesterNumber = number
            selectedSemesterUUID = existing.uuid.uuidString
            step = .subjects
            return
        }
        let created = Semester(
            name: name.trimmingCharacters(in: .whitespaces),
            number: number,
            startDate: calendar.startOfDay(for: startDate),
            endDate: calendar.startOfDay(for: endDate),
            instructionEndDate: calendar.startOfDay(for: instructionEndDate),
            aggregateMinPercent: aggregateMin
        )
        modelContext.insert(created)
        guard ModelContextSave.save(modelContext, operation: "OnboardingWizardView.createSemester") else { return }
        selectedSemesterNumber = number
        selectedSemesterUUID = created.uuid.uuidString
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
        let deletedIDs = Set(offsets.map { draftSubjects[$0].id })
        for index in offsets {
            let draft = draftSubjects[index]
            if let subject = semester.subjectList.first(where: { $0.persistentModelID == draft.id }) {
                modelContext.delete(subject)
            }
        }
        draftSubjects.remove(atOffsets: offsets)
        // Blocks pointing at deleted subjects would silently vanish at generation
        // time (replaceSlots skips missing subjects) — purge them up front.
        blocks.removeAll { block in
            block.subjectID.map { deletedIDs.contains($0) } ?? false
        }
        ModelContextSave.save(modelContext, operation: "OnboardingWizardView.deleteSubject")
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
            filter: .futureOnly,
            in: modelContext
        )
        if backfillFromTimetable, !hasStandingEntry {
            _ = ClassGenerator.generateFromTimetable(
                semester: semester,
                filter: .pastOnly,
                in: modelContext
            )
        }

        let anchor = semester.startDate
        if !backfillFromTimetable {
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
        }

        guard ModelContextSave.save(modelContext, operation: "OnboardingWizardView.finish") else { return }
        AnalyticsEvents.onboardingCompleted()
        NotificationScheduler.shared.reschedule(in: modelContext)
        NotificationScheduler.shared.requestAuthorizationIfNeeded()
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

    @State private var draft = SubjectFormDraft()

    private var existingCodes: [String] {
        semester.subjectList.map(\.displayCode)
    }

    private var canSave: Bool {
        draft.isValid(existingCodes: existingCodes)
    }

    var body: some View {
        NavigationStack {
            Form {
                SubjectFormFields(draft: $draft, existingCodes: existingCodes)
            }
            .navigationTitle("Add Subject")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { save() }
                        .disabled(!canSave)
                }
            }
            .onAppear {
                draft.courseStart = semester.startDate
                draft.courseEnd = semester.classGenerationEndDate
            }
        }
    }

    private func save() {
        guard canSave else { return }
        let trimmed = draft.code.trimmingCharacters(in: .whitespacesAndNewlines)
        let calendar = Calendar.current
        let subject = Subject(
            name: trimmed,
            code: trimmed,
            credits: draft.credits,
            isValueAdded: draft.isValueAdded,
            minPercentWithClaims: draft.minWithClaims,
            minPercentWithoutClaims: draft.hasWithoutClaims ? draft.minWithoutClaims : nil,
            expectedHours: draft.expectedHours,
            firstClassDate: draft.hasCourseDates ? calendar.startOfDay(for: draft.courseStart) : nil,
            lastClassDate: draft.hasCourseDates ? calendar.startOfDay(for: draft.courseEnd) : nil,
            semester: semester
        )
        modelContext.insert(subject)
        ModelContextSave.save(modelContext, operation: "WizardAddSubjectSheet.save")
        onCreated(subject)
        dismiss()
    }
}
