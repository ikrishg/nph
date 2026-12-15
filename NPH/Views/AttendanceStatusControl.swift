//
//  AttendanceStatusControl.swift
//  NPH
//
//  Tap to change attendance any time — Present / Absent / Clear.
//

import SwiftUI
import SwiftData

struct AttendanceQuickMarkButtons: View {
    var onPresent: () -> Void
    var onAbsent: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button("Present", action: onPresent)
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .frame(minWidth: 44, minHeight: 44)
            Button("Absent", action: onAbsent)
                .buttonStyle(.bordered)
                .tint(.red)
                .frame(minWidth: 44, minHeight: 44)
        }
    }
}

struct AttendanceStatusControl: View {
    @Environment(\.modelContext) private var modelContext
    let instance: ClassInstance
    var onChanged: () -> Void = {}

    @State private var confirmClaimRemoval = false
    @State private var pendingStatus: AttendanceStatus?

    var body: some View {
        Group {
            if instance.status == .unmarked {
                AttendanceQuickMarkButtons(
                    onPresent: { attemptSetStatus(.present) },
                    onAbsent: { attemptSetStatus(.absent) }
                )
            } else {
                Menu {
                    Button {
                        attemptSetStatus(.present)
                    } label: {
                        Label("Present", systemImage: "checkmark.circle.fill")
                    }
                    Button {
                        attemptSetStatus(.absent)
                    } label: {
                        Label("Absent", systemImage: "xmark.circle.fill")
                    }
                    if instance.status != .unmarked {
                        Button(role: .destructive) {
                            attemptSetStatus(.unmarked)
                        } label: {
                            Label("Clear", systemImage: "circle")
                        }
                    }
                } label: {
                    statusLabel
                        .contentShape(Rectangle())
                        .frame(minWidth: 44, minHeight: 44)
                        .padding(.horizontal, 4)
                }
                .accessibilityLabel("Attendance \(instance.status.rawValue)")
                .accessibilityHint("Change attendance")
            }
        }
        .confirmationDialog(
            claimRemovalTitle,
            isPresented: $confirmClaimRemoval,
            titleVisibility: .visible
        ) {
            Button(claimRemovalConfirmLabel, role: .destructive) {
                if let pendingStatus {
                    applyStatus(pendingStatus)
                }
                pendingStatus = nil
            }
            Button("Cancel", role: .cancel) {
                pendingStatus = nil
            }
        } message: {
            Text(claimRemovalMessage)
        }
    }

    private var claimRemovalTitle: String {
        if pendingStatus == .unmarked {
            return "Clear attendance"
        }
        return "Mark present"
    }

    private var claimRemovalConfirmLabel: String {
        pendingStatus == .unmarked ? "Clear" : "Mark present"
    }

    private var claimRemovalMessage: String {
        if pendingStatus == .unmarked {
            return "Clearing attendance removes this claim."
        }
        return "Marking present removes this claim."
    }

    private func attemptSetStatus(_ status: AttendanceStatus) {
        if AttendanceMarking.claimWouldBeRemoved(instance, newStatus: status) {
            pendingStatus = status
            confirmClaimRemoval = true
        } else {
            applyStatus(status)
        }
    }

    private func applyStatus(_ status: AttendanceStatus) {
        AttendanceMarking.mark(instance, status: status, in: modelContext)
        onChanged()
    }

    @ViewBuilder
    private var statusLabel: some View {
        switch instance.status {
        case .present:
            Label("Present", systemImage: "checkmark.circle.fill")
                .labelStyle(.titleAndIcon)
                .font(.subheadline)
                .foregroundStyle(.green)
        case .absent:
            Label(absentTitle, systemImage: "xmark.circle.fill")
                .labelStyle(.titleAndIcon)
                .font(.subheadline)
                .foregroundStyle(ClaimDisplayColor.absentTint(for: instance.claim))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        case .unmarked:
            Label("Mark", systemImage: "circle")
                .labelStyle(.titleAndIcon)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var absentTitle: String {
        guard let claim = instance.claim, claim.status != .rejected else {
            return "Absent"
        }
        switch claim.type {
        case .extracurricular: return "Extracurricular"
        case .medical: return "Medical"
        case .cpcg: return "CPCG"
        }
    }
}

/// Swipe actions shared by day list and subject history.
struct AttendanceSwipeModifier: ViewModifier {
    @Environment(\.modelContext) private var modelContext
    let instance: ClassInstance
    var onClaim: (() -> Void)?
    var onDelete: (() -> Void)?
    var onChanged: () -> Void = {}

    @State private var confirmClaimRemoval = false
    @State private var pendingStatus: AttendanceStatus?

    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if instance.status != .present {
                    Button {
                        attemptMark(.present)
                    } label: {
                        Label("Present", systemImage: "checkmark")
                    }
                    .tint(.green)
                }
                if instance.status != .absent {
                    Button {
                        attemptMark(.absent)
                    } label: {
                        Label("Absent", systemImage: "xmark")
                    }
                    .tint(.red)
                }
                if instance.status != .unmarked {
                    Button {
                        attemptMark(.unmarked)
                    } label: {
                        Label("Clear", systemImage: "circle")
                    }
                    .tint(.gray)
                }
                if let onDelete {
                    Button(role: .destructive, action: onDelete) {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
            .swipeActions(edge: .leading) {
                if instance.status != .present, let onClaim {
                    Button(action: onClaim) {
                        Label(instance.claim == nil ? "Claim" : "Edit claim", systemImage: "paperclip")
                    }
                    .tint(.blue)
                }
            }
            .contextMenu {
                if instance.status != .present, let onClaim {
                    Button(action: onClaim) {
                        Label(instance.claim == nil ? "File claim" : "Edit claim", systemImage: "paperclip")
                    }
                }
                if let onDelete {
                    Button(role: .destructive, action: onDelete) {
                        Label("Delete class", systemImage: "trash")
                    }
                }
            }
            .confirmationDialog(
                pendingStatus == .unmarked ? "Clear attendance" : "Mark present",
                isPresented: $confirmClaimRemoval,
                titleVisibility: .visible
            ) {
                Button(pendingStatus == .unmarked ? "Clear" : "Mark present", role: .destructive) {
                    if let pendingStatus {
                        AttendanceMarking.mark(instance, status: pendingStatus, in: modelContext)
                        onChanged()
                    }
                    pendingStatus = nil
                }
                Button("Cancel", role: .cancel) {
                    pendingStatus = nil
                }
            } message: {
                Text(
                    pendingStatus == .unmarked
                        ? "Clearing attendance removes this claim."
                        : "Marking present removes this claim."
                )
            }
    }

    private func attemptMark(_ status: AttendanceStatus) {
        if AttendanceMarking.claimWouldBeRemoved(instance, newStatus: status) {
            pendingStatus = status
            confirmClaimRemoval = true
        } else {
            AttendanceMarking.mark(instance, status: status, in: modelContext)
            onChanged()
        }
    }
}

extension View {
    func attendanceSwipe(
        instance: ClassInstance,
        onClaim: (() -> Void)? = nil,
        onDelete: (() -> Void)? = nil,
        onChanged: @escaping () -> Void = {}
    ) -> some View {
        modifier(
            AttendanceSwipeModifier(
                instance: instance,
                onClaim: onClaim,
                onDelete: onDelete,
                onChanged: onChanged
            )
        )
    }
}
