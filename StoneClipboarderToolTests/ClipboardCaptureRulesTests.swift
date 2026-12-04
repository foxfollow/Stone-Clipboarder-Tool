import XCTest
@testable import StoneClipboarderTool

/// The capture-mode matrix from ClipboardManager.captureKinds.
final class ClipboardCaptureRulesTests: XCTestCase {

    private func kinds(_ mode: ClipboardCaptureMode, text: Bool, image: Bool) -> [ClipboardManager.CaptureKind] {
        ClipboardManager.captureKinds(for: mode, hasText: text, hasImage: image)
    }

    func testNothingOnThePasteboardCapturesNothing() {
        for mode in ClipboardCaptureMode.allCases {
            XCTAssertEqual(kinds(mode, text: false, image: false), [], "\(mode)")
        }
    }

    func testTextOnlyPrefersTextButKeepsStandaloneImages() {
        XCTAssertEqual(kinds(.textOnly, text: true, image: true), [.text])
        XCTAssertEqual(kinds(.textOnly, text: true, image: false), [.text])
        XCTAssertEqual(kinds(.textOnly, text: false, image: true), [.image])
    }

    func testImageOnlyPrefersImageButKeepsStandaloneText() {
        XCTAssertEqual(kinds(.imageOnly, text: true, image: true), [.image])
        XCTAssertEqual(kinds(.imageOnly, text: false, image: true), [.image])
        XCTAssertEqual(kinds(.imageOnly, text: true, image: false), [.text])
    }

    func testBothCapturesTextThenImageSeparately() {
        XCTAssertEqual(kinds(.both, text: true, image: true), [.text, .image])
        XCTAssertEqual(kinds(.both, text: true, image: false), [.text])
        XCTAssertEqual(kinds(.both, text: false, image: true), [.image])
    }

    func testBothAsOneCombinesOnlyWhenBothArePresent() {
        XCTAssertEqual(kinds(.bothAsOne, text: true, image: true), [.combined])
        XCTAssertEqual(kinds(.bothAsOne, text: true, image: false), [.text])
        XCTAssertEqual(kinds(.bothAsOne, text: false, image: true), [.image])
    }

    // MARK: - After reading the text

    func testTextThatIsOnlyAttachmentsIsNoText() {
        XCTAssertNil(ClipboardManager.capturedText(string: "\u{FFFC}", rtf: nil))
        XCTAssertNil(ClipboardManager.capturedText(string: " \u{FFFC}\n", rtf: nil))
        XCTAssertEqual(ClipboardManager.capturedText(string: "a\u{FFFC}", rtf: nil), "a\u{FFFC}")
        XCTAssertEqual(ClipboardManager.capturedText(string: "  ", rtf: nil), "  ", "plain spaces stay text")
    }

    func testNoTextFallsBackToTheImage() {
        XCTAssertEqual(ClipboardManager.captureKinds([.text], mode: .textOnly, text: nil, hasImage: true), [.image])
        XCTAssertEqual(ClipboardManager.captureKinds([.combined], mode: .bothAsOne, text: nil, hasImage: true), [.image])
        XCTAssertEqual(ClipboardManager.captureKinds([.text], mode: .textOnly, text: nil, hasImage: false), [])
        XCTAssertEqual(ClipboardManager.captureKinds([.text], mode: .textOnly, text: "hi", hasImage: true), [.text])
    }
}
