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
}
