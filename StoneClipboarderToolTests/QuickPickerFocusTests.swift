import XCTest
@testable import StoneClipboarderTool

/// Where focus goes when the Quick Picker closes, a paste above all.
final class QuickPickerFocusTests: XCTestCase {

    private func focus(visible: Bool, atOpen: Bool, fromSelf: Bool) -> QuickPickerWindowManager.FocusAfterClosing {
        QuickPickerWindowManager.focusAfterClosing(
            settingsVisible: visible, settingsWasVisibleAtOpen: atOpen, previousAppIsSelf: fromSelf)
    }

    func testSettingsOpenBehindAnotherAppDoesNotTakeThePaste() {
        XCTAssertEqual(focus(visible: true, atOpen: true, fromSelf: false), .previousApp)
    }

    func testSettingsKeepFocusWhenTheUserWasInThem() {
        XCTAssertEqual(focus(visible: true, atOpen: true, fromSelf: true), .settings)
    }

    func testSettingsOpenedFromThePickerKeepFocus() {
        XCTAssertEqual(focus(visible: true, atOpen: false, fromSelf: false), .settings)
    }

    func testWithoutSettingsFocusGoesBack() {
        XCTAssertEqual(focus(visible: false, atOpen: true, fromSelf: false), .previousApp)
        XCTAssertEqual(focus(visible: false, atOpen: false, fromSelf: true), .previousApp)
    }

    func testTurningToSettingsDuringThePickerKeepsThem() {
        XCTAssertEqual(QuickPickerWindowManager.focusAfterClosing(
            settingsVisible: true, settingsWasVisibleAtOpen: true, previousAppIsSelf: false,
            settingsBecameKey: true), .settings, "⌘, or a click on Settings behind another app")
        XCTAssertEqual(QuickPickerWindowManager.focusAfterClosing(
            settingsVisible: false, settingsWasVisibleAtOpen: true, previousAppIsSelf: false,
            settingsBecameKey: true), .previousApp, "closed meanwhile")
    }

    func testFocusThatMovedToAnotherAppStaysThere() {
        // A click on another app, or Quick Look's "Open with Preview":
        // re-activating the app from before would cover the new one.
        for visible in [false, true] {
            XCTAssertEqual(QuickPickerWindowManager.focusAfterClosing(
                settingsVisible: visible, settingsWasVisibleAtOpen: false, previousAppIsSelf: true,
                settingsBecameKey: true, focusMovedAway: true), .unchanged)
        }
    }

    func testFocusReturnsAfterAClickOnlyWhenNothingElseTookIt() {
        func returns(active: Bool = true, picker: Bool = false, own: Bool = false) -> Bool {
            QuickPickerWindowManager.returnsFocusAfterClick(
                appIsActive: active, pickerIsOpen: picker, ownWindowCameForward: own)
        }
        XCTAssertTrue(returns(), "the Dock background, another app's menu bar icon")
        XCTAssertFalse(returns(active: false), "another app took it")
        XCTAssertFalse(returns(picker: true), "the picker opened again")
        XCTAssertFalse(returns(own: true), "Settings from this app's Dock icon")
    }

    func testPreviewsFloatAboveThePicker() {
        XCTAssertGreaterThan(QPQuickLookCoordinator.previewLevel.rawValue, NSWindow.Level.floating.rawValue)
    }

    func testTheMainWindowIsNotOpenedAsSettings() {
        XCTAssertTrue(SettingsWindow.isSettingsIdentifier("settings-AppWindow-1"))
        XCTAssertTrue(SettingsWindow.isSettingsIdentifier("com_apple_SwiftUI_Settings_window"))
        XCTAssertFalse(SettingsWindow.isSettingsIdentifier(
            "SwiftUI.WindowGroup<SwiftUI.ModifiedContent<ContentView, Optional<SettingsManager>>>-1-AppWindow-1"))
    }

    func testOpenSettingsPutTheAppInTheDock() {
        XCTAssertEqual(SettingsWindow.activationPolicy(showMainWindow: false, settingsOpen: true), .regular)
        XCTAssertEqual(SettingsWindow.activationPolicy(showMainWindow: false, settingsOpen: false), .accessory)
        XCTAssertEqual(SettingsWindow.activationPolicy(showMainWindow: true, settingsOpen: false), .regular)
    }
}
