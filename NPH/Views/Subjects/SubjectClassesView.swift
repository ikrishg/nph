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

    var body: some View {
        List {
            if subject.classList.isEmpty {
                Text("No classes")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(subject.classList.sorted { $0.start > $1.start }) { instance in
                    HStack {
                        VStack(alignment: .leading) {
                            if instance.origin == .summary {
                                Text(instance.status == .present ? "Standing · Present" : "Standing · Absent")
                                Text("No time slot")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text(
                                    instance.start,
                                    format: .dateTime.weekday().month().day().hour(.defaultDigits(amPM: .omitted)).minute()
                                )
                                .environment(\.locale, Locale(identifier: "en_GB"))
                                Text(instance.origin == .manual ? "Manual" : "Timetable")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        AttendanceStatusControl(instance: instance, onChanged: onChanged)
                    }
                    .attendanceSwipe(
                        instance: instance,
                        onClaim: { claimTarget = instance },
                        onDelete: {
                            modelContext.delete(instance)
                            try? modelContext.save()
                            let all = (try? modelContext.fetch(FetchDescriptor<ClassInstance>())) ?? []
                            NotificationScheduler.shared.reschedule(classes: all)
                            onChanged()
                        },
                        onChanged: onChanged
                    )
                }
            }
        }
        .navigationTitle("Classes")
        .sheet(item: $claimTarget) { instance in
            FileClaimView(instance: instance)
                .onDisappear { onChanged() }
        }
    }
}
