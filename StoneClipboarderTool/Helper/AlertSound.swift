//
//  AlertSound.swift
//  StoneClipboarderTool
//

import AppKit

/// The system alert sound for an action that had nothing to do, unless
/// "Play alert sounds" is off (Settings → General).
@MainActor
enum AlertSound {
    static func beep(_ settings: SettingsManager?) {
        guard settings?.playAlertSounds ?? true else { return }
        NSSound.beep()
    }
}
