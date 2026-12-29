//
//  PasteAccessSteps.swift
//  StoneClipboarderTool
//

import SwiftUI

/// How to allow pasting on this macOS version, step by step.
struct PasteAccessSteps: View {
    var hasProtectionOverride = PasteAccess.hasProtectionOverride

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(
                Array(PasteAccess.steps(hasProtectionOverride: hasProtectionOverride).enumerated()), id: \.offset
            ) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(index + 1).")
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                    Text(step)
                }
            }
            Group {
                if hasProtectionOverride {
                    Text(PasteAccess.everyAppNote)
                }
                Text(PasteAccess.staleEntryNote)
            }
            .font(.caption)
            .foregroundColor(.secondary)
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
    }
}
