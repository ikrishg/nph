//
//  SubjectClassesView.swift
//  NPH
//

import SwiftUI
import SwiftData

struct SubjectClassesView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var subject: Subject
    var onChanged: () -> Void = {}

    @State private var claimTarget: ClassInstance?
    @State private var showStandingSheet = false
    @State private var unmarkedOnly = false

    private var calendar: Calendar { .current }

    private var standingCounts: (present: Int, total: Int) {
        StandingHoursSummary.counts(for: subject)
    }

    private var regularClasses: [ClassInstance] {
        subject.classList
            .filter { $0.origin != .summary }
            .filter { !unmarkedOnly || $0.status == .unmarked }
            .sorted { $0.start > $1.start }
    }

    /// Hourless standing-hours entries (entered as present/total before the
    /// timetable existed). They carry no time of day; shown in creation order
    /// so claims can be filed/edited on their absent entries.
    private var standingHourRows: [ClassInstance] {
        subject.classList
            .filter { $0.origin == .summary }
            .sorted { $0.start < $1.start }
    }

    private var classesByMonth: [(month: Date, instances: [ClassInstance])] {
        let grouped = Dictionary(grouping: regularClasses) { instance in
            calendar.date(from: calendar.dateComponents([.year, .month], from: instance.start))!
        }
        return grouped.keys.sorted(by: >).map { month in
            (month, grouped[month]!.sorted { $0.start > $1.start })
        }
    }

    var body: some View {
        List {
            if standingCounts.total > 0 {
                Section {
                    Button {
                        showStandingSheet = true
                    } label: {
                        HStack {
                            Text("Standing hours: \(standingCounts.present)/\(standingCounts.total) present")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .foregroundStyle(.primary)
                }

                if !unmarkedOnly {
                    Section {
                        ForEach(Array(standingHourRows.enumerated()), id: \.element.persistentModelID) { index, instance in
                            standingHourRow(instance: instance, number: index + 1)
                        }
                    } header: {
                        Text("Standing hours entries")
                    } footer: {
                        Text("Entered before the timetable. File or edit claims on absent entries; timetable classes after these are generated separately.")
                    }
                }
            }

            if regularClasses.isEmpty && standingHourRows.isEmpty {
                Text(unmarkedOnly ? "No unmarked classes" : "No classes")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(classesByMonth, id: \.month) { section in
                    Section {
                        ForEach(section.instances) { instance in
                            classRow(instance: instance)
                        }
                    } header: {
                        Text(section.month.formatted(.dateTime.month(.wide).year()))
                    }
                }
            }
        }
        .navigationTitle("Classes")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Toggle("Unmarked only", isOn: $unmarkedOnly)
                    .labelsHidden()
                    .accessibilityLabel("Unmarked only")
            }
        }
        .sheet(item: $claimTarget) { instance in
            PlanClaimView(instance: instance)
                .onDisappear { onChanged() }
        }
        .sheet(isPresented: $showStandingSheet) {
            StandingHoursSheet(subject: subject, onDone: onChanged)
        }
    }

    @ViewBuilder
    private func standingHourRow(instance: ClassInstance, number: Int) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text("Standing hour \(number)")
                Text("No time set · Standing hours")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            AttendanceStatusControl(instance: instance, onChanged: onChanged)
        }
        .accessibilityLabel("Standing hour \(number), \(instance.status.rawValue)")
        .attendanceSwipe(
            instance: instance,
            onClaim: { claimTarget = instance },
            onDelete: !ClassDeletion.isDeletable(instance) ? nil : {
                ClassDeletion.delete([instance], in: modelContext)
                NotificationScheduler.shared.reschedule(in: modelContext)
                onChanged()
            },
            onChanged: onChanged
        )
    }

    @ViewBuilder
    private func classRow(instance: ClassInstance) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(ClassTimeFormat.dayAndTime(instance.start))
                Text(instance.origin == .manual ? "Manual" : "Timetable")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            AttendanceStatusControl(instance: instance, onChanged: onChanged)
        }
        .attendanceSwipe(
            instance: instance,
            onClaim: { claimTarget = instance },
            onDelete: !ClassDeletion.isDeletable(instance) ? nil : {
                ClassDeletion.delete([instance], in: modelContext)
                NotificationScheduler.shared.reschedule(in: modelContext)
                onChanged()
            },
            onChanged: onChanged
        )
    }
}
