//
//  PasteboardReadWatch.swift
//  StoneClipboarderTool
//
//  Tells when another app has read an image off the pasteboard, so a
//  multi-paste puts the next image there only after the previous one was
//  taken.
//

import AppKit

/// Puts an image on the pasteboard as a promise (PNG and TIFF, made on
/// request) and records when an app asks for it. A terminal app such as
/// Claude Code reads the pasteboard on its own a while after the ⌘V; with a
/// fixed pause the next image could already be there, and it got the same
/// image twice. A multi-paste waits on `waitForRead` instead.
///
/// The pasteboard server keeps each type once it was handed out, so a
/// second reader of the same type isn't seen; `waitForRead` therefore also
/// waits for reads to go quiet.
final class PasteboardReadWatch: NSObject, NSPasteboardItemDataProvider, @unchecked Sendable {
    static let pngType = NSPasteboard.PasteboardType.png
    static let tiffType = NSPasteboard.PasteboardType.tiff

    private let lock = NSLock()
    private var imageData: Data?
    private var armedAt: Date?
    private var lastReadAt: Date?
    private var readsAfterArming = 0

    /// An image was written through this watch: there is something to wait for.
    var isWatching: Bool {
        lock.withLock { imageData != nil }
    }

    /// Reads since `arm()`.
    var readCount: Int {
        lock.withLock { readsAfterArming }
    }

    /// Writes `imageData` (any format NSImage reads) to `pasteboard` as a
    /// promise. False when it isn't an image.
    @MainActor
    func write(imageData: Data, to pasteboard: NSPasteboard) -> Bool {
        guard NSBitmapImageRep(data: imageData) != nil || NSImage(data: imageData) != nil else { return false }
        lock.withLock { self.imageData = imageData }
        let item = NSPasteboardItem()
        guard item.setDataProvider(self, forTypes: [Self.pngType, Self.tiffType]) else { return false }
        pasteboard.clearContents()
        return pasteboard.writeObjects([item])
    }

    /// From now on reads count. Call right before the ⌘V: a clipboard
    /// manager reading the new contents earlier is not the paste.
    func arm() {
        lock.withLock {
            armedAt = Date()
            lastReadAt = nil
            readsAfterArming = 0
        }
    }

    /// Blocks until an app read the image after `arm()` and no further read
    /// came for `quiet` seconds, or `timeout` passes without a read. True
    /// when it was read. Call off the main thread: reads are answered there.
    @discardableResult
    func waitForRead(timeout: TimeInterval = 3, quiet: TimeInterval = 0.5, poll: TimeInterval = 0.02) -> Bool {
        let start = Date()
        while true {
            let (lastRead, armed) = lock.withLock { (lastReadAt, armedAt) }
            let now = Date()
            if let lastRead {
                if now.timeIntervalSince(lastRead) >= quiet { return true }
            } else if now.timeIntervalSince(armed ?? start) >= timeout {
                return false
            }
            Thread.sleep(forTimeInterval: poll)
        }
    }

    // MARK: - NSPasteboardItemDataProvider

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        let source: Data? = lock.withLock {
            if armedAt != nil {
                lastReadAt = Date()
                readsAfterArming += 1
            }
            return imageData
        }
        guard let source, let data = Self.data(of: type, from: source) else { return }
        item.setData(data, forType: type)
    }

    func pasteboardFinishedWithDataProvider(_ pasteboard: NSPasteboard) {}

    /// The stored bytes when they are already in that format, else converted.
    static func data(of type: NSPasteboard.PasteboardType, from source: Data) -> Data? {
        switch type {
        case pngType:
            if isPNG(source) { return source }
            return NSBitmapImageRep(data: source)?.representation(using: .png, properties: [:])
                ?? NSImage(data: source)?.tiffRepresentation.flatMap {
                    NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:])
                }
        case tiffType:
            if isTIFF(source) { return source }
            return NSImage(data: source)?.tiffRepresentation
        default:
            return nil
        }
    }

    private static func isPNG(_ data: Data) -> Bool {
        data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    }

    private static func isTIFF(_ data: Data) -> Bool {
        data.starts(with: [0x49, 0x49, 0x2A, 0x00]) || data.starts(with: [0x4D, 0x4D, 0x00, 0x2A])
    }
}
