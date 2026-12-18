//
//  CategoryChipView.swift
//  StoneClipboarderTool
//

import SwiftUI

/// One chip in the Quick Picker's category bar: icon, name, count. The
/// active chip is filled with the category's color.
struct CategoryChipView: View {
    let name: String
    let icon: CategoryIcon
    let color: Color
    /// nil hides the count.
    let count: Int?
    let isActive: Bool

    init(chip: QPCategoryChip, isActive: Bool) {
        self.init(name: chip.name, icon: chip.icon, color: chip.color, count: chip.count, isActive: isActive)
    }

    init(name: String, icon: CategoryIcon, color: Color, count: Int?, isActive: Bool) {
        self.name = name
        self.icon = icon
        self.color = color
        self.count = count
        self.isActive = isActive
    }

    var body: some View {
        HStack(spacing: 4) {
            CategoryIconView(icon: icon, color: isActive ? activeForeground : color, size: 9)
            Text(name)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
            if let count {
                Text("\(count)")
                    .font(.system(size: 9))
                    .foregroundStyle(isActive ? activeForeground.opacity(0.85) : Color.secondary)
            }
        }
        .fixedSize()
        .foregroundStyle(isActive ? activeForeground : Color.primary)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(isActive ? color : Color.clear))
        .overlay(
            Capsule().stroke(isActive ? Color.clear : color.opacity(0.45), lineWidth: 1)
        )
        .contentShape(Capsule())
    }

    /// White on the chip's color, black on a light one (a pale folder or
    /// category color), so the name stays readable.
    private var activeForeground: Color {
        Self.prefersDarkText(on: NSColor(color)) ? .black : .white
    }

    /// Relative luminance (WCAG) above 0.5. Saturated system colors (blue,
    /// orange, red) stay below and keep white text.
    static func prefersDarkText(on color: NSColor) -> Bool {
        guard let rgb = color.usingColorSpace(.sRGB) else { return false }
        func linear(_ channel: CGFloat) -> CGFloat {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent)
            + 0.0722 * linear(rgb.blueComponent)
        return luminance > 0.5
    }
}
