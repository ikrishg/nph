//
//  BulkSelectionBar.swift
//  NPH
//

import SwiftUI

/// Actions for multi-select. Uses safeAreaInset — not `.bottomBar` — so it sits above the tab bar.
struct BulkSelectionBar: View {
    var selectedCount: Int
    var onMarkPresent: (() -> Void)? = nil
    var onMarkAbsent: (() -> Void)? = nil
    var onFileClaims: () -> Void
    var onDelete: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            if let onMarkPresent {
                Button("Present", action: onMarkPresent)
                    .frame(minHeight: 44)
                    .disabled(selectedCount == 0)
            }
            if let onMarkAbsent {
                Button("Absent", action: onMarkAbsent)
                    .frame(minHeight: 44)
                    .disabled(selectedCount == 0)
            }
            Button("File claims", action: onFileClaims)
                .frame(minHeight: 44)
                .disabled(selectedCount == 0)
            Spacer(minLength: 0)
            Button("Delete", role: .destructive, action: onDelete)
                .frame(minHeight: 44)
                .disabled(selectedCount == 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .top) {
            Divider()
        }
        .accessibilityElement(children: .contain)
    }
}
