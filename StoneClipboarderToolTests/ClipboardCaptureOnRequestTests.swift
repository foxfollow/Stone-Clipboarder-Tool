import AppKit
import XCTest
@testable import StoneClipboarderTool

/// Save Clipboard to History (⌃⌥M), on a pasteboard of the test's own.
@MainActor
final class ClipboardCaptureOnRequestTests: XCTestCase {
    private var pasteboard: NSPasteboard!
    private var isolated: IsolatedDefaults!
    private var settings: SettingsManager!
    private var manager: ClipboardManager!
    private var captured: [(content: ClipboardContent, source: CaptureSource?)] = []

    override func setUp() async throws {
        try await super.setUp()
        pasteboard = RichTextFixture.makePasteboard()
        isolated = IsolatedDefaults()
        settings = SettingsManager(defaults: isolated.defaults)
        manager = ClipboardManager(pasteboard: pasteboard)
        manager.settingsManager = settings
        captured = []
        manager.onClipboardChange = { [weak self] content, source in self?.captured.append((content, source)) }
    }

    override func tearDown() async throws {
        manager = nil
        settings = nil
        isolated.remove()
        isolated = nil
        pasteboard.releaseGlobally()
        pasteboard = nil
        try await super.tearDown()
    }

    private func capture() async -> Bool {
        await withCheckedContinuation { continuation in
            manager.captureCurrentClipboard { continuation.resume(returning: $0) }
        }
    }

    private var capturedTexts: [String] {
        captured.compactMap { if case .text(let text, _) = $0.content { return text } else { return nil } }
    }

    func testSavesTextWhilePaused() async {
        manager.pauseMonitoring(for: 60)
        ClipboardManager.withPasteboardLock {
            pasteboard.clearContents()
            pasteboard.setString("copied on the phone", forType: .string)
        }

        let saved = await capture()
        XCTAssertTrue(saved)
        XCTAssertEqual(capturedTexts, ["copied on the phone"])

        manager.resumeMonitoring()
        manager.checkClipboard()
        XCTAssertEqual(captured.count, 1, "the poll doesn't take the same change again")
    }

    func testContentFromAnotherDeviceHasNoSourceApp() async {
        ClipboardManager.withPasteboardLock {
            pasteboard.clearContents()
            pasteboard.declareTypes([.string, ClipboardManager.remoteClipboardType], owner: nil)
            pasteboard.setString("from the phone", forType: .string)
            pasteboard.setData(Data(), forType: ClipboardManager.remoteClipboardType)
        }

        let saved = await capture()
        XCTAssertTrue(saved)
        XCTAssertEqual(capturedTexts, ["from the phone"])
        XCTAssertNil(captured.first?.source)
    }

    func testNeverSavesConcealedContent() async {
        ClipboardManager.withPasteboardLock {
            pasteboard.clearContents()
            pasteboard.declareTypes([.string, ClipboardManager.concealedType], owner: nil)
            pasteboard.setString("hunter2", forType: .string)
            pasteboard.setData(Data(), forType: ClipboardManager.concealedType)
        }

        let saved = await capture()
        XCTAssertFalse(saved)
        XCTAssertTrue(captured.isEmpty)
    }

    func testEmptyClipboardSavesNothing() async {
        ClipboardManager.withPasteboardLock {
            pasteboard.clearContents()
        }
        let saved = await capture()
        XCTAssertFalse(saved)
        XCTAssertTrue(captured.isEmpty)
    }

    func testImageFollowsTheCaptureMode() async throws {
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        ClipboardManager.withPasteboardLock {
            pasteboard.clearContents()
            pasteboard.setData(png, forType: .png)
        }

        let saved = await capture()
        XCTAssertTrue(saved)
        guard case .image(let data)? = captured.first?.content else { return XCTFail("no image") }
        XCTAssertEqual(data, png)
    }

    // MARK: - The app's own writes

    func testKnowsItsOwnWrites() {
        manager.copyToClipboard("from the history")
        XCTAssertTrue(ClipboardManager.holdsOwnWrite(pasteboard))

        ClipboardManager.withPasteboardLock {
            pasteboard.clearContents()
            pasteboard.setString("another app", forType: .string)
        }
        XCTAssertFalse(ClipboardManager.holdsOwnWrite(pasteboard))
    }

    func testSavesTheAppsOwnImageWithoutHanging() async throws {
        let image = NSImage(size: NSSize(width: 4, height: 4))
        image.lockFocus()
        NSColor.blue.setFill()
        NSRect(x: 0, y: 0, width: 4, height: 4).fill()
        image.unlockFocus()
        settings.clipboardCaptureMode = .imageOnly
        // NSImage is written as a promise this process answers on the main thread.
        manager.copyToClipboard(image)

        let saved = await capture()
        XCTAssertTrue(saved)
        guard case .image? = captured.first?.content else { return XCTFail("no image") }
    }
}
