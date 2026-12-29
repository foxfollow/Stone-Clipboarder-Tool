//
//  SettingsWindow.swift
//  StoneClipboarderTool
//
//  The app's Settings windows: the WindowGroup with id "settings" and the
//  standard Settings scene (⌘,). While one is open the app shows in the
//  Dock and ⌘Tab, even with "Show Main Window" off (AppDelegate).
//

import AppKit

@MainActor
enum SettingsWindow {
    static func isSettingsWindow(_ window: NSWindow) -> Bool {
        if window.title == "Settings" { return true }
        if let id = window.identifier?.rawValue,
           id.localizedCaseInsensitiveContains("settings") {
            return true
        }
        return false
    }

    /// "settings-AppWindow-1" for the WindowGroup,
    /// "com_apple_SwiftUI_Settings_window" for ⌘,. `isSettingsWindow` also
    /// takes the main window for one: SwiftUI makes its identifier of the
    /// views' type names, SettingsManager among them.
    nonisolated static func isSettingsIdentifier(_ identifier: String) -> Bool {
        identifier.hasPrefix("settings-") || identifier == "com_apple_SwiftUI_Settings_window"
    }

    /// Opens the "settings" window; set from `App.body`, whose
    /// `openWindow` works without any window on screen.
    static var openNewWindow: (() -> Void)?

    /// Brings Settings forward, or opens them, at a `SettingsSearchIndex`
    /// entry's row.
    static func open(at entryID: String, settingsManager: SettingsManager) {
        settingsManager.requestedSettingsEntry = entryID
        NSApp.activate(ignoringOtherApps: true)
        let window = NSApp.windows.first {
            isSettingsIdentifier($0.identifier?.rawValue ?? "") && ($0.isVisible || $0.isMiniaturized)
        }
        if let window {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            openNewWindow?()
        }
    }

    /// A Settings window on screen, or minimized to the Dock.
    static var isOpen: Bool {
        NSApp.windows.contains { isSettingsWindow($0) && ($0.isVisible || $0.isMiniaturized) }
    }

    /// The Dock / ⌘Tab presence the app wants: regular with "Show Main
    /// Window" on or while Settings are open, else accessory.
    nonisolated static func activationPolicy(
        showMainWindow: Bool, settingsOpen: Bool
    ) -> NSApplication.ActivationPolicy {
        showMainWindow || settingsOpen ? .regular : .accessory
    }
}
