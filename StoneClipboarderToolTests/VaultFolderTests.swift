import CryptoKit
import XCTest
@testable import StoneClipboarderTool

/// Folders on the Passwords tab: the model, the sealed file, and
/// VaultManager's folder operations.
final class VaultFolderModelTests: XCTestCase {

    private let work = VaultFolder(name: "Work")
    private let home = VaultFolder(name: "Home")

    func testEntriesFromBeforeFoldersStillDecode() throws {
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","itemType":"text","content":"pw","createdAt":1000,"orderIndex":0}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        XCTAssertNil(try decoder.decode(VaultPayload.self, from: Data(old.utf8)).folderID)
    }

    func testFilterMatches() {
        let filed = VaultPayload(itemType: .text, content: "a", folderID: work.id)
        let loose = VaultPayload(itemType: .text, content: "b")
        XCTAssertTrue(VaultFolderFilter.all.matches(filed))
        XCTAssertTrue(VaultFolderFilter.all.matches(loose))
        XCTAssertTrue(VaultFolderFilter.folder(work.id).matches(filed))
        XCTAssertFalse(VaultFolderFilter.folder(home.id).matches(filed))
        XCTAssertFalse(VaultFolderFilter.unfiled.matches(filed))
        XCTAssertTrue(VaultFolderFilter.unfiled.matches(loose))
    }

    func testOptionsShowNoFolderOnlyWhenItMeansSomething() {
        let filed = VaultPayload(itemType: .text, content: "a", folderID: work.id)
        let loose = VaultPayload(itemType: .text, content: "b")
        // No folders: just All.
        XCTAssertEqual(VaultFolderFilter.options(folders: [], entries: [loose]), [.all])
        // Everything filed: no No Folder chip…
        XCTAssertEqual(
            VaultFolderFilter.options(folders: [work, home], entries: [filed]),
            [.all, .folder(work.id), .folder(home.id)])
        // …unless it is the open one.
        XCTAssertEqual(
            VaultFolderFilter.options(folders: [work], entries: [filed], keeping: .unfiled),
            [.all, .folder(work.id), .unfiled])
        XCTAssertEqual(
            VaultFolderFilter.options(folders: [work], entries: [filed, loose]),
            [.all, .folder(work.id), .unfiled])
    }

    func testStepWrapsAndRecoversFromAGoneFolder() {
        let options: [VaultFolderFilter] = [.all, .folder(work.id), .folder(home.id)]
        XCTAssertEqual(VaultFolderFilter.all.step(1, in: options), .folder(work.id))
        XCTAssertEqual(VaultFolderFilter.folder(home.id).step(1, in: options), .all)
        XCTAssertEqual(VaultFolderFilter.all.step(-1, in: options), .folder(home.id))
        XCTAssertEqual(VaultFolderFilter.folder(UUID()).step(1, in: options), .all)
    }

    func testNextFolderIDCyclesThroughNone() {
        let folders = [work, home]
        XCTAssertEqual(VaultFolderFilter.nextFolderID(after: nil, step: 1, folders: folders), work.id)
        XCTAssertEqual(VaultFolderFilter.nextFolderID(after: work.id, step: 1, folders: folders), home.id)
        XCTAssertNil(VaultFolderFilter.nextFolderID(after: home.id, step: 1, folders: folders))
        XCTAssertEqual(VaultFolderFilter.nextFolderID(after: nil, step: -1, folders: folders), home.id)
        XCTAssertNil(VaultFolderFilter.nextFolderID(after: nil, step: 1, folders: []))
    }

    func testStartFolder() {
        let folders = [work, home]
        XCTAssertEqual(VaultStartFolder.all.filter(folders: folders, last: .folder(home.id)), .all)
        XCTAssertEqual(VaultStartFolder.first.filter(folders: folders, last: nil), .folder(work.id))
        XCTAssertEqual(VaultStartFolder.first.filter(folders: [], last: nil), .all)
        XCTAssertEqual(VaultStartFolder.lastUsed.filter(folders: folders, last: .folder(home.id)), .folder(home.id))
        XCTAssertEqual(VaultStartFolder.lastUsed.filter(folders: folders, last: .unfiled), .unfiled)
        XCTAssertEqual(VaultStartFolder.lastUsed.filter(folders: folders, last: nil), .all)
        XCTAssertEqual(VaultStartFolder.lastUsed.filter(folders: folders, last: .folder(UUID())), .all)
    }

    func testStartFolderRawValuesAreStable() {
        XCTAssertEqual(VaultStartFolder.allCases.map(\.rawValue), ["all", "first", "lastUsed"])
    }

    func testFolderIndexRoundTripsAndIsNotAnEntry() throws {
        let key = VaultCrypto.makeKey()
        let index = VaultFolderIndex(folders: [work, VaultFolder(name: "Bank", icon: .emoji("🏦"), colorHex: "#FF0000")])
        let sealed = try VaultCrypto.seal(index, with: key)
        XCTAssertEqual(try VaultCrypto.openFolders(sealed, with: key), index)
        XCTAssertNil(String(data: sealed, encoding: .utf8)?.range(of: "Bank"), "names are sealed")
        // Neither file opens as the other.
        let entry = VaultPayload(itemType: .text, content: "pw")
        XCTAssertThrowsError(try VaultCrypto.openFolders(VaultCrypto.seal(entry, with: key), with: key))
        XCTAssertThrowsError(try VaultCrypto.open(sealed, id: entry.id, with: key))
        XCTAssertThrowsError(try VaultCrypto.openFolders(sealed, with: VaultCrypto.makeKey()))
    }

    func testReorderedPassesOnlyVisibleNeighbors() {
        let entries = (0..<5).map { VaultPayload(itemType: .text, content: "\($0)", orderIndex: $0) }
        let ids = entries.map(\.id)
        // A folder shows 0, 2, 4: moving 4 up lands it right before 2.
        let visible = [ids[0], ids[2], ids[4]]
        let up = VaultManager.reordered(entries, moving: ids[4], by: -1, among: visible)
        XCTAssertEqual(up?.map(\.content), ["0", "1", "4", "2", "3"])
        // Moving 0 down lands it right after 2.
        let down = VaultManager.reordered(entries, moving: ids[0], by: 1, among: visible)
        XCTAssertEqual(down?.map(\.content), ["1", "2", "0", "3", "4"])
        XCTAssertNil(VaultManager.reordered(entries, moving: ids[0], by: -1, among: visible))
        XCTAssertNil(VaultManager.reordered(entries, moving: ids[1], by: 1, among: visible), "not listed")
        // Without `visible`, every entry counts.
        XCTAssertEqual(
            VaultManager.reordered(entries, moving: ids[4], by: -1, among: nil)?.map(\.content),
            ["0", "1", "2", "4", "3"])
    }
}

@MainActor
private final class YesAuthenticator: VaultAuthenticator {
    func authenticate(reason: String) async -> Bool { true }
}

@MainActor
final class VaultManagerFolderTests: XCTestCase {

    private var root: URL!
    private var keyProvider: InMemoryVaultKeyProvider!
    private var fingerprintProvider: InMemoryVaultKeyProvider!

    override func setUp() {
        super.setUp()
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("VaultFolderTests-\(UUID().uuidString)", isDirectory: true)
        keyProvider = InMemoryVaultKeyProvider()
        fingerprintProvider = InMemoryVaultKeyProvider()
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }

    private func makeManager() -> VaultManager {
        VaultManager(
            store: VaultStore(root: root), keyProvider: keyProvider, fingerprintKeyProvider: fingerprintProvider,
            hintProvider: InMemoryVaultKeyProvider(), authenticator: YesAuthenticator())
    }

    private func unlocked() async -> VaultManager {
        let manager = makeManager()
        await manager.unlock()
        return manager
    }

    func testFoldersNeedAnUnlockedVaultAndAName() async {
        let manager = makeManager()
        XCTAssertNil(manager.createFolder(name: "Work"), "locked")
        await manager.unlock()
        XCTAssertNil(manager.createFolder(name: "   "))
        XCTAssertNotNil(manager.createFolder(name: "  Work "))
        XCTAssertEqual(manager.folders.map(\.name), ["Work"])
    }

    func testFoldersAreSealedStoredAndGoneWhileLocked() async throws {
        let manager = await unlocked()
        let id = try XCTUnwrap(manager.createFolder(name: "Bank", icon: .emoji("🏦"), colorHex: "#00FF00"))
        let raw = try Data(contentsOf: VaultStore(root: root).foldersURL)
        XCTAssertNil(String(decoding: raw, as: UTF8.self).range(of: "Bank"))
        XCTAssertFalse(manager.hasStoredEntries, "a folder alone is not an entry")

        manager.lock()
        XCTAssertTrue(manager.folders.isEmpty)
        XCTAssertNil(manager.lastFolderFilter)

        let second = await unlocked()
        XCTAssertEqual(second.folders, [VaultFolder(id: id, name: "Bank", icon: .emoji("🏦"), colorHex: "#00FF00")])
    }

    func testUpdateMoveAndDeleteFolder() async throws {
        let manager = await unlocked()
        let a = try XCTUnwrap(manager.createFolder(name: "A"))
        let b = try XCTUnwrap(manager.createFolder(name: "B"))
        let c = try XCTUnwrap(manager.createFolder(name: "C"))

        XCTAssertTrue(manager.updateFolder(b, name: " Bee ", icon: .symbol("star"), colorHex: "#123456"))
        XCTAssertTrue(manager.updateFolder(b, name: "", icon: .symbol("star"), colorHex: nil), "keeps the name")
        XCTAssertEqual(manager.folders.first { $0.id == b }?.name, "Bee")

        XCTAssertTrue(manager.moveFolder(c, by: -5))
        XCTAssertEqual(manager.folders.map(\.id), [c, a, b])
        XCTAssertFalse(manager.moveFolder(c, by: -1), "already first")

        guard case .added(let entry) = manager.add(VaultPayload(itemType: .text, content: "pw", folderID: a)) else {
            return XCTFail("expected an added entry")
        }
        XCTAssertEqual(manager.entry(withID: entry)?.folderID, a)
        manager.lastFolderFilter = .folder(a)

        XCTAssertTrue(manager.deleteFolder(a))
        XCTAssertEqual(manager.folders.map(\.id), [c, b])
        XCTAssertNil(manager.entry(withID: entry)?.folderID, "the entry stays, in no folder")
        XCTAssertEqual(manager.entries.count, 1)
        XCTAssertNil(manager.lastFolderFilter)

        manager.lock()
        await manager.unlock()
        XCTAssertEqual(manager.folders.map(\.id), [c, b])
        XCTAssertNil(manager.entries.first?.folderID)
    }

    func testSetFolderOnlyToAnExistingFolder() async throws {
        let manager = await unlocked()
        let work = try XCTUnwrap(manager.createFolder(name: "Work"))
        guard case .added(let entry) = manager.add(VaultPayload(itemType: .text, content: "pw")) else {
            return XCTFail("expected an added entry")
        }
        XCTAssertFalse(manager.setFolder(entry, to: UUID()))
        XCTAssertTrue(manager.setFolder(entry, to: work))
        XCTAssertEqual(manager.entry(withID: entry)?.folderID, work)
        XCTAssertTrue(manager.setFolder(entry, to: nil))
        XCTAssertNil(manager.entry(withID: entry)?.folderID)
    }

    func testAddDropsAnUnknownFolder() async {
        let manager = await unlocked()
        guard case .added(let entry) = manager.add(VaultPayload(itemType: .text, content: "pw", folderID: UUID())) else {
            return XCTFail("expected an added entry")
        }
        XCTAssertNil(manager.entry(withID: entry)?.folderID)
    }

    func testMoveAmongAFoldersEntries() async throws {
        let manager = await unlocked()
        let work = try XCTUnwrap(manager.createFolder(name: "Work"))
        for (text, folder) in [("a", work), ("b", nil), ("c", work)] as [(String, UUID?)] {
            _ = manager.add(VaultPayload(itemType: .text, content: text, folderID: folder))
        }
        let c = try XCTUnwrap(manager.entries.first { $0.content == "c" }?.id)
        let visible = manager.entries.filter { $0.folderID == work }.map(\.id)
        XCTAssertTrue(manager.move(c, by: -1, among: visible))
        XCTAssertEqual(manager.entries.map(\.content), ["c", "a", "b"])
        XCTAssertEqual(manager.entries.map(\.orderIndex), [0, 1, 2])
    }

    func testUnreadableFoldersAreNotOverwritten() async throws {
        let manager = await unlocked()
        _ = manager.createFolder(name: "Work")
        manager.lock()
        let url = VaultStore(root: root).foldersURL
        let before = try Data(contentsOf: url)
        try VaultCrypto.seal(VaultFolderIndex(), with: VaultCrypto.makeKey()).write(to: url)
        let foreign = try Data(contentsOf: url)
        XCTAssertNotEqual(before, foreign)

        await manager.unlock()
        XCTAssertTrue(manager.folders.isEmpty)
        XCTAssertNil(manager.createFolder(name: "New"), "refused: the file didn't open")
        XCTAssertEqual(try Data(contentsOf: url), foreign)
    }

    func testDeleteAllRemovesFolders() async {
        let manager = await unlocked()
        _ = manager.createFolder(name: "Work")
        manager.deleteAll()
        XCTAssertFalse(FileManager.default.fileExists(atPath: VaultStore(root: root).foldersURL.path))
        await manager.unlock()
        XCTAssertTrue(manager.folders.isEmpty)
        XCTAssertNotNil(manager.createFolder(name: "Fresh"))
    }

    // MARK: - The editors

    func testEntryEditorFilesIntoAFolderOnSave() async throws {
        let manager = await unlocked()
        let work = try XCTUnwrap(manager.createFolder(name: "Work"))
        let home = try XCTUnwrap(manager.createFolder(name: "Home"))
        for (text, folder) in [("a", work), ("b", nil), ("c", work)] as [(String, UUID?)] {
            _ = manager.add(VaultPayload(itemType: .text, content: text, folderID: folder))
        }
        let c = try XCTUnwrap(manager.entries.first { $0.content == "c" })
        let model = QPVaultEditorModel(entry: c, vaultManager: manager) {
            manager.entries.filter { $0.folderID == work }.map(\.id)
        }
        // Counted among the open folder's entries.
        XCTAssertEqual(model.position, 1)
        XCTAssertEqual(model.count, 2)

        model.stepFolder(by: 1)
        XCTAssertEqual(model.folderID, home)
        XCTAssertEqual(manager.entry(withID: c.id)?.folderID, work, "only on save")
        model.stepFolder(by: 1)
        XCTAssertNil(model.folderID)
        model.stepFolder(by: -1)
        XCTAssertEqual(model.folder?.name, "Home")
        model.save()
        XCTAssertEqual(manager.entry(withID: c.id)?.folderID, home)
    }

    func testFolderEditorCreatesMovesAndDeletes() async throws {
        let manager = await unlocked()
        _ = manager.createFolder(name: "First")

        let new = QPVaultFolderEditorModel(folder: nil, vaultManager: manager)
        XCTAssertTrue(new.isNew)
        XCTAssertNil(new.save(), "needs a name")
        XCTAssertNotNil(new.message)
        new.name = "Bank"
        let id = try XCTUnwrap(new.save())
        XCTAssertEqual(manager.folders.map(\.name), ["First", "Bank"])

        let editor = QPVaultFolderEditorModel(
            folder: try XCTUnwrap(manager.folders.first { $0.id == id }), vaultManager: manager)
        XCTAssertEqual(editor.position, 1)
        editor.makeFirst()
        XCTAssertEqual(editor.position, 0)
        XCTAssertEqual(manager.folders.map(\.name), ["Bank", "First"])
        XCTAssertFalse(editor.canMoveEarlier)

        editor.requestDelete()
        XCTAssertTrue(editor.isConfirmingDelete)
        XCTAssertTrue(editor.confirmDelete())
        XCTAssertEqual(manager.folders.map(\.name), ["First"])
    }
}
