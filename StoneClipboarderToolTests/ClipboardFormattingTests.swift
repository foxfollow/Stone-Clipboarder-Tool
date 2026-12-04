import AppKit
import XCTest
@testable import StoneClipboarderTool

/// ClipboardManager reading and writing formatting, on a pasteboard of the
/// test's own.
@MainActor
final class ClipboardFormattingTests: XCTestCase {
    private var pasteboard: NSPasteboard!
    private var isolated: IsolatedDefaults!
    private var settings: SettingsManager!
    private var manager: ClipboardManager!
    private var captured: [ClipboardContent] = []

    override func setUp() async throws {
        try await super.setUp()
        pasteboard = RichTextFixture.makePasteboard()
        isolated = IsolatedDefaults()
        settings = SettingsManager(defaults: isolated.defaults)
        settings.recordSourceApp = false
        manager = ClipboardManager(pasteboard: pasteboard)
        manager.settingsManager = settings
        captured = []
        manager.onClipboardChange = { [weak self] content, _ in self?.captured.append(content) }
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

    private func copyFormatted(_ text: String, rtf: Data?, html: String?, plainText: Bool = true) {
        var types: [NSPasteboard.PasteboardType] = []
        if plainText { types.append(.string) }
        if rtf != nil { types.append(.rtf) }
        if html != nil { types.append(.html) }
        // Another app's copy: under the lock the app's background reads hold.
        ClipboardManager.withPasteboardLock {
            pasteboard.clearContents()
            pasteboard.declareTypes(types, owner: nil)
            if plainText { pasteboard.setString(text, forType: .string) }
            if let rtf { pasteboard.setData(rtf, forType: .rtf) }
            if let html { pasteboard.setData(Data(html.utf8), forType: .html) }
        }
    }

    /// Polls once and waits for the capture: formatting is read in the
    /// background and delivered on the main actor.
    private func checkClipboard() async {
        manager.checkClipboard()
        let deadline = Date().addingTimeInterval(2)
        while captured.isEmpty && Date() < deadline {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    private var capturedText: (text: String, rich: RichText?)? {
        guard captured.count == 1, case .text(let text, let rich) = captured[0] else { return nil }
        return (text, rich)
    }

    // MARK: - Capture

    func testCapturesFormattingWhenKept() async throws {
        let rtf = RichTextFixture.rtf("Hello", bold: true)
        copyFormatted("Hello", rtf: rtf, html: "<b>Hello</b>")

        await checkClipboard()

        let capture = try XCTUnwrap(capturedText)
        XCTAssertEqual(capture.text, "Hello")
        XCTAssertEqual(capture.rich, RichText(rtf: rtf, html: Data("<b>Hello</b>".utf8)))
    }

    func testFormattingOffCapturesPlainText() async throws {
        settings.keepTextFormatting = false
        copyFormatted("Hello", rtf: RichTextFixture.rtf("Hello", bold: true), html: "<b>Hello</b>")

        await checkClipboard()

        let capture = try XCTUnwrap(capturedText)
        XCTAssertEqual(capture.text, "Hello")
        XCTAssertNil(capture.rich)
    }

    func testRTFWithoutPlainTextIsCapturedAsItsText() async throws {
        copyFormatted("Only RTF", rtf: RichTextFixture.rtf("Only RTF", bold: true), html: nil, plainText: false)
        await checkClipboard()
        XCTAssertEqual(try XCTUnwrap(capturedText).text, "Only RTF")
        XCTAssertNotNil(try XCTUnwrap(capturedText).rich)

        captured = []
        settings.keepTextFormatting = false
        copyFormatted("Only RTF", rtf: RichTextFixture.rtf("Only RTF", bold: true), html: nil, plainText: false)
        await checkClipboard()
        XCTAssertEqual(try XCTUnwrap(capturedText).text, "Only RTF", "not missed with formatting off")
        XCTAssertNil(try XCTUnwrap(capturedText).rich)
    }

    func testCombinedCaptureCarriesFormatting() async throws {
        settings.clipboardCaptureMode = .bothAsOne
        let rich = RichTextFixture.rich("Caption", bold: true)
        let item = NSPasteboardItem()
        item.setString("Caption", forType: .string)
        item.setData(try XCTUnwrap(rich.rtf), forType: .rtf)
        let image = try XCTUnwrap(Self.image())
        ClipboardManager.withPasteboardLock {
            pasteboard.clearContents()
            pasteboard.writeObjects([item, image])
        }

        await checkClipboard()

        guard captured.count == 1, case .combined(let text, _, let capturedRich) = captured[0] else {
            return XCTFail("expected one combined capture, got \(captured.count)")
        }
        XCTAssertEqual(text, "Caption")
        XCTAssertEqual(capturedRich?.rtf, rich.rtf)
    }

    func testPlainTextIsCapturedAtOnce() throws {
        ClipboardManager.withPasteboardLock {
            pasteboard.clearContents()
            pasteboard.setString("plain", forType: .string)
        }

        manager.checkClipboard()

        XCTAssertEqual(try XCTUnwrap(capturedText).text, "plain", "no formatting to read, no wait")
    }

    func testCaptureIsDroppedWhenCopiedOverWhileReadingFormatting() async {
        copyFormatted("first", rtf: RichTextFixture.rtf("first", bold: true), html: nil)
        manager.checkClipboard()
        // Still on the main actor: the background read can't deliver yet.
        ClipboardManager.withPasteboardLock {
            pasteboard.clearContents()
            pasteboard.setString("second", forType: .string)
        }
        try? await Task.sleep(nanoseconds: 300_000_000)

        XCTAssertTrue(captured.isEmpty, "the stale capture is dropped")
        manager.checkClipboard()
        XCTAssertEqual(capturedText?.text, "second", "the next poll takes the newer copy")
    }

    func testImageOnlyModeDoesNotReadFormatting() async throws {
        settings.clipboardCaptureMode = .imageOnly
        let item = NSPasteboardItem()
        item.setString("Caption", forType: .string)
        item.setData(RichTextFixture.rtf("Caption", bold: true), forType: .rtf)
        let image = try XCTUnwrap(Self.image())
        ClipboardManager.withPasteboardLock {
            pasteboard.clearContents()
            pasteboard.writeObjects([item, image])
        }

        manager.checkClipboard()

        guard captured.count == 1, case .image = captured[0] else {
            return XCTFail("expected the image right away, got \(captured.count) captures")
        }
    }

    func testCapturedTextPrefersThePlainText() {
        let rtf = RichTextFixture.rtf("from RTF")
        XCTAssertEqual(ClipboardManager.capturedText(string: "plain", rtf: rtf), "plain")
        XCTAssertEqual(ClipboardManager.capturedText(string: "", rtf: rtf), "from RTF")
        XCTAssertNil(ClipboardManager.capturedText(string: nil, rtf: nil))
    }

    // MARK: - Writing back

    private func formattedItem(_ type: CBItemType = .text) throws -> (CBItem, RichText) {
        let rich = RichTextFixture.rich("Hello", bold: true, html: "<b>Hello</b>")
        let item = type == .combined
            ? CBItem(timestamp: Date(), content: "Hello", imageData: try XCTUnwrap(Self.image()?.pngRepresentation),
                     itemType: .combined)
            : CBItem(timestamp: Date(), content: "Hello", itemType: .text)
        item.setRichText(rich)
        return (item, rich)
    }

    func testFormattedCopyWritesTextAndFormatting() throws {
        let (item, rich) = try formattedItem()

        XCTAssertTrue(manager.copyItemToClipboard(item, formatted: true))

        XCTAssertEqual(pasteboard.string(forType: .string), "Hello")
        XCTAssertEqual(pasteboard.data(forType: .rtf), rich.rtf)
        XCTAssertEqual(pasteboard.data(forType: .html), rich.html)
    }

    func testPlainCopyWritesOnlyText() throws {
        let (item, _) = try formattedItem()

        XCTAssertTrue(manager.copyItemToClipboard(item, formatted: false))

        XCTAssertEqual(pasteboard.string(forType: .string), "Hello")
        XCTAssertNil(pasteboard.data(forType: .rtf))
        XCTAssertNil(pasteboard.data(forType: .html))
    }

    func testCombinedCopyWritesFormattingAndImage() throws {
        let (item, rich) = try formattedItem(.combined)

        XCTAssertTrue(manager.copyItemToClipboard(item, formatted: true))

        XCTAssertEqual(pasteboard.string(forType: .string), "Hello")
        XCTAssertEqual(pasteboard.data(forType: .rtf), rich.rtf)
        XCTAssertTrue(NSImage.canInit(with: pasteboard))
    }

    func testOwnWriteIsNotCapturedAgain() throws {
        let (item, _) = try formattedItem()
        manager.copyItemToClipboard(item, formatted: true)
        manager.copyToClipboard("joined", rich: RichTextFixture.rich("joined"))

        manager.checkClipboard()

        XCTAssertTrue(captured.isEmpty)
    }

    // MARK: - Safari's Copy Image

    /// What Safari's Copy Image writes: the picture as TIFF and as an RTFD
    /// holding only that picture, no plain text.
    private func copyImageLikeSafari() throws {
        let image = try XCTUnwrap(Self.image())
        let tiff = try XCTUnwrap(image.tiffRepresentation)
        let wrapper = FileWrapper(regularFileWithContents: tiff)
        wrapper.preferredFilename = "image.tiff"
        let attachment = NSTextAttachment(fileWrapper: wrapper)
        let string = NSAttributedString(attachment: attachment)
        let rtfd = try XCTUnwrap(string.rtfd(from: NSRange(location: 0, length: string.length), documentAttributes: [:]))
        ClipboardManager.withPasteboardLock {
            pasteboard.clearContents()
            pasteboard.declareTypes([.tiff, .rtfd], owner: nil)
            pasteboard.setData(tiff, forType: .tiff)
            pasteboard.setData(rtfd, forType: .rtfd)
        }
    }

    private var capturedImageCount: Int {
        captured.filter { if case .image = $0 { return true } else { return false } }.count
    }

    func testSafariCopyImageIsCapturedInTextOnlyMode() async throws {
        XCTAssertEqual(settings.clipboardCaptureMode, .textOnly)
        try copyImageLikeSafari()
        await checkClipboard()
        XCTAssertEqual(captured.count, 1)
        XCTAssertEqual(capturedImageCount, 1, "the RTFD holds no text: the image is saved")
    }

    func testSafariCopyImageWithFormattingOff() async throws {
        settings.keepTextFormatting = false
        try copyImageLikeSafari()
        await checkClipboard()
        XCTAssertEqual(capturedImageCount, 1)
    }

    func testSafariCopyImageAsOneItem() async throws {
        settings.clipboardCaptureMode = .bothAsOne
        try copyImageLikeSafari()
        await checkClipboard()
        XCTAssertEqual(captured.count, 1)
        XCTAssertEqual(capturedImageCount, 1, "no text to combine with")
    }

    private static func image() -> NSImage? {
        let image = NSImage(size: NSSize(width: 4, height: 4))
        image.lockFocus()
        NSColor.red.setFill()
        NSRect(x: 0, y: 0, width: 4, height: 4).fill()
        image.unlockFocus()
        return image
    }
}
