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
    var existingClasses: [ClassInstance] = []
    var onDone: () -> Void = {}

    @State private var selectedIndex = 0
    @State private var start: Date = .now
    @State private var periodCount = 1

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
                    Picker("Subject", selection: $selectedIndex) {
                        ForEach(subjects.indices, id: \.self) { index in
                            Text(subjects[index].displayCode).tag(index)
                        }
                    }
                    LabeledContent("Date") {
                        Text(day, format: .dateTime.weekday(.wide).month().day())
                    }
                    DatePicker(
                        "Start",
                        selection: $start,
                        displayedComponents: [.hourAndMinute]
                    )
                    .environment(\.locale, Locale(identifier: "en_GB"))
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
            .onAppear { applyDefaults() }
            .onChange(of: start) { _, newValue in
                let clamped = ClassDayHours.clampClassStart(
                    ClassDayHours.combine(day: day, timeFrom: newValue)
                )
                if clamped != newValue {
                    start = clamped
                }
                periodCount = min(periodCount, max(1, ClassDayHours.maxPeriods(from: clamped)))
            }
        }
    }

    private func applyDefaults() {
        let last = existingClasses.sorted { $0.start < $1.start }.last
        if let last {
            if let index = subjects.firstIndex(where: {
                $0.persistentModelID == last.subject?.persistentModelID
            }) {
                selectedIndex = index
            }
            start = ClassDayHours.combine(day: day, timeFrom: last.end)
        } else {
            selectedIndex = 0
            var comps = Calendar.current.dateComponents([.year, .month, .day], from: day)
            comps.hour = 9
            comps.minute = 0
            start = ClassDayHours.clampClassStart(
                Calendar.current.date(from: comps) ?? day
            )
        }
        periodCount = 1
    }

    private func add() {
        guard subjects.indices.contains(selectedIndex) else { return }
        let subject = subjects[selectedIndex]
        let clampedStart = ClassDayHours.clampClassStart(
            ClassDayHours.combine(day: day, timeFrom: start)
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
