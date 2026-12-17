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
/// is unlocked. An entry is in at most one folder (`VaultPayload.folderID`).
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

/// Everything sealed into `folders.sctv`: the folders in bar order.
/// A struct, not a bare array, so later fields decode as optional.
struct VaultFolderIndex: Codable, Equatable, Sendable {
    var folders: [VaultFolder] = []
}

/// What the Passwords tab lists: every entry, one folder, or the entries
/// in no folder.
enum VaultFolderFilter: Hashable, Sendable {
    case all
    case folder(UUID)
    case unfiled

    func matches(_ entry: VaultPayload) -> Bool {
        switch self {
        case .all: return true
        case .folder(let id): return entry.folderID == id
        case .unfiled: return entry.folderID == nil
        }
    }

    /// The folder an entry added from here goes into.
    var folderID: UUID? {
        if case .folder(let id) = self { return id }
        return nil
    }

    /// The chips of the bar, in order: All, each folder, then No Folder
    /// while there are folders and some entry is in none, or while it is
    /// open (`keeping`), so filing its last entry doesn't drop the chip.
    static func options(
        folders: [VaultFolder], entries: [VaultPayload], keeping open: VaultFolderFilter? = nil
    ) -> [VaultFolderFilter] {
        var options: [VaultFolderFilter] = [.all]
        options += folders.map { .folder($0.id) }
        if !folders.isEmpty, open == .unfiled || entries.contains(where: { $0.folderID == nil }) {
            options.append(.unfiled)
        }
        return options
    }

    /// ⌥← / ⌥→: the neighbor in `options`, wrapping around. A filter that
    /// is gone (deleted folder) starts again from All.
    func step(_ step: Int, in options: [VaultFolderFilter]) -> VaultFolderFilter {
        guard !options.isEmpty else { return .all }
        guard let index = options.firstIndex(of: self) else { return .all }
        return options[(index + step % options.count + options.count) % options.count]
    }

    /// The folder after `current` for ⌥F in the entry editor: none, then each
    /// folder in order, wrapping (backwards with a negative step).
    static func nextFolderID(after current: UUID?, step: Int, folders: [VaultFolder]) -> UUID? {
        let ids: [UUID?] = [nil] + folders.map(\.id)
        let index = ids.firstIndex(of: current) ?? 0
        return ids[(index + step % ids.count + ids.count) % ids.count]
    }
}
