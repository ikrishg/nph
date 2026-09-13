//
//  ClaimsView.swift
//  NPH
//

import SwiftUI
import SwiftData

struct ClaimsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Semester.number) private var semesters: [Semester]
    @Query private var allClaims: [Claim]

    @State private var filter: ClaimStatus? = nil
    @State private var showCreateSemester = false
    @State private var grouped: [(String, [Claim])] = []
    @State private var editingInstance: ClassInstance?

    var body: some View {
        NavigationStack {
            Group {
                if semesters.isEmpty {
                    ContentUnavailableView {
                        Label("No Semester", systemImage: "calendar.badge.plus")
                    } description: {
                        Text("Create a semester to track claims.")
                    } actions: {
                        Button("Create semester") { showCreateSemester = true }
                    }
                } else {
                    claimsContent
                }
            }
            .navigationTitle("Claims")
            .sheet(isPresented: $showCreateSemester) {
                OnboardingWizardView()
            }
            .sheet(item: $editingInstance) { instance in
                FileClaimView(instance: instance)
                    .onDisappear { refresh() }
            }
            .onAppear { refresh() }
            .onChange(of: allClaims.count) { _, _ in refresh() }
            .onChange(of: filter) { _, _ in refresh() }
        }
    }

    @ViewBuilder
    private var claimsContent: some View {
        VStack(spacing: 0) {
            Picker("Status", selection: $filter) {
                Text("All").tag(ClaimStatus?.none)
                Text("Planned").tag(ClaimStatus?.some(.planned))
                Text("Submitted").tag(ClaimStatus?.some(.submitted))
                Text("Credited").tag(ClaimStatus?.some(.credited))
                Text("Rejected").tag(ClaimStatus?.some(.rejected))
            }
            .pickerStyle(.segmented)
            .padding()

            if grouped.isEmpty {
                ContentUnavailableView(
                    "No Claims",
                    systemImage: "paperclip",
                    description: Text("File a claim from a class on Today.")
                )
            } else {
                List {
                    ForEach(grouped, id: \.0) { subjectName, claims in
                        Section(subjectName) {
                            ForEach(claims) { claim in
                                Button {
                                    if let instance = claim.classInstance {
                                        editingInstance = instance
                                    }
                                } label: {
                                    ClaimRow(claim: claim) {
                                        refresh()
                                    }
                                }
                                .buttonStyle(.plain)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        delete(claim)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func refresh() {
        var filtered = allClaims
        if let filter {
            filtered = filtered.filter { $0.status == filter }
        }
        let dict = Dictionary(grouping: filtered) { claim in
            claim.classInstance?.subject?.name ?? "Unknown"
        }
        grouped = dict.keys.sorted().map { ($0, dict[$0]!.sorted { lhs, rhs in
            (lhs.classInstance?.start ?? .distantPast) > (rhs.classInstance?.start ?? .distantPast)
        }) }
    }

    private func delete(_ claim: Claim) {
        if let instance = claim.classInstance {
            instance.claim = nil
        }
        modelContext.delete(claim)
        try? modelContext.save()
        refresh()
    }
}

struct ClaimRow: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var claim: Claim
    var onChange: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(claim.type.rawValue.capitalized)
                    .font(.headline)
                Spacer()
                Text(claim.status.rawValue.capitalized)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let start = claim.classInstance?.start {
                Text(start, format: .dateTime.weekday().month().day().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !claim.note.isEmpty {
                Text(claim.note)
                    .font(.subheadline)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens claim")
    }
}

#Preview {
    ClaimsView()
        .previewContainer()
}
