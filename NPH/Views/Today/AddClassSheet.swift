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
    var initialStart: Date = .now
    var onDone: () -> Void = {}

    @State private var selectedIndex = 0
    @State private var start: Date = .now

    var body: some View {
        NavigationStack {
            Form {
                if subjects.isEmpty {
                    Text("Add a subject first.")
                        .foregroundStyle(.secondary)
                } else {
                    Picker("Subject", selection: $selectedIndex) {
                        ForEach(subjects.indices, id: \.self) { index in
                            Text(subjects[index].name).tag(index)
                        }
                    }
                    DatePicker("Start", selection: $start)
                    Text("Duration is \(ClassDuration.minutes) minutes.")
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
                start = initialStart
                selectedIndex = 0
            }
        }
    }

    private func add() {
        guard subjects.indices.contains(selectedIndex) else { return }
        let subject = subjects[selectedIndex]
        let end = Calendar.current.date(
            byAdding: .minute,
            value: ClassDuration.minutes,
            to: start
        ) ?? start
        _ = ClassGenerator.addManual(for: subject, start: start, end: end, in: modelContext)
        let all = (try? modelContext.fetch(FetchDescriptor<ClassInstance>())) ?? []
        NotificationScheduler.shared.reschedule(classes: all)
        onDone()
        dismiss()
    }
}
