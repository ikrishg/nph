//
//  SemesterSwitcherMenu.swift
//  NPH
//

import SwiftData
import SwiftUI

/// Shared semester picker for tab toolbars.
struct SemesterSwitcherMenu: View {
    let semesters: [Semester]
    @Binding var selectedSemesterNumber: Int
    @Binding var selectedSemesterUUID: String
    var onSelected: () -> Void = {}
    var onNewSemester: (() -> Void)?
    var onEditSemester: (() -> Void)?
    var onManageBlackouts: (() -> Void)?

    @State private var showPrivacySupport = false

    private var selectedSemester: Semester? {
        SemesterSelection.resolveStored(
            from: semesters,
            storedNumber: selectedSemesterNumber,
            storedUUIDString: selectedSemesterUUID
        )
    }

    var body: some View {
        Menu {
            ForEach(semesters, id: \.persistentModelID) { semester in
                Button {
                    selectedSemesterNumber = semester.number
                    selectedSemesterUUID = semester.uuid.uuidString
                    onSelected()
                } label: {
                    if semester.number == selectedSemester?.number {
                        Label(semester.name, systemImage: "checkmark")
                    } else {
                        Text(semester.name)
                    }
                }
                .accessibilityAddTraits(
                    semester.number == selectedSemester?.number ? [.isSelected] : []
                )
            }
            if onEditSemester != nil || onManageBlackouts != nil || onNewSemester != nil {
                Divider()
            }
            if let onEditSemester, selectedSemester != nil {
                Button("Edit semester", systemImage: "pencil", action: onEditSemester)
            }
            if let onManageBlackouts, selectedSemester != nil {
                Button("Manage blackouts", systemImage: "calendar.badge.minus", action: onManageBlackouts)
            }
            if let onNewSemester {
                Button("New semester", systemImage: "plus", action: onNewSemester)
            }
            Divider()
            Button("Privacy & Support", systemImage: "lock.shield") {
                showPrivacySupport = true
            }
        } label: {
            Label("Semester", systemImage: "calendar")
        }
        .accessibilityLabel("Semester")
        .accessibilityValue(selectedSemester?.name ?? "None")
        .sheet(isPresented: $showPrivacySupport) {
            PrivacySupportView()
        }
    }
}
