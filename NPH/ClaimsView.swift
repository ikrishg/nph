//
//  ClaimsView.swift
//  NPH
//

import SwiftUI
import SwiftData

/// One list row: a single claim, or several continuous claims with the same event name + status.
struct ClaimGroup: Identifiable {
    var id: String
    var claims: [Claim]

    var primary: Claim { claims[0] }
    var eventName: String {
        primary.note.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    var status: ClaimStatus { primary.status }
    var type: ClaimType { primary.type }

    var starts: [Date] {
        claims.compactMap(\.classInstance?.start).sorted()
    }
}

struct ClaimsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Semester.number) private var semesters: [Semester]
    @Query private var allClaims: [Claim]

    @AppStorage(SemesterSelection.storageKey) private var selectedSemesterNumber = 0
    @State private var filter: ClaimStatus? = nil
    @State private var showCreateSemester = false
    @State private var attention: [ClaimGroup] = []
    @State private var recent: [ClaimGroup] = []
    @State private var editingInstance: ClassInstance?

    private let attentionDays = 5

    private var selectedSemester: Semester? {
        SemesterSelection.resolveStored(from: semesters, storedNumber: selectedSemesterNumber)
    }

    private func syncSemesterSelection() {
        _ = SemesterSelection.syncStoredNumber(&selectedSemesterNumber, semesters: semesters)
    }

    private var semesterClaims: [Claim] {
        guard let semester = selectedSemester else { return [] }
        let semesterID = semester.persistentModelID
        return allClaims.filter { claim in
            claim.classInstance?.subject?.semester?.persistentModelID == semesterID
        }
    }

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
            .toolbar {
                if !semesters.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        SemesterSwitcherMenu(
                            semesters: semesters,
                            selectedSemesterNumber: $selectedSemesterNumber,
                            onSelected: { refresh() },
                            onNewSemester: { showCreateSemester = true }
                        )
                    }
                }
            }
            .sheet(isPresented: $showCreateSemester) {
                OnboardingWizardView()
            }
            .sheet(item: $editingInstance) { instance in
                FileClaimView(instance: instance)
                    .onDisappear { refresh() }
            }
            .onAppear {
                syncSemesterSelection()
                refresh()
            }
            .onChange(of: selectedSemesterNumber) { _, _ in refresh() }
            .onChange(of: allClaims.count) { _, _ in refresh() }
            .onChange(of: semesters.count) { _, _ in
                syncSemesterSelection()
                refresh()
            }
            .onChange(of: filter) { _, _ in refresh() }
        }
    }

    @ViewBuilder
    private var claimsContent: some View {
        VStack(spacing: 0) {
            Picker("Status", selection: $filter) {
                Text(segmentTitle("All", count: count(for: nil), active: filter == nil))
                    .tag(ClaimStatus?.none)
                Text(segmentTitle("Planned", count: count(for: .planned), active: filter == .planned))
                    .tag(ClaimStatus?.some(.planned))
                Text(segmentTitle("Submitted", count: count(for: .submitted), active: filter == .submitted))
                    .tag(ClaimStatus?.some(.submitted))
                Text(segmentTitle("Credited", count: count(for: .credited), active: filter == .credited))
                    .tag(ClaimStatus?.some(.credited))
                Text(segmentTitle("Rejected", count: count(for: .rejected), active: filter == .rejected))
                    .tag(ClaimStatus?.some(.rejected))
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
                            ForEach(attention) { group in
                                claimGroupButton(group)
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
                            ForEach(recent) { group in
                                claimGroupButton(group)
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

    private func claimGroupButton(_ group: ClaimGroup) -> some View {
        Button {
            if let instance = group.primary.classInstance {
                editingInstance = instance
            }
        } label: {
            ClaimGroupRow(group: group)
        }
        .buttonStyle(.plain)
        .listRowBackground(ClaimDisplayColor.forStatus(group.status).opacity(0.12))
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                delete(group)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func count(for status: ClaimStatus?) -> Int {
        let scoped = semesterClaims
        guard let status else { return scoped.count }
        return scoped.filter { $0.status == status }.count
    }

    private func segmentTitle(_ name: String, count: Int, active: Bool) -> String {
        active ? "\(name) \(count)" : name
    }

    private func refresh() {
        var filtered = semesterClaims
        if let filter {
            filtered = filtered.filter { $0.status == filter }
        }

        let groups = Self.groupedContinuousClaims(filtered)
        let cutoff = Calendar.current.date(byAdding: .day, value: -attentionDays, to: .now) ?? .now

        let needsAttention = groups.filter { group in
            guard group.status == .planned else { return false }
            let anchor = group.starts.first ?? group.primary.filedOn ?? .distantFuture
            return anchor < cutoff
        }

        let attentionIDs = Set(needsAttention.flatMap(\.claims).map(\.persistentModelID))
        attention = needsAttention
        recent = groups.filter { group in
            !group.claims.contains { attentionIDs.contains($0.persistentModelID) }
        }
    }

    /// Merge claims that share event name + status + type and sit within 24h of each other.
    static func groupedContinuousClaims(_ claims: [Claim]) -> [ClaimGroup] {
        let sorted = claims.sorted {
            ($0.classInstance?.start ?? .distantPast) > ($1.classInstance?.start ?? .distantPast)
        }
        // Build ascending for continuity checks, then reverse groups for newest-first UI.
        let ascending = sorted.reversed()
        var runs: [[Claim]] = []
        for claim in ascending {
            let event = claim.note.trimmingCharacters(in: .whitespacesAndNewlines)
            if event.isEmpty || runs.isEmpty {
                runs.append([claim])
                continue
            }
            var lastRun = runs[runs.count - 1]
            let last = lastRun[lastRun.count - 1]
            let lastEvent = last.note.trimmingCharacters(in: .whitespacesAndNewlines)
            let lastEnd = last.classInstance?.end ?? last.classInstance?.start ?? .distantPast
            let nextStart = claim.classInstance?.start ?? .distantFuture
            let continuous = lastEvent == event
                && last.status == claim.status
                && last.type == claim.type
                && !lastEvent.isEmpty
                && nextStart.timeIntervalSince(lastEnd) <= 24 * 60 * 60
            if continuous {
                lastRun.append(claim)
                runs[runs.count - 1] = lastRun
            } else {
                runs.append([claim])
            }
        }
        return runs.reversed().map { run in
            let id = run.map { String(describing: $0.persistentModelID) }.joined(separator: "|")
            return ClaimGroup(id: id, claims: run)
        }
    }

    private func delete(_ group: ClaimGroup) {
        for claim in group.claims {
            if let instance = claim.classInstance {
                instance.claim = nil
            }
            modelContext.delete(claim)
        }
        try? modelContext.save()
        refresh()
    }
}

struct ClaimGroupRow: View {
    let group: ClaimGroup

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.headline)
                Spacer()
                Text(group.status.displayName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ClaimDisplayColor.forStatus(group.status))
            }
            Text(group.type.displayName)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let subjects = subjectLine {
                Text(subjects)
                    .font(.subheadline)
            }
            if let range = dateRangeLine {
                Text(range)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .environment(\.locale, Locale(identifier: "en_GB"))
            }
            if group.claims.count > 1 {
                Text("\(group.claims.count) hours")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens claim")
    }

    private var title: String {
        let name = group.eventName
        return name.isEmpty ? group.type.displayName : name
    }

    private var subjectLine: String? {
        let codes = group.claims.compactMap { $0.classInstance?.subject?.displayCode }
        var seen = Set<String>()
        let unique = codes.filter { seen.insert($0).inserted }
        guard !unique.isEmpty else { return nil }
        return unique.joined(separator: ", ")
    }

    private var dateRangeLine: String? {
        let starts = group.starts
        guard let first = starts.first else { return nil }
        let formatter = Date.FormatStyle()
            .weekday()
            .month()
            .day()
            .hour(.defaultDigits(amPM: .omitted))
            .minute()
            .locale(Locale(identifier: "en_GB"))
        if starts.count == 1, let only = starts.first {
            return only.formatted(formatter)
        }
        guard let last = starts.last else { return first.formatted(formatter) }
        if Calendar.current.isDate(first, inSameDayAs: last) {
            let day = first.formatted(.dateTime.weekday().month().day().locale(Locale(identifier: "en_GB")))
            let t0 = first.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
            let t1 = last.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
            return "\(day) \(t0)–\(t1)"
        }
        return "\(first.formatted(formatter)) – \(last.formatted(formatter))"
    }
}

#Preview {
    ClaimsView()
        .previewContainer()
}
