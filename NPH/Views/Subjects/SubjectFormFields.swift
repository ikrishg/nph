//
//  SubjectFormFields.swift
//  NPH
//

import SwiftUI

struct SubjectFormDraft: Equatable {
    var code = ""
    var credits: Int = 2
    var isValueAdded = false
    var expectedHoursText = "60"
    var minWithClaims: Double = 75
    var hasWithoutClaims = false
    var minWithoutClaims: Double = 85
    var hasCourseDates = false
    var courseStart = Date()
    var courseEnd = Date()

    var expectedHours: Int {
        guard let parsed = Int(expectedHoursText.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return 60
        }
        return max(0, parsed)
    }

    var expectedHoursParses: Bool {
        Int(expectedHoursText.trimmingCharacters(in: .whitespacesAndNewlines)) != nil
    }

    func codeError(existingCodes: [String], ignoring editingCode: String? = nil) -> String? {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.lowercased()
        let ignore = editingCode?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        for existing in existingCodes {
            let existingNorm = existing.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !existingNorm.isEmpty else { continue }
            if existingNorm == normalized, existingNorm != ignore {
                return "A subject with this code already exists."
            }
        }
        return nil
    }

    func isValid(existingCodes: [String], editingCode: String? = nil) -> Bool {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        guard codeError(existingCodes: existingCodes, ignoring: editingCode) == nil else { return false }
        guard expectedHoursParses else { return false }
        if hasCourseDates, courseEnd < courseStart { return false }
        return true
    }
}

struct SubjectFormFields: View {
    @Binding var draft: SubjectFormDraft
    var existingCodes: [String]
    var editingCode: String?

    var body: some View {
        let codeErr = draft.codeError(existingCodes: existingCodes, ignoring: editingCode)

        Section {
            TextField("Course code", text: $draft.code)
                .textInputAutocapitalization(.characters)
            LabeledContent("Expected hours") {
                TextField("Hours", text: $draft.expectedHoursText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
            }
            Stepper("Credits: \(draft.credits)", value: $draft.credits, in: 0...12)
            Toggle("Value-added course", isOn: $draft.isValueAdded)
        } header: {
            Text("Subject")
        } footer: {
            if draft.isValueAdded {
                Text("Excluded from the aggregate attendance calculation.")
            }
            if let codeErr {
                Text(codeErr)
                    .foregroundStyle(.red)
            }
        }

        Section {
            Stepper(
                "Minimum with claims: \(Int(draft.minWithClaims))%",
                value: $draft.minWithClaims,
                in: 50...100
            )
            Toggle("Also track stricter no-claim minimum", isOn: $draft.hasWithoutClaims)
            if draft.hasWithoutClaims {
                Stepper(
                    "Minimum without claims: \(Int(draft.minWithoutClaims))%",
                    value: $draft.minWithoutClaims,
                    in: 50...100
                )
            }
        } header: {
            Text("Attendance floors")
        } footer: {
            Text("Place hours on the semester timetable after adding.")
        }

        Section {
            Toggle("Course has its own dates", isOn: $draft.hasCourseDates)
            if draft.hasCourseDates {
                DatePicker("Starts", selection: $draft.courseStart, displayedComponents: .date)
                DatePicker("Ends", selection: $draft.courseEnd, displayedComponents: .date)
            }
        } header: {
            Text("Course dates")
        } footer: {
            Text("When set, timetable fill only creates classes inside this window.")
        }
    }
}
