//
//  TransientHotkey.swift
//  StoneClipboarderTool
//
//  A Carbon hotkey that lives only while something runs, like Escape during
//  type-out. Carbon hotkeys need no privacy permission, while a global key
//  monitor only works for an app allowed to watch every keystroke. The key
//  is swallowed, so the app being typed into doesn't see it.
//

import AppKit
import Carbon.HIToolbox

@MainActor
final class TransientHotkey {
    /// Not HotkeyManager's "SCBT": its handler ignores these events.
    private static let signature: OSType = 0x5343_5448  // "SCTH"
    private static var lastID: UInt32 = 0

    private let id: UInt32
    private let action: @MainActor () -> Void
    nonisolated(unsafe) private var hotKeyRef: EventHotKeyRef?
    nonisolated(unsafe) private var handlerRef: EventHandlerRef?

    /// nil when macOS refuses the hotkey (another app holds it).
    init?(keyCode: Int, carbonModifiers: Int = 0, action: @escaping @MainActor () -> Void) {
        Self.lastID &+= 1
        id = Self.lastID
        self.action = action

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: OSType(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(), Self.handle, 1, &eventType, selfPtr, &handlerRef)
        guard installStatus == noErr else {
            ErrorLogger.shared.log("Failed to install transient hotkey handler (OSStatus \(installStatus))",
                                   category: "Hotkeys")
            return nil
        }

        let registerStatus = RegisterEventHotKey(
            UInt32(keyCode), UInt32(carbonModifiers),
            EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(), 0, &hotKeyRef)
        guard registerStatus == noErr else {
            ErrorLogger.shared.log("Failed to register transient hotkey (OSStatus \(registerStatus))",
                                   category: "Hotkeys")
            return nil  // deinit removes the handler
        }
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }

    /// Runs on the main thread (the application event target). Events of
    /// other hotkeys go on to the next handler, HotkeyManager's included.
    private static let handle: EventHandlerProcPtr = { _, event, userData in
        guard let event, let userData else { return OSStatus(eventNotHandledErr) }
        var hotkeyID = EventHotKeyID()
        let status = GetEventParameter(
            event, OSType(kEventParamDirectObject), OSType(typeEventHotKeyID),
            nil, MemoryLayout<EventHotKeyID>.size, nil, &hotkeyID)
        guard status == noErr, hotkeyID.signature == signature else {
            return OSStatus(eventNotHandledErr)
        }
        return MainActor.assumeIsolated {
            let hotkey = Unmanaged<TransientHotkey>.fromOpaque(userData).takeUnretainedValue()
            guard hotkeyID.id == hotkey.id else { return OSStatus(eventNotHandledErr) }
            // After this handler returns: the action usually drops the
            // hotkey, which must not remove a handler that is still running.
            let action = hotkey.action
            Task { @MainActor in action() }
            return noErr
        }
    }
}
