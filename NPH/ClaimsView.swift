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

    var instances: [ClassInstance] {
        claims.compactMap(\.classInstance)
    }
}

struct ClaimsView: View {
    /// Jump action for the empty state (tab switch owned by ContentView).
    var onGoToToday: (() -> Void)? = nil

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Semester.number) private var semesters: [Semester]
    @Query private var allClaims: [Claim]

    @AppStorage(SemesterSelection.storageKey) private var selectedSemesterNumber = 0
    @AppStorage(SemesterSelection.storageUUIDKey) private var selectedSemesterUUID = ""
    @State private var filter: ClaimStatus? = nil
    @State private var showCreateSemester = false
    @State private var attention: [ClaimGroup] = []
    @State private var recent: [ClaimGroup] = []
    @State private var editingInstances: [ClassInstance]?
    @State private var groupPendingDelete: ClaimGroup?
    @State private var groupPendingReject: ClaimGroup?

    private let attentionDays = 5

    private var selectedSemester: Semester? {
        SemesterSelection.resolveStored(from: semesters, storedNumber: selectedSemesterNumber, storedUUIDString: selectedSemesterUUID)
    }

    private func syncSemesterSelection() {
        _ = SemesterSelection.syncStoredSelection(storedNumber: &selectedSemesterNumber, storedUUIDString: &selectedSemesterUUID, semesters: semesters)
    }

    private var semesterClaims: [Claim] {
        guard let semester = selectedSemester else { return [] }
        let semesterID = semester.persistentModelID
        return allClaims.filter { claim in
            claim.classInstance?.subject?.semester?.persistentModelID == semesterID
        }
    }

    private var isFilterEmpty: Bool {
        filter != nil && attention.isEmpty && recent.isEmpty && !semesterClaims.isEmpty
    }

    private var hasNoClaimsAtAll: Bool {
        semesterClaims.isEmpty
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
                            selectedSemesterUUID: $selectedSemesterUUID,
                            onSelected: { refresh() },
                            onNewSemester: { showCreateSemester = true }
                        )
                    }
                }
            }
            .sheet(isPresented: editingSheetPresented) {
                if let instances = editingInstances {
                    Group {
                        if instances.count == 1, let only = instances.first {
                            PlanClaimView(instance: only)
                        } else {
                            PlanClaimView(instances: instances)
                        }
                    }
                    .onDisappear { refresh() }
                }
            }
            .sheet(isPresented: $showCreateSemester) {
                OnboardingWizardView()
            }
            .confirmationDialog(
                "Mark \(groupPendingReject?.claims.count ?? 0) claim(s) rejected?",
                isPresented: Binding(
                    get: { groupPendingReject != nil },
                    set: { if !$0 { groupPendingReject = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Mark Rejected", role: .destructive) {
                    if let groupPendingReject {
                        setStatus(groupPendingReject, to: .rejected)
                    }
                    groupPendingReject = nil
                }
                Button("Cancel", role: .cancel) { groupPendingReject = nil }
            } message: {
                Text("Rejected claims no longer count toward standing.")
            }
            .confirmationDialog(
                deleteDialogTitle,
                isPresented: deleteDialogPresented,
                titleVisibility: .visible
            ) {
                if let group = groupPendingDelete {
                    Button("Remove \(group.claims.count) claims", role: .destructive) {
                        delete(group)
                        groupPendingDelete = nil
                    }
                }
                Button("Cancel", role: .cancel) {
                    groupPendingDelete = nil
                }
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

    private var editingSheetPresented: Binding<Bool> {
        Binding(
            get: { editingInstances != nil },
            set: { if !$0 { editingInstances = nil } }
        )
    }

    private var deleteDialogPresented: Binding<Bool> {
        Binding(
            get: { groupPendingDelete != nil },
            set: { if !$0 { groupPendingDelete = nil } }
        )
    }

    private var deleteDialogTitle: String {
        if let group = groupPendingDelete {
            return "Remove \(group.claims.count) claims?"
        }
        return "Remove claims?"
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

            if hasNoClaimsAtAll {
                ContentUnavailableView {
                    Label("No Claims", systemImage: "paperclip")
                } description: {
                    Text("Plan a claim from a class on Today.")
                } actions: {
                    if let onGoToToday {
                        Button("Go to Today", action: onGoToToday)
                    }
                }
            } else if isFilterEmpty, let filter {
                ContentUnavailableView {
                    Label("No \(filter.displayName) claims", systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text("No claims match this filter.")
                } actions: {
                    Button("Show all") { self.filter = nil }
                }
            } else if attention.isEmpty && recent.isEmpty {
                ContentUnavailableView {
                    Label("No Claims", systemImage: "paperclip")
                } description: {
                    Text("Plan a claim from a class on Today.")
                } actions: {
                    if let onGoToToday {
                        Button("Go to Today", action: onGoToToday)
                    }
                }
            } else {
                List {
                    if !attention.isEmpty {
                        Section {
                            ForEach(attention) { group in
                                claimGroupRow(group)
                            }
                        } header: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Needs attention")
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text("Planned more than 5 days ago")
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
                                claimGroupRow(group)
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

    private func claimGroupRow(_ group: ClaimGroup) -> some View {
        Button {
            let instances = group.instances
            guard !instances.isEmpty else { return }
            editingInstances = instances
        } label: {
            ClaimGroupRow(group: group)
        }
        .buttonStyle(.plain)
        .listRowBackground(ClaimDisplayColor.forStatus(group.status).opacity(0.12))
        .contextMenu {
            statusContextMenu(for: group)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if let next = leadingSwipeStatus(for: group.status) {
                Button {
                    setStatus(group, to: next)
                } label: {
                    Label(next.displayName, systemImage: "arrow.right.circle")
                }
                .tint(ClaimDisplayColor.forStatus(next))
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                groupPendingDelete = group
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private func statusContextMenu(for group: ClaimGroup) -> some View {
        if group.status == .planned {
            Button("Mark submitted") { setStatus(group, to: .submitted) }
        }
        if group.status == .submitted {
            Button("Mark credited") { setStatus(group, to: .credited) }
        }
        if group.status != .rejected {
            Button("Mark rejected", role: .destructive) { groupPendingReject = group }
        }
        if group.status == .rejected {
            Button("Mark planned") { setStatus(group, to: .planned) }
        }
    }

    private func leadingSwipeStatus(for status: ClaimStatus) -> ClaimStatus? {
        switch status {
        case .planned: return .submitted
        case .submitted: return .credited
        case .credited, .rejected: return nil
        }
    }

    private func setStatus(_ group: ClaimGroup, to newStatus: ClaimStatus) {
        for claim in group.claims {
            claim.status = newStatus
        }
        if ModelContextSave.save(modelContext, operation: "ClaimsView.setStatus") {
            refresh()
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
            // A freshly planned claim on an old class is not overdue: anchor on
            // the earliest filing in the group, falling back to the class date
            // only if nothing in the group was ever filed.
            let anchor = group.claims.compactMap(\.filedOn).min()
                ?? group.starts.first
                ?? .distantFuture
            return anchor < cutoff
        }

        let attentionIDs = Set(needsAttention.flatMap(\.claims).map(\.persistentModelID))
        attention = needsAttention
        recent = groups.filter { group in
            !group.claims.contains { attentionIDs.contains($0.persistentModelID) }
        }
    }

    // MARK: - Grouping & event names

    static func normalizedEventName(_ note: String) -> String {
        note.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace)
            .map { String($0).lowercased() }
            .joined(separator: " ")
    }

    static func recentEventNames(from claims: [Claim], limit: Int = 5) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        let sorted = claims.sorted {
            ($0.classInstance?.start ?? $0.filedOn ?? .distantPast)
                > ($1.classInstance?.start ?? $1.filedOn ?? .distantPast)
        }
        for claim in sorted {
            let display = claim.note.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !display.isEmpty else { continue }
            let key = normalizedEventName(display)
            guard seen.insert(key).inserted else { continue }
            result.append(display)
            if result.count >= limit { break }
        }
        return result
    }

    /// Merge claims that share event name + status + type and sit within 24h of each other.
    static func groupedContinuousClaims(_ claims: [Claim]) -> [ClaimGroup] {
        let sorted = claims.sorted {
            ($0.classInstance?.start ?? .distantPast) > ($1.classInstance?.start ?? .distantPast)
        }
        let ascending = sorted.reversed()
        var runs: [[Claim]] = []
        for claim in ascending {
            let eventKey = normalizedEventName(claim.note)
            if eventKey.isEmpty || runs.isEmpty {
                runs.append([claim])
                continue
            }
            var lastRun = runs[runs.count - 1]
            let last = lastRun[lastRun.count - 1]
            let lastEventKey = normalizedEventName(last.note)
            let lastEnd = last.classInstance?.end ?? last.classInstance?.start ?? .distantPast
            let nextStart = claim.classInstance?.start ?? .distantFuture
            let continuous = lastEventKey == eventKey
                && last.status == claim.status
                && last.type == claim.type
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
        if ModelContextSave.save(modelContext, operation: "ClaimsView.delete") {
            refresh()
        }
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
                    .foregroundStyle(ClaimDisplayColor.textColor(for: group.status))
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
        let instances = group.claims.compactMap(\.classInstance)
        let starts = instances.map(\.start).sorted()
        guard let first = starts.first else { return nil }
        if starts.count == 1, let only = instances.first {
            return ClassTimeFormat.dayAndTime(only.start)
        }
        guard let lastStart = starts.last else { return ClassTimeFormat.dayAndTime(first) }
        let lastEnd = instances.map(\.end).max() ?? lastStart
        if Calendar.current.isDate(first, inSameDayAs: lastStart) {
            let day = ClassTimeFormat.day(first)
            return "\(day) \(ClassTimeFormat.range(start: first, end: lastEnd))"
        }
        return "\(ClassTimeFormat.dayAndTime(first)) – \(ClassTimeFormat.dayAndTime(lastStart))"
    }
}

#Preview {
    ClaimsView()
        .previewContainer()
}
