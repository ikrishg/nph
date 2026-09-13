//
//  BulkFileClaimView.swift
//  NPH
//

import SwiftUI
import SwiftData

struct BulkFileClaimView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let instances: [ClassInstance]
    var onDone: () -> Void = {}

    @State private var type: ClaimType = .extracurricular
    @State private var status: ClaimStatus = .planned
    @State private var note = ""
    @State private var saveFailed = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("\(instances.count) class\(instances.count == 1 ? "" : "es")")
                        .foregroundStyle(.secondary)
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
                    TextField("Note (optional)", text: $note, axis: .vertical)
                        .lineLimit(3...6)
                }
                if saveFailed {
                    Section {
                        Text("Couldn’t save. Try again.")
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("File claims")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(instances.isEmpty)
                }
            }
        }
    }

    private func save() {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        for instance in instances {
            if instance.status != .absent {
                AttendanceMarking.mark(instance, status: .absent, in: modelContext)
            }
            if let existing = instance.claim {
                existing.type = type
                existing.status = status
                existing.note = trimmed
                if existing.filedOn == nil { existing.filedOn = .now }
            } else {
                let claim = Claim(
                    type: type,
                    status: status,
                    filedOn: .now,
                    note: trimmed,
                    classInstance: instance
                )
                modelContext.insert(claim)
                instance.claim = claim
            }
        }
        do {
            try modelContext.save()
            onDone()
            dismiss()
        } catch {
            saveFailed = true
        }
    }
}
