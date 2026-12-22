//
//  QPItemRow.swift
//  StoneClipboarderTool
//
//  Created by Heorhii Savoiskyi on 14.08.2025.
//

import SwiftData
import SwiftUI

struct QPItemRow: View {
    let item: CBItem
    let isSelected: Bool
    // True when this row is part of a Shift+Arrow range but is not the
    // current cursor row (the cursor row uses `isSelected`).
    var isInMultiSelection: Bool = false
    var showOCRHint: Bool = false
    var isPinned: Bool = false
    /// Enabled content and regex categories; the row shows up to three
    /// that the item belongs to.
    var badgeCategories: [ItemCategory] = []
    /// Show the detected language's code (the Languages category is on).
    var showLanguage: Bool = false
    /// Category icons, language and app icon in the meta line.
    var showBadges: Bool = true
    /// An image's recognized text under its "[Image - W×H]" line.
    var showImageText: Bool = true
    /// Mark formatted text (Keep text formatting is on).
    var showFormatting: Bool = false
    /// ⌃1…⌃9 pastes this row; set only while ⌃ is held.
    var pasteNumber: Int?
    /// Shows the row in the whole list; set only while the list is filtered.
    var onShowInList: (() -> Void)?

    private var imageTextSnippet: String? {
        guard showImageText, item.itemType != .text else { return nil }
        return item.recognizedTextSnippet
    }

    private static let maxBadges = 3

    private var badges: [ItemCategory] {
        Array(badgeCategories.lazy.filter { $0.matches(item) }.prefix(Self.maxBadges))
    }

    private var typeLabel: String {
        switch item.itemType {
        case .text: return "Text"
        case .image: return "Image"
        case .file: return "File"
        case .combined: return "Combined"
        }
    }

    // OCR is only meaningful on image content.
    private var isImageLike: Bool {
        switch item.itemType {
        case .image, .combined:
            return true
        case .file:
            return item.isImageFile
        case .text:
            return false
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            // Icon or thumbnail
            iconView

            // Content
            VStack(alignment: .leading, spacing: 4) {
                // A titled item shows its title, then one line of content,
                // so the row keeps its height.
                if let title = item.displayTitle {
                    // The tag marks it as the user's label, not the content
                    // that gets pasted.
                    HStack(spacing: 5) {
                        Image(systemName: "tag.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.accentColor)
                        Text(title)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                            .foregroundStyle(.primary)
                    }
                    Text(item.displayContent)
                        .font(.system(size: 11))
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                } else if let snippet = imageTextSnippet {
                    // The image's own text says more than its size.
                    Text(item.displayContent)
                        .font(.system(size: 13))
                        .lineLimit(1)
                        .foregroundStyle(.primary)
                    HStack(spacing: 4) {
                        Image(systemName: "text.viewfinder")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                        Text(snippet)
                            .font(.system(size: 11))
                            .lineLimit(1)
                            .foregroundStyle(.secondary)
                    }
                    .help("Text in the image")
                } else {
                    Text(item.displayContent)
                        .font(.system(size: 13))
                        .lineLimit(2)
                        .foregroundStyle(.primary)
                }

                HStack(spacing: 4) {
                    Text(item.timestamp, style: .relative)
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    Text("·")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)

                    Text(typeLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    if showFormatting && item.hasFormatting {
                        FormattedTextBadge()
                    }

                    if showBadges {
                        categoryBadges
                    }

                    Spacer()

                    if item.isFavorite {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.red)
                    }

                    if isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }

            Spacer()

            // Inline action hints on the selected row: ⌥⏎ OCR (image-like
            // items only, when enabled in settings), then ⏎ Paste.
            if isSelected {
                HStack(spacing: 4) {
                    if let onShowInList {
                        QPShowInListButton(action: onShowInList)
                    }
                    if showOCRHint && isImageLike {
                        Text("OCR:")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        rowKeyBadge("⌥⏎", help: "Extract text (OCR)")
                    }
                    rowKeyBadge("⌥E", help: "Edit title, favorite and favorite order")
                    rowKeyBadge("⏎", help: "Paste")
                }
            }
            if let pasteNumber {
                pasteNumberLabel(pasteNumber)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(backgroundFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(borderStroke, lineWidth: 1)
        )
    }

    /// Category icons, the language code and the source app's icon.
    @ViewBuilder
    private var categoryBadges: some View {
        ForEach(badges) { category in
            CategoryIconView(icon: category.icon, color: category.color, size: 9)
                .help(category.name)
        }
        if showLanguage, let language = item.languageCode {
            Text(language.uppercased())
                .font(.system(size: 8, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 3)
                .background(
                    RoundedRectangle(cornerRadius: 2)
                        .stroke(Color.secondary.opacity(0.4), lineWidth: 0.5)
                )
                .help(ItemCategory.languageName(language))
        }
        if let bundleID = item.sourceAppBundleID {
            Group {
                if let icon = AppIconCache.icon(for: bundleID) {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 12, height: 12)
                } else {
                    Image(systemName: "app")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
            }
            .help("Copied from \(item.sourceAppName ?? bundleID)")
        }
    }

    private var backgroundFill: Color {
        if isSelected { return Color.accentColor.opacity(0.2) }
        if isInMultiSelection { return Color.accentColor.opacity(0.1) }
        return Color.clear
    }

    private var borderStroke: Color {
        if isSelected { return Color.accentColor.opacity(0.5) }
        if isInMultiSelection { return Color.accentColor.opacity(0.25) }
        return Color.clear
    }

    private func pasteNumberLabel(_ number: Int) -> some View {
        rowKeyBadge("⌃\(number)", help: "⌃\(number) pastes this item")
    }

    private func rowKeyBadge(_ key: String, help: String) -> some View {
        Text(key)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.primary.opacity(0.08))
            )
            .help(help)
    }

    @ViewBuilder
    private var iconView: some View {
        if item.itemType == .image || (item.itemType == .file && item.isImageFile) {
            Group {
                if let thumbnail = item.thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: item.itemType.sfSybmolName)
                        .font(.title2)
                        .foregroundStyle(item.itemType.sybmolColor)
                }
            }
            .frame(width: 40, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
            )
        } else {
            Image(systemName: item.itemType.sfSybmolName)
                .font(.system(size: 18))
                .foregroundStyle(item.itemType.sybmolColor)
                .frame(width: 40, height: 40)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(item.itemType.sybmolColor.opacity(0.12))
                )
        }
    }
}

#Preview {
    let sampleImageData = Data(
        base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR42mP8//8/AwAI/wP+z4kAAAAASUVORK5CYII="
    )
    QPItemRow(
        item: CBItem(
            timestamp: Date(), content: nil, imageData: sampleImageData, fileData: nil,
            fileName: nil, fileUTI: nil, itemType: .image, isFavorite: false, orderIndex: 0),
        isSelected: false)
}
