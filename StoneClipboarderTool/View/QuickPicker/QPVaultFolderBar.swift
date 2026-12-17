//
//  QPVaultFolderBar.swift
//  StoneClipboarderTool
//

import SwiftUI

/// The folder chips on the unlocked Passwords tab, in the place of the
/// category bar: All, each folder, No Folder. A click opens one; ⌥← / ⌥→,
/// ⌥F (edit the open folder) and ⌥N (new folder) come through the picker.
struct QPVaultFolderBar: View {
    let folders: [VaultFolder]
    let entries: [VaultPayload]
    let selection: VaultFolderFilter
    let onSelect: (VaultFolderFilter) -> Void
    let onEdit: (VaultFolder) -> Void
    let onNew: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(VaultFolderFilter.options(folders: folders, entries: entries, keeping: selection), id: \.self) { option in
                            chip(for: option)
                                .id(option)
                        }
                        newButton
                    }
                    .padding(.vertical, 1)
                }
                .onChange(of: selection) { _, newValue in
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo(newValue, anchor: .center)
                    }
                }
            }
            hint
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
        .background(Color(NSColor.controlBackgroundColor))
    }

    @ViewBuilder
    private func chip(for option: VaultFolderFilter) -> some View {
        let count = entries.filter(option.matches).count
        switch option {
        case .all:
            Button { onSelect(.all) } label: {
                CategoryChipView(
                    name: "All", icon: .symbol("tray.full.fill"), color: .accentColor, count: count,
                    isActive: selection == .all)
            }
            .buttonStyle(.plain)
            .focusable(false)
            .help("Every password")
        case .unfiled:
            Button { onSelect(.unfiled) } label: {
                CategoryChipView(
                    name: "No Folder", icon: .symbol("tray"), color: .secondary, count: count,
                    isActive: selection == .unfiled)
            }
            .buttonStyle(.plain)
            .focusable(false)
            .help("Passwords in no folder")
        case .folder(let id):
            if let folder = folders.first(where: { $0.id == id }) {
                Button { onSelect(option) } label: {
                    CategoryChipView(
                        name: folder.name, icon: folder.icon, color: Self.color(of: folder), count: count,
                        isActive: selection == option)
                }
                .buttonStyle(.plain)
                .focusable(false)
                .help("Open \(folder.name); ⌥F edits it")
                .contextMenu {
                    Button("Edit Folder…  ⌥F") { onEdit(folder) }
                    Button("New Folder…  ⌥N", action: onNew)
                }
            }
        }
    }

    private var newButton: some View {
        Button(action: onNew) {
            HStack(spacing: 3) {
                Image(systemName: "plus")
                    .font(.system(size: 9, weight: .semibold))
                if folders.isEmpty {
                    Text("New Folder")
                        .font(.system(size: 10, weight: .medium))
                }
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .overlay(
                Capsule().stroke(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help("New folder (⌥N)")
    }

    private var hint: some View {
        Text(folders.isEmpty ? "⌥N" : "⌥←→  ⌥F")
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.primary.opacity(0.08))
            )
            .foregroundStyle(.tertiary)
            .help("⌥← / ⌥→ switch folders, ⌥F edits the open folder, ⌥N makes a new one. In an entry's ⌥E editor, ⌥F / ⌥⇧F move it to the next or previous folder.")
    }

    /// The folder's own color, else the accent color.
    static func color(of folder: VaultFolder) -> Color {
        folder.colorHex.flatMap(ItemCategory.nsColor(hex:)).map { Color(nsColor: $0) } ?? .accentColor
    }
}
