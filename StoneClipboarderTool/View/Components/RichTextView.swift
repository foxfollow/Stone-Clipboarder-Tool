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
        var string = RichText.attributedString(fromRTF: rtf) ?? NSAttributedString()
        if let maxLength, string.length > maxLength {
            string = string.attributedSubstring(from: NSRange(location: 0, length: maxLength))
        }
        textView.textStorage?.setAttributedString(string)
    }
}
