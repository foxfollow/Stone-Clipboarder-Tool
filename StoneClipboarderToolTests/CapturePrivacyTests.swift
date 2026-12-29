import AppKit
import SwiftData
import XCTest
@testable import StoneClipboarderTool

/// What must never reach the history by itself, and what is left of a pasted
/// Passwords entry. On a pasteboard and in folders of the test's own.
@MainActor
final class CapturePrivacyTests: XCTestCase {
    private var pasteboard: NSPasteboard!
    private var isolated: IsolatedDefaults!
    private var settings: SettingsManager!
    private var root: URL!
    private var manager: ClipboardManager!
    private var captured: [ClipboardContent] = []

    private var secretFiles: URL { root.appendingPathComponent("Secrets") }
    private var historyFiles: URL { root.appendingPathComponent("History") }

    override func setUp() async throws {
        try await super.setUp()
        pasteboard = RichTextFixture.makePasteboard()
        isolated = IsolatedDefaults()
        settings = SettingsManager(defaults: isolated.defaults)
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CapturePrivacyTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        manager = makeManager()
    }

    override func tearDown() async throws {
        manager = nil
        settings = nil
        isolated.remove()
        isolated = nil
        try? FileManager.default.removeItem(at: root)
        pasteboard.releaseGlobally()
        pasteboard = nil
        try await super.tearDown()
    }

    private func makeManager() -> ClipboardManager {
        let manager = ClipboardManager(pasteboard: pasteboard, secretFiles: secretFiles)
        manager.settingsManager = settings
        captured = []
        manager.onClipboardChange = { [weak self] content, _ in self?.captured.append(content) }
        return manager
    }

    /// Another app's copy.
    private func copy(
        _ data: [NSPasteboard.PasteboardType: Data], marked markers: [NSPasteboard.PasteboardType] = []
    ) {
        ClipboardManager.withPasteboardLock {
            pasteboard.clearContents()
            pasteboard.declareTypes(Array(data.keys) + markers, owner: nil)
            for (type, value) in data { pasteboard.setData(value, forType: type) }
            for marker in markers { pasteboard.setData(Data(), forType: marker) }
        }
    }

    /// Polls once and gives background reads time to deliver.
    private func poll(expecting count: Int) async {
        manager.checkClipboard()
        let deadline = Date().addingTimeInterval(count == 0 ? 0.3 : 2)
        while captured.count < max(count, 1) && Date() < deadline {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    // MARK: - Marked content

    private func samples() throws -> [String: [NSPasteboard.PasteboardType: Data]] {
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let file = root.appendingPathComponent("key.txt")
        try Data("key".utf8).write(to: file)
        let text = Data("not a real password".utf8)
        return [
            "text": [.string: text],
            "formatted text": [.string: text, .rtf: try XCTUnwrap(RichTextFixture.rtf("x", bold: true))],
            "image": [.png: try XCTUnwrap(rep.representation(using: .png, properties: [:]))],
            "file": [.fileURL: Data(file.absoluteString.utf8)],
        ]
    }

    func testThePollSkipsConcealedAndTransientCopiesOfEveryKind() async throws {
        let markers = ClipboardManager.concealedTypes.union(ClipboardManager.transientTypes)
        for (kind, data) in try samples() {
            for marker in markers {
                copy(data, marked: [marker])
                await poll(expecting: 0)
                XCTAssertTrue(captured.isEmpty, "\(kind) marked \(marker.rawValue)")
                captured = []
            }
            // The same copy without a marker is saved: the test would see it.
            copy(data)
            await poll(expecting: 1)
            XCTAssertEqual(captured.count, 1, kind)
            captured = []
        }
    }

    func testOnRequestTransientIsSavedButConcealedIsNot() {
        XCTAssertTrue(ClipboardManager.mayCapture([.string, ClipboardManager.transientType], onRequest: true))
        XCTAssertFalse(ClipboardManager.mayCapture([.string, ClipboardManager.transientType], onRequest: false))
        for type in ClipboardManager.concealedTypes {
            XCTAssertFalse(ClipboardManager.mayCapture([.string, type], onRequest: true))
            XCTAssertFalse(ClipboardManager.mayCapture([.string, type], onRequest: false))
        }
        XCTAssertTrue(ClipboardManager.mayCapture([.string], onRequest: false))
    }

    func testTheSettingSavesConfidentialCopies() async throws {
        XCTAssertFalse(settings.saveConfidentialCopies, "off on a fresh install")
        settings.saveConfidentialCopies = true
        XCTAssertTrue(SettingsManager(defaults: isolated.defaults).saveConfidentialCopies)
        // As password managers write it: often with the transient mark too.
        copy([.string: Data("not a real password".utf8)],
             marked: [ClipboardManager.concealedType, ClipboardManager.transientType])
        await poll(expecting: 1)
        XCTAssertEqual(captured.count, 1)

        let saved = await withCheckedContinuation { continuation in
            manager.captureCurrentClipboard { continuation.resume(returning: $0) }
        }
        XCTAssertTrue(saved, "⌃⌥M follows the setting too")
        // What is only transient still isn't saved by itself.
        XCTAssertFalse(ClipboardManager.mayCapture(
            [.string, ClipboardManager.transientType], onRequest: false, savesConfidential: true))
    }

    func testCopiesFromPasswordsAreNeverSavedWhateverTheSetting() async {
        settings.saveConfidentialCopies = true
        XCTAssertTrue(manager.copySecret(secretText, clearAfter: 0))
        let saved = await withCheckedContinuation { continuation in
            manager.captureCurrentClipboard { continuation.resume(returning: $0) }
        }
        XCTAssertFalse(saved)
        // Another copy of the app (a local build) that polls the same clipboard.
        copy([.string: Data("not a real password".utf8)],
             marked: [ClipboardManager.concealedType, ClipboardManager.ownSecretType])
        await poll(expecting: 0)
        XCTAssertTrue(captured.isEmpty)
    }

    // MARK: - Excluded apps

    private func settingsContext(excluding bundleIDs: [String]) throws -> ModelContext {
        let schema = Schema([HotkeyConfig.self, ExcludedApp.self, PinnedItemConfig.self])
        let config = ModelConfiguration("CapturePrivacyTests", schema: schema, isStoredInMemoryOnly: true)
        let context = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        bundleIDs.forEach { context.insert(ExcludedApp(bundleIdentifier: $0, appName: $0)) }
        try context.save()
        return context
    }

    func testAnyExcludedAppInFrontSinceTheLastPollCounts() throws {
        manager.setSettingsModelContext(try settingsContext(excluding: ["test.vault"]))
        settings.enableAppExclusion = true
        XCTAssertTrue(manager.isExcluded(["test.vault"]))
        XCTAssertTrue(manager.isExcluded(["test.editor", "test.vault"]))
        XCTAssertFalse(manager.isExcluded(["test.editor"]))
        settings.enableAppExclusion = false
        XCTAssertFalse(manager.isExcluded(["test.vault"]))
    }

    func testAnUnreadableExclusionListSavesNothing() async {
        settings.enableAppExclusion = true  // no settings store was set
        copy([.string: Data("hello".utf8)])
        await poll(expecting: 0)
        XCTAssertTrue(captured.isEmpty)
        XCTAssertTrue(manager.exclusionListUnreadable)

        settings.enableAppExclusion = false
        copy([.string: Data("hello again".utf8)])
        await poll(expecting: 1)
        XCTAssertEqual(captured.count, 1)
        XCTAssertFalse(manager.exclusionListUnreadable)
    }

    func testTheTrailKeepsAppsLeftSinceTheLastPoll() {
        var trail = FrontAppTrail()
        XCTAssertEqual(trail.take(), [])
        trail.activated("vault")
        trail.activated("editor")
        trail.activated("browser")
        XCTAssertEqual(trail.take(), ["vault", "editor", "browser"])
        XCTAssertEqual(trail.take(), ["browser"])
        trail.activated(nil)  // an app without a bundle id
        XCTAssertEqual(trail.take(), ["browser"])
        XCTAssertEqual(trail.take(), [])
    }

    // MARK: - Size limits

    func testAFileThatGrewOverTheLimitIsNotRead() throws {
        let file = root.appendingPathComponent("big.bin")
        try Data(repeating: 7, count: 1_000).write(to: file)
        XCTAssertEqual(try ClipboardManager.readFile(at: file, limit: 1_000)?.count, 1_000)
        XCTAssertNil(try ClipboardManager.readFile(at: file, limit: 999))
        try Data().write(to: file)
        XCTAssertEqual(try ClipboardManager.readFile(at: file, limit: 10), Data())
    }

    func testTextAndImagesHaveALimitToo() {
        let five = Data(repeating: 1, count: 5)
        XCTAssertEqual(ClipboardManager.size(of: .text("їжак", nil)), 8, "bytes, not characters")
        XCTAssertEqual(ClipboardManager.size(of: .image(five)), 5)
        XCTAssertEqual(ClipboardManager.size(of: .combined("1", five, nil)), 6)
    }

    func testTheSizeLimitComesFromSettings() throws {
        XCTAssertEqual(settings.maxCopySizeMB, 100)
        for (stored, expected) in [(25, 25), (0, 100), (-3, 100), (90_000, 500)] {
            isolated.defaults.set(stored, forKey: "maxCopySizeMB")
            XCTAssertEqual(SettingsManager(defaults: isolated.defaults).maxCopySizeMB, expected)
        }
    }

    // MARK: - The notice about the latest copy

    private func sparseFile(megabytes: Int) throws -> URL {
        let file = root.appendingPathComponent("\(megabytes).bin")
        FileManager.default.createFile(atPath: file.path, contents: nil)
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: UInt64(megabytes * 1024 * 1024))
        try handle.close()
        return file
    }

    func testAFileOverTheLimitIsNotedUntilTheNextSavedCopy() async throws {
        settings.maxCopySizeMB = 1
        copy([.fileURL: Data(try sparseFile(megabytes: 3).absoluteString.utf8)])
        await poll(expecting: 0)
        XCTAssertTrue(captured.isEmpty)
        let mb = 1024 * 1024
        XCTAssertEqual(manager.skippedCopy?.reason, .tooLarge(size: 3 * mb, limit: mb))
        XCTAssertEqual(manager.skippedCopy?.title, "Last copy not saved: 3 MB, over the 1 MB limit")

        // On request too, and a cleared clipboard isn't a later copy.
        manager.dismissSkippedCopy()
        let saved = await withCheckedContinuation { continuation in
            manager.captureCurrentClipboard { continuation.resume(returning: $0) }
        }
        XCTAssertFalse(saved)
        XCTAssertNotNil(manager.skippedCopy)
        ClipboardManager.withPasteboardLock { _ = pasteboard.clearContents() }
        await poll(expecting: 0)
        XCTAssertNotNil(manager.skippedCopy)

        copy([.string: Data("small".utf8)])
        await poll(expecting: 1)
        XCTAssertNil(manager.skippedCopy)

        settings.maxCopySizeMB = 10
        captured = []
        copy([.fileURL: Data(try sparseFile(megabytes: 3).absoluteString.utf8)])
        await poll(expecting: 1)
        XCTAssertEqual(captured.count, 1, "a higher limit lets it in")
    }

    func testTextOverTheLimitIsNoted() async {
        settings.maxCopySizeMB = 1
        copy([.string: Data(repeating: 0x61, count: 1024 * 1024 + 1)])
        await poll(expecting: 0)
        XCTAssertTrue(captured.isEmpty)
        XCTAssertEqual(manager.skippedCopy?.title, "Last copy not saved: 2 MB, over the 1 MB limit")
    }

    func testAConfidentialCopyIsNotedButOneFromPasswordsIsNot() async {
        let text = Data("not a real password".utf8)
        copy([.string: text], marked: [ClipboardManager.transientType])
        await poll(expecting: 0)
        XCTAssertNil(manager.skippedCopy)
        copy([.string: text], marked: [ClipboardManager.concealedType, ClipboardManager.ownSecretType])
        await poll(expecting: 0)
        XCTAssertNil(manager.skippedCopy)
        copy([.string: text], marked: [ClipboardManager.concealedType])
        await poll(expecting: 0)
        XCTAssertEqual(manager.skippedCopy?.reason, .confidential)
    }

    func testEveryReasonLeadsToARowInSettings() {
        let entries = SettingsSearchIndex.entries(categories: [])
        for reason in [SkippedCopy.Reason.confidential, .tooLarge(size: 1, limit: 1), .exclusionListUnreadable] {
            let id = SkippedCopy(reason: reason, date: Date()).settingsEntryID
            XCTAssertTrue(entries.contains { $0.id == id }, id)
        }
    }

    // MARK: - A pasted entry goes away

    private final class YesAuthenticator: VaultAuthenticator {
        func authenticate(reason: String) async -> Bool { true }
    }

    private let secretText = VaultPayload(itemType: .text, content: "not a real password")
    private var secretFile: VaultPayload {
        VaultPayload(itemType: .file, fileData: Data("key".utf8), fileName: "id_test", fileUTI: "public.data")
    }

    private var secretFilesOnDisk: [String] {
        (try? FileManager.default.subpathsOfDirectory(atPath: secretFiles.path)) ?? []
    }

    func testClearSecretTakesTextAndFilesBack() {
        for payload in [secretText, secretFile] {
            // 0 = never by itself.
            XCTAssertTrue(manager.copySecret(payload, clearAfter: 0))
            XCTAssertFalse((pasteboard.types ?? []).isEmpty)
            manager.clearSecret()
            XCTAssertTrue((pasteboard.types ?? []).isEmpty)
            XCTAssertTrue(secretFilesOnDisk.isEmpty)
        }
    }

    func testClearSecretLeavesALaterCopyAlone() {
        XCTAssertTrue(manager.copySecret(secretFile, clearAfter: 0))
        copy([.string: Data("copied since".utf8)])
        manager.clearSecret()
        XCTAssertEqual(pasteboard.string(forType: .string), "copied since")
        XCTAssertTrue(secretFilesOnDisk.isEmpty)
        manager.clearSecret()
        XCTAssertEqual(pasteboard.string(forType: .string), "copied since")
    }

    func testLockingPasswordsTakesThePastedEntryBack() async throws {
        let vault = VaultManager.makeInert(authenticator: YesAuthenticator())
        vault.clipboardManager = manager
        vault.settingsManager = settings
        settings.vaultClipboardClearSeconds = 0
        await vault.unlock()
        guard case .added(let id) = vault.add(secretText) else { return XCTFail("not added") }
        XCTAssertTrue(vault.copyToPasteboard(id))
        XCTAssertEqual(pasteboard.string(forType: .string), secretText.content)
        vault.lock()
        XCTAssertNil(pasteboard.string(forType: .string))
        vault.deleteAll()
    }

    func testTheDecryptedFileIsTheOwnersOnly() throws {
        XCTAssertTrue(manager.copySecret(secretFile, clearAfter: 0))
        let paths = secretFilesOnDisk
        XCTAssertEqual(paths.count, 2)  // a folder and the file in it
        for path in paths {
            let attributes = try FileManager.default.attributesOfItem(atPath: secretFiles.appendingPathComponent(path).path)
            let isFolder = attributes[.type] as? FileAttributeType == .typeDirectory
            XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, isFolder ? 0o700 : 0o600)
        }
    }

    func testTheNextLaunchRemovesWhatACrashLeft() throws {
        for payload in [secretText, secretFile] {
            XCTAssertTrue(manager.copySecret(payload, clearAfter: 30))
            // No quit: a new process finds the pasteboard and the file.
            manager = makeManager()
            manager.clearLeftovers(historyFiles: historyFiles)
            XCTAssertTrue((pasteboard.types ?? []).isEmpty)
            XCTAssertTrue(secretFilesOnDisk.isEmpty)
        }
    }

    func testTheNextLaunchKeepsAHistoryFileStillOnThePasteboard() throws {
        // Older versions put decrypted files in this folder too.
        let stale = historyFiles.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: stale, withIntermediateDirectories: true)
        try Data("stale".utf8).write(to: stale.appendingPathComponent("id_test"))
        let current = historyFiles.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: current, withIntermediateDirectories: true)
        let file = current.appendingPathComponent("notes.txt")
        try Data("notes".utf8).write(to: file)
        copy([.fileURL: Data(file.absoluteString.utf8)])

        manager.clearLeftovers(historyFiles: historyFiles)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: stale.path))

        copy([.string: Data("something else".utf8)])
        manager.clearLeftovers(historyFiles: historyFiles)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(pasteboard.string(forType: .string), "something else")
    }
}
