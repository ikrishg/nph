//
//  FileClaimView.swift
//  NPH
//

import SwiftUI
import SwiftData

struct FileClaimView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let instance: ClassInstance

    @State private var type: ClaimType = .extracurricular
    @State private var status: ClaimStatus = .planned
    @State private var note = ""
    @State private var saveFailed = false

    private var isEditingExisting: Bool { instance.claim != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let subject = instance.subject {
                        LabeledContent("Subject", value: subject.displayCode)
                    }
                    LabeledContent("Class") {
                        Text(instance.start, format: .dateTime.weekday().month().day().hour().minute())
                    }
                }

                Section {
                    Picker("Claim type", selection: $type) {
                        Text("Extracurricular").tag(ClaimType.extracurricular)
                        Text("Medical").tag(ClaimType.medical)
                        Text("CPCG").tag(ClaimType.cpcg)
                    }
                    Picker("Claim status", selection: $status) {
                        Text("Planned").tag(ClaimStatus.planned)
                        Text("Submitted").tag(ClaimStatus.submitted)
                        Text("Credited").tag(ClaimStatus.credited)
                        Text("Rejected").tag(ClaimStatus.rejected)
                    }
                    TextField("Event name", text: $note, axis: .vertical)
                        .lineLimit(3...6)
                } footer: {
                    Text("Filing a claim marks this class Absent. Credited claims raise standing. Submitted claims show on the Submitted Claims line. Continuous claims that share an event name and status are grouped in Claims.")
                }

                if isEditingExisting {
                    Section {
                        Button("Remove claim", role: .destructive) {
                            removeClaim()
                        }
                    }
                }

                if saveFailed {
                    Section {
                        Text("Couldn’t save. Try again.")
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(isEditingExisting ? "Edit Claim" : "File Claim")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                }
            }
            .onAppear {
                if let existing = instance.claim {
                    type = existing.type
                    status = existing.status
                    note = existing.note
                }
            }
        }
    }

    private func save() {
        // Claims only apply to absences.
        if instance.status != .absent {
            AttendanceMarking.mark(instance, status: .absent, in: modelContext)
        }

        if let existing = instance.claim {
            existing.type = type
            existing.status = status
            existing.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
            if existing.filedOn == nil { existing.filedOn = .now }
        } else {
            let claim = Claim(
                type: type,
                status: status,
                filedOn: .now,
                note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                classInstance: instance
            )
            modelContext.insert(claim)
            instance.claim = claim
        }

        do {
            try modelContext.save()
            saveFailed = false
            dismiss()
        } catch {
            saveFailed = true
        }
    }

    private func removeClaim() {
        if let existing = instance.claim {
            instance.claim = nil
            modelContext.delete(existing)
            try? modelContext.save()
        }
        dismiss()
    }
}
