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
    /// Class identity for VoiceOver ("CSC235, 11:00–12:00") — without it every
    /// row's buttons are indistinguishable in the rotor/buttons list.
    var contextLabel: String = ""

    var body: some View {
        HStack(spacing: 8) {
            Button("Present", action: onPresent)
                .buttonStyle(.borderedProminent)
                .tint(AttendanceStandingColor.adaptiveGreenText)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel(contextLabel.isEmpty ? "Mark present" : "Mark present, \(contextLabel)")
            Button("Absent", action: onAbsent)
                .buttonStyle(.bordered)
                .tint(AttendanceStandingColor.adaptiveRedText)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel(contextLabel.isEmpty ? "Mark absent" : "Mark absent, \(contextLabel)")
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
                    onAbsent: { attemptSetStatus(.absent) },
                    contextLabel: classContextLabel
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
                .accessibilityLabel("\(classContextLabel), attendance \(instance.status.rawValue)\(claimContextLabel)")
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

    private var classContextLabel: String {
        let code = instance.subject?.displayCode ?? "Class"
        let time = ClassTimeFormat.range(start: instance.start, end: instance.end)
        return "\(code), \(time)"
    }

    private var claimContextLabel: String {
        guard let claim = instance.claim else { return "" }
        let typeName: String
        switch claim.type {
        case .extracurricular: typeName = "Extracurricular"
        case .medical: typeName = "Medical"
        case .cpcg: typeName = "Placement"
        }
        return ", \(typeName) claim, \(claim.status.rawValue)"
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
                .foregroundStyle(AttendanceStandingColor.adaptiveGreenText)
        case .absent:
            Label(absentTitle, systemImage: "xmark.circle.fill")
                .labelStyle(.titleAndIcon)
                .font(.subheadline)
                .foregroundStyle(ClaimDisplayColor.absentTint(for: instance.claim))
                .lineLimit(2)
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
        case .cpcg: return "Placement"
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
                    .tint(AttendanceStandingColor.adaptiveGreenText)
                }
                if instance.status != .absent {
                    Button {
                        attemptMark(.absent)
                    } label: {
                        Label("Absent", systemImage: "xmark")
                    }
                    .tint(AttendanceStandingColor.adaptiveRedText)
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
                        Label(instance.claim == nil ? "Plan claim" : "Edit claim", systemImage: "paperclip")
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
