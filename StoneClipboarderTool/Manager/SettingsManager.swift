//
//  SettingsManager.swift
//  StoneClipboarderTool
//
//  Created by Heorhii Savoiskyi on 08.08.2025.
//

import Foundation
import ServiceManagement

@MainActor
final class SettingsManager: ObservableObject {
    /// Where every setting is persisted. `.standard` in the app; tests pass an
    /// isolated suite so they never touch the real preferences.
    private let defaults: UserDefaults

    @Published var showInMenubar: Bool {
        didSet {
            // Invariant: at least one of showInMenubar / showMainWindow must stay true,
            // otherwise the app becomes inaccessible (no menubar icon, no Dock icon, no Cmd+Tab).
            if !showInMenubar && !showMainWindow {
                showMainWindow = true
            }
            defaults.set(showInMenubar, forKey: "showInMenubar")
        }
    }

    @Published var showMainWindow: Bool {
        didSet {
            if !showMainWindow && !showInMenubar {
                showInMenubar = true
            }
            defaults.set(showMainWindow, forKey: "showMainWindow")
        }
    }

    @Published var confirmQuitOnCmdQ: Bool {
        didSet {
            defaults.set(confirmQuitOnCmdQ, forKey: "confirmQuitOnCmdQ")
        }
    }

    @Published var closeOtherWindowsOnQuickPicker: Bool {
        didSet {
            defaults.set(closeOtherWindowsOnQuickPicker, forKey: "closeOtherWindowsOnQuickPicker")
        }
    }

    @Published var maxLastItems: Int {
        didSet {
            defaults.set(maxLastItems, forKey: "maxLastItems")
        }
    }

    @Published var maxFavoriteItems: Int {
        didSet {
            defaults.set(maxFavoriteItems, forKey: "maxFavoriteItems")
        }
    }

    @Published var enableHotkeys: Bool {
        didSet {
            defaults.set(enableHotkeys, forKey: "enableHotkeys")
        }
    }

    @Published var enableAutoCleanup: Bool {
        didSet {
            defaults.set(enableAutoCleanup, forKey: "enableAutoCleanup")
        }
    }

    @Published var maxItemsToKeep: Int {
        didSet {
            defaults.set(maxItemsToKeep, forKey: "maxItemsToKeep")
        }
    }

    @Published var menuBarDisplayLimit: Int {
        didSet {
            defaults.set(menuBarDisplayLimit, forKey: "menuBarDisplayLimit")
        }
    }

    @Published var enableMemoryCleanup: Bool {
        didSet {
            defaults.set(enableMemoryCleanup, forKey: "enableMemoryCleanup")
        }
    }

    @Published var memoryCleanupInterval: Int {
        didSet {
            defaults.set(memoryCleanupInterval, forKey: "memoryCleanupInterval")
        }
    }

    @Published var maxInactiveTime: Int {
        didSet {
            defaults.set(maxInactiveTime, forKey: "maxInactiveTime")
        }
    }

    @Published var clipboardCaptureMode: ClipboardCaptureMode {
        didSet {
            defaults.set(clipboardCaptureMode.rawValue, forKey: "clipboardCaptureMode")
        }
    }

    /// The alert sound when a hotkey has nothing to do (⌃⌥M with nothing
    /// to save, ⌘⌥⇧⏎ with no text). Through `AlertSound`.
    @Published var playAlertSounds: Bool {
        didSet { defaults.set(playAlertSounds, forKey: "playAlertSounds") }
    }

    /// Save the RTF / HTML formatting of copied text and paste it back.
    /// Off: nothing new is saved and every paste is plain text.
    @Published var keepTextFormatting: Bool {
        didSet { defaults.set(keepTextFormatting, forKey: "keepTextFormatting") }
    }

    /// The same text copied with other formatting becomes its own item
    /// instead of updating the existing one. Needs keepTextFormatting.
    @Published var separateFormattingVariants: Bool {
        didSet { defaults.set(separateFormattingVariants, forKey: "separateFormattingVariants") }
    }

    /// In the Quick Picker ⏎ pastes plain text and ⇧⏎ keeps the formatting
    /// (off: the other way round). Needs keepTextFormatting.
    @Published var quickPickerReturnPastesPlain: Bool {
        didSet { defaults.set(quickPickerReturnPastesPlain, forKey: "quickPickerReturnPastesPlain") }
    }

    /// How the Quick Picker previews formatted text (.rtf or .txt).
    @Published var quickPickerFormattedTextPreview: FormattedTextPreview {
        didSet {
            defaults.set(quickPickerFormattedTextPreview.rawValue, forKey: "quickPickerFormattedTextPreview")
        }
    }

    /// Quick Look and the custom preview show the formatting.
    var quickPickerPreviewsFormatting: Bool {
        keepTextFormatting && quickPickerFormattedTextPreview == .richText
    }

    /// Whether a Quick Picker paste writes the formatting: ⏎ (`shift`
    /// false) or ⇧⏎ (true). Every other paste (hotkeys, menu bar, main
    /// window) follows keepTextFormatting alone.
    func quickPickerPastesFormatting(shift: Bool) -> Bool {
        guard keepTextFormatting else { return false }
        return shift == quickPickerReturnPastesPlain
    }

    @Published var enableAppExclusion: Bool {
        didSet {
            defaults.set(enableAppExclusion, forKey: "enableAppExclusion")
        }
    }

    /// Save copies their app marked as confidential (a password manager's)
    /// to the history. Off unless the user asks for it: the history isn't
    /// encrypted.
    @Published var saveConfidentialCopies: Bool {
        didSet {
            defaults.set(saveConfidentialCopies, forKey: "saveConfidentialCopies")
        }
    }

    static let maxCopySizeChoicesMB = [10, 25, 50, 100, 250, 500]
    static let defaultMaxCopySizeMB = 100

    /// Copies above this aren't saved. A copy is held in memory whole while
    /// it is saved, so there is no "unlimited".
    @Published var maxCopySizeMB: Int {
        didSet {
            defaults.set(maxCopySizeMB, forKey: "maxCopySizeMB")
        }
    }

    private static func validCopySize(_ stored: Int?) -> Int {
        guard let stored, stored > 0 else { return defaultMaxCopySizeMB }
        return min(stored, maxCopySizeChoicesMB.last ?? defaultMaxCopySizeMB)
    }

    /// The Quick Picker says when the latest copy wasn't saved, and why.
    @Published var showSkippedCopyNotice: Bool {
        didSet {
            defaults.set(showSkippedCopyNotice, forKey: "showSkippedCopyNotice")
        }
    }

    /// A `SettingsSearchIndex` entry an open or opening Settings window has
    /// to show next (`SettingsWindow.open(at:)`). Not stored.
    @Published var requestedSettingsEntry: String?

    @Published var lastPauseDuration: Int {
        didSet {
            defaults.set(lastPauseDuration, forKey: "lastPauseDuration")
        }
    }

    @Published var enableErrorFileLogging: Bool {
        didSet {
            defaults.set(enableErrorFileLogging, forKey: ErrorLogger.enableFileLoggingKey)
        }
    }

    @Published var quickLookMode: QuickLookMode {
        didSet {
            defaults.set(quickLookMode.rawValue, forKey: "quickLookMode")
        }
    }

    @Published var quickLookTriggerKey: QuickLookTriggerKey {
        didSet {
            defaults.set(quickLookTriggerKey.rawValue, forKey: "quickLookTriggerKey")
        }
    }

    @Published var enableOCROptionKey: Bool {
        didSet {
            defaults.set(enableOCROptionKey, forKey: "enableOCROptionKey")
        }
    }

    /// Delay in milliseconds between each synthetic keystroke when using the
    /// Quick Picker's type-out paste (⌘⇧Return). Higher = slower/steadier for
    /// text fields that drop characters; 0 = as fast as possible.
    @Published var typePasteCharDelayMs: Int {
        didSet {
            if typePasteCharDelayMs < 0 {
                typePasteCharDelayMs = 0  // re-enters didSet once, then persists
                return
            }
            defaults.set(typePasteCharDelayMs, forKey: "typePasteCharDelayMs")
        }
    }

    @Published var startAtLogin: Bool {
        didSet {
            defaults.set(startAtLogin, forKey: "startAtLogin")
            updateLoginItem()
        }
    }

    @Published var hasShownAutoStartPrompt: Bool {
        didSet {
            defaults.set(hasShownAutoStartPrompt, forKey: "hasShownAutoStartPrompt")
        }
    }

    // MARK: - Pin settings
    // Defaults are applied at pin-creation time. Per-pin state (opacity, lock,
    // click-through, size, etc.) is then stored on the PinnedItemConfig so
    // toggling a global default doesn't yank already-open pins around.

    @Published var pinPersistAcrossLaunches: Bool {
        didSet { defaults.set(pinPersistAcrossLaunches, forKey: "pinPersistAcrossLaunches") }
    }

    @Published var pinAlwaysShowChrome: Bool {
        didSet { defaults.set(pinAlwaysShowChrome, forKey: "pinAlwaysShowChrome") }
    }

    @Published var pinShowOverFullscreen: Bool {
        didSet {
            defaults.set(pinShowOverFullscreen, forKey: "pinShowOverFullscreen")
            NotificationCenter.default.post(name: .pinBehaviorSettingsChanged, object: nil)
        }
    }

    @Published var pinSnapToScreenEdges: Bool {
        didSet { defaults.set(pinSnapToScreenEdges, forKey: "pinSnapToScreenEdges") }
    }

    @Published var pinShadowEnabled: Bool {
        didSet {
            defaults.set(pinShadowEnabled, forKey: "pinShadowEnabled")
            NotificationCenter.default.post(name: .pinBehaviorSettingsChanged, object: nil)
        }
    }

    @Published var pinMaxConcurrent: Int {
        didSet {
            if pinMaxConcurrent < 0 {
                pinMaxConcurrent = 0  // re-enters didSet once, then persists
                return
            }
            defaults.set(pinMaxConcurrent, forKey: "pinMaxConcurrent")
        }
    }

    @Published var pinCornerRadius: Double {
        didSet {
            defaults.set(pinCornerRadius, forKey: "pinCornerRadius")
            NotificationCenter.default.post(name: .pinBehaviorSettingsChanged, object: nil)
        }
    }

    @Published var pinDefaultOpacity: Double {
        didSet { defaults.set(pinDefaultOpacity, forKey: "pinDefaultOpacity") }
    }

    @Published var pinDefaultTextWidth: Double {
        didSet { defaults.set(pinDefaultTextWidth, forKey: "pinDefaultTextWidth") }
    }

    @Published var pinDefaultTextHeight: Double {
        didSet { defaults.set(pinDefaultTextHeight, forKey: "pinDefaultTextHeight") }
    }

    @Published var pinDefaultImageWidth: Double {
        didSet { defaults.set(pinDefaultImageWidth, forKey: "pinDefaultImageWidth") }
    }

    @Published var pinDefaultImageHeight: Double {
        didSet { defaults.set(pinDefaultImageHeight, forKey: "pinDefaultImageHeight") }
    }

    @Published var pinDefaultFileWidth: Double {
        didSet { defaults.set(pinDefaultFileWidth, forKey: "pinDefaultFileWidth") }
    }

    @Published var pinDefaultFileHeight: Double {
        didSet { defaults.set(pinDefaultFileHeight, forKey: "pinDefaultFileHeight") }
    }

    @Published var pinAllowTextEdit: Bool {
        didSet { defaults.set(pinAllowTextEdit, forKey: "pinAllowTextEdit") }
    }

    @Published var pinDismissAllConfirm: Bool {
        didSet { defaults.set(pinDismissAllConfirm, forKey: "pinDismissAllConfirm") }
    }

    /// When true, opening the Quick Picker also hides pinned windows. Default
    /// false so pins survive the picker (they're meant to stay on top).
    @Published var pinQuickPickerDismissesPins: Bool {
        didSet { defaults.set(pinQuickPickerDismissesPins, forKey: "pinQuickPickerDismissesPins") }
    }

    // MARK: - Categories

    /// Built-in, regex and app-group categories, in display order. JSON in
    /// `itemCategories`; built-ins missing from it are added on load.
    @Published var itemCategories: [ItemCategory] {
        didSet { saveCategories() }
    }

    /// Saved categories this version can't read (from a newer version: an
    /// unknown kind or built-in). Written back after ours, so going back to
    /// an older version and editing doesn't lose them.
    private var unreadableCategoryJSON: [Any] = []

    /// Each category's saved JSON and how this version re-encodes what it
    /// read, by id. Values a newer version wrote that this one can't
    /// represent (an unknown match mode or icon, extra fields) are written
    /// back unless the user changed that field here.
    private var categoryJSONAsLoaded: [String: SavedCategoryJSON] = [:]

    struct SavedCategoryJSON {
        let raw: [String: Any]
        let reencoded: [String: Any]
    }

    private func saveCategories() {
        var objects: [Any] = []
        for category in itemCategories {
            guard var object = Self.jsonObject(for: category) else { continue }
            if let saved = categoryJSONAsLoaded[category.id] {
                var merged = saved.raw
                for (key, value) in object {
                    let unchanged = (saved.reencoded[key] as? NSObject)?.isEqual(value) == true
                    if !unchanged || merged[key] == nil { merged[key] = value }
                }
                object = merged
            }
            objects.append(object)
        }
        objects += unreadableCategoryJSON
        if let data = try? JSONSerialization.data(withJSONObject: objects) {
            defaults.set(data, forKey: Self.itemCategoriesKey)
        }
    }

    /// The chip row under the Quick Picker's tabs.
    @Published var showCategoryBar: Bool {
        didSet { defaults.set(showCategoryBar, forKey: "showCategoryBar") }
    }

    /// Look for text, codes, faces and transparency in images (Vision, in
    /// the background).
    @Published var analyzeImages: Bool {
        didSet { defaults.set(analyzeImages, forKey: "analyzeImages") }
    }

    /// OCR each new image once, right after it's copied. Off by default
    /// for the existing history: "Recognize Text in All Images" does that.
    @Published var recognizeTextInNewImages: Bool {
        didSet { defaults.set(recognizeTextInNewImages, forKey: "recognizeTextInNewImages") }
    }

    /// Search matches the text recognized in images.
    @Published var searchImageText: Bool {
        didSet { defaults.set(searchImageText, forKey: "searchImageText") }
    }

    /// Quick Picker rows of images show their recognized text.
    @Published var showImageTextInRows: Bool {
        didSet { defaults.set(showImageTextInRows, forKey: "showImageTextInRows") }
    }

    /// Quick Picker rows show category icons, the language and the app.
    @Published var showRowBadges: Bool {
        didSet { defaults.set(showRowBadges, forKey: "showRowBadges") }
    }

    /// Quick Picker tab ids (`QPTab` raw values) in the order shown; tabs
    /// not listed follow in the default order. Empty = default.
    @Published var quickPickerTabOrder: [String] {
        didSet { defaults.set(quickPickerTabOrder, forKey: "quickPickerTabOrder") }
    }

    // MARK: - Passwords vault

    /// The Quick Picker shows the Passwords tab.
    @Published var showPasswordsTab: Bool {
        didSet { defaults.set(showPasswordsTab, forKey: "showPasswordsTab") }
    }

    /// Minutes an unlocked vault stays unlocked after its last use.
    @Published var vaultRelockMinutes: Int {
        didSet {
            if vaultRelockMinutes < 1 {
                vaultRelockMinutes = 1  // re-enters didSet once, then persists
                return
            }
            defaults.set(vaultRelockMinutes, forKey: "vaultRelockMinutes")
        }
    }

    /// The vault key is wrapped with a password the user chose, which
    /// unlocks the Passwords tab instead of Touch ID. Mirrors what
    /// VaultManager finds in the Keychain.
    @Published var vaultUsesPassword: Bool {
        didSet { defaults.set(vaultUsesPassword, forKey: "vaultUsesPassword") }
    }

    /// When copies of saved Passwords entries stay out of the history.
    @Published var vaultCopyDetection: VaultCopyDetection {
        didSet { defaults.set(vaultCopyDetection.rawValue, forKey: "vaultCopyDetection") }
    }

    /// Which panel previews a Passwords entry. The custom panel keeps the
    /// decrypted entry off the disk.
    @Published var vaultPreviewMode: VaultPreviewMode {
        didSet { defaults.set(vaultPreviewMode.rawValue, forKey: "vaultPreviewMode") }
    }

    /// History copies of saved entries are deleted at unlock and after
    /// pasting from Passwords.
    @Published var vaultRemoveHistoryCopies: Bool {
        didSet { defaults.set(vaultRemoveHistoryCopies, forKey: "vaultRemoveHistoryCopies") }
    }

    /// The folder the Passwords tab opens in. The folders themselves are
    /// sealed in the vault; only this choice is stored here.
    @Published var vaultStartFolder: VaultStartFolder {
        didSet { defaults.set(vaultStartFolder.rawValue, forKey: "vaultStartFolder") }
    }

    /// A search on the Passwords tab looks in every folder, not only the
    /// open ones.
    @Published var vaultSearchAllFolders: Bool {
        didSet { defaults.set(vaultSearchAllFolders, forKey: "vaultSearchAllFolders") }
    }

    /// A hint saved by a 1.11 beta, which kept it here; returned once and
    /// removed. VaultManager moves it into the Keychain.
    func takeLegacyVaultPasswordHint() -> String? {
        guard let hint = defaults.string(forKey: "vaultPasswordHint") else { return nil }
        defaults.removeObject(forKey: "vaultPasswordHint")
        return hint
    }

    /// Seconds after pasting a password before the clipboard is cleared, if
    /// it still holds that password; 0 = never.
    @Published var vaultClipboardClearSeconds: Int {
        didSet {
            if vaultClipboardClearSeconds < 0 {
                vaultClipboardClearSeconds = 0
                return
            }
            defaults.set(vaultClipboardClearSeconds, forKey: "vaultClipboardClearSeconds")
        }
    }

    /// Store the frontmost app's name and bundle id with each capture.
    @Published var recordSourceApp: Bool {
        didSet { defaults.set(recordSourceApp, forKey: "recordSourceApp") }
    }

    static let itemCategoriesKey = "itemCategories"

    /// Decodes the saved list element by element: one this version can't
    /// read (an unknown kind or built-in) is set aside as raw JSON instead of
    /// taking the others down with it. Unknown match modes and icons fall
    /// back to defaults inside `ItemCategory`.
    static func loadCategories(
        from defaults: UserDefaults
    ) -> (categories: [ItemCategory], unreadable: [Any], saved: [String: SavedCategoryJSON]) {
        guard let data = defaults.data(forKey: itemCategoriesKey),
              let array = try? JSONSerialization.jsonObject(with: data) as? [Any] else {
            return (ItemCategory.builtIns, [], [:])
        }
        var stored: [ItemCategory] = []
        var unreadable: [Any] = []
        var saved: [String: SavedCategoryJSON] = [:]
        for element in array {
            if let object = element as? [String: Any],
               JSONSerialization.isValidJSONObject(object),
               let elementData = try? JSONSerialization.data(withJSONObject: object),
               let category = try? JSONDecoder().decode(ItemCategory.self, from: elementData),
               category.kind != .builtIn || category.builtIn != nil {
                stored.append(category)
                saved[category.id] = SavedCategoryJSON(raw: object, reencoded: jsonObject(for: category) ?? [:])
            } else {
                unreadable.append(element)
            }
        }
        if !unreadable.isEmpty {
            ErrorLogger.shared.debug("\(unreadable.count) saved categories are from a newer version; kept as they are",
                                     category: "Settings")
        }
        return (ItemCategory.merged(stored: stored), unreadable, saved)
    }

    private static func jsonObject(for category: ItemCategory) -> [String: Any]? {
        guard let data = try? JSONEncoder().encode(category) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    /// Replaces the category with the same id, or appends a new one.
    func saveCategory(_ category: ItemCategory) {
        if let index = itemCategories.firstIndex(where: { $0.id == category.id }) {
            itemCategories[index] = category
        } else {
            itemCategories.append(category)
        }
    }

    /// Built-ins can only be disabled, not deleted.
    func deleteCategory(id: String) {
        itemCategories.removeAll { $0.id == id && $0.kind != .builtIn }
    }

    /// Moves a category `offset` places among the categories of its
    /// Settings section (`orderGroup`); the chips follow. Clamped at the ends.
    func moveCategory(id: String, by offset: Int) {
        guard let category = itemCategories.first(where: { $0.id == id }) else { return }
        let group = itemCategories.indices.filter { itemCategories[$0].orderGroup == category.orderGroup }
        guard let position = group.firstIndex(where: { itemCategories[$0].id == id }) else { return }
        let target = min(max(position + offset, 0), group.count - 1)
        guard target != position else { return }
        var members = group.map { itemCategories[$0] }
        members.insert(members.remove(at: position), at: target)
        var result = itemCategories
        for (slot, member) in zip(group, members) { result[slot] = member }
        itemCategories = result
    }

    /// Whether `moveCategory(id:by:)` would move it.
    func canMoveCategory(id: String, by offset: Int) -> Bool {
        guard let category = itemCategories.first(where: { $0.id == id }) else { return false }
        let group = itemCategories.filter { $0.orderGroup == category.orderGroup }
        guard let position = group.firstIndex(where: { $0.id == id }) else { return false }
        return group.indices.contains(position + offset)
    }

    /// One built-in back to its icon, color, match mode and detection; it
    /// stays where it is, on or off.
    func restoreCategory(id: String) {
        guard let index = itemCategories.firstIndex(where: { $0.id == id }) else { return }
        itemCategories[index] = itemCategories[index].restoredToDefault()
    }

    /// Restores the built-ins' state, icons, colors, detection and order;
    /// custom ones stay.
    func resetBuiltInCategories() {
        var result = ItemCategory.builtIns
        result.append(contentsOf: itemCategories.filter { $0.kind != .builtIn })
        itemCategories = result
    }

    func updateLoginItem() {
        do {
            if startAtLogin {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            ErrorLogger.shared.log("Failed to update login item", category: "LoginItem", error: error)
        }
    }

    var loginItemStatus: SMAppService.Status {
        SMAppService.mainApp.status
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.showInMenubar = defaults.bool(forKey: "showInMenubar")
        self.showMainWindow = defaults.bool(forKey: "showMainWindow")
        self.confirmQuitOnCmdQ = defaults.object(forKey: "confirmQuitOnCmdQ") as? Bool ?? false
        self.closeOtherWindowsOnQuickPicker = defaults.object(forKey: "closeOtherWindowsOnQuickPicker") as? Bool ?? true
        self.keepTextFormatting = defaults.object(forKey: "keepTextFormatting") as? Bool ?? true
        self.playAlertSounds = defaults.object(forKey: "playAlertSounds") as? Bool ?? true
        self.separateFormattingVariants = defaults.object(forKey: "separateFormattingVariants") as? Bool ?? false
        self.quickPickerReturnPastesPlain = defaults.object(forKey: "quickPickerReturnPastesPlain") as? Bool ?? false
        self.quickPickerFormattedTextPreview = defaults.string(forKey: "quickPickerFormattedTextPreview")
            .flatMap(FormattedTextPreview.init(rawValue:)) ?? .richText
        self.maxLastItems = defaults.object(forKey: "maxLastItems") as? Int ?? 10
        self.maxFavoriteItems =
            defaults.object(forKey: "maxFavoriteItems") as? Int ?? 10
        self.enableHotkeys = defaults.object(forKey: "enableHotkeys") as? Bool ?? true
        self.enableAutoCleanup =
            defaults.object(forKey: "enableAutoCleanup") as? Bool ?? true
        self.maxItemsToKeep = defaults.object(forKey: "maxItemsToKeep") as? Int ?? 300
        self.menuBarDisplayLimit =
            defaults.object(forKey: "menuBarDisplayLimit") as? Int ?? 10
        self.enableMemoryCleanup =
            defaults.object(forKey: "enableMemoryCleanup") as? Bool ?? true
        self.memoryCleanupInterval =
            defaults.object(forKey: "memoryCleanupInterval") as? Int ?? 5
        self.maxInactiveTime =
            defaults.object(forKey: "maxInactiveTime") as? Int ?? 30
        self.enableAppExclusion = defaults.object(forKey: "enableAppExclusion") as? Bool ?? false
        self.saveConfidentialCopies = defaults.object(forKey: "saveConfidentialCopies") as? Bool ?? false
        self.maxCopySizeMB = Self.validCopySize(defaults.object(forKey: "maxCopySizeMB") as? Int)
        self.showSkippedCopyNotice = defaults.object(forKey: "showSkippedCopyNotice") as? Bool ?? true
        self.lastPauseDuration = defaults.object(forKey: "lastPauseDuration") as? Int ?? 300 // Default 5 minutes
        self.enableErrorFileLogging = defaults.bool(forKey: ErrorLogger.enableFileLoggingKey) // Default false

        if let savedQLMode = defaults.string(forKey: "quickLookMode"),
           let mode = QuickLookMode(rawValue: savedQLMode) {
            self.quickLookMode = mode
        } else {
            self.quickLookMode = .native
        }

        if let savedTrigger = defaults.string(forKey: "quickLookTriggerKey"),
           let trigger = QuickLookTriggerKey(rawValue: savedTrigger) {
            self.quickLookTriggerKey = trigger
        } else {
            self.quickLookTriggerKey = .space
        }

        self.enableOCROptionKey = defaults.object(forKey: "enableOCROptionKey") as? Bool ?? true
        self.typePasteCharDelayMs = defaults.object(forKey: "typePasteCharDelayMs") as? Int ?? 5
        self.startAtLogin = defaults.object(forKey: "startAtLogin") as? Bool ?? false
        self.hasShownAutoStartPrompt = defaults.object(forKey: "hasShownAutoStartPrompt") as? Bool ?? false

        // Pin settings
        self.pinPersistAcrossLaunches = defaults.object(forKey: "pinPersistAcrossLaunches") as? Bool ?? true
        self.pinAlwaysShowChrome = defaults.object(forKey: "pinAlwaysShowChrome") as? Bool ?? false
        self.pinShowOverFullscreen = defaults.object(forKey: "pinShowOverFullscreen") as? Bool ?? true
        self.pinSnapToScreenEdges = defaults.object(forKey: "pinSnapToScreenEdges") as? Bool ?? false
        self.pinShadowEnabled = defaults.object(forKey: "pinShadowEnabled") as? Bool ?? true
        self.pinMaxConcurrent = defaults.object(forKey: "pinMaxConcurrent") as? Int ?? 10
        self.pinCornerRadius = defaults.object(forKey: "pinCornerRadius") as? Double ?? 10
        self.pinDefaultOpacity = defaults.object(forKey: "pinDefaultOpacity") as? Double ?? 1.0
        self.pinDefaultTextWidth = defaults.object(forKey: "pinDefaultTextWidth") as? Double ?? 360
        self.pinDefaultTextHeight = defaults.object(forKey: "pinDefaultTextHeight") as? Double ?? 240
        self.pinDefaultImageWidth = defaults.object(forKey: "pinDefaultImageWidth") as? Double ?? 500
        self.pinDefaultImageHeight = defaults.object(forKey: "pinDefaultImageHeight") as? Double ?? 500
        self.pinDefaultFileWidth = defaults.object(forKey: "pinDefaultFileWidth") as? Double ?? 280
        self.pinDefaultFileHeight = defaults.object(forKey: "pinDefaultFileHeight") as? Double ?? 120
        self.pinAllowTextEdit = defaults.object(forKey: "pinAllowTextEdit") as? Bool ?? false
        self.pinDismissAllConfirm = defaults.object(forKey: "pinDismissAllConfirm") as? Bool ?? false
        self.pinQuickPickerDismissesPins = defaults.object(forKey: "pinQuickPickerDismissesPins") as? Bool ?? false

        let loaded = Self.loadCategories(from: defaults)
        self.itemCategories = loaded.categories
        self.unreadableCategoryJSON = loaded.unreadable
        self.categoryJSONAsLoaded = loaded.saved
        self.showCategoryBar = defaults.object(forKey: "showCategoryBar") as? Bool ?? true
        self.recordSourceApp = defaults.object(forKey: "recordSourceApp") as? Bool ?? true
        self.analyzeImages = defaults.object(forKey: "analyzeImages") as? Bool ?? true
        self.searchImageText = defaults.object(forKey: "searchImageText") as? Bool ?? true
        self.recognizeTextInNewImages = defaults.object(forKey: "recognizeTextInNewImages") as? Bool ?? true
        self.showImageTextInRows = defaults.object(forKey: "showImageTextInRows") as? Bool ?? true
        self.showRowBadges = defaults.object(forKey: "showRowBadges") as? Bool ?? true
        self.showPasswordsTab = defaults.object(forKey: "showPasswordsTab") as? Bool ?? true
        self.quickPickerTabOrder = defaults.stringArray(forKey: "quickPickerTabOrder") ?? []
        self.vaultRelockMinutes = max(
            1, defaults.object(forKey: "vaultRelockMinutes") as? Int ?? VaultLockPolicy.defaultTimeoutMinutes)
        self.vaultClipboardClearSeconds = max(0, defaults.object(forKey: "vaultClipboardClearSeconds") as? Int ?? 30)
        self.vaultUsesPassword = defaults.object(forKey: "vaultUsesPassword") as? Bool ?? false
        self.vaultCopyDetection = defaults.string(forKey: "vaultCopyDetection")
            .flatMap(VaultCopyDetection.init(rawValue:)) ?? .whileUnlocked
        // Until now Passwords followed "Preview mode": someone who chose the
        // custom panel keeps it rather than getting decrypted files.
        self.vaultPreviewMode = defaults.string(forKey: "vaultPreviewMode")
            .flatMap(VaultPreviewMode.init(rawValue:))
            ?? (defaults.string(forKey: "quickLookMode") == QuickLookMode.custom.rawValue ? .custom : .quickLook)
        self.vaultRemoveHistoryCopies = defaults.object(forKey: "vaultRemoveHistoryCopies") as? Bool ?? true
        self.vaultStartFolder = defaults.string(forKey: "vaultStartFolder")
            .flatMap(VaultStartFolder.init(rawValue:)) ?? .all
        self.vaultSearchAllFolders = defaults.object(forKey: "vaultSearchAllFolders") as? Bool ?? true

        // Migrate from old preferTextOverImage setting to new clipboardCaptureMode
        if let savedModeString = defaults.string(forKey: "clipboardCaptureMode"),
           let savedMode = ClipboardCaptureMode(rawValue: savedModeString) {
            self.clipboardCaptureMode = savedMode
        } else if let oldPreference = defaults.object(forKey: "preferTextOverImage") as? Bool {
            // Migrate old boolean setting: true = textOnly, false = imageOnly
            self.clipboardCaptureMode = oldPreference ? .textOnly : .imageOnly
            defaults.set(self.clipboardCaptureMode.rawValue, forKey: "clipboardCaptureMode")
            defaults.removeObject(forKey: "preferTextOverImage")
        } else {
            // Default to textOnly for new installations
            self.clipboardCaptureMode = .textOnly
        }

        // Default to showing menubar if first launch
        if defaults.object(forKey: "showInMenubar") == nil {
            self.showInMenubar = true
        }

        // Default to showing main window if first launch
        if defaults.object(forKey: "showMainWindow") == nil {
            self.showMainWindow = true
        }

        // The Quick Picker position was once written here although it only
        // lives for a session now (QuickPickerWindowManager.lastOrigin).
        for legacyKey in ["QuickPickerWindowX", "QuickPickerWindowY", "QuickPickerHasValidPosition"] {
            defaults.removeObject(forKey: legacyKey)
        }

        // Invariant repair: if persisted state has both disabled (e.g. manual defaults edit),
        // restore main-window visibility so the app stays reachable.
        if !self.showInMenubar && !self.showMainWindow {
            self.showMainWindow = true
        }
    }
}
