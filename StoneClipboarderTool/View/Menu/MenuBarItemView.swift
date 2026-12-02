//
//  MenuBarItemView.swift
//  StoneClipboarderTool
//
//  Created by Heorhii Savoiskyi on 14.08.2025.
//

import SwiftUI

struct MenuBarItemView: View {
    let item: CBItem
    /// Mark formatted text (Keep text formatting is on).
    var showFormatting: Bool = false

    private var contentPreview: String {
        let display = item.displayContent
        return display.count > 50 ? String(display.prefix(50)) + "..." : display
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                if let title = item.displayTitle {
                    Label(title, systemImage: "tag.fill")
                        .font(.headline)
                        .labelStyle(.titleAndIcon)
                        .lineLimit(1)
                }
                Text(contentPreview)
                    .font(.system(.body, design: .monospaced))
                    .lineLimit(item.displayTitle == nil ? 2 : 1)
                    .foregroundStyle(.primary)
                if item.itemType != .text, let thumbnail = item.thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxHeight: 100)
                        .cornerRadius(4)
                } else if item.itemType == .file && !item.isImageFile, let fileIcon = item.fileIcon {
                    Image(nsImage: fileIcon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxHeight: 36)
                        .cornerRadius(4)
                }

                Text(item.timestamp, format: Date.FormatStyle(date: .omitted, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if showFormatting && item.hasFormatting {
                FormattedTextBadge()
            }
            Image(systemName: item.itemType.sfSybmolName)
                .foregroundStyle(item.itemType.sybmolColor)
                .imageScale(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onHover { isHovering in
            if isHovering {
                NSCursor.pointingHand.set()
            } else {
                NSCursor.arrow.set()
            }
        }
    }
}
