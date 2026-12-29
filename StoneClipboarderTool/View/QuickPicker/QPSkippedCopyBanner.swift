//
//  QPSkippedCopyBanner.swift
//  StoneClipboarderTool
//

import SwiftUI

/// A row above the history saying that the latest copy isn't in it, and
/// why. As high as an item row, but not one: the arrows and ⏎ skip it.
struct QPSkippedCopyBanner: View {
    @ObservedObject var clipboardManager: ClipboardManager
    /// Opens Settings at the row that changes it.
    let onOpenSettings: (SkippedCopy) -> Void
    /// "Don't Show Again": switches the notice off in Settings.
    let onDisable: () -> Void
    /// Called after every button, to give the search its cursor back.
    let onDone: () -> Void

    var body: some View {
        if let copy = clipboardManager.skippedCopy {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.orange.opacity(0.15))
                    .frame(width: 40, height: 40)
                    .overlay(
                        Image(systemName: copy.reason == .confidential ? "key.slash" : "exclamationmark.triangle")
                            .font(.system(size: 18))
                            .foregroundStyle(.orange))

                VStack(alignment: .leading, spacing: 4) {
                    Text(copy.title)
                        .font(.system(size: 13))
                        .lineLimit(2)
                    HStack(spacing: 6) {
                        Text(copy.date, style: .relative)
                            .foregroundStyle(.secondary)
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Button("Change in Settings…") { onOpenSettings(copy) }
                            .foregroundStyle(Color.accentColor)
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Button("Don't Show Again") {
                            onDisable()
                            clipboardManager.dismissSkippedCopy()
                            onDone()
                        }
                        .foregroundStyle(Color.accentColor)
                        .help("Can be switched on again in Settings → General")
                    }
                    .font(.caption)
                    .buttonStyle(.plain)
                    .lineLimit(1)
                }

                Spacer(minLength: 0)

                Button {
                    clipboardManager.dismissSkippedCopy()
                    onDone()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Close")
                .accessibilityLabel("Close")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color.orange.opacity(0.06))
            .overlay(alignment: .bottom) { Divider() }
        }
    }
}
