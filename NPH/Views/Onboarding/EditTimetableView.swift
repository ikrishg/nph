//
//  EditTimetableView.swift
//  NPH
//

import SwiftUI
import SwiftData

struct EditTimetableView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    let semester: Semester
    var regenerateFuture: Bool = true
    var onDone: () -> Void = {}

    @State private var blocks: [TimetableBlockDraft] = []
    @State private var loadedBlocks: [TimetableBlockDraft] = []
    @State private var openBlockID: UUID?

    private var subjects: [Subject] {
        semester.subjectList.sorted { $0.displayCode < $1.displayCode }
    }

    private var filledBlockCount: Int {
        TimetablePersistence.filledBlockCount(blocks)
    }

    private var hasOverlappingBlocks: Bool {
        !TimetablePersistence.overlappingBlockIDs(blocks, validOnly: true).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                TimetableDayEditor(subjects: subjects, blocks: $blocks, openBlockID: $openBlockID)
                Section {
                    EmptyView()
                } footer: {
                    Text("Each day can have different times. A block like 09:45–13:45 becomes four classes. Saving rebuilds future generated classes; past marked rows stay.")
                }
            }
            .timetableBlockEditing(subjects: subjects, blocks: $blocks, openBlockID: $openBlockID)
            .navigationTitle("Timetable")
            .interactiveDismissDisabled(blocks != loadedBlocks)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(filledBlockCount == 0 || subjects.isEmpty || hasOverlappingBlocks)
                }
            }
            .onAppear {
                blocks = TimetablePersistence.loadBlocks(from: semester)
                loadedBlocks = blocks
            }
        }
    }

    private func save() {
        guard TimetablePersistence.replaceSlots(
            semester: semester,
            blocks: blocks,
            subjects: subjects,
            in: modelContext
        ) else { return }
        if regenerateFuture {
            _ = ClassGenerator.reconcileFuture(semester: semester, in: modelContext)
        } else {
            _ = ClassGenerator.generateFromTimetable(
                semester: semester,
                filter: .futureOnly,
                in: modelContext
            )
        }
        NotificationScheduler.shared.reschedule(in: modelContext)
        onDone()
        dismiss()
    }
}
