//
//  ClipboardManager.swift
//  StoneClipboarderTool
//
//  Created by Heorhii Savoiskyi on 08.08.2025.
//

import AppKit
import Foundation
import SwiftData
import UniformTypeIdentifiers

@MainActor
final class ClipboardManager: ObservableObject {
    private var timer: Timer?
    private var lastChangeCount: Int = 0
    private let pasteboard: NSPasteboard

    /// A new capture and, when "Remember the source app" is on, the app in
    /// front at the time.
    var onClipboardChange: ((ClipboardContent, CaptureSource?) -> Void)?
    weak var settingsManager: SettingsManager?
    var modelContext: ModelContext?
    /// Separate context for ExcludedApp queries — lives in the settings container
    private var settingsModelContext: ModelContext?

    // Pause timer properties
    @Published var isPaused: Bool = false
    @Published var pauseEndDate: Date?
    private var pauseTimer: Timer?

    /// Tests pass a pasteboard of their own (`NSPasteboard(name:)`), never
    /// the general one.
    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
        lastChangeCount = pasteboard.changeCount
    }

    func setModelContext(_ context: ModelContext) {
        self.modelContext = context
    }

    func setSettingsModelContext(_ context: ModelContext) {
        self.settingsModelContext = context
    }

    /// The frontmost app, recorded only when the setting allows it.
    private func captureSource(of app: NSRunningApplication?) -> CaptureSource? {
        guard settingsManager?.recordSourceApp ?? true,
              let app, let bundleID = app.bundleIdentifier else { return nil }
        let name = app.localizedName ?? app.bundleURL?.deletingPathExtension().lastPathComponent ?? bundleID
        return CaptureSource(bundleID: bundleID, name: name)
    }

    private func isAppExcluded(_ bundleIdentifier: String) -> Bool {
        guard let context = settingsModelContext ?? modelContext else { return false }
        guard settingsManager?.enableAppExclusion == true else { return false }

        let descriptor = FetchDescriptor<ExcludedApp>(
            predicate: #Predicate { app in
                app.bundleIdentifier == bundleIdentifier
            }
        )

        do {
            let excludedApps = try context.fetch(descriptor)
            return !excludedApps.isEmpty
        } catch {
            ErrorLogger.shared.log("Failed to fetch excluded apps", category: "SwiftData", error: error)
            return false
        }
    }
    
    func startMonitoring() {
        // Scheduled on the main run loop, so the block runs on the main actor.
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkClipboard() }
        }
    }
    
    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }
    
    /// What gets captured from a pasteboard holding text and/or an image.
    enum CaptureKind: Equatable {
        case text, image, combined
    }

    /// The capture-mode rules, kept pure so they can be tested. Files are
    /// handled before this and always captured.
    nonisolated static func captureKinds(
        for mode: ClipboardCaptureMode, hasText: Bool, hasImage: Bool
    ) -> [CaptureKind] {
        switch mode {
        case .textOnly:
            // Prefer text when both are present (Word also puts a picture of
            // the selection on the pasteboard), but still capture standalone
            // images such as screenshots.
            return hasText ? [.text] : (hasImage ? [.image] : [])
        case .imageOnly:
            return hasImage ? [.image] : (hasText ? [.text] : [])
        case .both:
            return (hasText ? [.text] : []) + (hasImage ? [.image] : [])
        case .bothAsOne:
            if hasText && hasImage { return [.combined] }
            return hasText ? [.text] : (hasImage ? [.image] : [])
        }
    }

    /// Files above this size are skipped, checked before anything is read.
    nonisolated static let maxFileSize = 100 * 1024 * 1024

    /// Runs every 0.5 s: must stay cheap until changeCount differs.
    /// Internal for tests.
    func checkClipboard() {
        guard pasteboard.changeCount != lastChangeCount else { return }

        lastChangeCount = pasteboard.changeCount
        pasteboardChangedAfterSecret()

        // Check if monitoring is paused
        if isPaused {
            return
        }

        // Check if the active app is excluded
        let activeApp = NSWorkspace.shared.frontmostApplication
        if let bundleId = activeApp?.bundleIdentifier, isAppExcluded(bundleId) {
            return
        }
        let source = captureSource(of: activeApp)

        // Files first, so a copied file isn't also captured as its path text.
        // Read the text once; only probe for an image (no decoding) and for
        // RTF and formatting (types only) here.
        let (fileURL, string, hasRTF, hasImage, hasFormatting) = Self.withPasteboardLock {
            let fileURL = (pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL])?.first.flatMap {
                $0.isFileURL ? $0 : nil
            }
            return (fileURL,
                    pasteboard.string(forType: .string).flatMap { $0.isEmpty ? nil : $0 },
                    pasteboard.availableType(from: [.rtf, .rtfd]) != nil,
                    NSImage.canInit(with: pasteboard),
                    pasteboard.availableType(from: [.rtf, .rtfd, .html]) != nil)
        }
        if let fileURL {
            captureFile(at: fileURL, source: source)
            return
        }

        let captureMode = settingsManager?.clipboardCaptureMode ?? .textOnly
        let kinds = Self.captureKinds(for: captureMode, hasText: string != nil || hasRTF, hasImage: hasImage)

        // Formatting is read only when the text is captured and it's kept;
        // RTF also when it is the only text.
        let keepsFormatting = settingsManager?.keepTextFormatting ?? true
        let capturesText = kinds.contains(.text) || kinds.contains(.combined)
        guard capturesText, keepsFormatting ? hasFormatting : (string == nil && hasRTF) else {
            deliverCapture(Self.captureKinds(kinds, mode: captureMode, text: string, hasImage: hasImage),
                           text: string, rich: nil, source: source)
            return
        }

        // Excel, Numbers and Word make the formatting of a large copy on
        // demand, tens of MB of it: read it off the main thread.
        let changeCount = pasteboard.changeCount
        // A name of its own: an earlier closure in this method reads the
        // property, and older compilers refuse a local declared after it.
        nonisolated(unsafe) let backgroundPasteboard = pasteboard
        Task.detached(priority: .userInitiated) { [weak self] in
            let (rich, rtf) = Self.withPasteboardLock {
                let rich = keepsFormatting ? RichText.read(from: backgroundPasteboard) : nil
                return (rich, rich?.rtf ?? (string == nil ? backgroundPasteboard.data(forType: .rtf) : nil))
            }
            let text = Self.capturedText(string: string, rtf: rtf)
            let finalKinds = Self.captureKinds(kinds, mode: captureMode, text: text, hasImage: hasImage)
            await self?.finishCapture(finalKinds, text: text, rich: rich, changeCount: changeCount, source: source)
        }
    }

    /// Delivers a capture whose formatting was read in the background,
    /// unless something else was copied meanwhile (the next poll takes that).
    private func finishCapture(
        _ kinds: [CaptureKind], text: String?, rich: RichText?, changeCount: Int, source: CaptureSource?
    ) {
        guard pasteboard.changeCount == changeCount else { return }
        deliverCapture(kinds, text: text, rich: rich, source: source)
    }

    private func deliverCapture(_ kinds: [CaptureKind], text: String?, rich: RichText?, source: CaptureSource?) {
        for kind in kinds {
            switch kind {
            case .text:
                if let text { onClipboardChange?(.text(text, rich), source) }
            case .image:
                if let data = pasteboardImageData() { onClipboardChange?(.image(data), source) }
            case .combined:
                if let text, let data = pasteboardImageData() {
                    onClipboardChange?(.combined(text, data, rich), source)
                } else if let text {
                    onClipboardChange?(.text(text, rich), source)
                }
            }
        }
    }

    /// The text of a copy: its plain text, or, when an app offers only RTF,
    /// the text of the RTF. nil when empty or only attachments: Safari's
    /// Copy Image writes an RTFD holding just the picture.
    nonisolated static func capturedText(string: String?, rtf: Data?) -> String? {
        if let string, !string.isEmpty, !isOnlyAttachments(string) { return string }
        return rtf.flatMap(RichText.plainText(fromRTF:)).flatMap { isOnlyAttachments($0) ? nil : $0 }
    }

    /// Attachment characters (U+FFFC) and white space, nothing else.
    private nonisolated static func isOnlyAttachments(_ text: String) -> Bool {
        text.unicodeScalars.contains("\u{FFFC}") && text.unicodeScalars.allSatisfy {
            $0 == "\u{FFFC}" || CharacterSet.whitespacesAndNewlines.contains($0)
        }
    }

    /// `kinds` once the text was read: RTF / RTFD that held no text is no
    /// text, so the image is captured instead (Safari's Copy Image in
    /// "Text only" saved nothing).
    nonisolated static func captureKinds(
        _ kinds: [CaptureKind], mode: ClipboardCaptureMode, text: String?, hasImage: Bool
    ) -> [CaptureKind] {
        guard text == nil else { return kinds }
        return captureKinds(for: mode, hasText: false, hasImage: hasImage)
    }

    /// Image bytes as the source app provided them: PNG, else TIFF, else
    /// whatever NSImage can read (PDF, JPEG, …) re-encoded as TIFF. Keeping
    /// the original encoding stores a Retina screenshot in a few MB instead of
    /// an uncompressed TIFF many times that size, and identical copies stay
    /// byte-identical for deduplication.
    private func pasteboardImageData() -> Data? {
        Self.withPasteboardLock { Self.imageData(on: pasteboard) }
    }

    private nonisolated static func imageData(on pasteboard: NSPasteboard) -> Data? {
        if let png = pasteboard.data(forType: .png) { return png }
        if let tiff = pasteboard.data(forType: .tiff) { return tiff }
        return NSImage(pasteboard: pasteboard)?.tiffRepresentation
    }

    // MARK: - Pasteboard across threads

    /// NSPasteboard isn't thread-safe: a background read (formatting,
    /// ⌃⌥M) that met a write on the main thread crashed in AppKit's
    /// ownership bookkeeping. Background reads and every write the app
    /// makes hold this lock; recursive, since writes nest.
    nonisolated(unsafe) private static let pasteboardLock = NSRecursiveLock()
    /// The last change each pasteboard (by name) got from this app. Under
    /// `pasteboardLock`.
    nonisolated(unsafe) private static var ownChangeCounts: [String: Int] = [:]

    nonisolated static func withPasteboardLock<T>(_ body: () throws -> T) rethrows -> T {
        pasteboardLock.lock()
        defer { pasteboardLock.unlock() }
        return try body()
    }

    /// Runs `write` under the lock and remembers the change as the app's
    /// own. Every write to a pasteboard goes through here, also those the
    /// monitor is meant to capture (OCR text, a pin's ⌘C). Returns the new
    /// `changeCount`.
    @discardableResult
    nonisolated static func write(to pasteboard: NSPasteboard, _ write: () -> Void) -> Int {
        withPasteboardLock {
            write()
            let changeCount = pasteboard.changeCount
            ownChangeCounts[pasteboard.name.rawValue] = changeCount
            return changeCount
        }
    }

    /// The pasteboard holds what this app wrote last. Its data may be a
    /// promise the main thread answers, so it is never read under the lock
    /// off the main thread.
    nonisolated static func holdsOwnWrite(_ pasteboard: NSPasteboard) -> Bool {
        withPasteboardLock { ownChangeCounts[pasteboard.name.rawValue] == pasteboard.changeCount }
    }

    private func captureFile(at url: URL, source: CaptureSource?) {
        let fileURL = url.resolvingSymlinksInPath()
        let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        // Folders, packages (.app) and unreachable URLs have no single blob to store.
        guard values?.isRegularFile == true else { return }
        if let size = values?.fileSize, size > Self.maxFileSize {
            ErrorLogger.shared.debug("Skipped copied file over the size limit (\(size) bytes)", category: "Clipboard")
            return
        }

        let uti = UTType(filenameExtension: fileURL.pathExtension)?.identifier ?? "public.data"
        // Up to 100 MB: read off the main thread (this runs from the poll
        // timer), then hand the item over on the main actor.
        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let data = try Data(contentsOf: fileURL)
                await self?.deliver(.file(url, uti, data), source: source)
            } catch {
                ErrorLogger.shared.log("Failed to read copied file", category: "Clipboard", error: error)
            }
        }
    }

    private func deliver(_ content: ClipboardContent, source: CaptureSource?) {
        onClipboardChange?(content, source)
    }

    // MARK: - Save on request

    /// Marks content that came from another device through Universal
    /// Clipboard (an iPhone, another Mac). Its data is fetched from that
    /// device on the first read, which can take seconds.
    static let remoteClipboardType = NSPasteboard.PasteboardType("com.apple.is-remote-clipboard")

    /// Saves what is on the pasteboard now (the Save Clipboard to History
    /// hotkey): also while capture is paused, from an excluded app, or
    /// content from another device that the poll left alone. Everything is
    /// read off the main thread, since Universal Clipboard content is
    /// fetched from the phone on that read. A password manager's or our own
    /// concealed copy is never saved. `completion` says whether anything
    /// was handed to the history.
    func captureCurrentClipboard(completion: @escaping @MainActor (Bool) -> Void = { _ in }) {
        let pasteboard = pasteboard
        let types = Self.withPasteboardLock { pasteboard.types ?? [] }
        guard !types.isEmpty, !types.contains(Self.concealedType) else {
            completion(false)
            return
        }
        let changeCount = pasteboard.changeCount
        // The poll won't take this change as well.
        lastChangeCount = changeCount
        pasteboardChangedAfterSecret()

        let isRemote = types.contains(Self.remoteClipboardType)
        // From another device: the app in front didn't copy it.
        let source = isRemote ? nil : captureSource(of: NSWorkspace.shared.frontmostApplication)
        let mode = settingsManager?.clipboardCaptureMode ?? .textOnly
        let keepsFormatting = settingsManager?.keepTextFormatting ?? true
        // The app's own write is local, and may be a promise only the main
        // thread answers: read it right here.
        if Self.holdsOwnWrite(pasteboard) {
            let contents = Self.readContents(of: pasteboard, mode: mode, keepsFormatting: keepsFormatting)
            finishRequestedCapture(contents, changeCount: changeCount, source: source, completion: completion)
            return
        }
        nonisolated(unsafe) let unsafePasteboard = pasteboard
        Task.detached(priority: .userInitiated) { [weak self] in
            let contents = Self.readContents(of: unsafePasteboard, mode: mode, keepsFormatting: keepsFormatting)
            await self?.finishRequestedCapture(contents, changeCount: changeCount, source: source,
                                               completion: completion)
        }
    }

    private func finishRequestedCapture(
        _ contents: [ClipboardContent], changeCount: Int, source: CaptureSource?,
        completion: @MainActor (Bool) -> Void
    ) {
        // A copy made while the phone's data was on its way wins; the poll takes it.
        guard pasteboard.changeCount == changeCount, !contents.isEmpty else {
            completion(false)
            return
        }
        ErrorLogger.shared.debug("Saved the clipboard on request (\(contents.count) items)", category: "Clipboard")
        contents.forEach { onClipboardChange?($0, source) }
        completion(true)
    }

    /// Everything the capture rules take from `pasteboard`: a file (up to
    /// `maxFileSize`), else text and/or an image by `mode`. Blocking: call
    /// off the main thread unless the app wrote it. Holds the pasteboard lock.
    nonisolated static func readContents(
        of pasteboard: NSPasteboard, mode: ClipboardCaptureMode, keepsFormatting: Bool
    ) -> [ClipboardContent] {
        withPasteboardLock { lockedReadContents(of: pasteboard, mode: mode, keepsFormatting: keepsFormatting) }
    }

    private nonisolated static func lockedReadContents(
        of pasteboard: NSPasteboard, mode: ClipboardCaptureMode, keepsFormatting: Bool
    ) -> [ClipboardContent] {
        if let url = (pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL])?.first, url.isFileURL {
            let fileURL = url.resolvingSymlinksInPath()
            let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values?.isRegularFile == true, (values?.fileSize ?? 0) <= maxFileSize,
                  let data = try? Data(contentsOf: fileURL) else { return [] }
            let uti = UTType(filenameExtension: fileURL.pathExtension)?.identifier ?? "public.data"
            return [.file(url, uti, data)]
        }

        let string = pasteboard.string(forType: .string).flatMap { $0.isEmpty ? nil : $0 }
        let hasRTF = pasteboard.availableType(from: [.rtf, .rtfd]) != nil
        let hasImage = NSImage.canInit(with: pasteboard)
        let probed = captureKinds(for: mode, hasText: string != nil || hasRTF, hasImage: hasImage)
        let capturesText = probed.contains(.text) || probed.contains(.combined)
        let rich = capturesText && keepsFormatting ? RichText.read(from: pasteboard) : nil
        let rtf = rich?.rtf ?? (string == nil && capturesText ? pasteboard.data(forType: .rtf) : nil)
        let text = capturedText(string: string, rtf: rtf)
        let kinds = captureKinds(probed, mode: mode, text: text, hasImage: hasImage)
        let needsImage = kinds.contains(.image) || kinds.contains(.combined)
        let image = needsImage ? imageData(on: pasteboard) : nil

        return kinds.compactMap { kind -> ClipboardContent? in
            switch kind {
            case .text: return text.map { .text($0, rich) }
            case .image: return image.map { .image($0) }
            case .combined:
                if let text, let image { return .combined(text, image, rich) }
                return text.map { .text($0, rich) }
            }
        }
    }

    /// Puts text on the pasteboard, with its formatting when given.
    func copyToClipboard(_ text: String, rich: RichText? = nil) {
        let pasteboard = pasteboard
        lastChangeCount = Self.write(to: pasteboard) {
            pasteboard.clearContents()
            pasteboard.writeObjects([RichText.pasteboardItem(text: text, rich: rich)])
        }
        pasteboardChangedAfterSecret()
    }
    
    func copyToClipboard(_ image: NSImage) {
        let pasteboard = pasteboard
        lastChangeCount = Self.write(to: pasteboard) {
            pasteboard.clearContents()
            pasteboard.writeObjects([image])
        }
        pasteboardChangedAfterSecret()
    }
    
    /// Puts a file on the pasteboard. The file stays on disk until the next
    /// file copy — see PasteboardFileStore.
    @discardableResult
    func copyFileToClipboard(data: Data, fileName: String) -> Bool {
        do {
            let fileURL = try PasteboardFileStore.write(data, fileName: fileName)
            let pasteboard = pasteboard
            lastChangeCount = Self.write(to: pasteboard) {
                pasteboard.clearContents()
                pasteboard.writeObjects([fileURL as NSURL])
            }
            pasteboardChangedAfterSecret()
            return true
        } catch {
            ErrorLogger.shared.log("Failed to create temp file for clipboard", category: "Clipboard", error: error)
            return false
        }
    }

    func saveItemToFile(_ item: CBItem) {
        let savePanel = NSSavePanel()
        // Formatted text saves as RTF (a .txt name still saves plain text).
        let rtf = (settingsManager?.keepTextFormatting ?? true) && item.hasFormatting ? item.rtfData : nil

        // Configure save panel based on item type
        switch item.itemType {
        case .text:
            if rtf != nil {
                savePanel.allowedContentTypes = [.rtf, .plainText]
                savePanel.nameFieldStringValue = "clipboard_text.rtf"
            } else {
                savePanel.allowedContentTypes = [.plainText]
                savePanel.nameFieldStringValue = "clipboard_text.txt"
            }

        case .image:
            savePanel.allowedContentTypes = [.png, .jpeg]
            savePanel.nameFieldStringValue = "clipboard_image.png"

        case .file:
            if let fileName = item.fileName {
                savePanel.nameFieldStringValue = fileName
                if let uti = item.fileUTI, let utType = UTType(uti) {
                    savePanel.allowedContentTypes = [utType]
                }
            } else {
                savePanel.nameFieldStringValue = "clipboard_file"
            }

        case .combined:
            // For combined items, save as a folder or prompt user
            savePanel.allowedContentTypes = [.folder]
            savePanel.nameFieldStringValue = "clipboard_combined"
            savePanel.canCreateDirectories = true
        }

        // Extract Sendable data from item before async closure
        let itemType = item.itemType
        let content = item.content
        let fileData = item.fileData

        // For images, extract tiff data synchronously
        let imageTiffData = item.image?.tiffRepresentation

        // Present save panel with @Sendable closure
        savePanel.begin { @MainActor result in
            guard result == .OK, let url = savePanel.url else { return }

            // Perform file writing on background queue
            Task.detached {
                do {
                    switch itemType {
                    case .text:
                        if let rtf, url.pathExtension.lowercased() == "rtf" {
                            try rtf.write(to: url)
                        } else {
                            let textContent = content ?? ""
                            try textContent.write(to: url, atomically: true, encoding: .utf8)
                        }

                    case .image:
                        guard let tiffData = imageTiffData,
                              let bitmapRep = NSBitmapImageRep(data: tiffData) else { return }

                        let imageData: Data?
                        if url.pathExtension.lowercased() == "png" {
                            imageData = bitmapRep.representation(using: .png, properties: [:])
                        } else {
                            imageData = bitmapRep.representation(using: .jpeg, properties: [.compressionFactor: 0.9])
                        }

                        guard let data = imageData else { return }
                        try data.write(to: url)

                    case .file:
                        guard let data = fileData else { return }
                        try data.write(to: url)

                    case .combined:
                        // Save both text and image in a folder
                        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)

                        // Save text file, and its formatting next to it
                        if let textContent = content {
                            let textFile = url.appendingPathComponent("text.txt")
                            try textContent.write(to: textFile, atomically: true, encoding: .utf8)
                        }
                        if let rtf {
                            try rtf.write(to: url.appendingPathComponent("text.rtf"))
                        }

                        // Save image file
                        if let tiffData = imageTiffData,
                           let bitmapRep = NSBitmapImageRep(data: tiffData),
                           let pngData = bitmapRep.representation(using: .png, properties: [:]) {
                            let imageFile = url.appendingPathComponent("image.png")
                            try pngData.write(to: imageFile)
                        }
                    }

                    ErrorLogger.shared.debug("Item saved to file", category: "SaveToFile")
                } catch {
                    ErrorLogger.shared.log("Failed to save item to file", category: "SaveToFile", error: error)
                }
            }
        }
    }
    
    /// Puts the item on the pasteboard, text with its formatting when
    /// `formatted` (the formatting's external storage isn't read otherwise).
    /// Returns false when it has nothing to copy (missing content or
    /// undecodable image data). With `readWatch`, an image goes on the
    /// pasteboard through it, so a multi-paste can wait until it was read.
    @discardableResult
    func copyItemToClipboard(_ item: CBItem, formatted: Bool, readWatch: PasteboardReadWatch? = nil) -> Bool {
        let rich = formatted ? item.richText : nil
        switch item.itemType {
        case .text:
            guard let content = item.content, !content.isEmpty else { return false }
            copyToClipboard(content, rich: rich)
            return true
        case .image:
            if let readWatch, let data = item.imageData {
                let pasteboard = pasteboard
                var wrote = false
                let changeCount = Self.write(to: pasteboard) {
                    wrote = readWatch.write(imageData: data, to: pasteboard)
                }
                if wrote {
                    lastChangeCount = changeCount
                    pasteboardChangedAfterSecret()
                    return true
                }
            }
            guard let image = item.image else { return false }
            copyToClipboard(image)
            return true
        case .file:
            guard let fileData = item.fileData, let fileName = item.fileName else { return false }
            return copyFileToClipboard(data: fileData, fileName: fileName)
        case .combined:
            // Copy both text and image to clipboard
            var objects: [NSPasteboardWriting] = []
            if let content = item.content, !content.isEmpty {
                objects.append(RichText.pasteboardItem(text: content, rich: rich))
            }
            if let image = item.image {
                objects.append(image)
            }
            guard !objects.isEmpty else { return false }
            let pasteboard = pasteboard
            lastChangeCount = Self.write(to: pasteboard) {
                pasteboard.clearContents()
                pasteboard.writeObjects(objects)
            }
            pasteboardChangedAfterSecret()
            return true
        }
    }

    // MARK: - Passwords

    /// nspasteboard.org markers: other clipboard managers skip concealed and
    /// transient content instead of recording it.
    static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    /// The pending clear of a pasted password.
    private var secretClearWork: DispatchWorkItem?
    /// The folder of a decrypted file entry on the pasteboard. Removed as
    /// soon as the pasteboard holds something else, when it is cleared,
    /// and at quit — never left behind in $TMPDIR.
    private var secretFileFolder: URL?
    /// `changeCount` of the last pasted Passwords entry.
    private var secretChangeCount: Int?

    /// Puts a vault entry on the pasteboard, marked concealed and transient.
    /// Like every write here it records `changeCount`, so the history never
    /// captures it. After `clearAfter` seconds (0 = never) the pasteboard is
    /// emptied, but only if it still holds this entry. Returns false when
    /// there is nothing to copy.
    @discardableResult
    func copySecret(_ payload: VaultPayload, clearAfter seconds: Int) -> Bool {
        secretClearWork?.cancel()
        secretClearWork = nil
        removeSecretFile()

        var objects: [NSPasteboardWriting] = []
        switch payload.itemType {
        case .text, .combined:
            if let content = payload.content, !content.isEmpty {
                objects.append(content as NSString)
            }
            if payload.itemType == .combined, let data = payload.imageData, let image = NSImage(data: data) {
                objects.append(image)
            }
        case .image:
            if let data = payload.imageData, let image = NSImage(data: data) {
                objects.append(image)
            }
        case .file:
            guard let data = payload.fileData, let name = payload.fileName else { return false }
            do {
                let url = try PasteboardFileStore.write(data, fileName: name)
                secretFileFolder = url.deletingLastPathComponent()
                objects.append(url as NSURL)
            } catch {
                ErrorLogger.shared.log("Failed to create temp file for a vault entry", category: "Vault", error: error)
                return false
            }
        }
        guard !objects.isEmpty else { return false }

        let pasteboard = pasteboard
        let written = Self.write(to: pasteboard) {
            pasteboard.clearContents()
            pasteboard.writeObjects(objects)
            pasteboard.addTypes([Self.concealedType, Self.transientType], owner: nil)
            pasteboard.setData(Data(), forType: Self.concealedType)
            pasteboard.setData(Data(), forType: Self.transientType)
        }
        lastChangeCount = written
        secretChangeCount = written

        if seconds > 0 {
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    self?.clearSecret(ifChangeCountIs: written)
                }
            }
            secretClearWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(seconds), execute: work)
        }
        return true
    }

    /// Empties the pasteboard if nothing was copied since the password, and
    /// deletes its file either way.
    private func clearSecret(ifChangeCountIs written: Int) {
        secretClearWork = nil
        if pasteboard.changeCount == written {
            let pasteboard = pasteboard
            lastChangeCount = Self.write(to: pasteboard) { pasteboard.clearContents() }
        }
        removeSecretFile()
    }

    /// Deletes the decrypted file of a pasted entry, if one is on disk.
    /// `clearingPasteboard` (at quit) also empties the pasteboard when it
    /// still points at that file.
    func removeSecretFile(clearingPasteboard: Bool = false) {
        if clearingPasteboard, secretFileFolder != nil, pasteboard.changeCount == secretChangeCount {
            let pasteboard = pasteboard
            lastChangeCount = Self.write(to: pasteboard) { pasteboard.clearContents() }
        }
        guard let folder = secretFileFolder else { return }
        try? FileManager.default.removeItem(at: folder)
        secretFileFolder = nil
    }

    /// The pasteboard no longer holds the pasted entry.
    private func pasteboardChangedAfterSecret() {
        guard secretFileFolder != nil, pasteboard.changeCount != secretChangeCount else { return }
        removeSecretFile()
    }

    // MARK: - Pause Timer Methods

    /// Pause clipboard monitoring for a specified duration
    /// - Parameter seconds: Duration in seconds to pause monitoring
    func pauseMonitoring(for seconds: Int) {
        // Cancel any existing pause timer
        pauseTimer?.invalidate()

        // Set pause state
        isPaused = true
        pauseEndDate = Date().addingTimeInterval(TimeInterval(seconds))

        // Schedule timer to resume monitoring
        pauseTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(seconds), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.resumeMonitoring() }
        }
    }

    /// Resume clipboard monitoring immediately
    func resumeMonitoring() {
        pauseTimer?.invalidate()
        pauseTimer = nil
        isPaused = false
        pauseEndDate = nil
    }

    /// Get remaining pause time in seconds
    var remainingPauseTime: TimeInterval {
        guard let endDate = pauseEndDate, isPaused else { return 0 }
        let remaining = endDate.timeIntervalSinceNow
        return max(0, remaining)
    }
}
