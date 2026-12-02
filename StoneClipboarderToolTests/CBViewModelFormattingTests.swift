import AppKit
import SwiftData
import XCTest
@testable import StoneClipboarderTool

/// How captures with formatting land in the history: stored, updated by
/// the latest copy, or kept apart per formatting.
@MainActor
final class CBViewModelFormattingTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private var viewModel: CBViewModel!
    private var isolated: IsolatedDefaults!
    private var settings: SettingsManager!

    override func setUp() async throws {
        try await super.setUp()
        let schema = Schema([CBItem.self])
        let config = ModelConfiguration("CBViewModelFormattingTests", schema: schema, isStoredInMemoryOnly: true)
        container = try ModelContainer(for: schema, configurations: [config])
        context = ModelContext(container)
        isolated = IsolatedDefaults()
        settings = SettingsManager(defaults: isolated.defaults)
        viewModel = CBViewModel()
        viewModel.setModelContext(context)
        viewModel.setSettingsManager(settings)
    }

    override func tearDown() async throws {
        viewModel = nil
        settings = nil
        isolated.remove()
        isolated = nil
        context = nil
        container = nil
        try await super.tearDown()
    }

    /// Captures through the monitor's callback, as ClipboardManager does,
    /// and waits for the item to be saved.
    private func capture(_ content: ClipboardContent) async {
        let before = try? context.fetch(FetchDescriptor<CBItem>()).map(\.timestamp).max()
        viewModel.getClipboardManager().onClipboardChange?(content, nil)
        await waitUntil {
            let newest = try? self.context.fetch(FetchDescriptor<CBItem>()).map(\.timestamp).max()
            return newest != nil && newest != before
        }
    }

    private func allItems() throws -> [CBItem] {
        try context.fetch(FetchDescriptor<CBItem>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)]))
    }

    // MARK: - Storing

    func testCapturedFormattingIsStored() async throws {
        let rich = RichTextFixture.rich("Hello", bold: true, html: "<b>Hello</b>")
        await capture(.text("Hello", rich))

        let item = try XCTUnwrap(allItems().first)
        XCTAssertEqual(item.content, "Hello")
        XCTAssertTrue(item.hasFormatting)
        XCTAssertEqual(item.richText, rich)
        XCTAssertEqual(item.formattingHash, rich.formattingHash)
    }

    func testCombinedCaptureStoresFormatting() async throws {
        let rich = RichTextFixture.rich("Caption", bold: true)
        let image = try Self.png()
        await capture(.combined("Caption", image, rich))

        let item = try XCTUnwrap(allItems().first)
        XCTAssertEqual(item.itemType, .combined)
        XCTAssertEqual(item.richText, rich)
    }

    func testPlainCaptureHasNoFormatting() async throws {
        await capture(.text("plain"))

        let item = try XCTUnwrap(allItems().first)
        XCTAssertFalse(item.hasFormatting)
        XCTAssertNil(item.richText)
        XCTAssertNil(item.formattingHash)
    }

    // MARK: - One item per text (default)

    func testRecopyWithOtherFormattingUpdatesTheItem() async throws {
        await capture(.text("Same", RichTextFixture.rich("Same", bold: true)))
        let italic = RichTextFixture.rich("Same", italic: true)
        await capture(.text("Same", italic))

        let items = try allItems()
        XCTAssertEqual(items.count, 1, "one item for one text")
        XCTAssertEqual(items.first?.richText, italic, "the latest copy's formatting")
    }

    func testPlainRecopyDropsTheFormatting() async throws {
        await capture(.text("Same", RichTextFixture.rich("Same", bold: true)))
        await capture(.text("Same"))

        let items = try allItems()
        XCTAssertEqual(items.count, 1)
        XCTAssertFalse(try XCTUnwrap(items.first).hasFormatting)
    }

    func testFormattingOffLeavesStoredFormattingAlone() async throws {
        let bold = RichTextFixture.rich("Same", bold: true)
        await capture(.text("Same", bold))
        settings.keepTextFormatting = false
        await capture(.text("Same"))

        let items = try allItems()
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.richText, bold, "nothing was read, so nothing changes")
    }

    // MARK: - Each formatting its own item

    func testVariantsKeepEachFormattingApart() async throws {
        settings.separateFormattingVariants = true
        let bold = RichTextFixture.rich("Same", bold: true)
        await capture(.text("Same", bold))
        await capture(.text("Same", RichTextFixture.rich("Same", italic: true)))
        await capture(.text("Same"))
        XCTAssertEqual(try allItems().count, 3, "bold, italic and plain")

        await capture(.text("Same", bold))
        let items = try allItems()
        XCTAssertEqual(items.count, 3, "the bold copy bumps its own item")
        XCTAssertEqual(items.first?.richText, bold)
    }

    func testVariantsNeedFormattingOn() async throws {
        settings.separateFormattingVariants = true
        settings.keepTextFormatting = false
        await capture(.text("Same"))
        await capture(.text("Same"))

        XCTAssertEqual(try allItems().count, 1)
    }

    // MARK: - Lookups and edits

    func testContentKeyMatchesAnyFormattingUnlessExact() async throws {
        let bold = RichTextFixture.rich("Pinned", bold: true)
        await capture(.text("Pinned", bold))

        XCTAssertNotNil(viewModel.existingItem(matching: CBItem.ContentKey(type: .text, content: "Pinned")),
                        "pins and Passwords match by text")
        XCTAssertNotNil(viewModel.existingItem(matching: CBItem.ContentKey(
            type: .text, content: "Pinned", formatting: .exact(bold.formattingHash))))
        XCTAssertNil(viewModel.existingItem(matching: CBItem.ContentKey(
            type: .text, content: "Pinned", formatting: .exact(nil))))
    }

    func testEditingTheTextDropsTheFormatting() async throws {
        await capture(.text("Draft", RichTextFixture.rich("Draft", bold: true)))
        let item = try XCTUnwrap(allItems().first)

        viewModel.updateItemContent(item, newContent: "Draft")
        XCTAssertTrue(item.hasFormatting, "saving the same text keeps it")

        viewModel.updateItemContent(item, newContent: "Final")
        XCTAssertFalse(item.hasFormatting)
        XCTAssertNil(item.rtfData)
        XCTAssertNil(item.htmlData)
    }

    func testExtractedTextLeavesTheFormattingAlone() async throws {
        let bold = RichTextFixture.rich("Invoice 42", bold: true)
        await capture(.text("Invoice 42", bold))

        viewModel.addTextItem(content: "Invoice 42")  // OCR's "Extract Text"

        let items = try allItems()
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.richText, bold, "not a copy: nothing to replace the formatting with")
    }

    func testOnlyTextHoldsFormatting() throws {
        let image = CBItem(timestamp: Date(), imageData: try Self.png(), itemType: .image)
        image.setRichText(RichTextFixture.rich("x"))
        XCTAssertFalse(image.hasFormatting)
        XCTAssertNil(image.rtfData)
    }

    func testPreviewsShowRTFOnlyWhenFormattingIsKept() async throws {
        let rich = RichTextFixture.rich("Shown", bold: true, html: "<b>Shown</b>")
        await capture(.text("Shown", rich))
        let item = try XCTUnwrap(allItems().first)

        XCTAssertEqual(viewModel.formattedRTF(of: item), rich.rtf)
        XCTAssertEqual(QPPreviewContent(item: item, formatted: true).rtfData, rich.rtf)
        XCTAssertNil(QPPreviewContent(item: item, formatted: false).rtfData)
        XCTAssertEqual(item.richTextExportFileName, "Clipboard Text.rtf")

        settings.keepTextFormatting = false
        XCTAssertNil(viewModel.formattedRTF(of: item))
    }

    func testHTMLOnlyFormattingHasNoRTFToShow() async throws {
        await capture(.text("Web", RichText(rtf: nil, html: Data("<b>Web</b>".utf8))))
        let item = try XCTUnwrap(allItems().first)

        XCTAssertTrue(item.hasFormatting, "still pasted with its HTML")
        XCTAssertNil(viewModel.formattedRTF(of: item), "HTML is never decoded for a preview")
    }

    func testVaultFingerprintIgnoresFormatting() {
        let key = VaultCrypto.makeKey()
        XCTAssertEqual(
            VaultFingerprint.of(.text("pw", RichTextFixture.rich("pw", bold: true)), key: key),
            VaultFingerprint.of(.text("pw"), key: key))
    }

    // MARK: - Helpers

    private static func png() throws -> Data {
        let image = NSImage(size: NSSize(width: 3, height: 3))
        image.lockFocus()
        NSColor.blue.setFill()
        NSRect(x: 0, y: 0, width: 3, height: 3).fill()
        image.unlockFocus()
        return try XCTUnwrap(image.pngRepresentation)
    }

    private func waitUntil(timeout: TimeInterval = 2, _ condition: () -> Bool) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}
