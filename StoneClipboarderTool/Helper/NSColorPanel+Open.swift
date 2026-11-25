//
//  NSColorPanel+Open.swift
//  StoneClipboarderTool
//
//  The shared Colors panel, as the Quick Picker sees it: a color well in one
//  of its editors opens it, and the picker stays open while it is up.
//

import AppKit

extension NSColorPanel {
    /// The shared Colors panel is on screen. Never creates the panel.
    @MainActor
    static var isOpen: Bool {
        sharedColorPanelExists && shared.isVisible
    }

    /// Hides the shared Colors panel if it is on screen, so it doesn't stay
    /// behind tied to a color well that is gone.
    @MainActor
    static func closeIfOpen() {
        guard isOpen else { return }
        shared.orderOut(nil)
    }
}
