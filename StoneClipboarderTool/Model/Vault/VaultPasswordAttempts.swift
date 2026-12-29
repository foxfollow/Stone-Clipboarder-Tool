//
//  VaultPasswordAttempts.swift
//  StoneClipboarderTool
//

import Foundation

/// Slows down guessing the Passwords password on the lock screen: after a
/// few wrong ones each next try has to wait, longer every time. Kept in
/// memory only, and no help against someone who copied the wrapped key and
/// guesses elsewhere; there only a long password counts.
struct VaultPasswordAttempts {
    static let freeAttempts = 5
    static let longestWait: TimeInterval = 60

    private var failures = 0
    private var lastFailure: Date?

    mutating func failed(at now: Date) {
        failures += 1
        lastFailure = now
    }

    /// Whole seconds until the next try is allowed; 0 = now.
    func secondsToWait(at now: Date) -> Int {
        guard failures >= Self.freeAttempts, let lastFailure else { return 0 }
        // 5, 10, 20, 40, 60, 60 …
        let wait = min(Self.longestWait, 5 * pow(2, Double(min(failures - Self.freeAttempts, 10))))
        // A clock set back must not make the wait longer.
        let elapsed = max(0, now.timeIntervalSince(lastFailure))
        return Int(max(0, wait - elapsed).rounded(.up))
    }
}
