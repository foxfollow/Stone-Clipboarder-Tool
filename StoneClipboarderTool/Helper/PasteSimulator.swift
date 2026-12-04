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

    /// One paste at a time: a ⌘V waits for the shortcut's modifiers to be
    /// released, and the next item must not reach the pasteboard before the
    /// previous ⌘V was posted (it would be pasted twice, the earlier never).
    nonisolated private static let queue = DispatchQueue(label: "PasteSimulator", qos: .userInitiated)

    /// Posts ⌘V after `delay`, or shows the Accessibility alert. For an item
    /// already on the pasteboard.
    static func paste(after delay: TimeInterval = defaultDelay) {
        paste(after: delay) { true }
    }

    /// In turn with every other paste: waits `delay`, runs `write` on the
    /// main actor to put the item on the pasteboard, then posts ⌘V (⌘ as its
    /// own key, so a remote desktop pastes instead of typing "v"). Nothing
    /// is posted when `write` returns false. When `write` put an image on
    /// the pasteboard through `readWatch`, the next paste waits until the
    /// target app has read it (or `readTimeout` passes).
    static func paste(
        after delay: TimeInterval = defaultDelay,
        readWatch: PasteboardReadWatch? = nil,
        readTimeout: TimeInterval = 3,
        writing write: @escaping @MainActor () -> Bool
    ) {
        guard ensureAccessibility() else { return }
        queue.async {
            usleep(UInt32(max(0, delay) * 1_000_000))
            let wrote = DispatchQueue.main.sync { MainActor.assumeIsolated { write() } }
            guard wrote else { return }
            guard let readWatch, readWatch.isWatching else {
                SyntheticKeyboard.postCommandV()
                return
            }
            readWatch.arm()
            SyntheticKeyboard.postCommandV()
            if !readWatch.waitForRead(timeout: readTimeout) {
                ErrorLogger.shared.debug("Pasted image wasn't read within \(readTimeout) s; going on",
                                         category: "Paste")
            }
        }
    }
}
