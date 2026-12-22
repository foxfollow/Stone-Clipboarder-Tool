//
//  QPShowInListButton.swift
//  StoneClipboarderTool
//

import SwiftUI

/// On the selected row of a filtered list: leaves the search and shows the
/// row among its neighbors in the whole list (⌥S).
struct QPShowInListButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: "list.bullet")
                    .font(.system(size: 9, weight: .semibold))
                Text("⌥S")
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.primary.opacity(0.08))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .fixedSize()
        .help("Show in the list, without the search (⌥S)")
    }
}
