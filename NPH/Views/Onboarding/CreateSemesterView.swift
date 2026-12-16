//
//  CreateSemesterView.swift
//  NPH
//

import SwiftUI
import SwiftData

enum SemesterDateDefaults {
    /// Typical instruction window (~3.5 months), then a short exam tail.
    static func instructionEnd(from start: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: 110, to: start) ?? start
    }

    static func semesterEnd(from start: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: 130, to: start) ?? start
    }
}

struct EditSemesterView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SemesterSelection.storageKey) private var selectedSemesterNumber = 0
    @AppStorage(SemesterSelection.storageUUIDKey) private var selectedSemesterUUID = ""
    @Query(sort: \Semester.number) private var allSemesters: [Semester]
    @Bindable var semester: Semester
    var onDone: () -> Void = {}

    @State private var name = ""
    @State private var number = 1
    @State private var startDate = Date()
    @State private var instructionEndDate = Date()
    @State private var endDate = Date()
    @State private var aggregateMin: Double = 85
    @State private var confirmDelete = false
    @State private var savedStartDate = Date()
    @State private var savedInstructionEndDate = Date()
    @State private var savedEndDate = Date()

    var body: some View {
        NavigationStack {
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
                    Text("Changing dates reconciles future timetable classes. Name, number, and aggregate minimum do not.")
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
                }

                Section {
                    Button("Delete semester", role: .destructive) {
                        confirmDelete = true
                    }
                } footer: {
                    Text("Deletes all subjects, classes, claims, timetable, and blackouts for this semester.")
                }
            }
            .navigationTitle("Edit Semester")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!canSave)
                }
            }
            .confirmationDialog(
                "Delete \(semester.name)?",
                isPresented: $confirmDelete,
                titleVisibility: .visible
            ) {
                Button("Delete semester", role: .destructive) { deleteSemester() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This cannot be undone. All subjects, classes, and claims in this semester will be removed.")
            }
            .onAppear {
                name = semester.name
                number = semester.number
                startDate = semester.startDate
                endDate = semester.endDate
                instructionEndDate = semester.instructionEndDate ?? semester.endDate
                aggregateMin = semester.aggregateMinPercent
                savedStartDate = semester.startDate
                savedInstructionEndDate = semester.instructionEndDate ?? semester.endDate
                savedEndDate = semester.endDate
            }
        }
    }

    private var numberConflict: Bool {
        allSemesters.contains { other in
            other.persistentModelID != semester.persistentModelID && other.number == number
        }
    }

    private var dateRangeConflict: Bool {
        let candidate = SemesterSelectionCandidate(number: number, startDate: startDate, endDate: endDate)
        return allSemesters.contains { other in
            other.persistentModelID != semester.persistentModelID
                && candidate.overlaps(other.selectionCandidate)
        }
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && instructionEndDate >= startDate
            && endDate >= instructionEndDate
            && !numberConflict
            && !dateRangeConflict
    }

    private var datesChanged: Bool {
        let calendar = Calendar.current
        return calendar.startOfDay(for: startDate) != calendar.startOfDay(for: savedStartDate)
            || calendar.startOfDay(for: instructionEndDate)
                != calendar.startOfDay(for: savedInstructionEndDate)
            || calendar.startOfDay(for: endDate) != calendar.startOfDay(for: savedEndDate)
    }

    private func save() {
        let calendar = Calendar.current
        let previousNumber = semester.number
        semester.name = name.trimmingCharacters(in: .whitespaces)
        semester.number = number
        semester.startDate = calendar.startOfDay(for: startDate)
        semester.endDate = calendar.startOfDay(for: endDate)
        semester.instructionEndDate = calendar.startOfDay(for: instructionEndDate)
        semester.aggregateMinPercent = aggregateMin
        if datesChanged {
            _ = ClassGenerator.reconcileFuture(semester: semester, in: modelContext)
            savedStartDate = semester.startDate
            savedInstructionEndDate = semester.instructionEndDate ?? semester.endDate
            savedEndDate = semester.endDate
        }
        ModelContextSave.save(modelContext, operation: "EditSemesterView.save")
        if selectedSemesterNumber == previousNumber {
            selectedSemesterNumber = number
            selectedSemesterUUID = semester.uuid.uuidString
        }
        NotificationScheduler.shared.reschedule(in: modelContext)
        onDone()
        dismiss()
    }

    private func deleteSemester() {
        let deletedNumber = semester.number
        modelContext.delete(semester)
        ModelContextSave.save(modelContext, operation: "EditSemesterView.delete")
        if selectedSemesterNumber == deletedNumber {
            selectedSemesterNumber = 0
            selectedSemesterUUID = ""
        }
        NotificationScheduler.shared.reschedule(in: modelContext)
        onDone()
        dismiss()
    }
}
