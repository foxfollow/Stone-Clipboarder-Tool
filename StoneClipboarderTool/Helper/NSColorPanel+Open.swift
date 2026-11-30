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

    /// Takes the shared Colors panel off screen, so it doesn't stay behind
    /// tied to a color well that is gone. Also when it is only hidden: the
    /// panel hides while the app is inactive and would come back with it.
    @MainActor
    static func closeIfOpen() {
        guard sharedColorPanelExists else { return }
        shared.orderOut(nil)
    }
}
