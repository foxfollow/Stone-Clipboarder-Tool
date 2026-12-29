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
    /// True when synthetic key events reach other apps: all of them, or on
    /// macOS 27.3 the ones the user chose. A grant made under Accessibility
    /// in older macOS versions counts too.
    static var isGranted: Bool {
        isGranted(canPostEvents: CGPreflightPostEventAccess(), isTrusted: AXIsProcessTrusted(),
                  hasProtectionOverride: hasProtectionOverride)
    }

    /// With "Choose Apps" macOS 27.3 answers no to the event-posting check
    /// although ⌘V arrives in the chosen apps; only the trust flag tells.
    /// It is read without a prompt and only there: before 27.3 the
    /// event-posting check says it all.
    nonisolated static func isGranted(canPostEvents: Bool, isTrusted: Bool, hasProtectionOverride: Bool) -> Bool {
        canPostEvents || (hasProtectionOverride && isTrusted)
    }

    /// macOS 27.3 split the Accessibility list. Posting keys moved to
    /// "System & App Protection Override", for every app or chosen ones.
    static let hasProtectionOverride = ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0))

    /// Where macOS lists the permission.
    nonisolated static func settingsLocation(hasProtectionOverride: Bool) -> String {
        hasProtectionOverride
            ? "System Settings → Privacy & Security → System & App Protection Override"
            : "System Settings → Privacy & Security → Accessibility"
    }

    /// How to allow pasting, with the names macOS shows (27.3, build 26C62).
    nonisolated static func steps(hasProtectionOverride: Bool) -> [String] {
        let location = settingsLocation(hasProtectionOverride: hasProtectionOverride)
        guard hasProtectionOverride else {
            return ["Open \(location).", "Turn on StoneClipboarder. If it isn't listed, add it with +."]
        }
        return [
            "Open \(location).",
            "Click + and pick StoneClipboarder under Recently Requested, or Choose App… → Applications.",
            "Click Choose Apps, add the apps you paste into and set each to Always. "
                + "With Ask First macOS may drop the paste without asking.",
        ]
    }

    /// The other choice on 27.3, and what it means.
    static let everyAppNote = "To paste into every app without a list, click Override System Protections instead "
        + "and confirm the warnings. That is the wider access: macOS then lets the app control the whole Mac."

    /// Builds aren't signed with a developer certificate, so macOS may take
    /// an update for another app.
    static let staleEntryNote = "Already listed, but pasting stopped after an update? Remove the app with − "
        + "and add it again."

    /// Asks macOS, which may show its own prompt, and opens the list.
    static func request() {
        if !CGRequestPostEventAccess() {
            openSystemSettings()
        }
    }

    /// This address opens the Accessibility list, from 27.3 System & App
    /// Protection Override; a macOS that doesn't know it opens Privacy &
    /// Security.
    static func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Explains why pasting didn't happen and offers to ask for access.
    static func showMissingAccessAlert() {
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)

            let steps = steps(hasProtectionOverride: hasProtectionOverride)
                .enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
            let alert = NSAlert()
            alert.messageText = "Allow StoneClipboarder to Paste"
            alert.informativeText = """
                To paste into the app you're working in, StoneClipboarder sends it ⌘V \
                (or types the text for Type Out). It doesn't read other apps' windows.

                \(steps)

                History, hotkeys and copying work without it. More in Settings → Permissions.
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
}
