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
    @State private var sundaySkipped = false
    @State private var startMinutes = 9 * 60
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

    private var start: Date {
        calendar.date(
            bySettingHour: startMinutes / 60,
            minute: startMinutes % 60,
            second: 0,
            of: effectiveDay
        ) ?? effectiveDay
    }

    private var maxPeriodsFromStart: Int {
        max(1, (ClassTimeGrid.latest - startMinutes) / ClassDuration.minutes)
    }

    var body: some View {
        NavigationStack {
            Form {
                if subjects.isEmpty {
                    Section {
                        Text("Add a subject first.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section {
                        if subjects.count > 1 {
                            Picker("Subject", selection: $selectedIndex) {
                                ForEach(subjects.indices, id: \.self) { index in
                                    Text(subjects[index].displayCode).tag(index)
                                }
                            }
                            .pickerStyle(.menu)
                        } else if let onlySubject = subjects.first {
                            LabeledContent("Subject", value: onlySubject.displayCode)
                        }
                        if allowsDateSelection {
                            DatePicker("Date", selection: $selectedDay, displayedComponents: .date)
                            if sundaySkipped {
                                Text("Sundays are skipped — moved to Monday.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            LabeledContent("Date") {
                                Text(day, format: .dateTime.weekday(.wide).month().day())
                            }
                        }
                        Picker("Start", selection: $startMinutes) {
                            ForEach(
                                ClassTimeGrid.options(
                                    in: ClassTimeGrid.earliest...ClassTimeGrid.latestStart,
                                    including: startMinutes
                                ),
                                id: \.self
                            ) { minutes in
                                Text(ClassTimeGrid.label(minutes)).tag(minutes)
                            }
                        }
                        .pickerStyle(.menu)
                    }

                    Section {
                        Stepper(
                            "Periods: \(periodCount)",
                            value: $periodCount,
                            in: 1...maxPeriodsFromStart
                        )
                    } footer: {
                        Text(
                            periodCount == 1
                                ? "One \(ClassDuration.minutes)-minute class. Classes run between 06:00 and 18:00."
                                : "\(periodCount) back-to-back \(ClassDuration.minutes)-minute classes. Classes run between 06:00 and 18:00."
                        )
                    }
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
            .onChange(of: selectedDay) { _, newDay in
                guard allowsDateSelection else { return }
                // Sundays are skipped entirely in day navigation — a picked or
                // prefilled Sunday advances to Monday instead of adding a class.
                // The sheet shows a note so the jump is never silent.
                if calendar.component(.weekday, from: newDay) == 1 {
                    sundaySkipped = true
                    selectedDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: newDay)) ?? newDay
                    return
                }
                sundaySkipped = false
                applyDefaults()
            }
            .onChange(of: startMinutes) { _, _ in
                periodCount = min(periodCount, maxPeriodsFromStart)
            }
        }
    }

    private func applySubjectDayDefault() {
        let nonSummary = subjects.first?.classList.filter { $0.origin != .summary } ?? []
        let last = nonSummary.sorted { $0.start < $1.start }.last
        if let last {
            selectedDay = skippingSunday(calendar.startOfDay(for: last.start))
        } else {
            selectedDay = skippingSunday(calendar.startOfDay(for: .now))
        }
    }

    /// Sundays are skipped entirely: a Sunday date advances to Monday.
    private func skippingSunday(_ date: Date) -> Date {
        guard calendar.component(.weekday, from: date) == 1 else { return date }
        return calendar.date(byAdding: .day, value: 1, to: date) ?? date
    }

    private func applyDefaults() {
        let last = classesForPrefill.sorted { $0.start < $1.start }.last
        if let last {
            if let index = subjects.firstIndex(where: {
                $0.persistentModelID == last.subject?.persistentModelID
            }) {
                selectedIndex = index
            }
            let comps = calendar.dateComponents([.hour, .minute], from: last.end)
            let minutes = (comps.hour ?? 9) * 60 + (comps.minute ?? 0)
            startMinutes = min(max(minutes, ClassTimeGrid.earliest), ClassTimeGrid.latestStart)
        } else {
            if subjects.count == 1 { selectedIndex = 0 }
            startMinutes = 9 * 60
        }
        periodCount = 1
    }

    private func add() {
        guard subjects.indices.contains(selectedIndex) else { return }
        let subject = subjects[selectedIndex]
        _ = ClassGenerator.addManualPeriods(
            for: subject,
            start: start,
            periodCount: periodCount,
            in: modelContext
        )
        NotificationScheduler.shared.reschedule(in: modelContext)
        onDone()
        dismiss()
    }
}
