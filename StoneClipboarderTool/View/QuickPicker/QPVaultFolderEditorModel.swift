//
//  QPVaultFolderEditorModel.swift
//  StoneClipboarderTool
//

import SwiftUI

/// State behind the folder card on the Passwords tab (⌥F edits the open
/// folder, ⌥N makes one): name, icon, color, place in the bar, delete.
/// Changes go through VaultManager.
@MainActor
final class QPVaultFolderEditorModel: ObservableObject {
    /// nil while making a new folder.
    private(set) var folderID: UUID?

    @Published var name: String
    @Published var icon: CategoryIcon
    @Published var color: Color
    @Published var isPickingIcon = false
    @Published var isConfirmingDelete = false
    @Published private(set) var position: Int?
    @Published private(set) var count: Int
    /// Entries in the folder (shown when deleting).
    @Published private(set) var entryCount = 0
    /// New passwords go into this folder. On for the first folder.
    @Published var isDefault: Bool
    /// Shown under the name, e.g. an empty name on save.
    @Published var message: String?

    private let vaultManager: VaultManager

    var isNew: Bool { folderID == nil }

    init(folder: VaultFolder?, vaultManager: VaultManager) {
        self.vaultManager = vaultManager
        folderID = folder?.id
        name = folder?.name ?? ""
        icon = folder?.icon ?? VaultFolder.defaultIcon
        color = folder.map(QPVaultFolderBar.color(of:)) ?? .accentColor
        isDefault = folder.map { $0.id == vaultManager.defaultFolderID }
            ?? (vaultManager.folders.isEmpty && vaultManager.defaultFolderID == nil)
        position = nil
        count = 0
        refresh()
    }

    var canMoveEarlier: Bool { (position ?? 0) > 0 }
    var canMoveLater: Bool {
        guard let position else { return false }
        return position < count - 1
    }

    /// Creates or updates the folder; its id, nil when nothing was saved.
    func save() -> UUID? {
        let hex = ItemCategory.hex(from: color)
        if let folderID {
            guard vaultManager.updateFolder(folderID, name: name, icon: icon, colorHex: hex) else { return nil }
            if isDefault {
                vaultManager.setDefaultFolder(folderID)
            } else if vaultManager.defaultFolderID == folderID {
                vaultManager.setDefaultFolder(nil)
            }
            return folderID
        }
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            message = "Give the folder a name."
            return nil
        }
        guard let id = vaultManager.createFolder(name: name, icon: icon, colorHex: hex, isDefault: isDefault) else {
            message = "Couldn't save the folder."
            return nil
        }
        folderID = id
        return id
    }

    /// ⌥↑ / ⌥↓: earlier or later in the bar (left / right).
    func move(by offset: Int) {
        guard let folderID else { return }
        vaultManager.moveFolder(folderID, by: offset)
        refresh()
    }

    /// ⌥↑ until it is the first folder.
    func makeFirst() {
        guard let position else { return }
        move(by: -position)
    }

    /// True when the folder is gone and the card should close.
    func confirmDelete() -> Bool {
        isConfirmingDelete = false
        guard let folderID else { return true }
        guard vaultManager.deleteFolder(folderID) else {
            message = "Couldn't delete the folder."
            return false
        }
        return true
    }

    func requestDelete() {
        guard !isNew else { return }
        isConfirmingDelete = true
    }

    private func refresh() {
        count = vaultManager.folders.count
        position = folderID.flatMap { id in vaultManager.folders.firstIndex { $0.id == id } }
        entryCount = folderID.map { id in vaultManager.entries.filter { $0.isIn(folder: id) }.count } ?? 0
    }
}
