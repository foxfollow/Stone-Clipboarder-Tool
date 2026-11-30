//
//  RichText.swift
//  StoneClipboarderTool
//
//  The formatting of a text copy (Settings → General → Keep text formatting).
//

import AppKit
import CryptoKit

/// The formatting a text copy carried: the RTF and HTML flavors the source
/// app put on the pasteboard, kept as it wrote them. The plain text stays
/// the item's content and identity; this rides along and is written back
/// next to it, so a paste into Pages, Notes or Mail keeps bold, fonts and
/// colors while a plain-text field still gets the text.
///
/// HTML is stored and written back as bytes and never decoded: AppKit's
/// HTML import goes through WebKit and can load remote resources, and the
/// app makes no network calls (AGENTS rule 1). RTF is decoded only for
/// previews, plain-text fallback and multi-item pastes.
struct RichText: Sendable, Equatable {
    let rtf: Data?
    let html: Data?
    /// Tells formatting apart when "Keep each formatting as its own item"
    /// is on; see `hash(rtf:html:)`. Computed once, or handed in by an item
    /// that stored it.
    let formattingHash: String

    /// nil when neither flavor has bytes.
    init?(rtf: Data?, html: Data?, formattingHash: String? = nil) {
        let rtf = rtf.flatMap { $0.isEmpty ? nil : $0 }
        let html = html.flatMap { $0.isEmpty ? nil : $0 }
        guard rtf != nil || html != nil else { return nil }
        self.rtf = rtf
        self.html = html
        self.formattingHash = formattingHash ?? Self.hash(rtf: rtf, html: html)
    }

    /// A flavor above this is skipped (a web page's HTML can inline its
    /// images as base64); the plain text is still captured.
    static let maxBytes = 10 * 1024 * 1024

    // MARK: - Pasteboard

    /// The formatting on `pasteboard`: RTF (flat RTF made from RTFD when an
    /// app offers only that) and HTML, each up to `maxBytes`. nil for plain
    /// text. Reads data, so call it only after a confirmed change.
    static func read(from pasteboard: NSPasteboard) -> RichText? {
        let types = Set(pasteboard.types ?? [])
        var rtf = types.contains(.rtf) ? pasteboard.data(forType: .rtf) : nil
        if rtf == nil, types.contains(.rtfd), let rtfd = pasteboard.data(forType: .rtfd) {
            rtf = flatRTF(fromRTFD: rtfd)
        }
        let html = types.contains(.html) ? pasteboard.data(forType: .html) : nil
        return RichText(rtf: capped(rtf, kind: "RTF"), html: capped(html, kind: "HTML"))
    }

    private static func capped(_ data: Data?, kind: String) -> Data? {
        guard let data else { return nil }
        guard data.count <= maxBytes else {
            ErrorLogger.shared.debug(
                "Skipped \(kind) formatting over the size limit (\(data.count) bytes)", category: "Clipboard")
            return nil
        }
        return data
    }

    /// One pasteboard item with the plain text and, when given, the
    /// formatting: apps take the richest flavor they understand.
    static func pasteboardItem(text: String, rich: RichText?) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        if let rtf = rich?.rtf { item.setData(rtf, forType: .rtf) }
        if let html = rich?.html { item.setData(html, forType: .html) }
        return item
    }

    // MARK: - RTF

    /// The text of an RTF document; nil when it doesn't decode or is empty.
    /// Used when a copy offers RTF but no plain text.
    static func plainText(fromRTF rtf: Data) -> String? {
        guard let string = attributedString(fromRTF: rtf)?.string, !string.isEmpty else { return nil }
        return string
    }

    /// The decoded RTF, for previews and joins.
    static func attributedString(fromRTF rtf: Data) -> NSAttributedString? {
        try? NSAttributedString(data: rtf, options: [.documentType: NSAttributedString.DocumentType.rtf],
                                documentAttributes: nil)
    }

    /// RTF without the attachments of an RTFD (images in TextEdit).
    static func flatRTF(fromRTFD rtfd: Data) -> Data? {
        guard let string = try? NSAttributedString(
            data: rtfd, options: [.documentType: NSAttributedString.DocumentType.rtfd], documentAttributes: nil)
        else { return nil }
        return rtf(from: string)
    }

    static func rtf(from string: NSAttributedString) -> Data? {
        string.rtf(from: NSRange(location: 0, length: string.length), documentAttributes: [:])
    }

    /// Several items pasted as one: their texts joined with `separator`,
    /// as one RTF document that keeps each part's formatting (parts without
    /// RTF join as plain text). nil when no part has RTF. HTML isn't joined.
    static func joined(_ parts: [(text: String, rich: RichText?)], separator: String = "\n") -> RichText? {
        guard parts.contains(where: { $0.rich?.rtf != nil }) else { return nil }
        let result = NSMutableAttributedString()
        for (index, part) in parts.enumerated() {
            if index > 0 { result.append(NSAttributedString(string: separator)) }
            if let rtf = part.rich?.rtf, let formatted = attributedString(fromRTF: rtf) {
                result.append(formatted)
            } else {
                result.append(NSAttributedString(string: part.text))
            }
        }
        return RichText(rtf: rtf(from: result), html: nil)
    }

    // MARK: - Identity

    /// SHA-256 of the RTF without the bookkeeping that changes from copy to
    /// copy of the same formatting, or of the HTML when there is no RTF.
    static func hash(rtf: Data?, html: Data?) -> String {
        let bytes = rtf.map(normalizedRTF) ?? html ?? Data()
        return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    /// Groups dropped before hashing: Word adds an editing-session id to
    /// `\rsidtbl` on every copy, and `\info` / `\generator` name the
    /// document and the app, not the formatting.
    private static let volatileGroups = ["{\\*\\rsidtbl", "{\\info", "{\\*\\generator"]

    /// Word's revision-session ids on runs, paragraphs and styles
    /// (`\insrsid8463`, `\charrsid…`, `\pararsid…`), which change when
    /// the document is edited elsewhere.
    private static let rsidControlWord = try? NSRegularExpression(pattern: "\\\\[a-z]*rsid-?[0-9]+ ?")

    /// The RTF with `volatileGroups` and rsid control words removed. RTF is
    /// 7-bit, so Latin-1 round-trips every byte.
    static func normalizedRTF(_ rtf: Data) -> Data {
        guard var text = String(data: rtf, encoding: .isoLatin1) else { return rtf }
        for group in volatileGroups {
            text = removingGroups(startingWith: group, from: text)
        }
        if let rsidControlWord {
            text = rsidControlWord.stringByReplacingMatches(
                in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        }
        return text.data(using: .isoLatin1) ?? rtf
    }

    /// `text` without every brace group that starts with `prefix`, nested
    /// groups included; `\{`, `\}` and `\\` are escapes, not braces.
    private static func removingGroups(startingWith prefix: String, from text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        let prefixScalars = Array(prefix.unicodeScalars)
        var result = String.UnicodeScalarView()
        var index = 0
        while index < scalars.count {
            if scalars[index] == "{",
               index + prefixScalars.count <= scalars.count,
               Array(scalars[index..<index + prefixScalars.count]) == prefixScalars {
                var depth = 0
                while index < scalars.count {
                    let scalar = scalars[index]
                    if scalar == "\\" {
                        index += 2
                        continue
                    }
                    if scalar == "{" { depth += 1 }
                    if scalar == "}" {
                        depth -= 1
                        if depth == 0 {
                            index += 1
                            break
                        }
                    }
                    index += 1
                }
                continue
            }
            result.append(scalars[index])
            index += 1
        }
        return String(result)
    }
}
