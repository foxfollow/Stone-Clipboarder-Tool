//
//  PasswordFoldersSettingsSection.swift
//  StoneClipboarderTool
//

import SwiftUI

/// Settings → Passwords → Folders: how the Passwords tab uses folders, and
/// (unlocked) the folders themselves: order, the one new passwords go
/// into, rename, icon, color, delete. Folder names are sealed with the
/// passwords, so the list needs the vault unlocked.
struct PasswordFoldersSettingsSection: View {
    @EnvironmentObject var settingsManager: SettingsManager
    @EnvironmentObject var vaultManager: VaultManager

    @State private var password = ""
    @State private var sheet: FolderSheetTarget?
    @State private var folderToDelete: VaultFolder?
    @State private var deleteFailed = false

    var body: some View {
        Section("Folders") {
            Text("Sort passwords into folders; one password can be in several. On the Passwords tab ⌥← / ⌥→ switch folders (⌥⇧ opens several), ⌥1…⌥9 put the selected password into folder 1…9 or take it out, a row dragged onto a folder joins it, ⌥F edits the open folder and ⌥N makes one.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Picker("Open the Passwords tab in", selection: $settingsManager.vaultStartFolder) {
                ForEach(VaultStartFolder.allCases, id: \.self) { choice in
                    Text(choice.displayName).tag(choice)
                }
            }
            .pickerStyle(.menu)
            .settingsAnchor("passwords.startFolder")

            Toggle(isOn: $settingsManager.vaultSearchAllFolders) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Search every folder")
                    Text(settingsManager.vaultSearchAllFolders
                         ? "Typing on the Passwords tab finds passwords in any folder."
                         : "Typing searches only the open folders.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .settingsAnchor("passwords.searchAllFolders")

            if vaultManager.isUnlocked {
                unlockedContent
            } else {
                lockedContent
            }
        }
        .sheet(item: $sheet) { target in
            VaultFolderSheet(folder: target.folder)
                .environmentObject(vaultManager)
        }
        .confirmationDialog(
            "Delete the folder \(folderToDelete?.name ?? "")?",
            isPresented: Binding(get: { folderToDelete != nil }, set: { if !$0 { folderToDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete Folder", role: .destructive) {
                if let folder = folderToDelete { deleteFailed = !vaultManager.deleteFolder(folder.id) }
                folderToDelete = nil
            }
            Button("Cancel", role: .cancel) { folderToDelete = nil }
        } message: {
            Text("Its passwords stay: in their other folders, or in none.")
        }
        // A folder name may not stay on screen once the vault locks.
        .onChange(of: vaultManager.isUnlocked) { _, unlocked in
            guard !unlocked else { return }
            folderToDelete = nil
            deleteFailed = false
            password = ""
        }
    }

    // MARK: - Locked

    @ViewBuilder
    private var lockedContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Folder names are encrypted with your passwords. Unlock to see and arrange them.", systemImage: "lock.fill")
                .font(.caption)
                .foregroundColor(.secondary)
            if vaultManager.usesPassword {
                HStack {
                    SecureField("Passwords password", text: $password)
                        .frame(maxWidth: 220)
                        .onSubmit(unlockWithPassword)
                    Button("Unlock", action: unlockWithPassword)
                        .disabled(password.isEmpty || vaultManager.isAuthenticating)
                }
            } else {
                Button {
                    Task { await vaultManager.unlock(reason: "manage your password folders") }
                } label: {
                    Label("Unlock to Manage Folders", systemImage: "touchid")
                }
                .disabled(vaultManager.isAuthenticating)
            }
            if let message = vaultManager.statusMessage {
                Text(message)
                    .font(.caption)
                    .foregroundColor(.red)
            }
        }
        .settingsAnchor("passwords.folders")
    }

    private func unlockWithPassword() {
        let typed = password
        guard !typed.isEmpty else { return }
        Task {
            await vaultManager.unlock(password: typed)
            password = ""
        }
    }

    // MARK: - Unlocked

    @ViewBuilder
    private var unlockedContent: some View {
        Picker("New passwords go into", selection: Binding(
            get: { vaultManager.defaultFolderID },
            set: { vaultManager.setDefaultFolder($0) })
        ) {
            Text("No folder").tag(UUID?.none)
            ForEach(vaultManager.folders) { folder in
                Text(folder.name).tag(UUID?.some(folder.id))
            }
        }
        .pickerStyle(.menu)
        .disabled(vaultManager.folders.isEmpty)
        .help("Where ⌥K (Move to Passwords) puts a new password")
        .settingsAnchor("passwords.defaultFolder")

        VStack(alignment: .leading, spacing: 0) {
            if vaultManager.folders.isEmpty {
                Text("No folders yet.")
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 4)
            }
            ForEach(Array(vaultManager.folders.enumerated()), id: \.element.id) { index, folder in
                folderRow(folder, index: index)
                if index < vaultManager.folders.count - 1 {
                    Divider()
                }
            }
        }
        .settingsAnchor("passwords.folders")

        if deleteFailed {
            Text("Couldn't delete the folder.")
                .font(.caption)
                .foregroundColor(.red)
        }

        HStack {
            Button("New Folder…") { sheet = FolderSheetTarget(folder: nil) }
            Spacer()
            Text("The first folder is the leftmost on the Passwords tab.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    private func folderRow(_ folder: VaultFolder, index: Int) -> some View {
        let count = vaultManager.entries.filter { $0.isIn(folder: folder.id) }.count
        let isDefault = folder.id == vaultManager.defaultFolderID
        return HStack(spacing: 10) {
            CategoryIconView(icon: folder.icon, color: QPVaultFolderBar.color(of: folder), size: 13)
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(QPVaultFolderBar.color(of: folder).opacity(0.12))
                )
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(folder.name)
                    if index < 9 {
                        Text("⌥\(index + 1)")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.tertiary)
                    }
                }
                Text(count == 1 ? "1 password" : "\(count) passwords")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button {
                vaultManager.setDefaultFolder(isDefault ? nil : folder.id)
            } label: {
                Image(systemName: isDefault ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                    .foregroundStyle(isDefault ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.borderless)
            .help(isDefault ? "New passwords go here (click to stop)" : "Put new passwords here")
            Button { vaultManager.moveFolder(folder.id, by: -1) } label: { Image(systemName: "arrow.up") }
                .buttonStyle(.borderless)
                .disabled(index == 0)
                .help("Earlier (further left)")
            Button { vaultManager.moveFolder(folder.id, by: 1) } label: { Image(systemName: "arrow.down") }
                .buttonStyle(.borderless)
                .disabled(index == vaultManager.folders.count - 1)
                .help("Later (further right)")
            Button("Edit…") { sheet = FolderSheetTarget(folder: folder) }
            Button(role: .destructive) {
                deleteFailed = false
                folderToDelete = folder
            } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless)
                .help("Delete the folder; its passwords stay")
        }
        .padding(.vertical, 5)
    }
}

/// What the folder sheet edits; nil makes a new folder.
private struct FolderSheetTarget: Identifiable {
    let id = UUID()
    let folder: VaultFolder?
}

/// A folder's name, icon, color and whether new passwords go into it.
struct VaultFolderSheet: View {
    @EnvironmentObject var vaultManager: VaultManager
    @Environment(\.dismiss) private var dismiss
    let folder: VaultFolder?
    @State private var model: QPVaultFolderEditorModel?

    var body: some View {
        Group {
            if let model {
                VaultFolderSheetForm(model: model, onSave: {
                    if model.save() != nil { dismiss() }
                }, onCancel: { dismiss() })
            } else {
                Color.clear
            }
        }
        .onAppear {
            if model == nil {
                model = QPVaultFolderEditorModel(folder: folder, vaultManager: vaultManager)
            }
        }
        // A lock while the sheet is open (screen lock, timeout) closes it.
        .onChange(of: vaultManager.isUnlocked) { _, unlocked in
            if !unlocked { dismiss() }
        }
    }
}

private struct VaultFolderSheetForm: View {
    @ObservedObject var model: QPVaultFolderEditorModel
    let onSave: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(model.isNew ? "New Folder" : "Edit Folder")
                .font(.headline)
            Form {
                TextField("Name", text: $model.name, prompt: Text("e.g. Work"))
                if let message = model.message {
                    Text(message)
                        .font(.caption)
                        .foregroundColor(.red)
                }
                HStack {
                    Text("Icon")
                    Spacer()
                    Button { model.isPickingIcon = true } label: {
                        CategoryIconView(icon: model.icon, color: model.color, size: 14)
                            .frame(width: 26, height: 26)
                    }
                    .popover(isPresented: $model.isPickingIcon, arrowEdge: .bottom) {
                        CategoryIconPicker(icon: $model.icon, color: model.color)
                            .padding(12)
                            .frame(width: 300)
                    }
                    ColorPicker("Color", selection: $model.color, supportsOpacity: false)
                        .labelsHidden()
                }
                Toggle("New passwords go into this folder", isOn: $model.isDefault)
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(model.isNew ? "Create" : "Save", action: onSave)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 400)
    }
}
