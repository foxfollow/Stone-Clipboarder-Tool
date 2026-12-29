//
//  ExclusionListWarning.swift
//  StoneClipboarderTool
//

import SwiftUI

/// Says why nothing is saved while the list of excluded apps can't be read.
struct ExclusionListWarning: View {
    @ObservedObject var clipboardManager: ClipboardManager

    var body: some View {
        if clipboardManager.exclusionListUnreadable {
            Label("The list of excluded apps can't be read, so no copies are saved. Restart the app, or turn exclusion off.",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(.orange)
        }
    }
}
