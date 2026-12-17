//
//  VaultStartFolder.swift
//  StoneClipboarderTool
//

import Foundation

/// Which folder the Passwords tab opens in. Raw values are stored: never
/// rename them.
enum VaultStartFolder: String, Codable, CaseIterable {
    /// Every entry (the default).
    case all = "all"
    /// The first folder in the bar, or All without folders.
    case first = "first"
    /// The folder new passwords go into, or All without one.
    case defaultFolder = "defaultFolder"
    /// The folders last open on the tab since the vault was unlocked.
    case lastUsed = "lastUsed"

    var displayName: String {
        switch self {
        case .all: return "All passwords"
        case .first: return "The first folder"
        case .defaultFolder: return "The folder for new passwords"
        case .lastUsed: return "The folder used last"
        }
    }

    /// The chips to open with. `last` is what was last open on the tab.
    func selection(
        folders: [VaultFolder], defaultFolderID: UUID?, last: VaultFolderSelection?
    ) -> VaultFolderSelection {
        switch self {
        case .all:
            return VaultFolderSelection()
        case .first:
            return folders.first.map { .only(.folder($0.id)) } ?? VaultFolderSelection()
        case .defaultFolder:
            guard let id = defaultFolderID, folders.contains(where: { $0.id == id }) else {
                return VaultFolderSelection()
            }
            return .only(.folder(id))
        case .lastUsed:
            guard var last else { return VaultFolderSelection() }
            let known = Set(folders.map(\.id))
            last.keep(only: Array(last.selected).filter { chip in
                if case .folder(let id) = chip { return known.contains(id) }
                return true
            })
            return last
        }
    }
}
