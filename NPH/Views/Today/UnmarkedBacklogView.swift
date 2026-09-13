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

    private var unmarked: [ClassInstance] {
        let _ = refreshTick
        let now = Date.now
        return semester.subjectList
            .flatMap(\.classList)
            .filter { $0.status == .unmarked && $0.start <= now }
            .sorted { $0.start < $1.start }
    }

    private var selectedInstances: [ClassInstance] {
        unmarked.filter { selectedIDs.contains($0.persistentModelID) }
    }

    var body: some View {
        List {
            ForEach(unmarked) { instance in
                HStack {
                    if isSelecting {
                        Image(systemName: selectedIDs.contains(instance.persistentModelID) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selectedIDs.contains(instance.persistentModelID) ? Color.accentColor : .secondary)
                    }
                    VStack(alignment: .leading) {
                        Text(instance.subject?.displayCode ?? "Class")
                        Text(instance.start, format: .dateTime.weekday().month().day().hour(.defaultDigits(amPM: .omitted)).minute())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .environment(\.locale, Locale(identifier: "en_GB"))
                    }
                    Spacer()
                    if !isSelecting {
                        Button("Present") {
                            AttendanceMarking.mark(instance, status: .present, in: modelContext)
                            bump()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        Button("Absent") {
                            AttendanceMarking.mark(instance, status: .absent, in: modelContext)
                            bump()
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if isSelecting { toggle(instance) }
                }
                .attendanceSwipe(
                    instance: instance,
                    onClaim: isSelecting ? nil : { claimTarget = instance },
                    onDelete: isSelecting ? nil : {
                        modelContext.delete(instance)
                        try? modelContext.save()
                        rescheduleNotifications()
                        bump()
                    },
                    onChanged: { bump() }
                )
            }
        }
        .navigationTitle("Unmarked classes")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(isSelecting ? "Done selecting" : "Select") {
                        if isSelecting {
                            exitSelection()
                        } else {
                            isSelecting = true
                        }
                    }
                    Button("Select all") {
                        isSelecting = true
                        selectedIDs = Set(unmarked.map(\.persistentModelID))
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
            if isSelecting {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("File claims") { showBulkClaim = true }
                        .disabled(selectedIDs.isEmpty)
                    Spacer()
                    Button("Delete", role: .destructive) { confirmBulkDelete = true }
                        .disabled(selectedIDs.isEmpty)
                }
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
                for instance in selectedInstances {
                    modelContext.delete(instance)
                }
                try? modelContext.save()
                rescheduleNotifications()
                exitSelection()
                bump()
            }
            Button("Cancel", role: .cancel) {}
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

    private func bump() {
        refreshTick += 1
        onChanged()
    }

    private func rescheduleNotifications() {
        let all = (try? modelContext.fetch(FetchDescriptor<ClassInstance>())) ?? []
        NotificationScheduler.shared.reschedule(classes: all)
    }
}
