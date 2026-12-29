//
//  SkippedCopy.swift
//  StoneClipboarderTool
//

import Foundation

/// Why the latest copy isn't in the history, for the Quick Picker's notice.
/// Never anything of the copy itself. A copy from an excluded app isn't one:
/// the user chose that app.
struct SkippedCopy: Equatable {
    enum Reason: Equatable {
        /// Its app marked it as confidential (a password manager).
        case confidential
        /// Larger than the limit; both in bytes.
        case tooLarge(size: Int?, limit: Int)
        /// App exclusion is on, but its list can't be read.
        case exclusionListUnreadable
    }

    let reason: Reason
    let date: Date

    var title: String {
        switch reason {
        case .confidential:
            return "Last copy not saved: marked as confidential"
        case .tooLarge(let size, let limit):
            let limitText = Self.megabytes(limit)
            guard let size else { return "Last copy not saved: over the \(limitText) limit" }
            return "Last copy not saved: \(Self.megabytes(size)), over the \(limitText) limit"
        case .exclusionListUnreadable:
            return "Last copy not saved: the excluded apps can't be read"
        }
    }

    /// The `SettingsSearchIndex` entry that changes it.
    var settingsEntryID: String {
        switch reason {
        case .confidential: return "excluded.confidential"
        case .tooLarge: return "general.maxCopySize"
        case .exclusionListUnreadable: return "excluded.enable"
        }
    }

    /// Rounded up, so a copy just over the limit doesn't read as equal to it.
    private static func megabytes(_ bytes: Int) -> String {
        let unit = 1024 * 1024
        return "\((bytes + unit - 1) / unit) MB"
    }
}
