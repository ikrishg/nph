//
//  BulkPlanClaimView.swift
//  NPH
//

import SwiftUI
import SwiftData

struct BulkPlanClaimView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var allClaims: [Claim]

    let instances: [ClassInstance]
    var onDone: () -> Void = {}

    @State private var type: ClaimType = .extracurricular
    @State private var status: ClaimStatus = .planned
    @State private var note = ""
    @State private var saveFailed = false

    private var isDirty: Bool {
        type != .extracurricular || status != .planned
            || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var eventNameSuggestions: [String] {
        ClaimsView.recentEventNames(from: allClaims, limit: 5)
    }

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
                        Text("Placement").tag(ClaimType.cpcg)
                    }
                    Picker("Claim status", selection: $status) {
                        Text("Planned").tag(ClaimStatus.planned)
                        Text("Submitted").tag(ClaimStatus.submitted)
                        Text("Credited").tag(ClaimStatus.credited)
                        Text("Rejected").tag(ClaimStatus.rejected)
                    }
                    TextField("Event name", text: $note, axis: .vertical)
                        .lineLimit(3...6)
                    if !eventNameSuggestions.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(eventNameSuggestions, id: \.self) { suggestion in
                                    Button(suggestion) {
                                        note = suggestion
                                    }
                                    .buttonStyle(.bordered)
                                    .frame(minHeight: 44)
                                }
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
                    }
                }
                if saveFailed {
                    Section {
                        Text("Couldn’t save. Try again.")
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Plan claims")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(isDirty)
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
            AnalyticsEvents.claimPlanned(type: type, status: status)
            onDone()
            dismiss()
        } catch {
            saveFailed = true
        }
    }
}
