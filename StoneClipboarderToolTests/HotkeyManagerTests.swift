import Carbon.HIToolbox
import XCTest
@testable import StoneClipboarderTool

/// A pressed hotkey reaches its action. The press is a made-up Carbon event
/// sent to this process; the shortcut is registered for real, so it is one
/// nobody uses.
@MainActor
final class HotkeyManagerTests: XCTestCase {

    private final class PickerSpy: QuickPickerDelegate {
        var opened = 0
        func showQuickPicker() { opened += 1 }
    }

    /// Sends what macOS sends for a press of the hotkey with this id.
    private func press(_ id: EventHotKeyID) throws -> OSStatus {
        var created: EventRef?
        XCTAssertEqual(CreateEvent(
            nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, EventAttributes(kEventAttributeNone),
            &created), noErr)
        let event = try XCTUnwrap(created)
        defer { ReleaseEvent(event) }
        var hotkeyID = id
        XCTAssertEqual(SetEventParameter(
            event, OSType(kEventParamDirectObject), OSType(typeEventHotKeyID),
            MemoryLayout<EventHotKeyID>.size, &hotkeyID), noErr)
        return SendEventToEventTarget(event, GetApplicationEventTarget())
    }

    func testAPressedHotkeyRunsItsAction() async throws {
        let isolated = IsolatedDefaults()
        defer { isolated.remove() }
        let settings = SettingsManager(defaults: isolated.defaults)
        settings.enableHotkeys = true
        let config = HotkeyConfig(action: .mainPanel, shortcutKeys: "⌃⌥⇧⌘F5")
        let shortcut = try XCTUnwrap(HotkeyShortcut(config.shortcutKeys))
        let spy = PickerSpy()
        let manager = HotkeyManager()
        manager.setSettingsManager(settings)
        manager.quickPickerDelegate = spy
        manager.hotkeyConfigs = [config]
        manager.refreshHotkeyRegistrations()

        let id = HotkeyManager.eventHotkeyID(for: shortcut)
        XCTAssertEqual(try press(id), noErr)
        // The handler runs the action in a main-actor task.
        for _ in 0..<100 where spy.opened == 0 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(spy.opened, 1)

        // Another signature is a TransientHotkey's (Esc during type-out).
        XCTAssertEqual(
            try press(EventHotKeyID(signature: HotkeyManager.signature &+ 1, id: id.id)), OSStatus(eventNotHandledErr))
        XCTAssertEqual(spy.opened, 1)
    }
}
