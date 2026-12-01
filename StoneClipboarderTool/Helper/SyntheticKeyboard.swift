//
//  SyntheticKeyboard.swift
//  StoneClipboarderTool
//
//  Posting key events the way a physical keyboard produces them. Shared by
//  the ⌘V of a paste (PasteSimulator) and type-out (TypePaster).
//

import AppKit
import Carbon.HIToolbox

/// Remote-desktop clients (Windows App, FreeRDP), VMs and web consoles don't
/// read the modifier flags riding on a key event: they forward modifier
/// keys from their own `flagsChanged` events, with device bits naming the
/// left or right key. A bare ⌘-flagged V therefore arrives in Windows as a
/// plain "v". So modifiers go down and up as real modifier events, each held
/// long enough for the client to sample, and each key stays down briefly
/// instead of being released in the same instant (Safari and VM keyboards
/// can miss a press that short).
enum SyntheticKeyboard {
    /// Wait after a modifier change before the next event. A client samples
    /// modifier state when it dequeues the key; a hand holds Shift ~100 ms,
    /// 25 ms is enough to be observed.
    static let modifierSettleMicroseconds: UInt32 = 25_000

    /// How long a key stays down between its press and release.
    static let keyHoldMicroseconds: UInt32 = 10_000

    /// Blocks until the user lets go of every modifier, `timeout` passes or
    /// `isCancelled` says stop. A still-held ⌘⇧ or ⌃⇧ of the shortcut that
    /// started the paste would otherwise reach a remote desktop with it.
    /// Call off the main thread.
    static func waitForModifierRelease(
        timeoutMicroseconds: Int = 1_000_000, isCancelled: () -> Bool = { false }
    ) {
        let interesting: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl]
        var waited = 0
        while waited < timeoutMicroseconds {
            if isCancelled() { return }
            if CGEventSource.flagsState(.combinedSessionState).intersection(interesting).isEmpty { return }
            usleep(20_000)
            waited += 20_000
        }
    }

    /// Every modifier key, left and right, for `releaseModifiers`.
    static let allModifierKeyCodes: [CGKeyCode] = [
        kVK_Control, kVK_RightControl, kVK_Option, kVK_RightOption,
        kVK_Shift, kVK_RightShift, kVK_Command, kVK_RightCommand,
    ].map { CGKeyCode($0) }

    /// Tells the target app every modifier is up. The shortcut that opened
    /// the Quick Picker (⌃⌥Space) went down while that app was in front and
    /// came up while the picker was: the app saw the press, never the
    /// release. A web console in Safari (vSphere) then holds Ctrl+Alt for
    /// good, so nothing typed arrives, by hand either, until it reloads.
    /// Call once the user has let go (`waitForModifierRelease`).
    static func releaseModifiers(source: CGEventSource, location: CGEventTapLocation) {
        for keyCode in allModifierKeyCodes {
            postModifier(keyCode: keyCode, down: false, flags: [], source: source, location: location)
        }
        usleep(modifierSettleMicroseconds)
    }

    /// One modifier press or release. `flags` is the cumulative state after
    /// this change, as the window server reports real modifier keys.
    static func postModifier(
        keyCode: CGKeyCode, down: Bool, flags: CGEventFlags,
        source: CGEventSource, location: CGEventTapLocation
    ) {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down)
        else { return }
        event.type = .flagsChanged
        // Device bits + non-coalesced, exactly what a physical left-hand
        // modifier produces; see `KeyStroke.hardwareFlags`.
        event.flags = KeyStroke.hardwareFlags(flags).union(.maskNonCoalesced)
        event.post(tap: location)
    }

    /// Press and release one key with `flags` (already held as modifier
    /// events) and, when given, an explicit Unicode payload.
    static func postKey(
        keyCode: CGKeyCode, flags: CGEventFlags, unicode: [UniChar]? = nil,
        source: CGEventSource, location: CGEventTapLocation
    ) {
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: isDown)
            else { continue }
            event.flags = KeyStroke.hardwareFlags(flags)
            if let unicode {
                event.keyboardSetUnicodeString(stringLength: unicode.count, unicodeString: unicode)
            }
            event.post(tap: location)
            if isDown { usleep(keyHoldMicroseconds) }
        }
    }

    /// How long ⌘ is down before V. A remote desktop must see it, but
    /// while it is down the user's own keystrokes would be ⌘ shortcuts, so
    /// it is shorter than a type-out modifier.
    static let commandSettleMicroseconds: UInt32 = 12_000

    /// ⌘V as a hand types it: ⌘ down, V down and up, ⌘ up. ⌘ is held
    /// about 27 ms in all (it was 60).
    static func postCommandV() {
        waitForModifierRelease(timeoutMicroseconds: 500_000)
        guard let source = CGEventSource(stateID: .hidSystemState) else { return }
        let location = CGEventTapLocation.cghidEventTap
        let command = CGKeyCode(kVK_Command)

        releaseModifiers(source: source, location: location)

        postModifier(keyCode: command, down: true, flags: .maskCommand, source: source, location: location)
        usleep(commandSettleMicroseconds)
        postKey(keyCode: CGKeyCode(kVK_ANSI_V), flags: .maskCommand, source: source, location: location)
        // A short cushion for clients that sample modifiers when they
        // dequeue the key; events stay in order either way.
        usleep(5_000)
        postModifier(keyCode: command, down: false, flags: [], source: source, location: location)
    }
}
