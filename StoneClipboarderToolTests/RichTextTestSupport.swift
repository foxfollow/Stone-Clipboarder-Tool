import AppKit
import XCTest
@testable import StoneClipboarderTool

/// Formatted text for the formatting tests, and a pasteboard of their own:
/// they never touch `NSPasteboard.general`.
enum RichTextFixture {
    static func font(bold: Bool = false, italic: Bool = false) -> NSFont {
        var font = NSFont(name: "Helvetica", size: 13) ?? NSFont.systemFont(ofSize: 13)
        if bold { font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) }
        if italic { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
        return font
    }

    static func rtf(_ text: String, bold: Bool = false, italic: Bool = false) -> Data {
        let string = NSAttributedString(string: text, attributes: [.font: font(bold: bold, italic: italic)])
        guard let data = RichText.rtf(from: string) else {
            preconditionFailure("Could not encode RTF")
        }
        return data
    }

    static func rich(_ text: String, bold: Bool = false, italic: Bool = false, html: String? = nil) -> RichText {
        guard let rich = RichText(rtf: rtf(text, bold: bold, italic: italic), html: html.map { Data($0.utf8) })
        else { preconditionFailure("Empty formatting") }
        return rich
    }

    static func isBold(_ string: NSAttributedString, at index: Int) -> Bool {
        guard let font = string.attribute(.font, at: index, effectiveRange: nil) as? NSFont else { return false }
        return NSFontManager.shared.traits(of: font).contains(.boldFontMask)
    }

    /// A private, uniquely named pasteboard; release it in tearDown.
    static func makePasteboard() -> NSPasteboard {
        NSPasteboard(name: NSPasteboard.Name("StoneClipboarderToolTests.\(UUID().uuidString)"))
    }
}
