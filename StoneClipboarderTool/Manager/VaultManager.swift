//
//  VaultManager.swift
//  StoneClipboarderTool
//
//  The Passwords vault while the app runs: lock state, the decrypted
//  entries, and every change to them.
//

import AppKit
import CryptoKit
import Foundation

/// Owns the vault for the Quick Picker's Passwords tab.
///
/// Locked at launch. `unlock` asks `VaultAuthenticator` (Touch ID or the
/// login password), then reads the key from `VaultKeyProvider` and opens the
/// entries. Locking drops the key and the decrypted entries. It locks when
/// the screen locks, the screen saver starts, the Mac or its displays sleep,
/// the user session switches, and after `vaultRelockMinutes` without use.
///
/// Vault content never goes through CBViewModel, the history store, pins,
/// Quick Look or the log: only counts and error descriptions are logged.
@MainActor
final class VaultManager: ObservableObject {
    @Published private(set) var isUnlocked = false
    /// Decrypted entries, in display order; empty while locked.
    @Published private(set) var entries: [VaultPayload] = []
    /// Folders in bar order; empty while locked.
    @Published private(set) var folders: [VaultFolder] = []
    /// Where new passwords go (⌥K); nil = no folder. Sealed with the folders.
    @Published private(set) var defaultFolderID: UUID?
    /// The folder chips last on on the Passwords tab, for
    /// `VaultStartFolder.lastUsed`. Forgotten when the vault locks.
    var lastFolderSelection: VaultFolderSelection?
    /// True while the Touch ID / password prompt is up: the Quick Picker
    /// stays open although another process has the focus.
    @Published private(set) var isAuthenticating = false
    /// Entry files that didn't open with the current key.
    @Published private(set) var unreadableCount = 0
    /// A short message for the Passwords tab, e.g. a keychain failure.
    @Published var statusMessage: String?
    /// The Passwords password's hint, read from the Keychain when a lock
    /// screen asks for it (`loadPasswordHint`); empty when none.
    @Published private(set) var passwordHint = ""

    enum AddResult: Equatable {
        case added(UUID)
        /// Already in the vault: the existing entry's id.
        case duplicate(UUID)
        case nothingToAdd
        case locked
        case failed
    }

    weak var settingsManager: SettingsManager?
    /// Writes pasted entries; never adds them to the history.
    weak var clipboardManager: ClipboardManager?
    /// Called with the decrypted entries after each unlock, so plaintext
    /// copies captured before an entry was saved leave the history.
    var onUnlocked: (([VaultPayload]) -> Void)?
    /// Called with an entry just pasted or typed out, for the same cleanup.
    var onEntryUsed: ((VaultPayload) -> Void)?

    private let store: VaultStore
    private let keyProvider: VaultKeyProvider
    private let fingerprintKeyProvider: VaultKeyProvider
    private let hintProvider: VaultKeyProvider
    private let authenticator: VaultAuthenticator
    private let now: () -> Date
    private var key: SymmetricKey?
    /// Kept while locked too: recognizes copies of saved entries.
    private var fingerprintKey: SymmetricKey?
    private var fingerprints: Set<String> = []
    private var policy = VaultLockPolicy()
    /// Bumped by every `lock()`: an unlock that was in flight when the user
    /// locked (Touch ID up, Keychain prompt, PBKDF2) is dropped, not applied.
    private var lockGeneration = 0
    /// False when `folders.sctv` exists but didn't open: folder changes are
    /// refused, so the file isn't overwritten with an empty list.
    private var foldersWritable = true
    private var passwordAttempts = VaultPasswordAttempts()

    nonisolated(unsafe) private var expiryTimer: Timer?
    nonisolated(unsafe) private var workspaceObservers: [NSObjectProtocol] = []
    nonisolated(unsafe) private var distributedObservers: [NSObjectProtocol] = []

    init(
        store: VaultStore = VaultStore(),
        keyProvider: VaultKeyProvider = KeychainVaultKeyProvider(),
        fingerprintKeyProvider: VaultKeyProvider = KeychainVaultKeyProvider(
            account: KeychainVaultKeyProvider.fingerprintAccount),
        hintProvider: VaultKeyProvider = KeychainVaultKeyProvider(account: KeychainVaultKeyProvider.hintAccount),
        authenticator: VaultAuthenticator? = nil,
        now: @escaping () -> Date = Date.init
    ) {
        self.store = store
        self.keyProvider = keyProvider
        self.fingerprintKeyProvider = fingerprintKeyProvider
        self.hintProvider = hintProvider
        self.authenticator = authenticator ?? LocalAuthenticationAuthenticator()
        self.now = now
    }

    /// The app's vault. A unit-test host and demo mode get a throwaway
    /// folder and an in-memory key, never the real vault or keychain.
    static func makeForApp() -> VaultManager {
        if AppEnvironment.isDemo {
            // The demo's made-up Passwords open without Touch ID.
            return makeInert(authenticator: DemoAuthenticator())
        }
        guard AppEnvironment.isRunningUnitTests else { return VaultManager() }
        return makeInert()
    }

    /// A vault in a throwaway folder with in-memory keys: tests, demo mode,
    /// previews and fallbacks. Never touches the real vault or Keychain.
    static func makeInert(authenticator: VaultAuthenticator? = nil) -> VaultManager {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("StoneClipboarderTool-Vault-\(UUID().uuidString)", isDirectory: true)
        return VaultManager(
            store: VaultStore(root: root), keyProvider: InMemoryVaultKeyProvider(),
            fingerprintKeyProvider: InMemoryVaultKeyProvider(), hintProvider: InMemoryVaultKeyProvider(),
            authenticator: authenticator)
    }

    deinit {
        expiryTimer?.invalidate()
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        for observer in distributedObservers {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
    }

    // MARK: - Lock state

    /// Whether entry files exist, readable without unlocking.
    var hasStoredEntries: Bool { store.hasEntries }

    private var relockMinutes: Int {
        settingsManager?.vaultRelockMinutes ?? VaultLockPolicy.defaultTimeoutMinutes
    }

    /// Unlocks with Touch ID (or the login password); true when unlocked. An
    /// unlocked vault only counts as used again. With a Passwords password
    /// set, use `unlock(password:)`.
    @discardableResult
    func unlock(reason: String = "unlock your saved passwords") async -> Bool {
        checkExpiry()
        if isUnlocked {
            noteUse()
            return true
        }
        guard !isAuthenticating else { return false }
        // The password is the gate then; Touch ID alone can't open the key.
        if usesPassword {
            statusMessage = "Enter your Passwords password."
            return false
        }

        isAuthenticating = true
        let generation = lockGeneration
        let confirmed = await authenticator.authenticate(reason: reason)
        guard confirmed, generation == lockGeneration else {
            isAuthenticating = false
            return false
        }

        return await loadKeyAndUnlock(password: nil, generation: generation)
    }

    /// Unlocks a vault whose key is wrapped with the Passwords password
    /// (`usesPassword`). Touch ID isn't asked: the password is the gate.
    @discardableResult
    func unlock(password: String) async -> Bool {
        checkExpiry()
        if isUnlocked {
            noteUse()
            return true
        }
        guard !isAuthenticating, !password.isEmpty else { return false }
        let wait = passwordAttempts.secondsToWait(at: now())
        guard wait == 0 else {
            statusMessage = "Too many wrong passwords. Try again in \(wait) s."
            return false
        }
        isAuthenticating = true
        return await loadKeyAndUnlock(password: password, generation: lockGeneration)
    }

    /// Whether the lock screen asks for the Passwords password instead of
    /// Touch ID. A UI hint only (UserDefaults, which anyone in the session
    /// can edit): the gate is decided by what the Keychain holds, in
    /// `loadKeyAndUnlock`.
    var usesPassword: Bool {
        settingsManager?.vaultUsesPassword ?? false
    }

    private enum KeyLoadFailure: Error {
        case needsPassword
        /// A password was given, but the key isn't wrapped with one: only
        /// Touch ID may open it.
        case needsTouchID
        /// Sealed files (entries or the folder list) exist but their key is
        /// gone from the Keychain. A new key would leave them unreadable for
        /// good, so none is made.
        case keyMissing
    }

    /// Reads the key off the main thread (a Keychain prompt blocks, and so
    /// does PBKDF2), unwrapping it with `password` when it is wrapped.
    /// Clears `isAuthenticating`. Gives up when `lock()` ran meanwhile.
    private func loadKeyAndUnlock(password: String?, generation: Int) async -> Bool {
        let provider = keyProvider
        let fingerprintProvider = fingerprintKeyProvider
        // The folder list counts too: under a new key it would never open
        // again, and folder changes would be refused for good.
        let hasSealedFiles = store.hasEntries || store.hasFolders
        let loaded: Result<(SymmetricKey, SymmetricKey?), Error> = await Task.detached(priority: .userInitiated) {
            Result {
                let key: SymmetricKey
                let data = try provider.readKeyData()
                if let data, VaultKeyWrapper.isWrapped(data) {
                    guard let password else { throw KeyLoadFailure.needsPassword }
                    key = try VaultKeyWrapper.unwrap(data, password: password)
                } else {
                    // A raw key (or none yet) is guarded by Touch ID alone. The
                    // password path skips Touch ID, so it must never open it,
                    // whatever the settings say.
                    guard password == nil else { throw KeyLoadFailure.needsTouchID }
                    if let data {
                        key = try VaultCrypto.key(from: data)
                    } else {
                        guard !hasSealedFiles else { throw KeyLoadFailure.keyMissing }
                        key = try provider.loadOrCreateKey()
                    }
                }
                return (key, try? fingerprintProvider.loadOrCreateKey())
            }
        }.value
        isAuthenticating = false
        guard generation == lockGeneration else { return false }

        switch loaded {
        case .success(let (loadedKey, loadedFingerprintKey)):
            // The setting follows what is really stored.
            if password == nil, usesPassword {
                settingsManager?.vaultUsesPassword = false
            }
            passwordAttempts = VaultPasswordAttempts()
            key = loadedKey
            fingerprintKey = loadedFingerprintKey ?? fingerprintKey
            isUnlocked = true
            statusMessage = nil
            reloadEntries()
            rebuildFingerprints()
            noteUse()
            startExpiryTimer()
            onUnlocked?(entries)
            return true
        case .failure(KeyLoadFailure.keyMissing):
            ErrorLogger.shared.log("The vault key is missing while sealed files exist", category: "Vault")
            statusMessage = "The key of your saved passwords is missing from the Keychain, so they can't be opened. Delete All Passwords in Settings starts over."
            return false
        case .failure(KeyLoadFailure.needsTouchID):
            settingsManager?.vaultUsesPassword = false
            statusMessage = "Passwords has no password: unlock it with Touch ID."
            return false
        case .failure(KeyLoadFailure.needsPassword):
            settingsManager?.vaultUsesPassword = true
            statusMessage = "Enter your Passwords password."
            return false
        case .failure(VaultKeyWrapper.Failure.wrongPassword):
            passwordAttempts.failed(at: now())
            statusMessage = "Wrong password."
            return false
        case .failure(let error):
            ErrorLogger.shared.log("Could not read the vault key", category: "Vault", error: error)
            statusMessage = "Couldn't read the key from the Keychain."
            return false
        }
    }

    // MARK: - Passwords password

    /// Reads the hint for a lock screen (off the main thread: the Keychain
    /// may prompt). Only in password mode.
    func loadPasswordHint() async {
        guard usesPassword else { return }
        let provider = hintProvider
        let data = await Task.detached(priority: .userInitiated) { try? provider.readKeyData() }.value
        passwordHint = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    /// Stores the hint in the Keychain, or removes it when empty.
    private func storePasswordHint(_ hint: String) async {
        let provider = hintProvider
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            Result {
                if hint.isEmpty {
                    try provider.deleteKey()
                } else {
                    try provider.writeKeyData(Data(hint.utf8))
                }
            }
        }.value
        if case .failure(let error) = result {
            ErrorLogger.shared.log("Failed to store the Passwords hint", category: "Vault", error: error)
        }
        passwordHint = hint
    }

    /// 1.11 betas kept the hint in UserDefaults: move it to the Keychain.
    func migrateLegacyPasswordHint() async {
        guard let legacy = settingsManager?.takeLegacyVaultPasswordHint() else { return }
        if !legacy.isEmpty {
            await storePasswordHint(legacy)
        }
    }

    /// Wraps the vault key with `password` (the Keychain then holds only the
    /// wrapped key) and stores the optional hint. Needs an unlocked vault.
    /// `rounds` is lowered only by tests.
    @discardableResult
    func setPassword(_ password: String, hint: String?, rounds: UInt32 = VaultKeyWrapper.defaultRounds) async -> Bool {
        guard isUnlocked, let key, !password.isEmpty else { return false }
        let provider = keyProvider
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            Result { try provider.writeKeyData(VaultKeyWrapper.wrap(key, password: password, rounds: rounds)) }
        }.value
        switch result {
        case .success:
            let trimmedHint = hint?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            await storePasswordHint(trimmedHint)
            settingsManager?.vaultUsesPassword = true
            noteUse()
            return true
        case .failure(let error):
            ErrorLogger.shared.log("Failed to set the Passwords password", category: "Vault", error: error)
            return false
        }
    }

    /// Back to Touch ID: stores the key unwrapped again. Needs an unlocked vault.
    @discardableResult
    func removePassword() async -> Bool {
        guard isUnlocked, let key else { return false }
        let provider = keyProvider
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            Result { try provider.writeKeyData(VaultCrypto.keyData(key)) }
        }.value
        switch result {
        case .success:
            settingsManager?.vaultUsesPassword = false
            await storePasswordHint("")
            noteUse()
            return true
        case .failure(let error):
            ErrorLogger.shared.log("Failed to remove the Passwords password", category: "Vault", error: error)
            return false
        }
    }

    /// Drops the key and the decrypted entries, and takes a pasted entry
    /// off the clipboard if it is still there.
    func lock() {
        lockGeneration += 1
        clipboardManager?.clearSecret()
        expiryTimer?.invalidate()
        expiryTimer = nil
        key = nil
        entries = []
        folders = []
        defaultFolderID = nil
        lastFolderSelection = nil
        isUnlocked = false
        policy.reset()
    }

    /// Restarts the unlock window (opening the tab, pasting, editing).
    func noteUse() {
        guard isUnlocked else { return }
        policy.timeout = VaultLockPolicy(timeoutMinutes: relockMinutes).timeout
        policy.touch(at: now())
    }

    /// Locks when the unlock window ran out.
    func checkExpiry() {
        guard isUnlocked else { return }
        policy.timeout = VaultLockPolicy(timeoutMinutes: relockMinutes).timeout
        if !policy.isOpen(at: now()) {
            lock()
        }
    }

    private func startExpiryTimer() {
        expiryTimer?.invalidate()
        expiryTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkExpiry() }
        }
    }

    /// Locks on screen lock, screen saver, sleep, display sleep and a
    /// session switch. Called once from `AppDelegate.performSetup`.
    func startObservingSystemLocks() {
        guard workspaceObservers.isEmpty else { return }
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        let workspaceNames: [Notification.Name] = [
            NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ]
        workspaceObservers = workspaceNames.map { name in
            workspaceCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.lock() }
            }
        }
        let distributedNames = ["com.apple.screenIsLocked", "com.apple.screensaver.didstart"]
        distributedObservers = distributedNames.map { name in
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(name), object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.lock() }
            }
        }
    }

    // MARK: - Copies of saved entries

    private var copyDetection: VaultCopyDetection {
        settingsManager?.vaultCopyDetection ?? .whileUnlocked
    }

    /// Reads the fingerprints and their key so copies of saved entries are
    /// recognized while the vault is locked. Only for `.always`: at launch
    /// and when the setting changes to it. Does nothing (and never touches
    /// the Keychain) otherwise or for an empty vault.
    func prepareCopyDetection() async {
        guard copyDetection == .always else { return }
        let saved = store.loadFingerprints()
        guard !saved.isEmpty else { return }
        fingerprints = saved
        let provider = fingerprintKeyProvider
        let loaded = await Task.detached(priority: .utility) {
            try? provider.readKeyData().flatMap { try? VaultCrypto.key(from: $0) }
        }.value
        if fingerprintKey == nil {
            fingerprintKey = loaded
        }
    }

    /// Whether a new capture has the same content as a saved entry, so the
    /// history must not keep it in plaintext. Follows `vaultCopyDetection`:
    /// by default only while unlocked, so a locked vault reveals nothing.
    func isStoredSecret(_ capture: ClipboardContent) -> Bool {
        switch copyDetection {
        case .off: return false
        case .whileUnlocked: guard isUnlocked else { return false }
        case .always: break
        }
        guard let fingerprintKey, !fingerprints.isEmpty else { return false }
        return fingerprints.contains(VaultFingerprint.of(capture, key: fingerprintKey))
    }

    /// From the decrypted entries: covers entries from before fingerprints
    /// and drops deleted ones.
    private func rebuildFingerprints() {
        guard let fingerprintKey else { return }
        fingerprints = Set(entries.map { VaultFingerprint.of($0, key: fingerprintKey) })
        saveFingerprints()
    }

    private func saveFingerprints() {
        do {
            try store.saveFingerprints(fingerprints)
        } catch {
            ErrorLogger.shared.log("Failed to save vault fingerprints", category: "Vault", error: error)
        }
    }

    // MARK: - Entries

    /// Puts an entry on the pasteboard for ⏎ (concealed, cleared after
    /// `vaultClipboardClearSeconds`). False when locked or nothing to copy.
    func copyToPasteboard(_ id: UUID) -> Bool {
        guard isUnlocked, let entry = entry(withID: id), let clipboardManager else { return false }
        noteUse()
        guard clipboardManager.copySecret(entry, clearAfter: settingsManager?.vaultClipboardClearSeconds ?? 30)
        else { return false }
        onEntryUsed?(entry)
        return true
    }

    /// The text ⌘⇧⏎ types out; nil for images, files or a locked vault.
    func typeableText(of id: UUID) -> String? {
        guard isUnlocked, let entry = entry(withID: id), let text = entry.typeableText else { return nil }
        noteUse()
        onEntryUsed?(entry)
        return text
    }

    func entry(withID id: UUID) -> VaultPayload? {
        entries.first { $0.id == id }
    }

    /// Adds a copy of `payload` at the end, unless the same content is
    /// already there. Needs an unlocked vault. `intoDefaultFolder` files an
    /// entry that names no folder into `defaultFolderID`.
    func add(_ payload: VaultPayload, intoDefaultFolder: Bool = false) -> AddResult {
        guard isUnlocked, let key else { return .locked }
        guard payload.hasContent else { return .nothingToAdd }
        if let existing = VaultPayload.duplicate(of: payload, in: entries) {
            noteUse()
            return .duplicate(existing.id)
        }
        var entry = payload
        entry.orderIndex = (entries.map(\.orderIndex).max() ?? -1) + 1
        entry.folderIDs = knownFolderIDs(entry.folderIDs ?? [])
        if entry.isUnfiled, intoDefaultFolder, let defaultFolderID {
            entry.folderIDs = [defaultFolderID]
        }
        do {
            try store.save(entry, with: key)
        } catch {
            ErrorLogger.shared.log("Failed to save a vault entry", category: "Vault", error: error)
            return .failed
        }
        entries.append(entry)
        if let fingerprintKey {
            fingerprints.insert(VaultFingerprint.of(entry, key: fingerprintKey))
            saveFingerprints()
        }
        noteUse()
        return .added(entry.id)
    }

    /// Sets or clears (empty) the title.
    @discardableResult
    func rename(_ id: UUID, to title: String) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return update(id) { $0.title = trimmed.isEmpty ? nil : trimmed }
    }

    /// Sets the row's icon and color; nil goes back to the type's.
    @discardableResult
    func setAppearance(_ id: UUID, icon: CategoryIcon?, colorHex: String?) -> Bool {
        update(id) {
            $0.icon = icon
            $0.colorHex = icon == nil ? nil : colorHex
        }
    }

    @discardableResult
    func delete(_ id: UUID) -> Bool {
        guard isUnlocked, entries.contains(where: { $0.id == id }) else { return false }
        do {
            try store.delete(id: id)
        } catch {
            ErrorLogger.shared.log("Failed to delete a vault entry", category: "Vault", error: error)
            return false
        }
        entries.removeAll { $0.id == id }
        rebuildFingerprints()
        noteUse()
        return true
    }

    /// Moves an entry up (negative) or down; renumbers the order 0…n-1 and
    /// saves only the entries whose place changed. With `visible` (the ids
    /// a folder or search shows, in order) it passes the neighbors listed
    /// there, so it moves one row on screen whatever lies between.
    @discardableResult
    func move(_ id: UUID, by offset: Int, among visible: [UUID]? = nil) -> Bool {
        guard isUnlocked, let key, offset != 0,
              let reordered = Self.reordered(entries, moving: id, by: offset, among: visible)
        else { return false }
        var saved = reordered
        for index in saved.indices where saved[index].orderIndex != index {
            saved[index].orderIndex = index
            do {
                try store.save(saved[index], with: key)
            } catch {
                ErrorLogger.shared.log("Failed to reorder the vault", category: "Vault", error: error)
                reloadEntries()
                return false
            }
        }
        entries = saved
        noteUse()
        return true
    }

    /// `entries` with `id` moved past `offset` of its neighbors in `visible`
    /// (all entries when nil); nil when it can't move that way.
    nonisolated static func reordered(
        _ entries: [VaultPayload], moving id: UUID, by offset: Int, among visible: [UUID]?
    ) -> [VaultPayload]? {
        let shown = visible ?? entries.map(\.id)
        guard let position = shown.firstIndex(of: id), shown.indices.contains(position + offset),
              let from = entries.firstIndex(where: { $0.id == id })
        else { return nil }
        let neighbor = shown[position + offset]
        var reordered = entries
        let moved = reordered.remove(at: from)
        guard let neighborIndex = reordered.firstIndex(where: { $0.id == neighbor }) else { return nil }
        reordered.insert(moved, at: offset < 0 ? neighborIndex : neighborIndex + 1)
        return reordered
    }

    // MARK: - Folders

    /// Sets the folders an entry is in (empty = none). Unknown ids are dropped.
    @discardableResult
    func setFolders(_ id: UUID, to folderIDs: [UUID]) -> Bool {
        // The folder list didn't open: every id would look unknown and be
        // dropped from the entry for good.
        guard foldersWritable else { return false }
        let wanted = knownFolderIDs(folderIDs)
        guard let current = entry(withID: id) else { return false }
        guard Set(current.folderIDs ?? []) != Set(wanted) else { return true }
        return update(id) { $0.folderIDs = wanted.isEmpty ? nil : wanted }
    }

    /// Adds the entry to a folder, or takes it out when it is in it.
    @discardableResult
    func toggleFolder(_ folderID: UUID, of id: UUID) -> Bool {
        guard folders.contains(where: { $0.id == folderID }), let current = entry(withID: id) else { return false }
        var ids = current.folderIDs ?? []
        if let index = ids.firstIndex(of: folderID) {
            ids.remove(at: index)
        } else {
            ids.append(folderID)
        }
        return setFolders(id, to: ids)
    }

    /// Adds the entry to a folder (a drop on a chip); true when it is in it.
    @discardableResult
    func addToFolder(_ folderID: UUID, entry id: UUID) -> Bool {
        guard let current = entry(withID: id) else { return false }
        if current.isIn(folder: folderID) { return true }
        return setFolders(id, to: (current.folderIDs ?? []) + [folderID])
    }

    /// Adds a folder at the end of the bar; its id, nil when locked or the
    /// name is empty. `isDefault` makes new passwords go into it.
    @discardableResult
    func createFolder(
        name: String, icon: CategoryIcon = VaultFolder.defaultIcon, colorHex: String? = nil, isDefault: Bool = false
    ) -> UUID? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let folder = VaultFolder(name: trimmed, icon: icon, colorHex: colorHex)
        guard saveFolders(folders + [folder], defaultFolderID: isDefault ? folder.id : defaultFolderID) else {
            return nil
        }
        return folder.id
    }

    /// Renames a folder and sets its icon and color. An empty name keeps
    /// the old one.
    @discardableResult
    func updateFolder(_ id: UUID, name: String, icon: CategoryIcon, colorHex: String?) -> Bool {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return false }
        var changed = folders
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { changed[index].name = trimmed }
        changed[index].icon = icon
        changed[index].colorHex = colorHex
        return saveFolders(changed)
    }

    /// Where new passwords go; nil = no folder.
    @discardableResult
    func setDefaultFolder(_ id: UUID?) -> Bool {
        if let id, !folders.contains(where: { $0.id == id }) { return false }
        guard id != defaultFolderID else { return isUnlocked }
        return saveFolders(folders, defaultFolderID: id)
    }

    /// Moves a folder earlier (negative) or later in the bar.
    @discardableResult
    func moveFolder(_ id: UUID, by offset: Int) -> Bool {
        guard let from = folders.firstIndex(where: { $0.id == id }) else { return false }
        let to = min(max(from + offset, 0), folders.count - 1)
        guard to != from else { return false }
        var changed = folders
        changed.insert(changed.remove(at: from), at: to)
        return saveFolders(changed)
    }

    /// Deletes a folder; its entries stay, in their other folders or none.
    /// The list is saved first: if that fails nothing has changed, and an
    /// entry that can't be saved afterwards only keeps an id that
    /// `reloadEntries` ignores.
    @discardableResult
    func deleteFolder(_ id: UUID) -> Bool {
        guard isUnlocked, let key, folders.contains(where: { $0.id == id }),
              saveFolders(
                folders.filter { $0.id != id }, defaultFolderID: defaultFolderID == id ? nil : defaultFolderID)
        else { return false }
        for index in entries.indices where entries[index].isIn(folder: id) {
            var entry = entries[index]
            let rest = (entry.folderIDs ?? []).filter { $0 != id }
            entry.folderIDs = rest.isEmpty ? nil : rest
            do {
                try store.save(entry, with: key)
            } catch {
                ErrorLogger.shared.log(
                    "Failed to take an entry out of a deleted vault folder", category: "Vault", error: error)
            }
            entries[index] = entry
        }
        if var last = lastFolderSelection {
            last.keep(only: Array(last.selected).filter { $0 != .folder(id) })
            lastFolderSelection = last
        }
        return true
    }

    /// `ids` without unknown folders or repeats, in their order.
    private func knownFolderIDs(_ ids: [UUID]) -> [UUID] {
        let known = Set(folders.map(\.id))
        var seen = Set<UUID>()
        return ids.filter { known.contains($0) && seen.insert($0).inserted }
    }

    private func saveFolders(_ changed: [VaultFolder]) -> Bool {
        saveFolders(changed, defaultFolderID: defaultFolderID)
    }

    private func saveFolders(_ changed: [VaultFolder], defaultFolderID newDefault: UUID?) -> Bool {
        guard isUnlocked, let key, foldersWritable else { return false }
        do {
            try store.saveFolders(VaultFolderIndex(folders: changed, defaultFolderID: newDefault), with: key)
        } catch {
            ErrorLogger.shared.log("Failed to save the vault folders", category: "Vault", error: error)
            return false
        }
        folders = changed
        defaultFolderID = newDefault
        noteUse()
        return true
    }

    /// Removes every entry file and the key, then locks. The next unlock
    /// starts an empty vault with a new key.
    func deleteAll() {
        lock()
        do {
            try store.deleteAll()
            try keyProvider.deleteKey()
            try fingerprintKeyProvider.deleteKey()
            fingerprints = []
            fingerprintKey = nil
            settingsManager?.vaultUsesPassword = false
            try hintProvider.deleteKey()
            passwordHint = ""
            unreadableCount = 0
            statusMessage = nil
            foldersWritable = true
        } catch {
            ErrorLogger.shared.log("Failed to delete the vault", category: "Vault", error: error)
            statusMessage = "Couldn't delete every saved password."
        }
    }

    private func update(_ id: UUID, _ change: (inout VaultPayload) -> Void) -> Bool {
        guard isUnlocked, let key, let index = entries.firstIndex(where: { $0.id == id }) else { return false }
        var entry = entries[index]
        change(&entry)
        do {
            try store.save(entry, with: key)
        } catch {
            ErrorLogger.shared.log("Failed to update a vault entry", category: "Vault", error: error)
            return false
        }
        entries[index] = entry
        noteUse()
        return true
    }

    private func reloadEntries() {
        guard let key else { return }
        let result = store.loadAll(with: key)
        entries = result.entries
        unreadableCount = result.unreadableCount
        switch store.loadFolders(with: key) {
        case .loaded(let index):
            folders = index.folders
            defaultFolderID = index.defaultFolderID.flatMap { id in folders.contains { $0.id == id } ? id : nil }
            foldersWritable = true
        case .missing:
            folders = []
            defaultFolderID = nil
            foldersWritable = true
        case .unreadable:
            folders = []
            defaultFolderID = nil
            foldersWritable = false
            ErrorLogger.shared.log("The vault folders could not be opened", category: "Vault")
        }
        // Folders that are gone don't count. Not while the folder list
        // didn't open: then every id would look gone, and the next save of
        // an entry (a rename, a move) would take it out of its folders for good.
        if foldersWritable {
            let known = Set(folders.map(\.id))
            for index in entries.indices {
                if let ids = entries[index].folderIDs, ids.contains(where: { !known.contains($0) }) {
                    let rest = ids.filter(known.contains)
                    entries[index].folderIDs = rest.isEmpty ? nil : rest
                }
            }
        }
        if result.unreadableCount > 0 {
            ErrorLogger.shared.log(
                "\(result.unreadableCount) vault entries could not be opened", category: "Vault")
        }
    }
}
