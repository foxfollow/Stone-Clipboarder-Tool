//
//  FrontAppTrail.swift
//  StoneClipboarderTool
//

/// Bundle ids of the apps that were in front since the clipboard was last
/// polled. The poll sees a copy up to half a second late; by then the user
/// may have switched away from the app that made it.
///
/// Only as good as "the app in front made the copy": a background app or a
/// menu bar password manager writes to the clipboard without being there.
struct FrontAppTrail {
    private var current: String?
    private var earlier: Set<String> = []

    mutating func activated(_ bundleID: String?) {
        if let current { earlier.insert(current) }
        current = bundleID
    }

    /// The app in front and those before it since the last call.
    mutating func take() -> Set<String> {
        defer { if !earlier.isEmpty { earlier = [] } }
        guard let current else { return earlier }
        return earlier.union([current])
    }
}
