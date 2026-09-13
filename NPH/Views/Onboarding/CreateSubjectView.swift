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

    @State private var name = ""
    @State private var code = ""
    @State private var credits = 2
    @State private var minWithClaims: Double = 75
    @State private var hasWithoutClaims = false
    @State private var minWithoutClaims: Double = 85
    @State private var expectedHoursText = "60"
    @State private var showTimetable = false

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
            }
            .navigationTitle("Add Subject")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { save() }
                        .disabled(name.isEmpty || code.isEmpty)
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
        }
    }

    private func save() {
        let subject = Subject(
            name: name,
            code: code,
            credits: credits,
            gradingType: .notGraded,
            countsTowardCGPA: false,
            minPercentWithClaims: minWithClaims,
            minPercentWithoutClaims: hasWithoutClaims ? minWithoutClaims : nil,
            expectedHours: expectedHours,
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
