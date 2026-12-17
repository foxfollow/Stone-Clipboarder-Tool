//
//  QPVaultFolderBar.swift
//  StoneClipboarderTool
//

import SwiftUI

/// The folder chips on the unlocked Passwords tab, in the place of the
/// category bar: All, each folder, No Folder. A click opens one, ⇧-click
/// adds or removes one; ⌥← / ⌥→, ⌥⇧← / ⌥⇧→, ⌥F (edit the open folder) and
/// ⌥N (new folder) come through the picker. A row dropped on a folder
/// joins it; dropped on No Folder it leaves every folder.
struct QPVaultFolderBar: View {
    let folders: [VaultFolder]
    let entries: [VaultPayload]
    let selection: VaultFolderSelection
    let defaultFolderID: UUID?
    /// nil = All; true when ⇧ was held.
    let onClick: (VaultFolderChip?, Bool) -> Void
    let onEdit: (VaultFolder) -> Void
    let onNew: () -> Void
    /// An entry dropped on a chip.
    let onDrop: (UUID, VaultFolderChip) -> Void

    @State private var dropTarget: VaultFolderChip?

    var body: some View {
        HStack(spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        allChip
                        ForEach(VaultFolderChip.chips(
                            folders: folders, entries: entries, keeping: selection.selected), id: \.self
                        ) { chip in
                            chipView(for: chip)
                                .id(chip)
                        }
                        newButton
                    }
                    .padding(.vertical, 1)
                }
                .onChange(of: selection.cursor) { _, newValue in
                    guard let newValue else { return }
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

    private var allChip: some View {
        Button { onClick(nil, false) } label: {
            CategoryChipView(
                name: "All", icon: .symbol("tray.full.fill"), color: .accentColor, count: entries.count,
                isActive: selection.isEmpty)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help("Every password")
    }

    @ViewBuilder
    private func chipView(for chip: VaultFolderChip) -> some View {
        let count = entries.filter(chip.matches).count
        let isActive = selection.selected.contains(chip)
        switch chip {
        case .unfiled:
            Button { onClick(.unfiled, NSEvent.modifierFlags.contains(.shift)) } label: {
                CategoryChipView(name: "No Folder", icon: .symbol("tray"), color: .secondary, count: count, isActive: isActive)
                    .overlay(dropHighlight(for: chip))
            }
            .buttonStyle(.plain)
            .focusable(false)
            .help("Passwords in no folder; drop a row here to take it out of every folder")
            .dropDestination(for: String.self) { items, _ in drop(items, on: chip) } isTargeted: { setTarget(chip, $0) }
        case .folder(let id):
            if let folder = folders.first(where: { $0.id == id }) {
                Button { onClick(chip, NSEvent.modifierFlags.contains(.shift)) } label: {
                    HStack(spacing: 0) {
                        CategoryChipView(
                            name: folder.name, icon: folder.icon, color: Self.color(of: folder), count: count,
                            isActive: isActive)
                    }
                    .overlay(alignment: .topTrailing) {
                        if folder.id == defaultFolderID {
                            Circle()
                                .fill(Color.accentColor)
                                .frame(width: 5, height: 5)
                                .offset(x: 1, y: -1)
                                .help("New passwords go here")
                        }
                    }
                    .overlay(dropHighlight(for: chip))
                }
                .buttonStyle(.plain)
                .focusable(false)
                .help("Open \(folder.name); ⇧-click adds it to the others, ⌥F edits it, drop a row here to add it")
                .dropDestination(for: String.self) { items, _ in drop(items, on: chip) } isTargeted: { setTarget(chip, $0) }
                .contextMenu {
                    Button("Edit Folder…  ⌥F") { onEdit(folder) }
                    Button("New Folder…  ⌥N", action: onNew)
                }
            }
        }
    }

    private func dropHighlight(for chip: VaultFolderChip) -> some View {
        Capsule()
            .stroke(Color.accentColor, lineWidth: 2)
            .opacity(dropTarget == chip ? 1 : 0)
    }

    private func setTarget(_ chip: VaultFolderChip, _ targeted: Bool) {
        if targeted {
            dropTarget = chip
        } else if dropTarget == chip {
            dropTarget = nil
        }
    }

    private func drop(_ items: [String], on chip: VaultFolderChip) -> Bool {
        let ids = items.compactMap(VaultEntryDrag.entryID(from:))
        for id in ids { onDrop(id, chip) }
        dropTarget = nil
        return !ids.isEmpty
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
            .help("⌥← / ⌥→ switch folders, ⌥⇧← / ⌥⇧→ open several, ⇧-click adds one. ⌥F edits the open folder, ⌥N makes one. ⌥1…⌥9 put the selected password into folder 1…9 (again takes it out); drag a row onto a folder to add it.")
    }

    /// The folder's own color, else the accent color.
    static func color(of folder: VaultFolder) -> Color {
        folder.colorHex.flatMap(ItemCategory.nsColor(hex:)).map { Color(nsColor: $0) } ?? .accentColor
    }
}

/// What a dragged Passwords row carries: its id only, never the secret.
enum VaultEntryDrag {
    private static let prefix = "stone-clipboarder-vault-entry:"

    static func text(for id: UUID) -> String {
        prefix + id.uuidString
    }

    static func entryID(from text: String) -> UUID? {
        guard text.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(text.dropFirst(prefix.count)))
    }
}
