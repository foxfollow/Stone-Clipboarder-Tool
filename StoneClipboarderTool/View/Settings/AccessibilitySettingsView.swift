//
//  AccessibilitySettingsView.swift
//  StoneClipboarderTool
//
//  Created by Claude on 20.03.2026.
//

import ServiceManagement
import SwiftUI

struct AccessibilitySettingsView: View {
    @EnvironmentObject var settingsManager: SettingsManager

    @Binding var accessibilityGranted: Bool
    @State private var refreshTimer: Timer?

    var body: some View {
        Form {
            Section("Launch at Login") {
                Toggle("Start StoneClipboarder at login", isOn: $settingsManager.startAtLogin)
                    .settingsAnchor("accessibility.login")
                    .help("Automatically launch StoneClipboarder when you log in to your Mac")

                Text("You can also manage this in System Settings > General > Login Items.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section("Paste Permission") {
                HStack {
                    Text("Status")
                    Spacer()
                    if accessibilityGranted {
                        Label("Granted", systemImage: "checkmark.circle.fill")
                            .foregroundColor(.green)
                            .font(.system(size: 13, weight: .medium))
                    } else {
                        Label("Not Granted", systemImage: "xmark.circle.fill")
                            .foregroundColor(.red)
                            .font(.system(size: 13, weight: .medium))
                    }
                }
                .settingsAnchor("accessibility.status")

                Text("StoneClipboarder asks macOS for one permission: to send ⌘V, or type the text for Type Out, to the app you paste into. It doesn't read other apps' windows. History, hotkeys, the Quick Picker and copying work without it.")
                    .font(.caption)
                    .foregroundColor(.secondary)

                if !accessibilityGranted {
                    PasteAccessSteps()

                    Button("Allow Pasting…") {
                        PasteAccess.request()
                    }
                    .settingsAnchor("accessibility.open")
                } else if PasteAccess.hasProtectionOverride {
                    // macOS doesn't say which apps were chosen, and drops
                    // the paste into any other without a word.
                    Text("If you allowed only some apps, pasting into others does nothing: click ⓘ next to StoneClipboarder in the list and add them, set to Always. macOS shows in the menu bar when the app pastes.")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Button("Choose Apps in System Settings…") {
                        PasteAccess.openSystemSettings()
                    }
                    .settingsAnchor("accessibility.apps")
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            accessibilityGranted = PasteAccess.isGranted
            refreshTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { _ in
                DispatchQueue.main.async {
                    accessibilityGranted = PasteAccess.isGranted
                }
            }
        }
        .onDisappear {
            refreshTimer?.invalidate()
            refreshTimer = nil
        }
    }
}
