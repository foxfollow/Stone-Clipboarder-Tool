//
//  PasteboardFileStore.swift
//  StoneClipboarderTool
//
//  Temp files behind file items put back on the pasteboard.
//
//  A file on the pasteboard is only a URL; the receiving app reads the file
//  when the user pastes, possibly minutes later. The old code deleted the
//  temp file after 5 s, so a later paste pointed at nothing. Now the latest
//  file stays until the next file copy replaces it. Each copy gets its own
//  folder, so the original file name is kept without collisions.
//

import Foundation

enum PasteboardFileStore {
    static var directory: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("StoneClipboarderTool", isDirectory: true)
            .appendingPathComponent("Pasteboard", isDirectory: true)
    }

    /// Writes `data` as `fileName` into a fresh folder and returns the URL to
    /// put on the pasteboard. The files of earlier copies are removed only
    /// after the write succeeds: if it fails, the pasteboard still points at
    /// the previous file and that file must stay. `root` is only overridden
    /// by tests.
    static func write(_ data: Data, fileName: String, root: URL = directory) throws -> URL {
        let fileManager = FileManager.default
        let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(safeFileName(fileName))
            try data.write(to: url)
            let earlier = (try? fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
            for item in earlier where item.lastPathComponent != folder.lastPathComponent {
                try? fileManager.removeItem(at: item)
            }
            return url
        } catch {
            try? fileManager.removeItem(at: folder)
            throw error
        }
    }

    /// Decrypted files of pasted Passwords entries: apart from the history's,
    /// so a launch can remove whatever a crash left here.
    static var secretDirectory: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("StoneClipboarderTool", isDirectory: true)
            .appendingPathComponent("PasteboardSecrets", isDirectory: true)
    }

    /// Like `write`, but the folder and the file are the owner's only from
    /// the moment they exist. Replaces any earlier one.
    static func writeSecret(_ data: Data, fileName: String, root: URL = secretDirectory) throws -> URL {
        let fileManager = FileManager.default
        removeAll(root: root)
        let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let url = folder.appendingPathComponent(safeFileName(fileName))
        guard fileManager.createFile(atPath: url.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            removeAll(root: root)
            throw CocoaError(.fileWriteUnknown)
        }
        return url
    }

    /// Removes the files of earlier copies except the one `url` is in.
    static func removeLeftovers(keeping url: URL?, root: URL = directory) {
        let fileManager = FileManager.default
        // By the folder's UUID: the temp folder's path has two spellings
        // (/var and /private/var).
        let kept = url?.deletingLastPathComponent().lastPathComponent
        let folders = (try? fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for folder in folders where folder.lastPathComponent != kept {
            try? fileManager.removeItem(at: folder)
        }
    }

    static func removeAll(root: URL = directory) {
        try? FileManager.default.removeItem(at: root)
    }

    /// Keeps only the last path component so a stored name can't point
    /// outside the folder.
    static func safeFileName(_ name: String) -> String {
        let last = (name as NSString).lastPathComponent
        return ["", ".", "..", "/"].contains(last) ? "Clipboard File" : last
    }
}
