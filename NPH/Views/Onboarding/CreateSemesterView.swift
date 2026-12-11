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

struct CreateSemesterView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SemesterSelection.storageKey) private var selectedSemesterNumber = 0

    @State private var name = "Sem 1"
    @State private var number = 1
    @State private var startDate = Date()
    @State private var instructionEndDate = SemesterDateDefaults.instructionEnd(from: Date())
    @State private var endDate = SemesterDateDefaults.semesterEnd(from: Date())
    @State private var aggregateMin: Double = 85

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
                    Text("Number is used for sorting and selecting the active semester.")
                }

                Section {
                    DatePicker("Starts", selection: $startDate, displayedComponents: .date)
                    DatePicker("Last day of classes", selection: $instructionEndDate, displayedComponents: .date)
                    DatePicker("Semester ends", selection: $endDate, displayedComponents: .date)
                } header: {
                    Text("Dates")
                } footer: {
                    Text("Classes generate through the last day of classes. Semester ends can be later for exams.")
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
                    Text("Christite Handbook: at least 85% aggregate attendance is required for End-Semester Examination admission. Subject floors are often 75%.")
                }
            }
            .navigationTitle("New Semester")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") { create() }
                        .disabled(!canSave)
                }
            }
            .onChange(of: startDate) { _, newStart in
                if instructionEndDate < newStart {
                    instructionEndDate = SemesterDateDefaults.instructionEnd(from: newStart)
                }
                if endDate < instructionEndDate {
                    endDate = SemesterDateDefaults.semesterEnd(from: newStart)
                }
            }
        }
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && instructionEndDate >= startDate
            && endDate >= instructionEndDate
    }

    private func create() {
        let calendar = Calendar.current
        let semester = Semester(
            name: name.trimmingCharacters(in: .whitespaces),
            number: number,
            startDate: calendar.startOfDay(for: startDate),
            endDate: calendar.startOfDay(for: endDate),
            instructionEndDate: calendar.startOfDay(for: instructionEndDate),
            aggregateMinPercent: aggregateMin
        )
        modelContext.insert(semester)
        try? modelContext.save()
        selectedSemesterNumber = number
        dismiss()
    }
}

struct EditSemesterView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SemesterSelection.storageKey) private var selectedSemesterNumber = 0
    @Bindable var semester: Semester
    var onDone: () -> Void = {}

    @State private var name = ""
    @State private var number = 1
    @State private var startDate = Date()
    @State private var instructionEndDate = Date()
    @State private var endDate = Date()
    @State private var aggregateMin: Double = 85
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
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
                    Text("Saving rebuilds future generated classes through the last day of classes.")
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
            }
        }
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && instructionEndDate >= startDate
            && endDate >= instructionEndDate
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
        for subject in semester.subjectList {
            _ = ClassGenerator.deleteFutureGenerated(for: subject, in: modelContext)
        }
        _ = ClassGenerator.generateFromTimetable(
            semester: semester,
            filter: .futureOnly,
            in: modelContext
        )
        try? modelContext.save()
        if selectedSemesterNumber == previousNumber {
            selectedSemesterNumber = number
        }
        let all = (try? modelContext.fetch(FetchDescriptor<ClassInstance>())) ?? []
        NotificationScheduler.shared.reschedule(classes: all)
        onDone()
        dismiss()
    }

    private func deleteSemester() {
        let deletedNumber = semester.number
        modelContext.delete(semester)
        try? modelContext.save()
        if selectedSemesterNumber == deletedNumber {
            selectedSemesterNumber = 0
        }
        let all = (try? modelContext.fetch(FetchDescriptor<ClassInstance>())) ?? []
        NotificationScheduler.shared.reschedule(classes: all)
        onDone()
        dismiss()
    }
}
