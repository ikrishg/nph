//
//  AttendanceStatusControl.swift
//  NPH
//
//  Tap to change attendance any time — Present / Absent / Clear.
//

import SwiftUI
import SwiftData

struct AttendanceStatusControl: View {
    @Environment(\.modelContext) private var modelContext
    let instance: ClassInstance
    var onChanged: () -> Void = {}

    var body: some View {
        Menu {
            Button {
                setStatus(.present)
            } label: {
                Label("Present", systemImage: "checkmark.circle.fill")
            }
            Button {
                setStatus(.absent)
            } label: {
                Label("Absent", systemImage: "xmark.circle.fill")
            }
            if instance.status != .unmarked {
                Button(role: .destructive) {
                    setStatus(.unmarked)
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

    private func setStatus(_ status: AttendanceStatus) {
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
        case .extracurricular: return "Extra"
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

    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if instance.status != .present {
                    Button {
                        AttendanceMarking.mark(instance, status: .present, in: modelContext)
                        onChanged()
                    } label: {
                        Label("Present", systemImage: "checkmark")
                    }
                    .tint(.green)
                }
                if instance.status != .absent {
                    Button {
                        AttendanceMarking.mark(instance, status: .absent, in: modelContext)
                        onChanged()
                    } label: {
                        Label("Absent", systemImage: "xmark")
                    }
                    .tint(.red)
                }
                if instance.status != .unmarked {
                    Button {
                        AttendanceMarking.mark(instance, status: .unmarked, in: modelContext)
                        onChanged()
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
