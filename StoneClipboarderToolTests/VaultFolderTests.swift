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
        let payload = try decoder.decode(VaultPayload.self, from: Data(old.utf8))
        XCTAssertNil(payload.folderIDs)
        XCTAssertTrue(payload.isUnfiled)
    }

    func testChipsMatchAnEntryInSeveralFolders() {
        let both = VaultPayload(itemType: .text, content: "a", folderIDs: [work.id, home.id])
        let loose = VaultPayload(itemType: .text, content: "b", folderIDs: [])
        XCTAssertTrue(VaultFolderChip.folder(work.id).matches(both))
        XCTAssertTrue(VaultFolderChip.folder(home.id).matches(both))
        XCTAssertFalse(VaultFolderChip.unfiled.matches(both))
        XCTAssertTrue(VaultFolderChip.unfiled.matches(loose), "an empty list is no folder")
    }

    func testSelectionMatchesAnyChipOnAndNoneIsAll() {
        let atWork = VaultPayload(itemType: .text, content: "a", folderIDs: [work.id])
        let atHome = VaultPayload(itemType: .text, content: "b", folderIDs: [home.id])
        let loose = VaultPayload(itemType: .text, content: "c")
        let all = VaultFolderSelection()
        XCTAssertTrue([atWork, atHome, loose].allSatisfy(all.matches))
        let workOnly = VaultFolderSelection.only(.folder(work.id))
        XCTAssertEqual([atWork, atHome, loose].filter(workOnly.matches).map(\.content), ["a"])
        XCTAssertEqual(workOnly.singleFolderID, work.id)
        let workAndLoose = VaultFolderSelection(selected: [.folder(work.id), .unfiled])
        XCTAssertEqual([atWork, atHome, loose].filter(workAndLoose.matches).map(\.content), ["a", "c"])
        XCTAssertNil(workAndLoose.singleFolderID)
    }

    func testChipsShowNoFolderOnlyWhenItMeansSomething() {
        let filed = VaultPayload(itemType: .text, content: "a", folderIDs: [work.id])
        let loose = VaultPayload(itemType: .text, content: "b")
        XCTAssertEqual(VaultFolderChip.chips(folders: [], entries: [loose]), [])
        XCTAssertEqual(
            VaultFolderChip.chips(folders: [work, home], entries: [filed]), [.folder(work.id), .folder(home.id)])
        XCTAssertEqual(
            VaultFolderChip.chips(folders: [work], entries: [filed], keeping: [.unfiled]),
            [.folder(work.id), .unfiled])
        XCTAssertEqual(VaultFolderChip.chips(folders: [work], entries: [filed, loose]), [.folder(work.id), .unfiled])
    }

    func testStepAndExtendLikeTheCategoryChips() {
        let chips: [VaultFolderChip] = [.folder(work.id), .folder(home.id), .unfiled]
        var selection = VaultFolderSelection()
        selection.step(1, in: chips)
        XCTAssertEqual(selection.selected, [.folder(work.id)])
        selection.step(-1, in: chips)
        XCTAssertTrue(selection.isEmpty, "back to All")
        selection.step(-1, in: chips)
        XCTAssertEqual(selection.selected, [.unfiled], "wraps")
        var run = VaultFolderSelection.only(.folder(work.id))
        run.extend(1, in: chips)
        XCTAssertEqual(run.selected, [.folder(work.id), .folder(home.id)])
    }

    func testStartFolder() {
        let folders = [work, home]
        let last = VaultFolderSelection.only(.folder(home.id))
        XCTAssertTrue(VaultStartFolder.all.selection(folders: folders, defaultFolderID: home.id, last: last).isEmpty)
        XCTAssertEqual(
            VaultStartFolder.first.selection(folders: folders, defaultFolderID: nil, last: nil).selected,
            [.folder(work.id)])
        XCTAssertTrue(VaultStartFolder.first.selection(folders: [], defaultFolderID: nil, last: nil).isEmpty)
        XCTAssertEqual(
            VaultStartFolder.defaultFolder.selection(folders: folders, defaultFolderID: home.id, last: nil).selected,
            [.folder(home.id)])
        XCTAssertTrue(
            VaultStartFolder.defaultFolder.selection(folders: folders, defaultFolderID: UUID(), last: nil).isEmpty)
        XCTAssertEqual(
            VaultStartFolder.lastUsed.selection(folders: folders, defaultFolderID: nil, last: last).selected,
            [.folder(home.id)])
        let gone = VaultFolderSelection(selected: [.folder(UUID()), .unfiled])
        XCTAssertEqual(
            VaultStartFolder.lastUsed.selection(folders: folders, defaultFolderID: nil, last: gone).selected, [.unfiled])
        XCTAssertTrue(VaultStartFolder.lastUsed.selection(folders: folders, defaultFolderID: nil, last: nil).isEmpty)
    }

    func testStartFolderRawValuesAreStable() {
        XCTAssertEqual(VaultStartFolder.allCases.map(\.rawValue), ["all", "first", "defaultFolder", "lastUsed"])
    }

    func testLightChipColorsGetDarkText() {
        XCTAssertTrue(CategoryChipView.prefersDarkText(on: NSColor(srgbRed: 1, green: 0.88, blue: 0.82, alpha: 1)))
        XCTAssertTrue(CategoryChipView.prefersDarkText(on: .white))
        XCTAssertTrue(CategoryChipView.prefersDarkText(on: NSColor(srgbRed: 1, green: 0.84, blue: 0.04, alpha: 1)))
        XCTAssertFalse(CategoryChipView.prefersDarkText(on: NSColor(srgbRed: 0.04, green: 0.52, blue: 1, alpha: 1)))
        XCTAssertFalse(CategoryChipView.prefersDarkText(on: NSColor(srgbRed: 1, green: 0.62, blue: 0.04, alpha: 1)))
        XCTAssertFalse(CategoryChipView.prefersDarkText(on: .black))
    }

    func testDragCarriesOnlyTheID() {
        let id = UUID()
        let text = VaultEntryDrag.text(for: id)
        XCTAssertEqual(VaultEntryDrag.entryID(from: text), id)
        XCTAssertNil(VaultEntryDrag.entryID(from: id.uuidString), "plain text dropped from elsewhere")
        XCTAssertNil(VaultEntryDrag.entryID(from: "s3cret"))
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
        XCTAssertNil(manager.lastFolderSelection)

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

        guard case .added(let both) = manager.add(VaultPayload(itemType: .text, content: "1", folderIDs: [a, b])),
              case .added(let onlyA) = manager.add(VaultPayload(itemType: .text, content: "2", folderIDs: [a]))
        else { return XCTFail("expected added entries") }
        XCTAssertTrue(manager.setDefaultFolder(a))
        manager.lastFolderSelection = VaultFolderSelection(selected: [.folder(a), .folder(b)])

        XCTAssertTrue(manager.deleteFolder(a))
        XCTAssertEqual(manager.folders.map(\.id), [c, b])
        XCTAssertEqual(manager.entry(withID: both)?.folderIDs, [b], "keeps its other folder")
        XCTAssertTrue(manager.entry(withID: onlyA)?.isUnfiled == true, "stays, in no folder")
        XCTAssertEqual(manager.entries.count, 2)
        XCTAssertNil(manager.defaultFolderID, "the default went with it")
        XCTAssertEqual(manager.lastFolderSelection?.selected, [.folder(b)])

        manager.lock()
        await manager.unlock()
        XCTAssertEqual(manager.folders.map(\.id), [c, b])
        XCTAssertEqual(manager.entry(withID: both)?.folderIDs, [b])
    }

    func testSeveralFoldersPerEntry() async throws {
        let manager = await unlocked()
        let work = try XCTUnwrap(manager.createFolder(name: "Work"))
        let home = try XCTUnwrap(manager.createFolder(name: "Home"))
        guard case .added(let entry) = manager.add(VaultPayload(itemType: .text, content: "pw")) else {
            return XCTFail("expected an added entry")
        }
        XCTAssertTrue(manager.toggleFolder(work, of: entry))
        XCTAssertTrue(manager.toggleFolder(home, of: entry))
        XCTAssertEqual(manager.entry(withID: entry)?.folderIDs, [work, home])
        XCTAssertTrue(manager.toggleFolder(work, of: entry))
        XCTAssertEqual(manager.entry(withID: entry)?.folderIDs, [home])
        XCTAssertFalse(manager.toggleFolder(UUID(), of: entry))

        XCTAssertTrue(manager.addToFolder(work, entry: entry))
        XCTAssertTrue(manager.addToFolder(work, entry: entry), "already in: nothing changes")
        XCTAssertEqual(manager.entry(withID: entry)?.folderIDs, [home, work])

        XCTAssertTrue(manager.setFolders(entry, to: [work, UUID(), work]))
        XCTAssertEqual(manager.entry(withID: entry)?.folderIDs, [work], "unknown ids and repeats dropped")
        XCTAssertTrue(manager.setFolders(entry, to: []))
        XCTAssertTrue(manager.entry(withID: entry)?.isUnfiled == true)

        manager.lock()
        await manager.unlock()
        XCTAssertTrue(manager.entries.first?.isUnfiled == true)
    }

    func testNewPasswordsGoIntoTheDefaultFolder() async throws {
        let manager = await unlocked()
        let work = try XCTUnwrap(manager.createFolder(name: "Work", isDefault: true))
        let home = try XCTUnwrap(manager.createFolder(name: "Home"))
        XCTAssertEqual(manager.defaultFolderID, work, "a later folder doesn't take it over")

        guard case .added(let filed) = manager.add(VaultPayload(itemType: .text, content: "1"), intoDefaultFolder: true),
              case .added(let named) = manager.add(
                VaultPayload(itemType: .text, content: "2", folderIDs: [home]), intoDefaultFolder: true),
              case .added(let plain) = manager.add(VaultPayload(itemType: .text, content: "3"))
        else { return XCTFail("expected added entries") }
        XCTAssertEqual(manager.entry(withID: filed)?.folderIDs, [work])
        XCTAssertEqual(manager.entry(withID: named)?.folderIDs, [home], "a named folder wins")
        XCTAssertTrue(manager.entry(withID: plain)?.isUnfiled == true, "only when asked")

        XCTAssertFalse(manager.setDefaultFolder(UUID()))
        XCTAssertTrue(manager.setDefaultFolder(home))
        manager.lock()
        XCTAssertNil(manager.defaultFolderID)
        await manager.unlock()
        XCTAssertEqual(manager.defaultFolderID, home, "sealed with the folders")
        XCTAssertTrue(manager.setDefaultFolder(nil))
        XCTAssertNil(manager.defaultFolderID)
    }

    func testAddDropsAnUnknownFolder() async {
        let manager = await unlocked()
        guard case .added(let entry) = manager.add(VaultPayload(itemType: .text, content: "pw", folderIDs: [UUID()]))
        else { return XCTFail("expected an added entry") }
        XCTAssertTrue(manager.entry(withID: entry)?.isUnfiled == true)
    }

    func testMoveAmongAFoldersEntries() async throws {
        let manager = await unlocked()
        let work = try XCTUnwrap(manager.createFolder(name: "Work"))
        for (text, folders) in [("a", [work]), ("b", []), ("c", [work])] as [(String, [UUID])] {
            _ = manager.add(VaultPayload(itemType: .text, content: text, folderIDs: folders))
        }
        let c = try XCTUnwrap(manager.entries.first { $0.content == "c" }?.id)
        let visible = manager.entries.filter { $0.isIn(folder: work) }.map(\.id)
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

    func testUnreadableFoldersKeepTheEntriesFolders() async throws {
        let manager = await unlocked()
        let work = try XCTUnwrap(manager.createFolder(name: "Work"))
        guard case .added(let id) = manager.add(VaultPayload(itemType: .text, content: "pw", folderIDs: [work])) else {
            return XCTFail("not added")
        }
        manager.lock()
        let url = VaultStore(root: root).foldersURL
        let sealed = try Data(contentsOf: url)
        try VaultCrypto.seal(VaultFolderIndex(), with: VaultCrypto.makeKey()).write(to: url)

        await manager.unlock()
        XCTAssertEqual(manager.entry(withID: id)?.folderIDs, [work], "kept while the list doesn't open")
        XCTAssertTrue(manager.rename(id, to: "Bank"))
        XCTAssertFalse(manager.setFolders(id, to: []), "refused: the list didn't open")

        // The list opens again: the entry is still in its folder.
        manager.lock()
        try sealed.write(to: url)
        await manager.unlock()
        XCTAssertEqual(manager.entry(withID: id)?.folderIDs, [work])
        XCTAssertEqual(manager.entry(withID: id)?.title, "Bank")
    }

    func testAFailedReadOfTheFoldersIsNotTakenForNoFolders() async throws {
        let manager = await unlocked()
        let work = try XCTUnwrap(manager.createFolder(name: "Work"))
        guard case .added(let id) = manager.add(VaultPayload(itemType: .text, content: "pw", folderIDs: [work])) else {
            return XCTFail("not added")
        }
        manager.lock()
        let path = VaultStore(root: root).foldersURL.path
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: path)

        await manager.unlock()
        XCTAssertNil(manager.createFolder(name: "New"), "would replace the file")
        XCTAssertTrue(manager.rename(id, to: "Bank"))
        manager.lock()

        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        await manager.unlock()
        XCTAssertEqual(manager.folders.map(\.id), [work])
        XCTAssertEqual(manager.entry(withID: id)?.folderIDs, [work])
    }

    func testAFailedFolderDeletionChangesNothing() async throws {
        let manager = await unlocked()
        let work = try XCTUnwrap(manager.createFolder(name: "Work", isDefault: true))
        guard case .added(let id) = manager.add(VaultPayload(itemType: .text, content: "pw", folderIDs: [work])) else {
            return XCTFail("not added")
        }
        // Only the folder list can't be replaced; entries still could be.
        let path = VaultStore(root: root).foldersURL.path
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: path) }

        let editor = QPVaultFolderEditorModel(folder: manager.folders.first, vaultManager: manager)
        XCTAssertFalse(editor.confirmDelete())
        XCTAssertNotNil(editor.message, "the card says so")
        manager.lock()
        await manager.unlock()
        XCTAssertEqual(manager.folders.map(\.id), [work])
        XCTAssertEqual(manager.defaultFolderID, work)
        XCTAssertEqual(manager.entry(withID: id)?.folderIDs, [work], "still in its folder on disk")
    }

    func testAnEntryThatCannotBeSavedDoesNotStopTheFolderDeletion() async throws {
        let manager = await unlocked()
        let work = try XCTUnwrap(manager.createFolder(name: "Work"))
        guard case .added(let id) = manager.add(VaultPayload(itemType: .text, content: "pw", folderIDs: [work])) else {
            return XCTFail("not added")
        }
        let file = try XCTUnwrap(
            FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
                .first { $0.lastPathComponent.uppercased().hasPrefix(id.uuidString) })
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: file.path)
        defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: file.path) }

        XCTAssertTrue(manager.deleteFolder(work))
        XCTAssertNil(manager.entry(withID: id)?.folderIDs)
        manager.lock()
        await manager.unlock()
        XCTAssertTrue(manager.folders.isEmpty)
        XCTAssertNil(manager.entry(withID: id)?.folderIDs, "the id left on disk is ignored")
    }

    func testAMissingKeyIsNotReplacedWhileFoldersExist() async throws {
        let manager = await unlocked()
        _ = manager.createFolder(name: "Work")
        manager.lock()
        let url = VaultStore(root: root).foldersURL
        let sealed = try Data(contentsOf: url)
        try keyProvider.deleteKey()

        let unlocked = await manager.unlock()
        XCTAssertFalse(unlocked)
        XCTAssertFalse(keyProvider.hasKey, "no new key that would orphan the folders")
        XCTAssertNotNil(manager.statusMessage)
        XCTAssertEqual(try Data(contentsOf: url), sealed)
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

    func testEntryEditorTogglesFoldersAndSavesThem() async throws {
        let manager = await unlocked()
        let work = try XCTUnwrap(manager.createFolder(name: "Work"))
        let home = try XCTUnwrap(manager.createFolder(name: "Home"))
        for (text, folders) in [("a", [work]), ("b", []), ("c", [work])] as [(String, [UUID])] {
            _ = manager.add(VaultPayload(itemType: .text, content: text, folderIDs: folders))
        }
        let c = try XCTUnwrap(manager.entries.first { $0.content == "c" })
        let model = QPVaultEditorModel(entry: c, vaultManager: manager) {
            manager.entries.filter { $0.isIn(folder: work) }.map(\.id)
        }
        // Counted among the open folder's entries.
        XCTAssertEqual(model.position, 1)
        XCTAssertEqual(model.count, 2)

        model.toggleFolder(number: 2)
        XCTAssertEqual(model.folderIDs, [work, home])
        XCTAssertEqual(manager.entry(withID: c.id)?.folderIDs, [work], "only on save")
        model.toggleFolder(number: 1)
        model.toggleFolder(number: 9)  // no ninth folder: nothing
        XCTAssertEqual(model.folderIDs, [home])
        model.save()
        XCTAssertEqual(manager.entry(withID: c.id)?.folderIDs, [home])

        model.clearFolders()
        model.save()
        XCTAssertTrue(manager.entry(withID: c.id)?.isUnfiled == true)
    }

    func testTheFirstNewFolderIsTheDefault() async throws {
        let manager = await unlocked()
        let first = QPVaultFolderEditorModel(folder: nil, vaultManager: manager)
        XCTAssertTrue(first.isDefault, "checked for the first folder")
        first.name = "Work"
        let work = try XCTUnwrap(first.save())
        XCTAssertEqual(manager.defaultFolderID, work)

        let second = QPVaultFolderEditorModel(folder: nil, vaultManager: manager)
        XCTAssertFalse(second.isDefault)
        second.name = "Home"
        let home = try XCTUnwrap(second.save())
        XCTAssertEqual(manager.defaultFolderID, work)

        let editHome = QPVaultFolderEditorModel(
            folder: try XCTUnwrap(manager.folders.first { $0.id == home }), vaultManager: manager)
        editHome.isDefault = true
        _ = editHome.save()
        XCTAssertEqual(manager.defaultFolderID, home)
        editHome.isDefault = false
        _ = editHome.save()
        XCTAssertNil(manager.defaultFolderID)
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
