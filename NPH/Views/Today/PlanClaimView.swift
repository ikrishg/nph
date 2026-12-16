//
//  PlanClaimView.swift
//  NPH
//

import SwiftUI
import SwiftData

struct PlanClaimView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var allClaims: [Claim]

    private let instances: [ClassInstance]

    @State private var type: ClaimType = .extracurricular
    @State private var status: ClaimStatus = .planned
    @State private var note = ""
    @State private var saveFailed = false
    @State private var confirmRemoveGroup = false
    // Snapshot of values as loaded, for swipe-dismiss data-loss guard.
    @State private var loadedType: ClaimType = .extracurricular
    @State private var loadedStatus: ClaimStatus = .planned
    @State private var loadedNote = ""

    private var isDirty: Bool {
        type != loadedType || status != loadedStatus || note != loadedNote
    }

    init(instance: ClassInstance) {
        self.instances = [instance]
    }

    init(instances: [ClassInstance]) {
        self.instances = instances
    }

    private var primary: ClassInstance? {
        instances.first
    }

    private var isGroup: Bool { instances.count > 1 }

    private var isEditingExisting: Bool {
        instances.contains { $0.claim != nil }
    }

    private var eventNameSuggestions: [String] {
        ClaimsView.recentEventNames(from: allClaims, limit: 5)
    }

    var body: some View {
        NavigationStack {
            Form {
                if isGroup {
                    Section {
                        LabeledContent("Hours", value: "\(instances.count)")
                        if let range = groupDateRangeLine {
                            LabeledContent("When", value: range)
                        }
                    }
                } else {
                    Section {
                        if let subject = primary?.subject {
                            LabeledContent("Subject", value: subject.displayCode)
                        }
                        if let primary {
                            LabeledContent("Class") {
                                Text(ClassTimeFormat.dayAndTime(primary.start))
                            }
                        }
                    }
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
                } footer: {
                    Text("Marks absent. Credited claims count toward standing.")
                }

                if isEditingExisting {
                    Section {
                        Button("Remove claim", role: .destructive) {
                            confirmRemoveGroup = true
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
            .navigationTitle(navigationTitle)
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
            .interactiveDismissDisabled(isDirty)
            .confirmationDialog(
                removeDialogTitle,
                isPresented: $confirmRemoveGroup,
                titleVisibility: .visible
            ) {
                Button(removeDialogTitle, role: .destructive) {
                    removeClaims()
                }
                Button("Cancel", role: .cancel) {}
            }
            .onAppear {
                loadExistingValues()
            }
        }
    }

    private var removeDialogTitle: String {
        isGroup ? "Remove \(instances.count) claims?" : "Remove claim?"
    }

    private var navigationTitle: String {
        if isGroup {
            return isEditingExisting ? "Edit claims" : "Plan claims"
        }
        return isEditingExisting ? "Edit Claim" : "Plan Claim"
    }

    private var groupDateRangeLine: String? {
        let starts = instances.map(\.start).sorted()
        guard let first = starts.first, let last = starts.last else { return nil }
        if starts.count == 1 {
            return ClassTimeFormat.dayAndTime(first)
        }
        if Calendar.current.isDate(first, inSameDayAs: last) {
            let day = ClassTimeFormat.day(first)
            let lastEnd = instances.map(\.end).max() ?? last
            return "\(day) \(ClassTimeFormat.range(start: first, end: lastEnd))"
        }
        return "\(ClassTimeFormat.dayAndTime(first)) – \(ClassTimeFormat.dayAndTime(last))"
    }

    private func loadExistingValues() {
        if let existing = primary?.claim {
            type = existing.type
            status = existing.status
            note = existing.note
        }
        loadedType = type
        loadedStatus = status
        loadedNote = note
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
            saveFailed = false
            AnalyticsEvents.claimPlanned(type: type, status: status)
            dismiss()
        } catch {
            saveFailed = true
        }
    }

    private func removeClaims() {
        for instance in instances {
            if let existing = instance.claim {
                instance.claim = nil
                modelContext.delete(existing)
            }
        }
        do {
            try modelContext.save()
            saveFailed = false
            dismiss()
        } catch {
            saveFailed = true
        }
    }
}
