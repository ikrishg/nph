//
//  SubjectDetailView.swift
//  NPH
//

import SwiftUI
import SwiftData

struct SubjectDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Bindable var subject: Subject

    @State private var attendance: SubjectAttendanceResult?
    @State private var showAddClass = false
    @State private var showEditTimetable = false
    @State private var showBlackouts = false
    @State private var showEdit = false
    @State private var showEditSemester = false
    @State private var showStandingSheet = false
    @State private var confirmDeleteSubject = false

    private var tracksWithout: Bool {
        subject.minPercentWithoutClaims != nil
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
                        Button("Standing hours", systemImage: "clock.arrow.circlepath") {
                            showStandingSheet = true
                        }
                        Button("Edit semester", systemImage: "calendar.badge.clock") {
                            showEditSemester = true
                        }
                        Button("Manage blackouts", systemImage: "calendar.badge.minus") {
                            showBlackouts = true
                        }
                    }
                    Button("Edit subject", systemImage: "pencil") { showEdit = true }
                    Divider()
                    Button("Delete subject", systemImage: "trash", role: .destructive) {
                        confirmDeleteSubject = true
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("Subject actions")
            }
        }
        .onAppear { refresh() }
        .sheet(isPresented: $showAddClass) {
            AddClassSheet(
                subjects: [subject],
                allowsDateSelection: true,
                onDone: { refresh() }
            )
        }
        .sheet(isPresented: $showStandingSheet) {
            StandingHoursSheet(subject: subject, onDone: { refresh() })
        }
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
        .confirmationDialog(
            "Delete subject?",
            isPresented: $confirmDeleteSubject,
            titleVisibility: .visible
        ) {
            Button("Delete subject", role: .destructive) {
                deleteSubject()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removes this subject, its classes, claims, and timetable slots.")
        }
    }

    private func deleteSubject() {
        // TimetableSlot.subject is .nullify, so slots must be deleted explicitly.
        for slot in subject.timetableSlotList {
            modelContext.delete(slot)
        }
        modelContext.delete(subject)
        ModelContextSave.save(modelContext, operation: "SubjectDetailView.deleteSubject")
        NotificationScheduler.shared.reschedule(in: modelContext)
        dismiss()
    }

    private func refresh() {
        // Medical band is aggregate-scoped: take this subject's result from the
        // two-pass aggregate computation so detail matches Today/Subjects.
        if let semester = subject.semester,
           let index = semester.subjectList.firstIndex(where: { $0.persistentModelID == subject.persistentModelID }) {
            let results = semester.aggregateAttendance().subjectResults
            if results.indices.contains(index) {
                attendance = results[index]
                return
            }
        }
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

    @State private var draft = SubjectFormDraft()
    @State private var initialDraft = SubjectFormDraft()

    private var existingCodes: [String] {
        (subject.semester?.subjectList ?? []).map(\.displayCode)
    }

    private var canSave: Bool {
        draft.isValid(existingCodes: existingCodes, editingCode: subject.displayCode)
    }

    var body: some View {
        NavigationStack {
            Form {
                SubjectFormFields(
                    draft: $draft,
                    existingCodes: existingCodes,
                    editingCode: subject.displayCode
                )
            }
            .navigationTitle("Edit Subject")
            .interactiveDismissDisabled(draft != initialDraft)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { save() }
                        .disabled(!canSave)
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        draft.code = subject.displayCode
        draft.credits = subject.credits
        draft.isValueAdded = subject.isValueAdded
        draft.expectedHoursText = "\(subject.expectedHours)"
        draft.minWithClaims = subject.minPercentWithClaims
        draft.hasWithoutClaims = subject.minPercentWithoutClaims != nil
        draft.minWithoutClaims = subject.minPercentWithoutClaims ?? 85
        draft.hasCourseDates = subject.firstClassDate != nil || subject.lastClassDate != nil
        draft.courseStart = subject.firstClassDate ?? subject.semester?.startDate ?? .now
        draft.courseEnd = subject.lastClassDate ?? subject.semester?.classGenerationEndDate ?? .now
        initialDraft = draft
    }

    private func save() {
        guard canSave else { return }
        let trimmed = draft.code.trimmingCharacters(in: .whitespacesAndNewlines)
        let calendar = Calendar.current
        let oldFirst = subject.firstClassDate
        let oldLast = subject.lastClassDate
        subject.code = trimmed
        subject.name = trimmed
        subject.credits = draft.credits
        subject.isValueAdded = draft.isValueAdded
        subject.minPercentWithClaims = draft.minWithClaims
        subject.minPercentWithoutClaims = draft.hasWithoutClaims ? draft.minWithoutClaims : nil
        subject.expectedHours = draft.expectedHours
        subject.firstClassDate = draft.hasCourseDates ? calendar.startOfDay(for: draft.courseStart) : nil
        subject.lastClassDate = draft.hasCourseDates ? calendar.startOfDay(for: draft.courseEnd) : nil
        // Course-window edits must take effect now, not at next manual regenerate:
        // shrinking the window sweeps stale future rows via reconcileFuture.
        let datesChanged = subject.firstClassDate != oldFirst || subject.lastClassDate != oldLast
        if datesChanged, let semester = subject.semester {
            _ = ClassGenerator.reconcileFuture(semester: semester, in: modelContext)
        }
        if ModelContextSave.save(modelContext, operation: "SubjectDetailView.save") {
            onDone()
            dismiss()
        }
    }
}

#Preview {
    NavigationStack {
        SubjectDetailView(subject: Subject(name: "MAT", code: "MAT", credits: 0, expectedHours: 60))
    }
    .previewContainer()
}
