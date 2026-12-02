//
//  RichTextView.swift
//  StoneClipboarderTool
//
//  Read-only, selectable view of a formatted text's RTF.
//

import AppKit
import SwiftUI

/// Shows RTF the way TextEdit does: fonts, bold, colors and links, with
/// dark text mapped to stay readable in Dark Mode. It takes the bytes (a
/// snapshot), never a model, and decodes them once per change.
struct RichTextView: NSViewRepresentable {
    let rtf: Data
    /// Characters shown at most; longer documents are cut, like the plain
    /// previews.
    var maxLength: Int?

    final class Coordinator {
        var shownRTF: Data?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        if let textView = scrollView.documentView as? NSTextView {
            textView.isEditable = false
            textView.isSelectable = true
            textView.drawsBackground = false
            textView.usesAdaptiveColorMappingForDarkAppearance = true
            textView.textContainerInset = NSSize(width: 0, height: 4)
            textView.textContainer?.lineFragmentPadding = 0
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard context.coordinator.shownRTF != rtf,
              let textView = scrollView.documentView as? NSTextView
        else { return }
        context.coordinator.shownRTF = rtf
        let string = RichText.attributedString(fromRTF: rtf) ?? NSAttributedString()
        textView.textStorage?.setAttributedString(Self.truncated(string, to: maxLength))
    }

    /// The first `maxLength` UTF-16 units, cut before a character that
    /// would be split (an emoji, a letter with its accent), followed by how
    /// much was left out, as the plain previews say it.
    static func truncated(_ string: NSAttributedString, to maxLength: Int?) -> NSAttributedString {
        guard let maxLength, string.length > maxLength else { return string }
        let end = (string.string as NSString).rangeOfComposedCharacterSequence(at: maxLength).location
        let shown = NSMutableAttributedString(attributedString: string.attributedSubstring(
            from: NSRange(location: 0, length: end)))
        let hidden = String(string.string.utf16.dropFirst(end)) ?? ""
        shown.append(NSAttributedString(
            string: "\n\n... (\(hidden.count) more characters)",
            attributes: [.foregroundColor: NSColor.secondaryLabelColor, .font: NSFont.systemFont(ofSize: 12)]))
        return shown
    }
}
