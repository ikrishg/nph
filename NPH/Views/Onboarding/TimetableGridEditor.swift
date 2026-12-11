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

    private var overlappingIDs: Set<UUID> {
        TimetablePersistence.overlappingBlockIDs(blocks)
    }

    var body: some View {
        ForEach(weekdays, id: \.0) { weekday, label in
            Section {
                let dayBlocks = bindingBlocks(for: weekday)
                if dayBlocks.isEmpty {
                    Text("No classes")
                        .foregroundStyle(.secondary)
                }
                ForEach(dayBlocks) { block in
                    blockEditor(block, overlaps: overlappingIDs.contains(block.id))
                }
                .onDelete { offsets in
                    deleteBlocks(weekday: weekday, at: offsets)
                }
                Button("Add block") {
                    blocks.append(Self.defaultBlock(weekday: weekday, blocks: blocks))
                }
            } header: {
                HStack {
                    Text(label)
                    Spacer()
                    dayMenu(weekday: weekday, label: label)
                }
            } footer: {
                Text(daySummary(weekday: weekday))
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func dayMenu(weekday: Int, label: String) -> some View {
        Menu {
            ForEach(weekdays.filter { $0.0 != weekday }, id: \.0) { target, targetLabel in
                Button("Copy to \(targetLabel)") {
                    blocks = TimetablePersistence.copyDayBlocks(
                        from: weekday,
                        to: [target],
                        in: blocks
                    )
                }
            }
            Button("Copy to all other days") {
                let targets = weekdays.map(\.0).filter { $0 != weekday }
                blocks = TimetablePersistence.copyDayBlocks(
                    from: weekday,
                    to: targets,
                    in: blocks
                )
            }
            Button("Copy to Mon–Fri") {
                let targets = [2, 3, 4, 5, 6].filter { $0 != weekday }
                guard !targets.isEmpty else { return }
                blocks = TimetablePersistence.copyDayBlocks(
                    from: weekday,
                    to: targets,
                    in: blocks
                )
            }
            Divider()
            Button("Clear day", role: .destructive) {
                blocks = TimetablePersistence.clearWeekday(weekday, in: blocks)
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .accessibilityLabel("\(label) actions")
        }
    }

    private func daySummary(weekday: Int) -> String {
        let dayBlocks = bindingBlocks(for: weekday)
        guard !dayBlocks.isEmpty else { return "No classes" }
        let count = dayBlocks.reduce(0) { partial, block in
            partial + block.expandedStarts().count
        }
        if count == 0 {
            return "\(dayBlocks.count) block\(dayBlocks.count == 1 ? "" : "s")"
        }
        return "\(count) class\(count == 1 ? "" : "es")"
    }

    @ViewBuilder
    private func blockEditor(_ block: TimetableBlockDraft, overlaps: Bool) -> some View {
        let index = blocks.firstIndex(where: { $0.id == block.id })
        VStack(alignment: .leading, spacing: 10) {
            Picker("Subject", selection: subjectBinding(for: block.id)) {
                Text("Select subject").tag(Optional<PersistentIdentifier>.none)
                ForEach(subjects, id: \.persistentModelID) { subject in
                    Text(subject.displayCode)
                        .tag(Optional(subject.persistentModelID))
                }
            }

            if let index {
                let startRange = Self.startTimeRange
                let endRange = Self.endTimeRange(for: blocks[index])
                DatePicker(
                    "Starts",
                    selection: timeBinding(for: block.id, end: false),
                    in: startRange,
                    displayedComponents: .hourAndMinute
                )
                .environment(\.locale, ClassTimeFormat.locale)
                DatePicker(
                    "Ends",
                    selection: timeBinding(for: block.id, end: true),
                    in: endRange,
                    displayedComponents: .hourAndMinute
                )
                .environment(\.locale, ClassTimeFormat.locale)
            }

            if overlaps {
                Text("Overlaps another block")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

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
                    return Self.referenceDate(hour: 9, minute: 0)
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
                let minute = Self.snapToFiveMinutes(comps.minute ?? 0)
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

    static var startTimeRange: ClosedRange<Date> {
        let earliest = referenceDate(hour: ClassDayHours.earliestHour, minute: 0)
        let latestStart = referenceDate(
            hour: ClassDayHours.latestHour,
            minute: 0
        )
        .addingTimeInterval(TimeInterval(-ClassDuration.minutes * 60))
        return earliest...latestStart
    }

    static func endTimeRange(for block: TimetableBlockDraft) -> ClosedRange<Date> {
        let minimumEnd = block.startMinutes + ClassDuration.minutes
        let minDate = referenceDate(hour: minimumEnd / 60, minute: minimumEnd % 60)
        let maxDate = referenceDate(hour: ClassDayHours.latestHour, minute: 0)
        if minDate <= maxDate {
            return minDate...maxDate
        }
        return maxDate...maxDate
    }

    static func snapToFiveMinutes(_ minute: Int) -> Int {
        min(55, max(0, (minute / 5) * 5))
    }

    static func defaultBlock(weekday: Int, blocks: [TimetableBlockDraft]) -> TimetableBlockDraft {
        let dayBlocks = blocks
            .filter { $0.weekday == weekday }
            .sorted { $0.startMinutes < $1.startMinutes }
        let start: Int
        if let previous = dayBlocks.last {
            start = previous.endMinutes
        } else if let other = TimetablePersistence.earliestStartOnOtherDays(excluding: weekday, blocks: blocks) {
            start = other
        } else {
            start = 9 * 60
        }
        let clampedStart = min(
            max(start, ClassDayHours.earliestHour * 60),
            ClassDayHours.latestHour * 60 - ClassDuration.minutes
        )
        let end = clampedStart + ClassDuration.minutes
        return TimetableBlockDraft(
            weekday: weekday,
            startHour: clampedStart / 60,
            startMinute: clampedStart % 60,
            endHour: end / 60,
            endMinute: end % 60,
            subjectID: dayBlocks.last?.subjectID
        )
    }

    /// Kept for call-site compatibility; prefer `defaultBlock(weekday:blocks:)`.
    static func defaultBlock(weekday: Int, after previous: TimetableBlockDraft?) -> TimetableBlockDraft {
        if let previous {
            return defaultBlock(
                weekday: weekday,
                blocks: [TimetableBlockDraft(
                    weekday: weekday,
                    startHour: previous.startHour,
                    startMinute: previous.startMinute,
                    endHour: previous.endHour,
                    endMinute: previous.endMinute,
                    subjectID: previous.subjectID
                )]
            )
        }
        return defaultBlock(weekday: weekday, blocks: [])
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
    struct SlotKey: Hashable {
        var weekday: Int
        var hour: Int
        var minute: Int
        var subjectID: PersistentIdentifier
    }

    /// IDs of blocks that overlap another block on the same weekday.
    static func overlappingBlockIDs(_ blocks: [TimetableBlockDraft]) -> Set<UUID> {
        var overlapping = Set<UUID>()
        let byDay = Dictionary(grouping: blocks, by: \.weekday)
        for dayBlocks in byDay.values {
            let sorted = dayBlocks.sorted { $0.startMinutes < $1.startMinutes }
            for i in sorted.indices {
                for j in sorted.indices where j > i {
                    let a = sorted[i]
                    let b = sorted[j]
                    if a.startMinutes < b.endMinutes && b.startMinutes < a.endMinutes {
                        overlapping.insert(a.id)
                        overlapping.insert(b.id)
                    }
                }
            }
        }
        return overlapping
    }

    /// Earliest valid start (minutes from midnight) on weekdays other than `weekday`.
    static func earliestStartOnOtherDays(
        excluding weekday: Int,
        blocks: [TimetableBlockDraft]
    ) -> Int? {
        let candidates = blocks
            .filter { $0.weekday != weekday }
            .map(\.startMinutes)
        return candidates.min()
    }

    /// Replace target weekdays' blocks with copies (new IDs) of the source day.
    static func copyDayBlocks(
        from sourceWeekday: Int,
        to targetWeekdays: [Int],
        in blocks: [TimetableBlockDraft]
    ) -> [TimetableBlockDraft] {
        guard !targetWeekdays.isEmpty else { return blocks }
        let source = blocks
            .filter { $0.weekday == sourceWeekday }
            .sorted { $0.startMinutes < $1.startMinutes }
        var result = blocks.filter { !targetWeekdays.contains($0.weekday) }
        for target in targetWeekdays {
            for block in source {
                var copy = block
                copy.id = UUID()
                copy.weekday = target
                result.append(copy)
            }
        }
        return result
    }

    static func clearWeekday(_ weekday: Int, in blocks: [TimetableBlockDraft]) -> [TimetableBlockDraft] {
        blocks.filter { $0.weekday != weekday }
    }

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
        var inserted = Set<SlotKey>()
        for block in blocks where block.isValid {
            guard let id = block.subjectID, let subject = byID[id] else { continue }
            for start in block.expandedStarts() {
                let key = SlotKey(weekday: block.weekday, hour: start.hour, minute: start.minute, subjectID: id)
                guard inserted.insert(key).inserted else { continue }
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
