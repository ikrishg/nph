//
//  TimetableGridEditor.swift
//  NPH
//
//  Per-weekday class blocks (start–end + subject). Each block expands to
//  fixed 60-minute TimetableSlot rows for generation.
//

import SwiftUI
import SwiftData

/// One contiguous teaching block on a weekday (e.g. 9:45–13:45 Maths).
struct TimetableBlockDraft: Identifiable, Equatable {
    var id = UUID()
    var weekday: Int
    var startHour: Int
    var startMinute: Int
    var endHour: Int
    var endMinute: Int
    var subjectID: PersistentIdentifier?

    var startMinutes: Int { startHour * 60 + startMinute }
    var endMinutes: Int { endHour * 60 + endMinute }

    var isValid: Bool {
        subjectID != nil && endMinutes > startMinutes
    }

    /// Expand into 60-minute starts in [start, end).
    func expandedStarts() -> [(hour: Int, minute: Int)] {
        guard endMinutes > startMinutes else { return [] }
        var result: [(Int, Int)] = []
        var cursor = startMinutes
        while cursor + ClassDuration.minutes <= endMinutes {
            result.append((cursor / 60, cursor % 60))
            cursor += ClassDuration.minutes
        }
        return result
    }
}

struct TimetableDayEditor: View {
    let subjects: [Subject]
    @Binding var blocks: [TimetableBlockDraft]

    private let weekdays: [(Int, String)] = [
        (2, "Monday"),
        (3, "Tuesday"),
        (4, "Wednesday"),
        (5, "Thursday"),
        (6, "Friday"),
        (7, "Saturday"),
    ]

    var body: some View {
        ForEach(weekdays, id: \.0) { weekday, label in
            Section {
                let dayBlocks = bindingBlocks(for: weekday)
                if dayBlocks.isEmpty {
                    Text("No classes")
                        .foregroundStyle(.secondary)
                }
                ForEach(dayBlocks) { block in
                    blockEditor(block)
                }
                .onDelete { offsets in
                    deleteBlocks(weekday: weekday, at: offsets)
                }
                Button("Add block") {
                    blocks.append(Self.defaultBlock(weekday: weekday, after: dayBlocks.last))
                }
            } header: {
                Text(label)
            }
        }
    }

    @ViewBuilder
    private func blockEditor(_ block: TimetableBlockDraft) -> some View {
        let index = blocks.firstIndex(where: { $0.id == block.id })
        VStack(alignment: .leading, spacing: 10) {
            Picker("Subject", selection: subjectBinding(for: block.id)) {
                Text("Select subject").tag(Optional<PersistentIdentifier>.none)
                ForEach(subjects, id: \.persistentModelID) { subject in
                    Text(subject.code.isEmpty ? subject.name : "\(subject.code) · \(subject.name)")
                        .tag(Optional(subject.persistentModelID))
                }
            }

            DatePicker(
                "Starts",
                selection: timeBinding(for: block.id, end: false),
                displayedComponents: .hourAndMinute
            )
            DatePicker(
                "Ends",
                selection: timeBinding(for: block.id, end: true),
                displayedComponents: .hourAndMinute
            )

            if let index, !blocks[index].isValid {
                Text("Pick a subject and an end time after the start. Classes are \(ClassDuration.minutes) minutes each.")
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if let index {
                let count = blocks[index].expandedStarts().count
                Text("\(count) class\(count == 1 ? "" : "es") · \(ClassDuration.minutes) min each")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func bindingBlocks(for weekday: Int) -> [TimetableBlockDraft] {
        blocks
            .filter { $0.weekday == weekday }
            .sorted { $0.startMinutes < $1.startMinutes }
    }

    private func deleteBlocks(weekday: Int, at offsets: IndexSet) {
        let day = bindingBlocks(for: weekday)
        let ids = offsets.map { day[$0].id }
        blocks.removeAll { ids.contains($0.id) }
    }

    private func subjectBinding(for id: UUID) -> Binding<PersistentIdentifier?> {
        Binding(
            get: { blocks.first(where: { $0.id == id })?.subjectID },
            set: { newValue in
                guard let i = blocks.firstIndex(where: { $0.id == id }) else { return }
                blocks[i].subjectID = newValue
            }
        )
    }

    private func timeBinding(for id: UUID, end: Bool) -> Binding<Date> {
        Binding(
            get: {
                guard let block = blocks.first(where: { $0.id == id }) else {
                    return Self.referenceDate(hour: 9, minute: 45)
                }
                if end {
                    return Self.referenceDate(hour: block.endHour, minute: block.endMinute)
                }
                return Self.referenceDate(hour: block.startHour, minute: block.startMinute)
            },
            set: { date in
                guard let i = blocks.firstIndex(where: { $0.id == id }) else { return }
                let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
                let hour = min(max(comps.hour ?? 0, ClassDayHours.earliestHour), ClassDayHours.latestHour)
                var minute = comps.minute ?? 0
                if end {
                    let endMinutes = hour * 60 + minute
                    let capped = min(endMinutes, ClassDayHours.latestHour * 60)
                    blocks[i].endHour = capped / 60
                    blocks[i].endMinute = capped % 60
                } else {
                    let startMinutes = hour * 60 + minute
                    let minM = ClassDayHours.earliestHour * 60
                    let maxStart = ClassDayHours.latestHour * 60 - ClassDuration.minutes
                    let clamped = min(max(startMinutes, minM), maxStart)
                    blocks[i].startHour = clamped / 60
                    blocks[i].startMinute = clamped % 60
                    if blocks[i].endMinutes <= blocks[i].startMinutes {
                        let bumped = blocks[i].startMinutes + ClassDuration.minutes
                        blocks[i].endHour = bumped / 60
                        blocks[i].endMinute = bumped % 60
                    }
                }
            }
        )
    }

    static func defaultBlock(weekday: Int, after previous: TimetableBlockDraft?) -> TimetableBlockDraft {
        let start = previous.map { $0.endMinutes } ?? (9 * 60 + 45)
        let end = start + ClassDuration.minutes
        return TimetableBlockDraft(
            weekday: weekday,
            startHour: start / 60,
            startMinute: start % 60,
            endHour: end / 60,
            endMinute: end % 60,
            subjectID: previous?.subjectID
        )
    }

    static func referenceDate(hour: Int, minute: Int) -> Date {
        var comps = DateComponents()
        comps.year = 2001
        comps.month = 1
        comps.day = 1
        comps.hour = hour
        comps.minute = minute
        return Calendar.current.date(from: comps) ?? Date()
    }
}

enum TimetablePersistence {
    /// Replace semester slots from day blocks; does not generate classes.
    @MainActor
    static func replaceSlots(
        semester: Semester,
        blocks: [TimetableBlockDraft],
        subjects: [Subject],
        in context: ModelContext
    ) {
        for slot in semester.timetableSlotList {
            context.delete(slot)
        }
        let byID = Dictionary(uniqueKeysWithValues: subjects.map { ($0.persistentModelID, $0) })
        for block in blocks where block.isValid {
            guard let id = block.subjectID, let subject = byID[id] else { continue }
            for start in block.expandedStarts() {
                let slot = TimetableSlot(
                    weekday: block.weekday,
                    hour: start.hour,
                    minute: start.minute,
                    subject: subject,
                    semester: semester
                )
                context.insert(slot)
            }
        }
        try? context.save()
    }

    @MainActor
    static func loadBlocks(from semester: Semester) -> [TimetableBlockDraft] {
        struct Key: Hashable {
            var weekday: Int
            var subjectID: PersistentIdentifier
        }

        let slots = semester.timetableSlotList
            .compactMap { slot -> (TimetableSlot, PersistentIdentifier)? in
                guard let id = slot.subject?.persistentModelID else { return nil }
                return (slot, id)
            }
            .sorted {
                ($0.0.weekday, $0.0.hour, $0.0.minute) < ($1.0.weekday, $1.0.hour, $1.0.minute)
            }

        var blocks: [TimetableBlockDraft] = []
        var current: (key: Key, start: Int, end: Int)?

        func flush() {
            guard let current else { return }
            blocks.append(
                TimetableBlockDraft(
                    weekday: current.key.weekday,
                    startHour: current.start / 60,
                    startMinute: current.start % 60,
                    endHour: current.end / 60,
                    endMinute: current.end % 60,
                    subjectID: current.key.subjectID
                )
            )
        }

        for (slot, subjectID) in slots {
            let key = Key(weekday: slot.weekday, subjectID: subjectID)
            let start = slot.hour * 60 + slot.minute
            let end = start + max(slot.durationMinutes, ClassDuration.minutes)
            if let open = current, open.key == key, open.end == start {
                current = (key, open.start, end)
            } else {
                flush()
                current = (key, start, end)
            }
        }
        flush()
        return blocks
    }

    static func filledBlockCount(_ blocks: [TimetableBlockDraft]) -> Int {
        blocks.filter(\.isValid).count
    }
}
