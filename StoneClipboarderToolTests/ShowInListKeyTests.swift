import AppKit
import Carbon.HIToolbox
import XCTest
@testable import StoneClipboarderTool

/// ⌥S in the Quick Picker: taken only while something filters the list.
@MainActor
final class ShowInListKeyTests: XCTestCase {

    private func press(_ flags: NSEvent.ModifierFlags = .option, repeated: Bool = false) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: "ß", charactersIgnoringModifiers: "s", isARepeat: repeated, keyCode: UInt16(kVK_ANSI_S)))
    }

    private func nextTurn() async {
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }

    func testTakenOnceWhileFiltered() async throws {
        let keys = TabKeyInterceptor()
        var filtered = true
        var count = 0
        keys.canShowInList = { filtered }
        keys.onOptionS = { count += 1; filtered = false }
        XCTAssertNil(keys.intercept(try press()))
        await nextTurn()
        XCTAssertNil(keys.intercept(try press(repeated: true)), "still held: no ß in the emptied search")
        await nextTurn()
        XCTAssertEqual(count, 1)
        XCTAssertNotNil(keys.intercept(try press()), "nothing to leave: ⌥S types its character")
    }

    func testOtherModifiersPass() async throws {
        let keys = TabKeyInterceptor()
        keys.canShowInList = { true }
        keys.onOptionS = { XCTFail("not ⌥S") }
        XCTAssertNotNil(keys.intercept(try press([.command, .option])))
        XCTAssertNotNil(keys.intercept(try press([])))
        await nextTurn()
    }
}
