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
    @State private var attention: [Claim] = []
    @State private var recent: [Claim] = []
    @State private var editingInstance: ClassInstance?

    private let attentionDays = 5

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

            if attention.isEmpty && recent.isEmpty {
                ContentUnavailableView(
                    "No Claims",
                    systemImage: "paperclip",
                    description: Text("File a claim from a class on Today.")
                )
            } else {
                List {
                    if !attention.isEmpty {
                        Section {
                            ForEach(attention) { claim in
                                claimButton(claim)
                            }
                        } header: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Needs attention")
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text("Following claims need to be submitted urgently:")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .textCase(nil)
                            .padding(.bottom, 4)
                        }
                    }

                    if !recent.isEmpty {
                        Section {
                            ForEach(recent) { claim in
                                claimButton(claim)
                            }
                        } header: {
                            if !attention.isEmpty {
                                Text("All claims")
                            }
                        }
                    }
                }
            }
        }
    }

    private func claimButton(_ claim: Claim) -> some View {
        Button {
            if let instance = claim.classInstance {
                editingInstance = instance
            }
        } label: {
            ClaimRow(claim: claim)
        }
        .buttonStyle(.plain)
        .listRowBackground(ClaimDisplayColor.forStatus(claim.status).opacity(0.12))
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                delete(claim)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func refresh() {
        var filtered = allClaims
        if let filter {
            filtered = filtered.filter { $0.status == filter }
        }

        let cutoff = Calendar.current.date(byAdding: .day, value: -attentionDays, to: .now) ?? .now
        let needsAttention = filtered.filter { claim in
            guard claim.status == .planned else { return false }
            let anchor = claim.classInstance?.start ?? claim.filedOn ?? .distantFuture
            return anchor < cutoff
        }
        .sorted { lhs, rhs in
            (lhs.classInstance?.start ?? .distantPast) > (rhs.classInstance?.start ?? .distantPast)
        }

        let attentionIDs = Set(needsAttention.map(\.persistentModelID))
        attention = needsAttention
        recent = filtered
            .filter { !attentionIDs.contains($0.persistentModelID) }
            .sorted { lhs, rhs in
                (lhs.classInstance?.start ?? .distantPast) > (rhs.classInstance?.start ?? .distantPast)
            }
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
    @Bindable var claim: Claim

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(claim.type.rawValue.capitalized)
                    .font(.headline)
                Spacer()
                Text(claim.status.rawValue.capitalized)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ClaimDisplayColor.forStatus(claim.status))
            }
            if let subject = claim.classInstance?.subject?.displayCode {
                Text(subject)
                    .font(.subheadline)
            }
            if let start = claim.classInstance?.start {
                Text(start, format: .dateTime.weekday().month().day().hour(.defaultDigits(amPM: .omitted)).minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .environment(\.locale, Locale(identifier: "en_GB"))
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
