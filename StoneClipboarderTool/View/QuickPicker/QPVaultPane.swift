//
//  QPVaultPane.swift
//  StoneClipboarderTool
//

import SwiftUI

/// The Passwords tab's body: the lock screen, or the decrypted entries.
/// Keys are handled by QuickPickerView; this view only shows state and
/// takes clicks.
struct QPVaultPane: View {
    @ObservedObject var vaultManager: VaultManager
    let entries: [VaultPayload]
    @Binding var selectedIndex: Int
    let revealedID: UUID?
    let searchText: String
    let onUnlock: () -> Void
    let onPaste: () -> Void
    let onEdit: (VaultPayload) -> Void
    /// The row's eye: show or hide its content.
    var onToggleReveal: (VaultPayload) -> Void = { _ in }
    /// ⌃ held: rows show the ⌃1…⌃9 that pastes them.
    var showsPasteNumbers = false
    var folders: [VaultFolder] = []
    /// The open folder chip; rows show their folder only under All.
    var folderFilter: VaultFolderFilter = .all
    /// Context menu "Move to Folder": the entry and its new folder.
    var onMoveToFolder: (VaultPayload, UUID?) -> Void = { _, _ in }

    var body: some View {
        if vaultManager.isUnlocked {
            if entries.isEmpty {
                emptyState
            } else {
                list
            }
        } else {
            lockScreen
        }
    }

    private var lockScreen: some View {
        VStack(spacing: 14) {
            Image(systemName: lockSymbol)
                .font(.system(size: 44))
                .foregroundStyle(Color.accentColor)
            Text("Passwords are locked")
                .font(.headline)
            if vaultManager.usesPassword {
                passwordPrompt
            } else {
                Button(action: onUnlock) {
                    Label("Unlock with Touch ID", systemImage: "touchid")
                }
                .controlSize(.large)
                .disabled(vaultManager.isAuthenticating)
                .focusable(false)
                Text("⏎ to unlock. They lock again when the screen locks or after a while unused.")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }
            if let message = vaultManager.statusMessage {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The hint lives in the Keychain; read it when this screen shows.
        .task(id: vaultManager.usesPassword) { await vaultManager.loadPasswordHint() }
    }

    private var lockSymbol: String {
        if vaultManager.isAuthenticating { return vaultManager.usesPassword ? "hourglass" : "touchid" }
        return vaultManager.usesPassword ? "lock.rectangle" : "lock.fill"
    }

    /// The field itself is the search bar above (it has the cursor).
    @ViewBuilder
    private var passwordPrompt: some View {
        Text("Type your Passwords password in the field above and press ⏎.")
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 40)
        if !vaultManager.passwordHint.isEmpty {
            let hint = vaultManager.passwordHint
            Label("Hint: \(hint)", systemImage: "lightbulb")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 40)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "key.viewfinder")
                .font(.system(size: 44))
                .foregroundStyle(.tertiary)
            if searchText.isEmpty, folderFilter != .all {
                Text(folderFilter == .unfiled ? "Every password is in a folder" : "This folder is empty")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Text("⌥E on a password, then ⌥F, puts it into a folder. ⌥← / ⌥→ switch folders.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            } else if searchText.isEmpty {
                Text("No passwords yet")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Text("Select an item on another tab, press ⌥E and choose Move to Passwords (⌥K).")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            } else {
                Text("No passwords found")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
            if vaultManager.unreadableCount > 0 {
                unreadableNote
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var unreadableNote: some View {
        Text("\(vaultManager.unreadableCount) saved item(s) can't be opened with the current key.")
            .font(.system(size: 11))
            .foregroundStyle(.orange)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                        QPVaultRow(
                            entry: entry, isSelected: index == selectedIndex, isRevealed: entry.id == revealedID,
                            onToggleReveal: { onToggleReveal(entry) },
                            pasteNumber: showsPasteNumbers
                                ? QPTab.passwords.pasteNumber(forRow: index, count: entries.count) : nil,
                            folder: folderFilter == .all ? folder(of: entry) : nil)
                            .id(entry.id)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selectedIndex = index
                                onPaste()
                            }
                            .contextMenu {
                                Button("Paste") {
                                    selectedIndex = index
                                    onPaste()
                                }
                                Button(entry.id == revealedID ? "Hide  ⌥R" : "Show  ⌥R") {
                                    onToggleReveal(entry)
                                }
                                Button("Edit: Name, Folder, Order…  ⌥E") {
                                    selectedIndex = index
                                    onEdit(entry)
                                }
                                if !folders.isEmpty {
                                    Menu("Move to Folder") {
                                        Button("No Folder") { onMoveToFolder(entry, nil) }
                                            .disabled(entry.folderID == nil)
                                        Divider()
                                        ForEach(folders) { folder in
                                            Button(folder.name) { onMoveToFolder(entry, folder.id) }
                                                .disabled(entry.folderID == folder.id)
                                        }
                                    }
                                }
                            }
                    }
                    if vaultManager.unreadableCount > 0 {
                        unreadableNote
                            .padding(.vertical, 8)
                    }
                }
            }
            .onChange(of: selectedIndex) { _, newIndex in
                guard entries.indices.contains(newIndex) else { return }
                let entry = entries[newIndex]
                withAnimation(.easeInOut(duration: 0.15)) {
                    proxy.scrollTo(entry.id, anchor: .center)
                }
            }
        }
    }

    private func folder(of entry: VaultPayload) -> VaultFolder? {
        entry.folderID.flatMap { id in folders.first { $0.id == id } }
    }
}
