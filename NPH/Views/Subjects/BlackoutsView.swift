//
//  BlackoutsView.swift
//  NPH
//

import SwiftUI
import SwiftData

struct BlackoutsView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var semester: Semester

    @State private var showForm = false
    @State private var pendingCancel: Blackout?
    @State private var editingBlackout: Blackout?
    @State private var rangeStart = Date()
    @State private var rangeEnd = Date()
    @State private var note = ""

    private var sortedBlackouts: [Blackout] {
        semester.blackoutList.sorted { $0.startDate < $1.startDate }
    }

    private var formTitle: String {
        editingBlackout == nil ? "Add Blackout" : "Edit Blackout"
    }

    var body: some View {
        List {
            Section {
                if sortedBlackouts.isEmpty {
                    Text("No blackouts")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(sortedBlackouts) { blackout in
                        Button {
                            beginEditing(blackout)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(blackout.note.isEmpty ? "Blackout" : blackout.note)
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text(rangeLabel(blackout))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                pendingCancel = blackout
                            } label: {
                                Label("Cancel", systemImage: "trash")
                            }
                        }
                        .contextMenu {
                            Button("Edit") { beginEditing(blackout) }
                            Button("Cancel blackout", role: .destructive) {
                                pendingCancel = blackout
                            }
                        }
                    }
                    .onDelete { offsets in
                        // Confirm once for the first targeted blackout; the
                        // rest are cancelled together after confirmation.
                        if let first = offsets.min().map({ sortedBlackouts[$0] }) {
                            pendingCancel = first
                        }
                    }
                }
            } footer: {
                Text("Date ranges skip timetable generation. Cancel or edit to change coverage; unmarked generated classes adjust on save.")
            }
        }
        .confirmationDialog(
            "Cancel this blackout?",
            isPresented: Binding(
                get: { pendingCancel != nil },
                set: { if !$0 { pendingCancel = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Cancel Blackout", role: .destructive) {
                if let pendingCancel { cancel(pendingCancel) }
                pendingCancel = nil
            }
            Button("Keep Blackout", role: .cancel) { pendingCancel = nil }
        } message: {
            Text("Timetable classes will be regenerated for the uncovered dates.")
        }
        .navigationTitle("Blackouts")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add", systemImage: "plus") { beginAdd() }
            }
        }
        .sheet(isPresented: $showForm) {
            NavigationStack {
                Form {
                    Section {
                        DatePicker("Starts", selection: $rangeStart, displayedComponents: .date)
                        DatePicker(
                            "Ends",
                            selection: $rangeEnd,
                            in: rangeStart...,
                            displayedComponents: .date
                        )
                        TextField("Note", text: $note)
                    } footer: {
                        if rangeOverlapsExisting {
                            Text("This range overlaps another blackout.")
                                .foregroundStyle(.red)
                        }
                    }
                }
                .navigationTitle(formTitle)
                .interactiveDismissDisabled(isFormDirty)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { closeForm() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(editingBlackout == nil ? "Add" : "Save") { saveForm() }
                            .disabled(
                                rangeEnd < rangeStart
                                    || rangeOverlapsExisting
                                    || note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            )
                    }
                }
                .onAppear {
                    resetFormIfAdding()
                }
                .onChange(of: rangeStart) { _, newStart in
                    if rangeEnd < newStart {
                        rangeEnd = newStart
                    }
                }
            }
        }
    }

    private var isFormDirty: Bool {
        if let editingBlackout {
            let calendar = Calendar.current
            return calendar.startOfDay(for: rangeStart) != calendar.startOfDay(for: editingBlackout.startDate)
                || calendar.startOfDay(for: rangeEnd) != calendar.startOfDay(for: editingBlackout.endDate)
                || note != editingBlackout.note
        }
        return !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Inclusive day-range overlap with another blackout (excluding the one being edited).
    private var rangeOverlapsExisting: Bool {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: rangeStart)
        let end = calendar.startOfDay(for: rangeEnd)
        return semester.blackoutList.contains { other in
            guard other.persistentModelID != editingBlackout?.persistentModelID else { return false }
            let otherStart = calendar.startOfDay(for: other.startDate)
            let otherEnd = calendar.startOfDay(for: other.endDate)
            return start <= otherEnd && otherStart <= end
        }
    }

    private func rangeLabel(_ blackout: Blackout) -> String {
        let start = blackout.startDate.formatted(.dateTime.month(.abbreviated).day())
        let end = blackout.endDate.formatted(.dateTime.month(.abbreviated).day())
        if Calendar.current.isDate(blackout.startDate, inSameDayAs: blackout.endDate) {
            return start
        }
        return "\(start) – \(end)"
    }

    private func beginAdd() {
        editingBlackout = nil
        let today = Calendar.current.startOfDay(for: Date())
        rangeStart = today
        rangeEnd = today
        note = ""
        showForm = true
    }

    private func beginEditing(_ blackout: Blackout) {
        editingBlackout = blackout
        rangeStart = blackout.startDate
        rangeEnd = blackout.endDate
        note = blackout.note
        showForm = true
    }

    private func closeForm() {
        showForm = false
        editingBlackout = nil
    }

    private func resetFormIfAdding() {
        guard editingBlackout == nil else { return }
        let today = Calendar.current.startOfDay(for: Date())
        rangeStart = today
        rangeEnd = today
        note = ""
    }

    private func cancel(_ blackout: Blackout) {
        modelContext.delete(blackout)
        ModelContextSave.save(modelContext, operation: "BlackoutsView.cancel")
        ClassGenerator.regenerateAfterBlackoutChange(semester: semester, in: modelContext)
        rescheduleNotifications()
    }

    private func saveForm() {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: rangeStart)
        let end = calendar.startOfDay(for: rangeEnd)
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if let editingBlackout {
            let oldStart = calendar.startOfDay(for: editingBlackout.startDate)
            let oldEnd = calendar.startOfDay(for: editingBlackout.endDate)
            editingBlackout.startDate = start
            editingBlackout.endDate = end
            editingBlackout.note = trimmed
            deleteUnmarkedOnNewlyCoveredDays(
                oldStart: oldStart,
                oldEnd: oldEnd,
                newStart: start,
                newEnd: end
            )
        } else {
            let blackout = Blackout(
                startDate: start,
                endDate: end,
                note: trimmed,
                semester: semester
            )
            modelContext.insert(blackout)
            _ = ClassGenerator.deleteUnmarkedGenerated(
                in: semester,
                from: start,
                to: end,
                in: modelContext,
                futureOnly: true
            )
        }

        ModelContextSave.save(modelContext, operation: "BlackoutsView.save")
        ClassGenerator.regenerateAfterBlackoutChange(semester: semester, in: modelContext)
        rescheduleNotifications()
        closeForm()
    }

    private func deleteUnmarkedOnNewlyCoveredDays(
        oldStart: Date,
        oldEnd: Date,
        newStart: Date,
        newEnd: Date
    ) {
        let calendar = Calendar.current
        var day = newStart
        while day <= newEnd {
            let coveredBefore = day >= oldStart && day <= oldEnd
            if !coveredBefore {
                _ = ClassGenerator.deleteUnmarkedGenerated(
                    in: semester,
                    from: day,
                    to: day,
                    in: modelContext,
                    calendar: calendar,
                    futureOnly: true
                )
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
    }

    private func rescheduleNotifications() {
        NotificationScheduler.shared.reschedule(in: modelContext)
    }
}
