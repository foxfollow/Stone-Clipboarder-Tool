//
//  FormattedTextPreview.swift
//  StoneClipboarderTool
//

import Foundation

/// How the Quick Picker shows formatted text: in Quick Look and the custom
/// preview, and as the file Quick Look's "Open with" hands to another app.
enum FormattedTextPreview: String, Codable, CaseIterable {
    case richText = "rtf"
    case plainText = "txt"

    var displayName: String {
        switch self {
        case .richText: return "Rich text (.rtf)"
        case .plainText: return "Plain text (.txt)"
        }
    }
}
