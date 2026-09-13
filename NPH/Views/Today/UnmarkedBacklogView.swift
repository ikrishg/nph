//
//  UnmarkedBacklogView.swift
//  NPH
//

import SwiftUI
import SwiftData

struct UnmarkedBacklogView: View {
    @Environment(\.modelContext) private var modelContext
    let semester: Semester
    var onChanged: () -> Void = {}

    @State private var claimTarget: ClassInstance?

    private var unmarked: [ClassInstance] {
        let now = Date.now
        return semester.subjectList
            .flatMap(\.classList)
            .filter { $0.status == .unmarked && $0.start <= now }
            .sorted { $0.start < $1.start }
    }

    var body: some View {
        List {
            ForEach(unmarked) { instance in
                HStack {
                    VStack(alignment: .leading) {
                        Text(instance.subject?.name ?? "Class")
                        Text(instance.start, format: .dateTime.weekday().month().day().hour().minute())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Present") {
                        AttendanceMarking.mark(instance, status: .present, in: modelContext)
                        onChanged()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    Button("Absent") {
                        AttendanceMarking.mark(instance, status: .absent, in: modelContext)
                        onChanged()
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                }
                .attendanceSwipe(
                    instance: instance,
                    onClaim: {
                        claimTarget = instance
                    },
                    onDelete: {
                        modelContext.delete(instance)
                        try? modelContext.save()
                        rescheduleNotifications()
                        onChanged()
                    },
                    onChanged: onChanged
                )
            }
        }
        .navigationTitle("Unmarked classes")
        .sheet(item: $claimTarget) { instance in
            FileClaimView(instance: instance)
                .onDisappear { onChanged() }
        }
        .overlay {
            if unmarked.isEmpty {
                ContentUnavailableView(
                    "All caught up",
                    systemImage: "checkmark.circle",
                    description: Text("No past classes waiting to be marked.")
                )
            }
        }
    }

    private func rescheduleNotifications() {
        let all = (try? modelContext.fetch(FetchDescriptor<ClassInstance>())) ?? []
        NotificationScheduler.shared.reschedule(classes: all)
    }
}
