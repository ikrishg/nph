//
//  BlackoutsView.swift
//  NPH
//

import SwiftUI
import SwiftData

struct BlackoutsView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var semester: Semester

    @State private var showAdd = false
    @State private var rangeStart = Date()
    @State private var rangeEnd = Date()
    @State private var note = ""

    private var sortedBlackouts: [Blackout] {
        semester.blackoutList.sorted { $0.startDate < $1.startDate }
    }

    var body: some View {
        List {
            Section {
                if sortedBlackouts.isEmpty {
                    Text("No blackouts")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(sortedBlackouts) { blackout in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(blackout.note.isEmpty ? "Blackout" : blackout.note)
                                .font(.headline)
                            Text(rangeLabel(blackout))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                cancel(blackout)
                            } label: {
                                Label("Cancel", systemImage: "trash")
                            }
                        }
                        .contextMenu {
                            Button("Cancel blackout", role: .destructive) {
                                cancel(blackout)
                            }
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            cancel(sortedBlackouts[index])
                        }
                    }
                }
            } footer: {
                Text("Holidays and exam weeks skip generation. Swipe or use Cancel to remove a blackout; classes refill from the timetable.")
            }
        }
        .navigationTitle("Blackouts")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add", systemImage: "plus") { showAdd = true }
            }
        }
        .sheet(isPresented: $showAdd) {
            NavigationStack {
                Form {
                    DatePicker("Starts", selection: $rangeStart, displayedComponents: .date)
                    DatePicker("Ends", selection: $rangeEnd, displayedComponents: .date)
                    TextField("Note", text: $note)
                }
                .navigationTitle("Add Blackout")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showAdd = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add") { addBlackout() }
                            .disabled(
                                rangeEnd < rangeStart
                                    || note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            )
                    }
                }
            }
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

    private func cancel(_ blackout: Blackout) {
        modelContext.delete(blackout)
        try? modelContext.save()
        ClassGenerator.regenerateAfterBlackoutChange(semester: semester, in: modelContext)
        let all = (try? modelContext.fetch(FetchDescriptor<ClassInstance>())) ?? []
        NotificationScheduler.shared.reschedule(classes: all)
    }

    private func addBlackout() {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: rangeStart)
        let end = calendar.startOfDay(for: rangeEnd)
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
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
            in: modelContext
        )
        try? modelContext.save()
        note = ""
        showAdd = false
    }
}
