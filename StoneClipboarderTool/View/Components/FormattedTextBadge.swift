//
//  FormattedTextBadge.swift
//  StoneClipboarderTool
//
//  Marks a row whose text keeps its formatting (Keep text formatting).
//

import SwiftUI

struct FormattedTextBadge: View {
    var body: some View {
        Image(systemName: "textformat")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.secondary)
            .help("Formatted text: pasted with its bold, fonts and colors where the app supports them")
            .accessibilityLabel("Formatted text")
    }
}
