//
//  VaultFolder.swift
//  StoneClipboarderTool
//
//  Folders on the Passwords tab.
//

import Foundation

/// A folder of Passwords entries. Folders are vault content like the
/// entries: their names can say what is stored, so they are sealed into
/// `Vault/folders.sctv` (`VaultFolderIndex`) and exist only while the vault
/// is unlocked. An entry can be in several folders (`VaultPayload.folderIDs`).
struct VaultFolder: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var icon: CategoryIcon
    /// "#RRGGBB"; nil = the accent color.
    var colorHex: String?

    static let defaultIcon = CategoryIcon.symbol("folder.fill")

    init(id: UUID = UUID(), name: String, icon: CategoryIcon = VaultFolder.defaultIcon, colorHex: String? = nil) {
        self.id = id
        self.name = name
        self.icon = icon
        self.colorHex = colorHex
    }
}

/// Everything sealed into `folders.sctv`. A struct, not a bare array, so
/// later fields decode as optional.
struct VaultFolderIndex: Codable, Equatable, Sendable {
    /// In bar order; the first is the leftmost.
    var folders: [VaultFolder] = []
    /// Where new passwords go (⌥K); nil = no folder.
    var defaultFolderID: UUID?
}

/// A folder chip on the Passwords tab. No chip on means All.
enum VaultFolderChip: Hashable, Sendable {
    case folder(UUID)
    /// Entries in no folder.
    case unfiled

    func matches(_ entry: VaultPayload) -> Bool {
        switch self {
        case .folder(let id): return entry.isIn(folder: id)
        case .unfiled: return entry.isUnfiled
        }
    }

    /// The chips of the bar after All, in order: each folder, then No Folder
    /// while there are folders and some entry is in none, or while it is on
    /// (`keeping`), so filing its last entry doesn't drop the chip.
    static func chips(
        folders: [VaultFolder], entries: [VaultPayload], keeping selected: Set<VaultFolderChip> = []
    ) -> [VaultFolderChip] {
        var chips: [VaultFolderChip] = folders.map { .folder($0.id) }
        if !folders.isEmpty, selected.contains(.unfiled) || entries.contains(where: \.isUnfiled) {
            chips.append(.unfiled)
        }
        return chips
    }
}

/// The folder chips that are on (⌥←/→, ⌥⇧←/→, click, ⇧-click).
typealias VaultFolderSelection = ChipSelectionOf<VaultFolderChip>

extension ChipSelectionOf where Chip == VaultFolderChip {
    /// Nothing on lists every entry; otherwise an entry in any chip that is on.
    func matches(_ entry: VaultPayload) -> Bool {
        selected.isEmpty || selected.contains { $0.matches(entry) }
    }

    /// Only `chip` on.
    static func only(_ chip: VaultFolderChip) -> Self {
        Self(selected: [chip], cursor: chip, anchor: nil)
    }

    /// The one folder on, if exactly one folder is.
    var singleFolderID: UUID? {
        guard selected.count == 1, case .folder(let id) = selected.first else { return nil }
        return id
    }
}
