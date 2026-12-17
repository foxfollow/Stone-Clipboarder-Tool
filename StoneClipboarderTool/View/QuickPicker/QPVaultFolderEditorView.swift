//
//  QPVaultFolderEditorView.swift
//  StoneClipboarderTool
//

import SwiftUI

/// The folder card on the Passwords tab. Keys arrive through
/// `TabKeyInterceptor`'s editor mode: ⏎ save, Esc cancel, ⌥↑ / ⌥↓ move the
/// folder left / right in the bar, ⌃⌥⌫ delete (⏎ confirms, Esc keeps).
struct QPVaultFolderEditorView: View {
    @ObservedObject var model: QPVaultFolderEditorModel
    let onSave: () -> Void
    let onCancel: () -> Void
    let onDelete: () -> Void

    @FocusState private var isNameFocused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
                .contentShape(Rectangle())
                .onTapGesture { onCancel() }

            card
                .padding(.horizontal, 36)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .onAppear {
            DispatchQueue.main.async { isNameFocused = true }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            nameField
            Divider()
            orderAndDelete
            Divider()
            footer
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(NSColor.windowBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.primary.opacity(0.15), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.3), radius: 16, y: 6)
    }

    private var header: some View {
        HStack(spacing: 10) {
            CategoryIconView(icon: model.icon, color: model.color, size: 14)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(model.color.opacity(0.12))
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(model.isNew ? "New folder" : "Folder")
                    .font(.system(size: 12, weight: .semibold))
                Text("Encrypted with your passwords")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Name", systemImage: "folder.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            TextField("e.g. Work", text: $model.name)
                .textFieldStyle(.roundedBorder)
                .focused($isNameFocused)
            if let message = model.message {
                Text(message)
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
            }
            appearanceRow
            Toggle("New passwords go into this folder", isOn: $model.isDefault)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))
                .focusable(false)
                .help("Where ⌥K (Move to Passwords) puts a new password. One folder at a time; Settings → Passwords too.")
        }
    }

    private var appearanceRow: some View {
        HStack(spacing: 8) {
            Text("Icon")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Button { model.isPickingIcon = true } label: {
                CategoryIconView(icon: model.icon, color: model.color, size: 14)
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.primary.opacity(0.2), lineWidth: 1)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .help("Choose an SF Symbol or an emoji")
            .popover(isPresented: $model.isPickingIcon, arrowEdge: .bottom) {
                CategoryIconPicker(icon: $model.icon, color: model.color)
                    .padding(12)
                    .frame(width: 300)
            }
            ColorPicker("Color", selection: $model.color, supportsOpacity: false)
                .labelsHidden()
                .help("Folder color")
            Spacer()
        }
    }

    @ViewBuilder
    private var orderAndDelete: some View {
        if model.isConfirmingDelete {
            HStack(spacing: 8) {
                Image(systemName: "trash")
                    .foregroundStyle(.red)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Delete this folder?")
                        .font(.system(size: 12, weight: .medium))
                    Text(model.entryCount == 0
                         ? "It is empty."
                         : "Its \(model.entryCount) password(s) stay, in no folder.")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") { model.isConfirmingDelete = false }
                    .focusable(false)
                Button("Delete", role: .destructive, action: onDelete)
                    .focusable(false)
            }
            .controlSize(.small)
        } else if model.isNew {
            Text("A new folder goes to the end of the bar; ⌥F on it later moves it.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        } else {
            HStack(spacing: 8) {
                if let position = model.position {
                    Text(position == 0 ? "First of \(model.count)" : "\(position + 1) of \(model.count)")
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                }
                Spacer()
                Button("Make First") { model.makeFirst() }
                    .disabled(!model.canMoveEarlier)
                    .help("Leftmost in the bar; the Passwords tab can open in it (Settings → Passwords)")
                    .focusable(false)
                Button { model.move(by: -1) } label: { Image(systemName: "arrow.left") }
                    .disabled(!model.canMoveEarlier)
                    .help("Move left (⌥↑)")
                    .focusable(false)
                Button { model.move(by: 1) } label: { Image(systemName: "arrow.right") }
                    .disabled(!model.canMoveLater)
                    .help("Move right (⌥↓)")
                    .focusable(false)
                Button("Delete…", role: .destructive) { model.requestDelete() }
                    .help("Delete (⌃⌥⌫); its passwords stay")
                    .focusable(false)
            }
            .controlSize(.small)
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if model.isConfirmingDelete {
                keyHint("⏎", "Delete")
                keyHint("ESC", "Keep")
            } else {
                keyHint("⏎", model.isNew ? "Create" : "Save")
                keyHint("ESC", "Cancel")
                if !model.isNew {
                    keyHint("⌥↑↓", "Move")
                    keyHint("⌃⌥⌫", "Delete")
                }
            }
            Spacer()
            Button(model.isNew ? "Create" : "Save", action: onSave)
                .keyboardShortcut(.defaultAction)
                .controlSize(.small)
                .focusable(false)
                .disabled(model.isConfirmingDelete)
        }
    }

    private func keyHint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 3) {
            Text(key)
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.primary.opacity(0.08))
                )
            Text(label)
                .font(.system(size: 9))
        }
        .foregroundStyle(.tertiary)
    }
}
