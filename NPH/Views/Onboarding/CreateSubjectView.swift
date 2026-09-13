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

    @State private var code = ""
    @State private var minWithClaims: Double = 75
    @State private var hasWithoutClaims = false
    @State private var minWithoutClaims: Double = 85
    @State private var expectedHoursText = "60"
    @State private var showTimetable = false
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
                } header: {
                    Text("Subject")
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
                    LabeledContent("Expected hours") {
                        TextField("Hours", text: $expectedHoursText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                } header: {
                    Text("Attendance floors")
                } footer: {
                    Text("Place hours on the semester timetable after adding.")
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
            .sheet(isPresented: $showTimetable, onDismiss: {
                onCreated?()
                dismiss()
            }) {
                EditTimetableView(semester: semester) {
                    onCreated?()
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
            minPercentWithoutClaims: hasWithoutClaims ? minWithoutClaims : nil,
            expectedHours: expectedHours,
            firstClassDate: hasCourseDates ? calendar.startOfDay(for: courseStart) : nil,
            lastClassDate: hasCourseDates ? calendar.startOfDay(for: courseEnd) : nil,
            semester: semester
        )
        modelContext.insert(subject)
        try? modelContext.save()
        showTimetable = true
    }
}

struct EditableSlot: Identifiable {
    let id = UUID()
    var weekday: Int
    var time: Date

    init(weekday: Int, hour: Int, minute: Int) {
        self.weekday = weekday
        var comps = DateComponents()
        comps.hour = hour
        comps.minute = minute
        self.time = Calendar.current.date(from: comps) ?? Date()
    }
}
