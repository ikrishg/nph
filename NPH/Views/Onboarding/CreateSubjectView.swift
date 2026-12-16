//
//  CreateSubjectView.swift
//  NPH
//

import SwiftUI
import SwiftData

enum ClassDuration {
    /// Every class hour is one fixed block.
    static let minutes = 60
}

struct CreateSubjectView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let semester: Semester
    var onCreated: (() -> Void)? = nil

    @State private var draft = SubjectFormDraft()
    @State private var showTimetable = false

    private var existingCodes: [String] {
        semester.subjectList.map(\.code)
    }

    private var canSave: Bool {
        draft.isValid(existingCodes: existingCodes)
    }

    var body: some View {
        NavigationStack {
            Form {
                SubjectFormFields(
                    draft: $draft,
                    existingCodes: existingCodes
                )
            }
            .navigationTitle("Add Subject")
            .interactiveDismissDisabled(draft != SubjectFormDraft())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { save() }
                        .disabled(!canSave)
                }
            }
            .sheet(isPresented: $showTimetable, onDismiss: {
                onCreated?()
                dismiss()
            }) {
                EditTimetableView(semester: semester) {
                    onCreated?()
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
            gradingType: .notGraded,
            countsTowardCGPA: false,
            minPercentWithClaims: draft.minWithClaims,
            minPercentWithoutClaims: draft.hasWithoutClaims ? draft.minWithoutClaims : nil,
            expectedHours: draft.expectedHours,
            firstClassDate: draft.hasCourseDates ? calendar.startOfDay(for: draft.courseStart) : nil,
            lastClassDate: draft.hasCourseDates ? calendar.startOfDay(for: draft.courseEnd) : nil,
            semester: semester
        )
        modelContext.insert(subject)
        if ModelContextSave.save(modelContext, operation: "CreateSubjectView.save") {
            showTimetable = true
        }
    }
}
