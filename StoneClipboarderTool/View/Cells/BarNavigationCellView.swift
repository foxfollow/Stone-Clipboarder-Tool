//
//  Created by Heorhii Savoiskyi on 08.08.2025.
//

import SwiftUI

struct BarNavigationCellView: View {
    let item: CBItem
    /// Mark formatted text (Keep text formatting is on).
    var showFormatting: Bool = false

    var contentPreview: String {
        return item.displayContent
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                if let title = item.displayTitle {
                    Label(title, systemImage: "tag.fill")
                        .font(.headline)
                        .labelStyle(.titleAndIcon)
                        .lineLimit(1)
                }
                Text(contentPreview)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack {
                    Image(systemName: item.itemType.sfSybmolName)
                        .foregroundStyle(item.itemType.sybmolColor)
                        .imageScale(.small)
                    Text(
                        item.timestamp,
                        format: Date.FormatStyle(date: .abbreviated, time: .shortened)
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    if showFormatting && item.hasFormatting {
                        FormattedTextBadge()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if (item.itemType == .image || item.itemType == .combined || (item.itemType == .file && item.isImageFile)),
               let thumbnail = item.thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(maxWidth: 40, maxHeight: 30)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}
