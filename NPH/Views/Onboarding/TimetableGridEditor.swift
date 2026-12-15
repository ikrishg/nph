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

/// 15-minute time grid shared by timetable blocks and manual class entry.
enum ClassTimeGrid {
    static let stepMinutes = 15
    static var earliest: Int { ClassDayHours.earliestHour * 60 }
    static var latest: Int { ClassDayHours.latestHour * 60 }
    static var latestStart: Int { latest - ClassDuration.minutes }

    static func label(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    /// Grid options in `range`; includes `including` when it is off-grid so existing data stays selectable.
    static func options(in range: ClosedRange<Int>, including current: Int? = nil) -> [Int] {
        guard range.lowerBound <= range.upperBound else { return [] }
        var values = Array(stride(from: range.lowerBound, through: range.upperBound, by: stepMinutes))
        if let current, range.contains(current), !values.contains(current) {
            values.append(current)
            values.sort()
        }
        return values
    }

    static func snapUp(_ minutes: Int) -> Int {
        let remainder = minutes % stepMinutes
        return remainder == 0 ? minutes : minutes + (stepMinutes - remainder)
    }
}

struct TimetableDayEditor: View {
    let subjects: [Subject]
    @Binding var blocks: [TimetableBlockDraft]
    @Binding var openBlockID: UUID?

    private static let weekdays: [(Int, String)] = [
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
        ForEach(Self.weekdays, id: \.0) { weekday, label in
            Section {
                let dayBlocks = blocks(on: weekday)
                ForEach(dayBlocks) { block in
                    blockRow(block, overlaps: overlappingIDs.contains(block.id))
                }
                .onDelete { offsets in
                    deleteBlocks(weekday: weekday, at: offsets)
                }
                Button {
                    let new = Self.defaultBlock(weekday: weekday, blocks: blocks)
                    blocks.append(new)
                    openBlockID = new.id
                } label: {
                    Label("Add Block", systemImage: "plus")
                }
            } header: {
                HStack {
                    Text(label)
                    Spacer()
                    dayMenu(weekday: weekday, label: label)
                }
            } footer: {
                if let summary = daySummary(weekday: weekday) {
                    Text(summary)
                }
            }
        }
    }

    private func blockRow(_ block: TimetableBlockDraft, overlaps: Bool) -> some View {
        Button {
            openBlockID = block.id
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(subjectCode(for: block) ?? "Choose subject")
                        .foregroundStyle(block.subjectID == nil ? Color.red : Color.primary)
                    Text(rowSubtitle(block, overlaps: overlaps))
                        .font(.subheadline)
                        .foregroundStyle(overlaps ? Color.red : Color.secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func rowSubtitle(_ block: TimetableBlockDraft, overlaps: Bool) -> String {
        let range = "\(ClassTimeGrid.label(block.startMinutes))–\(ClassTimeGrid.label(block.endMinutes))"
        if overlaps { return "\(range) · Overlaps another block" }
        let count = block.expandedStarts().count
        return "\(range) · \(count) class\(count == 1 ? "" : "es")"
    }

    private func subjectCode(for block: TimetableBlockDraft) -> String? {
        guard let id = block.subjectID else { return nil }
        return subjects.first { $0.persistentModelID == id }?.displayCode
    }

    @ViewBuilder
    private func dayMenu(weekday: Int, label: String) -> some View {
        Menu {
            ForEach(Self.weekdays.filter { $0.0 != weekday }, id: \.0) { target, targetLabel in
                Button("Copy to \(targetLabel)") {
                    blocks = TimetablePersistence.copyDayBlocks(from: weekday, to: [target], in: blocks)
                }
            }
            Button("Copy to all other days") {
                let targets = Self.weekdays.map(\.0).filter { $0 != weekday }
                blocks = TimetablePersistence.copyDayBlocks(from: weekday, to: targets, in: blocks)
            }
            Button("Copy to Mon–Fri") {
                let targets = [2, 3, 4, 5, 6].filter { $0 != weekday }
                guard !targets.isEmpty else { return }
                blocks = TimetablePersistence.copyDayBlocks(from: weekday, to: targets, in: blocks)
            }
            Divider()
            Button("Clear day", role: .destructive) {
                blocks = TimetablePersistence.clearWeekday(weekday, in: blocks)
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .accessibilityLabel("\(label) actions")
        }
        .textCase(nil)
    }

    private func daySummary(weekday: Int) -> String? {
        let dayBlocks = blocks(on: weekday)
        guard !dayBlocks.isEmpty else { return nil }
        let count = dayBlocks.reduce(0) { $0 + $1.expandedStarts().count }
        return "\(count) class\(count == 1 ? "" : "es") on this day"
    }

    private func blocks(on weekday: Int) -> [TimetableBlockDraft] {
        blocks
            .filter { $0.weekday == weekday }
            .sorted { $0.startMinutes < $1.startMinutes }
    }

    private func deleteBlocks(weekday: Int, at offsets: IndexSet) {
        let day = blocks(on: weekday)
        let ids = offsets.map { day[$0].id }
        blocks.removeAll { ids.contains($0.id) }
    }

    static func weekdayName(_ weekday: Int) -> String {
        weekdays.first { $0.0 == weekday }?.1 ?? "Day"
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
        let clampedStart = min(max(start, ClassTimeGrid.earliest), ClassTimeGrid.latestStart)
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
}

/// Pushed editor for one block: native Form rows, 15-minute time menus.
struct TimetableBlockDetailView: View {
    let subjects: [Subject]
    @Binding var blocks: [TimetableBlockDraft]
    let blockID: UUID
    @Environment(\.dismiss) private var dismiss

    private var block: TimetableBlockDraft? {
        blocks.first { $0.id == blockID }
    }

    var body: some View {
        Form {
            if let block {
                Section {
                    Picker("Subject", selection: subjectBinding) {
                        if block.subjectID == nil {
                            Text("Choose").tag(Optional<PersistentIdentifier>.none)
                        }
                        ForEach(subjects, id: \.persistentModelID) { subject in
                            Text(subject.displayCode).tag(Optional(subject.persistentModelID))
                        }
                    }
                    .pickerStyle(.menu)
                }

                Section {
                    Picker("Starts", selection: startBinding) {
                        ForEach(
                            ClassTimeGrid.options(
                                in: ClassTimeGrid.earliest...ClassTimeGrid.latestStart,
                                including: block.startMinutes
                            ),
                            id: \.self
                        ) { minutes in
                            Text(ClassTimeGrid.label(minutes)).tag(minutes)
                        }
                    }
                    .pickerStyle(.menu)
                    Picker("Ends", selection: endBinding) {
                        ForEach(
                            ClassTimeGrid.options(
                                in: (block.startMinutes + ClassDuration.minutes)...ClassTimeGrid.latest,
                                including: block.endMinutes
                            ),
                            id: \.self
                        ) { minutes in
                            Text(ClassTimeGrid.label(minutes)).tag(minutes)
                        }
                    }
                    .pickerStyle(.menu)
                } footer: {
                    Text(footerText(for: block))
                }

                Section {
                    Button("Delete Block", role: .destructive) {
                        blocks.removeAll { $0.id == blockID }
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(block.map { TimetableDayEditor.weekdayName($0.weekday) } ?? "Block")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: block == nil) { _, missing in
            if missing { dismiss() }
        }
    }

    private func footerText(for block: TimetableBlockDraft) -> String {
        let span = block.endMinutes - block.startMinutes
        let count = block.expandedStarts().count
        var text = "\(count) class\(count == 1 ? "" : "es"), \(ClassDuration.minutes) minutes each."
        let leftover = span - count * ClassDuration.minutes
        if leftover > 0 {
            text += " The last \(leftover) minutes are not a full class and are ignored."
        }
        if block.subjectID == nil {
            text += " Choose a subject."
        }
        return text
    }

    private var subjectBinding: Binding<PersistentIdentifier?> {
        Binding(
            get: { block?.subjectID },
            set: { newValue in
                guard let i = blocks.firstIndex(where: { $0.id == blockID }) else { return }
                blocks[i].subjectID = newValue
            }
        )
    }

    private var startBinding: Binding<Int> {
        Binding(
            get: { block?.startMinutes ?? 9 * 60 },
            set: { newStart in
                guard let i = blocks.firstIndex(where: { $0.id == blockID }) else { return }
                let old = blocks[i]
                let duration = max(ClassDuration.minutes, old.endMinutes - old.startMinutes)
                let start = min(max(newStart, ClassTimeGrid.earliest), ClassTimeGrid.latestStart)
                let end = min(ClassTimeGrid.latest, max(start + ClassDuration.minutes, start + duration))
                blocks[i].startHour = start / 60
                blocks[i].startMinute = start % 60
                blocks[i].endHour = end / 60
                blocks[i].endMinute = end % 60
            }
        )
    }

    private var endBinding: Binding<Int> {
        Binding(
            get: { block?.endMinutes ?? 10 * 60 },
            set: { newEnd in
                guard let i = blocks.firstIndex(where: { $0.id == blockID }) else { return }
                let end = min(
                    ClassTimeGrid.latest,
                    max(blocks[i].startMinutes + ClassDuration.minutes, newEnd)
                )
                blocks[i].endHour = end / 60
                blocks[i].endMinute = end % 60
            }
        )
    }
}

extension View {
    /// Pushes the block editor when `openBlockID` is set. Attach once, outside the Form.
    func timetableBlockEditing(
        subjects: [Subject],
        blocks: Binding<[TimetableBlockDraft]>,
        openBlockID: Binding<UUID?>
    ) -> some View {
        navigationDestination(item: openBlockID) { id in
            TimetableBlockDetailView(subjects: subjects, blocks: blocks, blockID: id)
        }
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
    /// `validOnly` restricts to savable blocks — used by save gating so a
    /// subject-less placeholder (skipped by replaceSlots) cannot block saving.
    static func overlappingBlockIDs(_ blocks: [TimetableBlockDraft], validOnly: Bool = false) -> Set<UUID> {
        var overlapping = Set<UUID>()
        let considered = validOnly ? blocks.filter(\.isValid) : blocks
        let byDay = Dictionary(grouping: considered, by: \.weekday)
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
    /// Returns whether the save succeeded so callers can gate dismissal.
    @MainActor
    @discardableResult
    static func replaceSlots(
        semester: Semester,
        blocks: [TimetableBlockDraft],
        subjects: [Subject],
        in context: ModelContext
    ) -> Bool {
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
        return ModelContextSave.save(context, operation: "TimetablePersistence.replaceSlots")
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
