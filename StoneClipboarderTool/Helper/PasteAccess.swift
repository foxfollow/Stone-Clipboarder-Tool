//
//  PasteAccess.swift
//  StoneClipboarderTool
//
//  The one macOS permission the app asks for: posting key events (⌘V and
//  type-out) to the app the user pastes into. It is asked for through the
//  event-posting API (CGRequestPostEventAccess), not the Accessibility API
//  (AXIsProcessTrustedWithOptions): the app never reads or drives other
//  apps' windows, so it shouldn't ask for that.
//

import AppKit

@MainActor
enum PasteAccess {
    /// True when synthetic key events reach other apps. A grant made under
    /// Accessibility in older macOS versions counts too.
    static var isGranted: Bool { CGPreflightPostEventAccess() }

    /// Where macOS lists the permission: the broad Accessibility list was
    /// split in macOS 27.3, and key posting moved to "System & App
    /// Protection Override".
    static var settingsLocation: String {
        isProtectionOverrideSystem
            ? "System Settings → Privacy & Security → System & App Protection Override"
            : "System Settings → Privacy & Security → Accessibility"
    }

    /// Shows macOS's own prompt (only the first time macOS allows it) and
    /// opens Privacy & Security, where the app is now listed.
    static func request() {
        if !CGRequestPostEventAccess() {
            openSystemSettings()
        }
    }

    static func openSystemSettings() {
        // macOS 27.3 ignores the old Accessibility anchor for this list and
        // publishes no new one: open Privacy & Security itself.
        let link = isProtectionOverrideSystem
            ? "x-apple.systempreferences:com.apple.preference.security"
            : "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        if let url = URL(string: link) {
            NSWorkspace.shared.open(url)
        }
    }

    /// Explains why pasting didn't happen and offers to ask for access.
    static func showMissingAccessAlert() {
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)

            let alert = NSAlert()
            alert.messageText = "Allow StoneClipboarder to Paste"
            alert.informativeText = """
                To paste into the app you're working in, StoneClipboarder sends it ⌘V \
                (or types the text for Type Out). It doesn't read other apps' windows.

                Allow it in \(settingsLocation). If macOS asks which apps it may control, \
                choose the apps you paste into.

                History, hotkeys and copying work without it.
                """
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Allow…")
            alert.addButton(withTitle: "Cancel")

            alert.window.level = .floating

            if alert.runModal() == .alertFirstButtonReturn {
                request()
            }
        }
    }

    private static var isProtectionOverrideSystem: Bool {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0))
    }
}
