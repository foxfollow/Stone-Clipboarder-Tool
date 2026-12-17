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
    /// The folder last open on the tab since the vault was unlocked.
    case lastUsed = "lastUsed"

    var displayName: String {
        switch self {
        case .all: return "All passwords"
        case .first: return "The first folder"
        case .lastUsed: return "The folder used last"
        }
    }

    /// The filter to open with. `last` is the folder last open on the tab.
    func filter(folders: [VaultFolder], last: VaultFolderFilter?) -> VaultFolderFilter {
        switch self {
        case .all:
            return .all
        case .first:
            return folders.first.map { .folder($0.id) } ?? .all
        case .lastUsed:
            guard let last else { return .all }
            if case .folder(let id) = last, !folders.contains(where: { $0.id == id }) { return .all }
            return last
        }
    }
}
