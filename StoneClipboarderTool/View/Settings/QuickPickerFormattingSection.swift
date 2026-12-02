//
//  QuickPickerFormattingSection.swift
//  StoneClipboarderTool
//
//  Settings → Quick Picker → Formatting: what ⏎ and ⇧⏎ do with formatted text.
//

import SwiftUI

struct QuickPickerFormattingSection: View {
    @EnvironmentObject var settingsManager: SettingsManager

    var body: some View {
        Section("Formatting") {
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Return pastes plain text", isOn: $settingsManager.quickPickerReturnPastesPlain)
                Text(settingsManager.quickPickerReturnPastesPlain
                     ? "⏎ pastes without the formatting, ⇧⏎ with it."
                     : "⏎ pastes with the formatting, ⇧⏎ without it.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .disabled(!settingsManager.keepTextFormatting)
            .help(settingsManager.keepTextFormatting
                  ? "Swap what Return and Shift-Return do with formatted text"
                  : "Turn on Keep text formatting (General) first")
            .settingsAnchor("quickPicker.returnPastesPlain")

            Picker("Formatted text previews as:", selection: $settingsManager.quickPickerFormattedTextPreview) {
                ForEach(FormattedTextPreview.allCases, id: \.self) { preview in
                    Text(preview.displayName).tag(preview)
                }
            }
            .pickerStyle(.menu)
            .disabled(!settingsManager.keepTextFormatting)
            .help("How Quick Look and the custom preview show formatted text, and the file Quick Look's \"Open with\" gets")
            .settingsAnchor("quickPicker.formattedPreview")
        }
    }
}
