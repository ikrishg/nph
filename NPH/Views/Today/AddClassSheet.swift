//
//  AddClassSheet.swift
//  NPH
//

import SwiftUI
import SwiftData

struct AddClassSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let subjects: [Subject]
    var day: Date = Calendar.current.startOfDay(for: .now)
    var allowsDateSelection: Bool = false
    var existingClasses: [ClassInstance] = []
    var onDone: () -> Void = {}

    @State private var selectedIndex = 0
    @State private var selectedDay: Date = Calendar.current.startOfDay(for: .now)
    @State private var start: Date = .now
    @State private var periodCount = 1

    private var calendar: Calendar { .current }

    private var effectiveDay: Date {
        allowsDateSelection ? calendar.startOfDay(for: selectedDay) : calendar.startOfDay(for: day)
    }

    private var classesForPrefill: [ClassInstance] {
        if allowsDateSelection, subjects.count == 1, let subject = subjects.first {
            return subject.classList.filter { instance in
                instance.origin != .summary
                    && calendar.isDate(instance.start, inSameDayAs: effectiveDay)
            }
        }
        return existingClasses
    }

    private var maxPeriodsFromStart: Int {
        ClassDayHours.maxPeriods(from: start)
    }

    var body: some View {
        NavigationStack {
            Form {
                if subjects.isEmpty {
                    Text("Add a subject first.")
                        .foregroundStyle(.secondary)
                } else {
                    if subjects.count > 1 {
                        Picker("Subject", selection: $selectedIndex) {
                            ForEach(subjects.indices, id: \.self) { index in
                                Text(subjects[index].displayCode).tag(index)
                            }
                        }
                    }
                    if allowsDateSelection {
                        DatePicker("Date", selection: $selectedDay, displayedComponents: .date)
                    } else {
                        LabeledContent("Date") {
                            Text(day, format: .dateTime.weekday(.wide).month().day())
                        }
                    }
                    DatePicker(
                        "Start",
                        selection: $start,
                        displayedComponents: [.hourAndMinute]
                    )
                    .environment(\.locale, ClassTimeFormat.locale)
                    Stepper(
                        "Periods: \(periodCount)",
                        value: $periodCount,
                        in: 1...max(1, maxPeriodsFromStart)
                    )
                    Text(
                        periodCount == 1
                            ? "One \(ClassDuration.minutes)-minute class."
                            : "\(periodCount) separate \(ClassDuration.minutes)-minute blocks back to back."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    Text("Classes run between 06:00 and 18:00.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Add Class")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { add() }
                        .disabled(subjects.isEmpty)
                }
            }
            .onAppear {
                if allowsDateSelection {
                    applySubjectDayDefault()
                }
                applyDefaults()
            }
            .onChange(of: selectedDay) { _, _ in
                guard allowsDateSelection else { return }
                applyDefaults()
            }
            .onChange(of: start) { _, newValue in
                let clamped = ClassDayHours.clampClassStart(
                    ClassDayHours.combine(day: effectiveDay, timeFrom: newValue)
                )
                if clamped != newValue {
                    start = clamped
                }
                periodCount = min(periodCount, max(1, ClassDayHours.maxPeriods(from: clamped)))
            }
        }
    }

    private func applySubjectDayDefault() {
        let nonSummary = subjects.first?.classList.filter { $0.origin != .summary } ?? []
        let last = nonSummary.sorted { $0.start < $1.start }.last
        if let last {
            selectedDay = calendar.startOfDay(for: last.start)
        } else {
            selectedDay = calendar.startOfDay(for: .now)
        }
    }

    private func applyDefaults() {
        let last = classesForPrefill.sorted { $0.start < $1.start }.last
        if let last {
            if let index = subjects.firstIndex(where: {
                $0.persistentModelID == last.subject?.persistentModelID
            }) {
                selectedIndex = index
            }
            start = ClassDayHours.combine(day: effectiveDay, timeFrom: last.end)
        } else {
            if subjects.count == 1 { selectedIndex = 0 }
            var comps = calendar.dateComponents([.year, .month, .day], from: effectiveDay)
            comps.hour = 9
            comps.minute = 0
            start = ClassDayHours.clampClassStart(
                calendar.date(from: comps) ?? effectiveDay
            )
        }
        periodCount = 1
    }

    private func add() {
        guard subjects.indices.contains(selectedIndex) else { return }
        let subject = subjects[selectedIndex]
        let clampedStart = ClassDayHours.clampClassStart(
            ClassDayHours.combine(day: effectiveDay, timeFrom: start)
        )
        _ = ClassGenerator.addManualPeriods(
            for: subject,
            start: clampedStart,
            periodCount: periodCount,
            in: modelContext
        )
        let all = (try? modelContext.fetch(FetchDescriptor<ClassInstance>())) ?? []
        NotificationScheduler.shared.reschedule(classes: all)
        onDone()
        dismiss()
    }
}
