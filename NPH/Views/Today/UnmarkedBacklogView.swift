//
//  UnmarkedBacklogView.swift
//  NPH
//

import SwiftUI
import SwiftData

struct UnmarkedBacklogView: View {
    @Environment(\.modelContext) private var modelContext
    let semester: Semester
    var onChanged: () -> Void = {}

    @State private var claimTarget: ClassInstance?
    @State private var isSelecting = false
    @State private var selectedIDs: Set<PersistentIdentifier> = []
    @State private var showBulkClaim = false
    @State private var confirmBulkDelete = false
    @State private var refreshTick = 0
    @State private var confirmClaimRemoval = false
    @State private var pendingMarkInstance: ClassInstance?
    @State private var pendingMarkStatus: AttendanceStatus?
    @State private var confirmBulkClaimRemoval = false
    @State private var pendingBulkStatus: AttendanceStatus?
    @State private var bulkClaimsRemovalCount = 0

    private var calendar: Calendar { .current }

    private func fetchUnmarked() -> [ClassInstance] {
        let _ = refreshTick
        let now = Date.now
        return semester.subjectList
            .flatMap(\.classList)
            .filter { $0.origin != .summary && $0.status == .unmarked && $0.start <= now }
            .sorted { $0.start < $1.start }
    }

    private var unmarkedByDay: [(day: Date, instances: [ClassInstance])] {
        let unmarked = fetchUnmarked()
        let grouped = Dictionary(grouping: unmarked) { calendar.startOfDay(for: $0.start) }
        return grouped.keys.sorted(by: >).map { day in
            (day, grouped[day]!.sorted { $0.start < $1.start })
        }
    }

    private var allUnmarked: [ClassInstance] {
        unmarkedByDay.flatMap(\.instances)
    }

    private var selectedInstances: [ClassInstance] {
        allUnmarked.filter { selectedIDs.contains($0.persistentModelID) }
    }

    var body: some View {
        let unmarked = allUnmarked
        List {
            ForEach(unmarkedByDay, id: \.day) { section in
                Section {
                    ForEach(section.instances) { instance in
                        backlogRow(instance: instance)
                    }
                } header: {
                    Text(section.day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                }
            }
        }
        .navigationTitle("Unmarked classes")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if isSelecting {
                    Button("Done") { exitSelection() }
                } else {
                    Menu {
                        Button("Select") {
                            isSelecting = true
                        }
                        Button("Select all") {
                            isSelecting = true
                            selectedIDs = Set(unmarked.map(\.persistentModelID))
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Options")
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isSelecting {
                BulkSelectionBar(
                    selectedCount: selectedIDs.count,
                    onMarkPresent: { startBulkMark(status: .present) },
                    onMarkAbsent: { startBulkMark(status: .absent) },
                    onFileClaims: { showBulkClaim = true },
                    onDelete: { confirmBulkDelete = true }
                )
            }
        }
        .sheet(item: $claimTarget) { instance in
            FileClaimView(instance: instance)
                .onDisappear { bump() }
        }
        .sheet(isPresented: $showBulkClaim) {
            BulkFileClaimView(instances: selectedInstances) {
                exitSelection()
                bump()
            }
        }
        .confirmationDialog(
            "Delete \(selectedIDs.count) class\(selectedIDs.count == 1 ? "" : "es")?",
            isPresented: $confirmBulkDelete,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                _ = ClassDeletion.delete(selectedInstances, in: modelContext)
                rescheduleNotifications()
                exitSelection()
                bump()
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Remove \(bulkClaimsRemovalCount) claim\(bulkClaimsRemovalCount == 1 ? "" : "s")?",
            isPresented: $confirmBulkClaimRemoval,
            titleVisibility: .visible
        ) {
            Button("Remove claims", role: .destructive) {
                if let pendingBulkStatus {
                    finishBulkMark(status: pendingBulkStatus)
                }
                pendingBulkStatus = nil
            }
            Button("Cancel", role: .cancel) {
                pendingBulkStatus = nil
            }
        }
        .confirmationDialog(
            pendingMarkStatus == .present ? "Mark present" : "Mark absent",
            isPresented: $confirmClaimRemoval,
            titleVisibility: .visible
        ) {
            Button(pendingMarkStatus == .present ? "Mark present" : "Continue", role: .destructive) {
                if let pendingMarkInstance, let pendingMarkStatus {
                    AttendanceMarking.mark(pendingMarkInstance, status: pendingMarkStatus, in: modelContext)
                    bump()
                }
                pendingMarkInstance = nil
                pendingMarkStatus = nil
            }
            Button("Cancel", role: .cancel) {
                pendingMarkInstance = nil
                pendingMarkStatus = nil
            }
        } message: {
            if pendingMarkStatus == .present {
                Text("Marking present removes this claim.")
            }
        }
        .overlay {
            if unmarked.isEmpty {
                ContentUnavailableView(
                    "All caught up",
                    systemImage: "checkmark.circle",
                    description: Text("No past classes waiting to be marked.")
                )
            }
        }
    }

    @ViewBuilder
    private func backlogRow(instance: ClassInstance) -> some View {
        let code = instance.subject?.displayCode ?? "Class"
        let timeLabel = ClassTimeFormat.dayAndTime(instance.start)
        let selected = selectedIDs.contains(instance.persistentModelID)

        HStack {
            if isSelecting {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading) {
                Text(code)
                Text(timeLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !isSelecting {
                AttendanceQuickMarkButtons(
                    onPresent: { attemptMark(instance, status: .present) },
                    onAbsent: { attemptMark(instance, status: .absent) },
                    contextLabel: "\(code), \(timeLabel)"
                )
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if isSelecting { toggle(instance) }
        }
        .accessibilityElement(children: isSelecting ? .combine : .contain)
        .accessibilityAddTraits(isSelecting ? [.isButton] : [])
        .accessibilityAddTraits(isSelecting && selected ? .isSelected : [])
        .accessibilityLabel("\(code), \(timeLabel)")
        .accessibilityHint(isSelecting ? "Double tap to select" : "")
        .attendanceSwipe(
            instance: instance,
            onClaim: isSelecting ? nil : { claimTarget = instance },
            onDelete: isSelecting ? nil : {
                let result = ClassDeletion.delete([instance], in: modelContext)
                if result.deleted > 0 {
                    rescheduleNotifications()
                }
                bump()
            },
            onChanged: { bump() }
        )
    }

    private func attemptMark(_ instance: ClassInstance, status: AttendanceStatus) {
        if AttendanceMarking.claimWouldBeRemoved(instance, newStatus: status) {
            pendingMarkInstance = instance
            pendingMarkStatus = status
            confirmClaimRemoval = true
        } else {
            AttendanceMarking.mark(instance, status: status, in: modelContext)
            bump()
        }
    }

    private func toggle(_ instance: ClassInstance) {
        let id = instance.persistentModelID
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    private func exitSelection() {
        isSelecting = false
        selectedIDs = []
    }

    private func startBulkMark(status: AttendanceStatus) {
        let instances = selectedInstances
        guard !instances.isEmpty else { return }
        let removals = instances.filter { AttendanceMarking.claimWouldBeRemoved($0, newStatus: status) }
        if removals.isEmpty {
            finishBulkMark(status: status)
        } else {
            pendingBulkStatus = status
            bulkClaimsRemovalCount = removals.count
            confirmBulkClaimRemoval = true
        }
    }

    private func finishBulkMark(status: AttendanceStatus) {
        AttendanceMarking.markAll(selectedInstances, status: status, in: modelContext)
        exitSelection()
        bump()
    }

    private func bump() {
        refreshTick += 1
        onChanged()
    }

    private func rescheduleNotifications() {
        NotificationScheduler.shared.reschedule(in: modelContext)
    }
}
