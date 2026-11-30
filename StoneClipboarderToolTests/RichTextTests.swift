import AppKit
import XCTest
@testable import StoneClipboarderTool

final class RichTextTests: XCTestCase {
    private var pasteboard: NSPasteboard!

    override func setUp() {
        super.setUp()
        pasteboard = RichTextFixture.makePasteboard()
    }

    override func tearDown() {
        pasteboard.releaseGlobally()
        pasteboard = nil
        super.tearDown()
    }

    // MARK: - Value

    func testNeedsAtLeastOneFlavor() {
        XCTAssertNil(RichText(rtf: nil, html: nil))
        XCTAssertNil(RichText(rtf: Data(), html: Data()), "empty flavors count as none")
        let htmlOnly = RichText(rtf: Data(), html: Data("<b>x</b>".utf8))
        XCTAssertNil(htmlOnly?.rtf)
        XCTAssertEqual(htmlOnly?.html, Data("<b>x</b>".utf8))
    }

    // MARK: - Reading the pasteboard

    func testReadsRTFAndHTML() {
        let rtf = RichTextFixture.rtf("Hello", bold: true)
        let html = Data("<b>Hello</b>".utf8)
        pasteboard.clearContents()
        pasteboard.declareTypes([.string, .rtf, .html], owner: nil)
        pasteboard.setString("Hello", forType: .string)
        pasteboard.setData(rtf, forType: .rtf)
        pasteboard.setData(html, forType: .html)

        XCTAssertEqual(RichText.read(from: pasteboard), RichText(rtf: rtf, html: html))
    }

    func testPlainTextHasNoFormatting() {
        pasteboard.clearContents()
        pasteboard.setString("plain", forType: .string)

        XCTAssertNil(RichText.read(from: pasteboard))
    }

    func testFlavorOverTheLimitIsSkipped() {
        let rtf = RichTextFixture.rtf("Hello")
        pasteboard.clearContents()
        pasteboard.declareTypes([.string, .rtf, .html], owner: nil)
        pasteboard.setString("Hello", forType: .string)
        pasteboard.setData(rtf, forType: .rtf)
        pasteboard.setData(Data(count: RichText.maxBytes + 1), forType: .html)

        let rich = RichText.read(from: pasteboard)
        XCTAssertEqual(rich?.rtf, rtf)
        XCTAssertNil(rich?.html, "a huge HTML flavor is dropped, the rest kept")
    }

    func testRTFDBecomesFlatRTF() throws {
        let string = NSAttributedString(string: "From TextEdit", attributes: [.font: RichTextFixture.font(bold: true)])
        let rtfd = try XCTUnwrap(string.rtfd(from: NSRange(location: 0, length: string.length), documentAttributes: [:]))
        pasteboard.clearContents()
        pasteboard.declareTypes([.rtfd], owner: nil)
        pasteboard.setData(rtfd, forType: .rtfd)

        let rtf = try XCTUnwrap(RichText.read(from: pasteboard)?.rtf)
        let decoded = try XCTUnwrap(RichText.attributedString(fromRTF: rtf))
        XCTAssertEqual(decoded.string, "From TextEdit")
        XCTAssertTrue(RichTextFixture.isBold(decoded, at: 0))
    }

    // MARK: - RTF

    func testPlainTextOfRTF() {
        XCTAssertEqual(RichText.plainText(fromRTF: RichTextFixture.rtf("Привіт, world")), "Привіт, world")
        XCTAssertNil(RichText.plainText(fromRTF: Data("not rtf".utf8)))
        XCTAssertNil(RichText.plainText(fromRTF: RichTextFixture.rtf("")))
    }

    func testPasteboardItemCarriesTextAndFormatting() {
        let rich = RichTextFixture.rich("Hello", bold: true, html: "<b>Hello</b>")
        pasteboard.clearContents()
        pasteboard.writeObjects([RichText.pasteboardItem(text: "Hello", rich: rich)])

        XCTAssertEqual(pasteboard.string(forType: .string), "Hello")
        XCTAssertEqual(pasteboard.data(forType: .rtf), rich.rtf)
        XCTAssertEqual(pasteboard.data(forType: .html), rich.html)
    }

    func testPasteboardItemWithoutFormattingIsPlain() {
        pasteboard.clearContents()
        pasteboard.writeObjects([RichText.pasteboardItem(text: "Hello", rich: nil)])

        XCTAssertEqual(pasteboard.string(forType: .string), "Hello")
        XCTAssertNil(pasteboard.data(forType: .rtf))
        XCTAssertNil(pasteboard.data(forType: .html))
    }

    // MARK: - Joining

    func testJoinedKeepsEachPartsFormatting() throws {
        let joined = RichText.joined([
            (text: "Bold", rich: RichTextFixture.rich("Bold", bold: true)),
            (text: "plain", rich: nil),
        ])

        XCTAssertNil(joined?.html, "HTML isn't joined")
        let decoded = try XCTUnwrap(joined?.rtf.flatMap(RichText.attributedString(fromRTF:)))
        XCTAssertEqual(decoded.string, "Bold\nplain")
        XCTAssertTrue(RichTextFixture.isBold(decoded, at: 0))
        XCTAssertFalse(RichTextFixture.isBold(decoded, at: decoded.length - 1))
    }

    func testJoinedWithoutRTFIsNil() {
        let htmlOnly = RichText(rtf: nil, html: Data("<b>a</b>".utf8))
        XCTAssertNil(RichText.joined([(text: "a", rich: htmlOnly), (text: "b", rich: nil)]))
    }

    // MARK: - Identity

    func testFormattingHashFollowsTheFormatting() {
        let bold = RichTextFixture.rich("Same", bold: true)
        XCTAssertEqual(bold.formattingHash, RichTextFixture.rich("Same", bold: true).formattingHash)
        XCTAssertNotEqual(bold.formattingHash, RichTextFixture.rich("Same", italic: true).formattingHash)

        let html = RichText(rtf: nil, html: Data("<b>Same</b>".utf8))
        XCTAssertEqual(html?.formattingHash.count, 64, "SHA-256 in hex")
        XCTAssertNotEqual(html?.formattingHash, bold.formattingHash)
    }

    // MARK: - Word's revision bookkeeping

    /// The shape of Word's clipboard RTF: a session table that grows on
    /// every copy, document info, and rsid ids on runs and paragraphs.
    private func wordRTF(sessions: String, runRsid: String, bold: Bool = true, author: String = "A") -> Data {
        let run = bold ? "\\b\\insrsid\(runRsid) bold words\\b0" : "\\i\\insrsid\(runRsid) bold words\\i0"
        let rtf = "{\\rtf1\\ansi{\\fonttbl{\\f0 Calibri;}}{\\*\\rsidtbl \(sessions)}"
            + "{\\info{\\author \(author)}{\\revtim\\yr2026\\mo11\\dy30}}"
            + "\\pard\\pararsid\(runRsid) Stone test: {\(run)} here and plain tail.\\par}"
        return Data(rtf.utf8)
    }

    func testWordSessionIdsDontChangeTheHash() {
        let first = RichText(rtf: wordRTF(sessions: "\\rsid423293\\rsid920217", runRsid: "423293"), html: nil)
        let again = RichText(
            rtf: wordRTF(sessions: "\\rsid423293\\rsid920217\\rsid16660192", runRsid: "2233142", author: "B"),
            html: nil)

        XCTAssertNotEqual(first?.rtf, again?.rtf, "precondition: different bytes")
        XCTAssertEqual(first?.formattingHash, again?.formattingHash, "the same formatting copied again")
    }

    func testWordFormattingStillCounts() {
        let bold = RichText(rtf: wordRTF(sessions: "\\rsid1", runRsid: "1"), html: nil)
        let italic = RichText(rtf: wordRTF(sessions: "\\rsid1", runRsid: "1", bold: false), html: nil)
        XCTAssertNotEqual(bold?.formattingHash, italic?.formattingHash)
    }

    func testNormalizingKeepsEscapedBracesAndOtherGroups() throws {
        let rtf = Data("{\\rtf1{\\fonttbl{\\f0 A;}}{\\info{\\title a \\} b}}\\b x\\{y\\}\\b0}".utf8)
        let normalized = try XCTUnwrap(String(data: RichText.normalizedRTF(rtf), encoding: .isoLatin1))
        XCTAssertEqual(normalized, "{\\rtf1{\\fonttbl{\\f0 A;}}\\b x\\{y\\}\\b0}")
    }

    func testStoredHashIsReused() {
        let rich = RichText(rtf: Data("{\\rtf1 x}".utf8), html: nil, formattingHash: "stored")
        XCTAssertEqual(rich?.formattingHash, "stored", "no rehash when an item rebuilds its formatting")
    }

    // MARK: - Preview length

    func testPreviewCutsBeforeASplitCharacterAndSaysWhatIsLeft() {
        // "ab" + 👍 (two UTF-16 units) + "cd": a cut at 3 would halve the emoji.
        let string = NSAttributedString(string: "ab\u{1F44D}cd")

        let cut = RichTextView.truncated(string, to: 3).string

        XCTAssertTrue(cut.hasPrefix("ab\n"), "the emoji goes whole to the hidden part")
        XCTAssertTrue(cut.hasSuffix("... (3 more characters)"), "👍, c and d")
    }

    func testShortPreviewIsUnchanged() {
        let string = NSAttributedString(string: "short")
        XCTAssertEqual(RichTextView.truncated(string, to: 100).string, "short")
        XCTAssertEqual(RichTextView.truncated(string, to: nil).string, "short")
    }
}
