import AppKit
import XCTest
@testable import StoneClipboarderTool

/// The image promise a multi-paste waits on, on a pasteboard of the test's own.
@MainActor
final class PasteboardReadWatchTests: XCTestCase {
    private var pasteboard: NSPasteboard!

    override func setUp() async throws {
        try await super.setUp()
        pasteboard = RichTextFixture.makePasteboard()
    }

    override func tearDown() async throws {
        pasteboard.releaseGlobally()
        pasteboard = nil
        try await super.tearDown()
    }

    private func pngData() throws -> Data {
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 6, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }

    func testOffersPNGAndTIFFAndHandsOutTheStoredPNG() throws {
        let png = try pngData()
        let watch = PasteboardReadWatch()
        XCTAssertTrue(watch.write(imageData: png, to: pasteboard))
        XCTAssertTrue(watch.isWatching)

        let types = pasteboard.types ?? []
        XCTAssertTrue(types.contains(.png))
        XCTAssertTrue(types.contains(.tiff))
        XCTAssertEqual(pasteboard.data(forType: .png), png)
        let tiff = try XCTUnwrap(pasteboard.data(forType: .tiff))
        XCTAssertNotNil(NSBitmapImageRep(data: tiff))
    }

    func testOnlyReadsAfterArmingCount() throws {
        let watch = PasteboardReadWatch()
        XCTAssertTrue(watch.write(imageData: try pngData(), to: pasteboard))

        _ = pasteboard.data(forType: .tiff)
        XCTAssertEqual(watch.readCount, 0, "a read before the ⌘V is another clipboard manager, not the paste")

        watch.arm()
        _ = pasteboard.data(forType: .png)
        XCTAssertEqual(watch.readCount, 1)
        XCTAssertTrue(watch.waitForRead(timeout: 1, quiet: 0.05, poll: 0.01))
    }

    func testGivesUpWhenNothingReads() throws {
        let watch = PasteboardReadWatch()
        XCTAssertTrue(watch.write(imageData: try pngData(), to: pasteboard))
        watch.arm()
        XCTAssertFalse(watch.waitForRead(timeout: 0.05, quiet: 0.05, poll: 0.01))
    }

    func testRefusesDataThatIsNoImage() {
        let watch = PasteboardReadWatch()
        XCTAssertFalse(watch.write(imageData: Data("not an image".utf8), to: pasteboard))
        XCTAssertFalse(watch.isWatching)
    }

    func testClipboardManagerWritesAnImageThroughTheWatch() throws {
        let png = try pngData()
        let manager = ClipboardManager(pasteboard: pasteboard)
        let item = CBItem(timestamp: Date(), imageData: png, itemType: .image)
        let watch = PasteboardReadWatch()

        XCTAssertTrue(manager.copyItemToClipboard(item, formatted: false, readWatch: watch))
        XCTAssertTrue(watch.isWatching)
        XCTAssertEqual(pasteboard.data(forType: .png), png)
    }

    func testTextIgnoresTheWatch() {
        let manager = ClipboardManager(pasteboard: pasteboard)
        let item = CBItem(timestamp: Date(), content: "hello", itemType: .text)
        let watch = PasteboardReadWatch()

        XCTAssertTrue(manager.copyItemToClipboard(item, formatted: false, readWatch: watch))
        XCTAssertFalse(watch.isWatching, "nothing to wait for: the paste goes on after its usual pause")
        XCTAssertEqual(pasteboard.string(forType: .string), "hello")
    }
}
