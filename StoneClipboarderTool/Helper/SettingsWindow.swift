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
