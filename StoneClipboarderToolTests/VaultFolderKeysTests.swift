import AppKit
import Carbon.HIToolbox
import XCTest
@testable import StoneClipboarderTool

/// ⌥1…⌥9 on the Passwords tab, and the selection after a row left the
/// open folder.
@MainActor
final class VaultFolderKeysTests: XCTestCase {

    private func optionOne(repeated: Bool) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .option, timestamp: 0, windowNumber: 0, context: nil,
            characters: "¡", charactersIgnoringModifiers: "1", isARepeat: repeated, keyCode: UInt16(kVK_ANSI_1)))
    }

    /// The interceptor calls its handlers on the next main-queue turn.
    private func nextTurn() async {
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }

    func testHoldingAFolderKeyFilesOnlyOnce() async throws {
        let keys = TabKeyInterceptor()
        var numbers: [Int] = []
        keys.isPasswordsTab = { true }
        keys.onOptionDigit = { numbers.append($0) }
        XCTAssertNil(keys.intercept(try optionOne(repeated: false)))
        XCTAssertNil(keys.intercept(try optionOne(repeated: true)), "taken, or it would type a character")
        await nextTurn()
        XCTAssertEqual(numbers, [1])
    }

    func testHoldingAFolderKeyInTheEditorTogglesOnlyOnce() async throws {
        let keys = TabKeyInterceptor()
        var count = 0
        keys.editorTakesOptionDigits = true
        keys.onEditorKey = { key in if case .folderNumber(1) = key { count += 1 } }
        XCTAssertNil(keys.intercept(try optionOne(repeated: false)))
        XCTAssertNil(keys.intercept(try optionOne(repeated: true)))
        await nextTurn()
        XCTAssertEqual(count, 1)
    }

    func testSelectionStaysOnItsEntryOrTakesTheNextOne() {
        let (a, b, c) = (UUID(), UUID(), UUID())
        XCTAssertEqual(QuickPickerView.vaultIndex(keeping: b, at: 1, in: [b, c]), 0, "a row above it left")
        XCTAssertEqual(QuickPickerView.vaultIndex(keeping: a, at: 0, in: [b, c]), 0, "the next took its place")
        XCTAssertEqual(QuickPickerView.vaultIndex(keeping: c, at: 2, in: [a, b]), 1, "it was the last")
        XCTAssertEqual(QuickPickerView.vaultIndex(keeping: a, at: 0, in: []), 0)
    }
}
