//
//  StandingHoursSheet.swift
//  NPH
//

import SwiftUI
import SwiftData

enum StandingHoursSummary {
    static func counts(for subject: Subject) -> (present: Int, total: Int) {
        let rows = subject.classList.filter { $0.origin == .summary }
        let total = rows.count
        let present = rows.filter { $0.status == .present }.count
        return (present, total)
    }

}

struct StandingHoursSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let subject: Subject
    var onDone: () -> Void = {}

    @State private var presentText = ""
    @State private var totalText = ""
    @State private var initialPresentText = ""
    @State private var initialTotalText = ""

    private var isDirty: Bool {
        presentText != initialPresentText || totalText != initialTotalText
    }

    private var parsedPresent: Int? { Int(presentText.trimmingCharacters(in: .whitespaces)) }
    private var parsedTotal: Int? { Int(totalText.trimmingCharacters(in: .whitespaces)) }

    private var saveEnabled: Bool {
        guard let total = parsedTotal, total >= 0, total <= 5000,
              let present = parsedPresent, present >= 0 else {
            return false
        }
        return present <= total
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Hours present") {
                        TextField("0", text: $presentText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Hours total") {
                        TextField("0", text: $totalText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                } footer: {
                    Text("Standing hours from before this app. Set total to 0 to clear.")
                    if let present = parsedPresent, let total = parsedTotal, present > total {
                        Text("Present cannot exceed total.")
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Standing hours")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!saveEnabled)
                }
            }
            .interactiveDismissDisabled(isDirty)
            .onAppear {
                let counts = StandingHoursSummary.counts(for: subject)
                presentText = counts.total > 0 ? "\(counts.present)" : ""
                totalText = counts.total > 0 ? "\(counts.total)" : "0"
                initialPresentText = presentText
                initialTotalText = totalText
            }
        }
    }

    private func save() {
        guard let total = parsedTotal, let present = parsedPresent else { return }
        // addSummaryStanding clears + inserts in a single save (total 0 clears).
        let anchor = subject.semester?.startDate ?? .now
        _ = ClassGenerator.addSummaryStanding(
            for: subject,
            presentHours: present,
            totalHours: total,
            anchorDay: anchor,
            in: modelContext
        )
        NotificationScheduler.shared.reschedule(in: modelContext)
        onDone()
        dismiss()
    }
}
