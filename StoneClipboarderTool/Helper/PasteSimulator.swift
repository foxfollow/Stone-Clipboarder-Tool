//
//  PasteSimulator.swift
//  StoneClipboarderTool
//
//  Posts ⌘V to the frontmost app once an item is on the pasteboard. Used by
//  global hotkeys and the Quick Picker.
//

import AppKit
import Carbon.HIToolbox

@MainActor
enum PasteSimulator {
    /// Gives focus time to return to the target app (the Quick Picker has
    /// just closed, or the hotkey's modifiers are still being released).
    nonisolated static let defaultDelay: TimeInterval = 0.15

    /// True when synthetic key events can be posted. Without Accessibility
    /// permission macOS drops them silently, so show the explanation instead.
    @discardableResult
    static func ensureAccessibility() -> Bool {
        guard AccessibilityAlertHelper.isAccessibilityGranted else {
            AccessibilityAlertHelper.showAccessibilityAlert()
            return false
        }
        return true
    }

    /// Posts ⌘V after `delay`, or shows the Accessibility alert. ⌘ goes
    /// down as its own key (SyntheticKeyboard), so a remote desktop pastes
    /// instead of typing "v". Runs off the main thread: it waits for the
    /// shortcut's modifiers to be released and holds each key briefly.
    static func paste(after delay: TimeInterval = defaultDelay) {
        guard ensureAccessibility() else { return }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay) {
            SyntheticKeyboard.postCommandV()
        }
    }
}
