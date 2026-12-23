import XCTest
@testable import StoneClipboarderTool

/// The paste permission before and after macOS 27.3 split the list.
final class PasteAccessTests: XCTestCase {

    func testChosenAppsCountAsGranted() {
        // "Choose Apps": the event-posting check says no, the trust flag yes.
        XCTAssertTrue(PasteAccess.isGranted(canPostEvents: false, isTrusted: true, hasProtectionOverride: true))
        XCTAssertTrue(PasteAccess.isGranted(canPostEvents: true, isTrusted: false, hasProtectionOverride: true))
        XCTAssertFalse(PasteAccess.isGranted(canPostEvents: false, isTrusted: false, hasProtectionOverride: true))
    }

    func testBeforeTheSplitOnlyPostingCounts() {
        XCTAssertTrue(PasteAccess.isGranted(canPostEvents: true, isTrusted: false, hasProtectionOverride: false))
        XCTAssertFalse(PasteAccess.isGranted(canPostEvents: false, isTrusted: true, hasProtectionOverride: false))
    }

    func testStepsNameTheListOfTheirVersion() {
        let new = PasteAccess.steps(hasProtectionOverride: true).joined(separator: " ")
        XCTAssertTrue(new.contains("System & App Protection Override"))
        XCTAssertTrue(new.contains("Choose Apps") && new.contains("Always"))
        let old = PasteAccess.steps(hasProtectionOverride: false).joined(separator: " ")
        XCTAssertTrue(old.contains("Accessibility"))
        XCTAssertFalse(old.contains("Protection Override"))
    }
}
