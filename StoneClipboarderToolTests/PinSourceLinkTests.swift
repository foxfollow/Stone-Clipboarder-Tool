import SwiftData
import XCTest
@testable import StoneClipboarderTool

/// A restored pin finds its history item by content, even when that item
/// isn't loaded and its timestamp moved since pinning.
@MainActor
final class PinSourceLinkTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext!
    private var viewModel: CBViewModel!

    override func setUp() async throws {
        try await super.setUp()
        let schema = Schema([CBItem.self])
        let config = ModelConfiguration("PinSourceLinkTests", schema: schema, isStoredInMemoryOnly: true)
        container = try ModelContainer(for: schema, configurations: [config])
        context = ModelContext(container)
        viewModel = CBViewModel()
        viewModel.setModelContext(context)
    }

    override func tearDown() async throws {
        viewModel = nil
        context = nil
        container = nil
        try await super.tearDown()
    }

    func testPinnedTextFindsItsSourceWithoutLoadedRows() throws {
        let source = CBItem(timestamp: Date(timeIntervalSince1970: 100), content: "pinned text", itemType: .text)
        context.insert(source)
        try context.save()
        XCTAssertTrue(viewModel.items.isEmpty, "precondition: nothing loaded, as at launch")

        let pin = makePin(type: .text, content: "pinned text", sourceTimestamp: Date(timeIntervalSince1970: 1))

        XCTAssertEqual(viewModel.existingItem(matching: pin.contentKey)?.persistentModelID, source.persistentModelID)
    }

    func testEditedPinTextNoLongerLinks() throws {
        context.insert(CBItem(timestamp: Date(), content: "original", itemType: .text))
        try context.save()

        let pin = makePin(type: .text, content: "original, edited in the pin")

        XCTAssertNil(viewModel.existingItem(matching: pin.contentKey))
    }

    func testPinnedFileLinksByNameAndBytes() throws {
        let source = CBItem(timestamp: Date(), fileData: Data([7, 7]), fileName: "doc.bin", itemType: .file)
        context.insert(source)
        try context.save()

        let pin = makePin(type: .file, fileData: Data([7, 7]), fileName: "doc.bin")

        XCTAssertEqual(viewModel.existingItem(matching: pin.contentKey)?.persistentModelID, source.persistentModelID)
    }

    // MARK: - Formatting variants

    private func insertText(_ text: String, rich: RichText?, at seconds: TimeInterval) throws -> CBItem {
        let item = CBItem(timestamp: Date(timeIntervalSince1970: seconds), content: text, itemType: .text)
        item.setRichText(rich)
        context.insert(item)
        try context.save()
        return item
    }

    func testPinLinksToItsOwnFormattingWhenVariantsAreKept() throws {
        let isolated = IsolatedDefaults()
        defer { isolated.remove() }
        let settings = SettingsManager(defaults: isolated.defaults)
        settings.separateFormattingVariants = true
        viewModel.setSettingsManager(settings)

        let bold = RichTextFixture.rich("Same", bold: true)
        let boldItem = try insertText("Same", rich: bold, at: 100)
        let plainItem = try insertText("Same", rich: nil, at: 200)  // newer
        let pin = makePin(type: .text, content: "Same")
        pin.setRichText(bold)

        XCTAssertEqual(viewModel.sourceItem(ofPin: pin)?.persistentModelID, boldItem.persistentModelID)

        settings.separateFormattingVariants = false
        XCTAssertEqual(viewModel.sourceItem(ofPin: pin)?.persistentModelID, plainItem.persistentModelID,
                       "one item per text: the newest")
    }

    func testPinFallsBackToTheTextWhenItsVariantIsGone() throws {
        let isolated = IsolatedDefaults()
        defer { isolated.remove() }
        let settings = SettingsManager(defaults: isolated.defaults)
        settings.separateFormattingVariants = true
        viewModel.setSettingsManager(settings)

        let plainItem = try insertText("Same", rich: nil, at: 100)
        let pin = makePin(type: .text, content: "Same")
        pin.setRichText(RichTextFixture.rich("Same", italic: true))

        XCTAssertEqual(viewModel.sourceItem(ofPin: pin)?.persistentModelID, plainItem.persistentModelID)
    }

    private func makePin(
        type: CBItemType, content: String? = nil, fileData: Data? = nil,
        fileName: String? = nil, sourceTimestamp: Date? = nil
    ) -> PinnedItemConfig {
        PinnedItemConfig(
            itemType: type, content: content, fileData: fileData, fileName: fileName,
            x: 0, y: 0, width: 200, height: 100, sourceTimestamp: sourceTimestamp)
    }
}
