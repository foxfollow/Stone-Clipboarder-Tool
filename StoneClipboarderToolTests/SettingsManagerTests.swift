import XCTest
@testable import StoneClipboarderTool

@MainActor
final class SettingsManagerTests: XCTestCase {

    private var isolated: IsolatedDefaults!
    private var defaults: UserDefaults { isolated.defaults }

    override func setUp() async throws {
        try await super.setUp()
        isolated = IsolatedDefaults()
    }

    override func tearDown() async throws {
        isolated.remove()
        isolated = nil
        try await super.tearDown()
    }

    // MARK: - Defaults and persistence

    func testFreshInstallDefaults() {
        let settings = SettingsManager(defaults: defaults)
        XCTAssertTrue(settings.showInMenubar)
        XCTAssertTrue(settings.showMainWindow)
        XCTAssertEqual(settings.clipboardCaptureMode, .textOnly)
        XCTAssertEqual(settings.maxItemsToKeep, 300)
        XCTAssertEqual(settings.typePasteCharDelayMs, 5)
        XCTAssertEqual(settings.quickLookMode, .native)
    }

    func testChangesArePersisted() {
        let settings = SettingsManager(defaults: defaults)
        settings.maxItemsToKeep = 1200
        settings.clipboardCaptureMode = .bothAsOne

        XCTAssertEqual(defaults.integer(forKey: "maxItemsToKeep"), 1200)
        XCTAssertEqual(SettingsManager(defaults: defaults).clipboardCaptureMode, .bothAsOne)
    }

    func testFormattingDefaults() {
        let settings = SettingsManager(defaults: defaults)
        XCTAssertTrue(settings.keepTextFormatting, "formatting is kept on a fresh install")
        XCTAssertFalse(settings.separateFormattingVariants)
        XCTAssertFalse(settings.quickPickerReturnPastesPlain)
    }

    func testFormattingSettingsArePersisted() {
        let settings = SettingsManager(defaults: defaults)
        settings.keepTextFormatting = false
        settings.separateFormattingVariants = true
        settings.quickPickerReturnPastesPlain = true

        XCTAssertEqual(defaults.object(forKey: "keepTextFormatting") as? Bool, false)
        let reloaded = SettingsManager(defaults: defaults)
        XCTAssertFalse(reloaded.keepTextFormatting)
        XCTAssertTrue(reloaded.separateFormattingVariants)
        XCTAssertTrue(reloaded.quickPickerReturnPastesPlain)
    }

    func testQuickPickerReturnAndShiftReturnPasteOppositeWays() {
        let settings = SettingsManager(defaults: defaults)
        XCTAssertTrue(settings.quickPickerPastesFormatting(shift: false), "⏎ keeps the formatting")
        XCTAssertFalse(settings.quickPickerPastesFormatting(shift: true), "⇧⏎ pastes plain text")

        settings.quickPickerReturnPastesPlain = true
        XCTAssertFalse(settings.quickPickerPastesFormatting(shift: false))
        XCTAssertTrue(settings.quickPickerPastesFormatting(shift: true))

        settings.keepTextFormatting = false
        XCTAssertFalse(settings.quickPickerPastesFormatting(shift: false), "off: always plain")
        XCTAssertFalse(settings.quickPickerPastesFormatting(shift: true))
    }

    func testFormattedTextPreviewSetting() {
        let settings = SettingsManager(defaults: defaults)
        XCTAssertEqual(settings.quickPickerFormattedTextPreview, .richText)
        XCTAssertTrue(settings.quickPickerPreviewsFormatting)

        settings.quickPickerFormattedTextPreview = .plainText
        XCTAssertEqual(defaults.string(forKey: "quickPickerFormattedTextPreview"), "txt")
        XCTAssertEqual(SettingsManager(defaults: defaults).quickPickerFormattedTextPreview, .plainText)
        XCTAssertFalse(settings.quickPickerPreviewsFormatting)

        settings.quickPickerFormattedTextPreview = .richText
        settings.keepTextFormatting = false
        XCTAssertFalse(settings.quickPickerPreviewsFormatting, "formatting off: always plain")

        defaults.set("docx", forKey: "quickPickerFormattedTextPreview")
        XCTAssertEqual(SettingsManager(defaults: defaults).quickPickerFormattedTextPreview, .richText)
        XCTAssertEqual(FormattedTextPreview.allCases.map(\.rawValue), ["rtf", "txt"], "shipped raw values")
    }

    func testUnknownStoredEnumFallsBackToDefault() {
        defaults.set("gone", forKey: "quickLookMode")
        XCTAssertEqual(SettingsManager(defaults: defaults).quickLookMode, .native)
    }

    // MARK: - The app must stay reachable

    func testBothHiddenInStorageIsRepairedOnLaunch() {
        defaults.set(false, forKey: "showInMenubar")
        defaults.set(false, forKey: "showMainWindow")
        XCTAssertTrue(SettingsManager(defaults: defaults).showMainWindow)
    }

    func testHidingTheMenuBarItemWhileTheWindowIsHiddenBringsTheWindowBack() {
        let settings = SettingsManager(defaults: defaults)
        settings.showMainWindow = false
        settings.showInMenubar = false
        XCTAssertTrue(settings.showMainWindow)
    }

    // MARK: - Migrations and clamps

    func testPreferTextOverImageMigratesToCaptureMode() {
        defaults.set(false, forKey: "preferTextOverImage")
        let settings = SettingsManager(defaults: defaults)
        XCTAssertEqual(settings.clipboardCaptureMode, .imageOnly)
        XCTAssertEqual(defaults.string(forKey: "clipboardCaptureMode"), "imageOnly")
        XCTAssertNil(defaults.object(forKey: "preferTextOverImage"))
    }

    func testNegativeValuesAreClampedToZero() {
        let settings = SettingsManager(defaults: defaults)
        settings.typePasteCharDelayMs = -5
        settings.pinMaxConcurrent = -1
        XCTAssertEqual(settings.typePasteCharDelayMs, 0)
        XCTAssertEqual(settings.pinMaxConcurrent, 0)
        XCTAssertEqual(defaults.integer(forKey: "typePasteCharDelayMs"), 0)
    }

    func testLegacyQuickPickerPositionKeysAreRemoved() {
        defaults.set(485.0, forKey: "QuickPickerWindowX")
        defaults.set(171.0, forKey: "QuickPickerWindowY")
        defaults.set(true, forKey: "QuickPickerHasValidPosition")

        _ = SettingsManager(defaults: defaults)

        XCTAssertNil(defaults.object(forKey: "QuickPickerWindowX"))
        XCTAssertNil(defaults.object(forKey: "QuickPickerWindowY"))
        XCTAssertNil(defaults.object(forKey: "QuickPickerHasValidPosition"))
    }

    func testAlertSoundsAreOnUntilSwitchedOff() {
        let settings = SettingsManager(defaults: defaults)
        XCTAssertTrue(settings.playAlertSounds)
        settings.playAlertSounds = false
        XCTAssertFalse(SettingsManager(defaults: defaults).playAlertSounds)
    }

    // MARK: - Categories

    func testCategoryDefaults() {
        let settings = SettingsManager(defaults: defaults)
        XCTAssertEqual(settings.itemCategories, ItemCategory.builtIns)
        XCTAssertTrue(settings.showCategoryBar)
        XCTAssertTrue(settings.recordSourceApp)
        XCTAssertTrue(settings.analyzeImages)
        XCTAssertTrue(settings.searchImageText)
        XCTAssertTrue(settings.recognizeTextInNewImages)
        XCTAssertTrue(settings.showImageTextInRows)
        XCTAssertTrue(settings.showRowBadges)
    }

    func testCategoriesPersist() {
        let settings = SettingsManager(defaults: defaults)
        var rule = ItemCategory.newRegex()
        rule.name = "Documents"
        rule.pattern = "№"
        rule.icon = .emoji("📄")
        settings.saveCategory(rule)
        var link = settings.itemCategories[0]
        link.isEnabled = false
        settings.saveCategory(link)
        settings.showCategoryBar = false
        settings.recordSourceApp = false
        settings.analyzeImages = false
        settings.searchImageText = false
        settings.recognizeTextInNewImages = false
        settings.showImageTextInRows = false
        settings.showRowBadges = false

        let reloaded = SettingsManager(defaults: defaults)
        XCTAssertEqual(reloaded.itemCategories.last, rule)
        XCTAssertFalse(reloaded.itemCategories[0].isEnabled)
        XCTAssertFalse(reloaded.showCategoryBar)
        XCTAssertFalse(reloaded.recordSourceApp)
        XCTAssertFalse(reloaded.analyzeImages)
        XCTAssertFalse(reloaded.searchImageText)
        XCTAssertFalse(reloaded.recognizeTextInNewImages)
        XCTAssertFalse(reloaded.showImageTextInRows)
        XCTAssertFalse(reloaded.showRowBadges)
    }

    func testBuiltInsCannotBeDeletedButCanBeReset() {
        let settings = SettingsManager(defaults: defaults)
        var rule = ItemCategory.newAppGroup()
        rule.name = "Messengers"
        settings.saveCategory(rule)
        var link = settings.itemCategories[0]
        link.colorHex = "#000000"
        settings.saveCategory(link)

        settings.deleteCategory(id: "link")
        XCTAssertTrue(settings.itemCategories.contains { $0.id == "link" })

        settings.resetBuiltInCategories()
        XCTAssertEqual(Array(settings.itemCategories.prefix(ItemCategory.builtIns.count)), ItemCategory.builtIns)
        XCTAssertEqual(settings.itemCategories.last?.name, "Messengers")

        settings.deleteCategory(id: rule.id)
        XCTAssertEqual(settings.itemCategories, ItemCategory.builtIns)
    }

    func testCategoriesMoveWithinTheirSectionOnly() {
        let settings = SettingsManager(defaults: defaults)
        var first = ItemCategory.newRegex()
        first.name = "First"
        var second = ItemCategory.newRegex()
        second.name = "Second"
        var group = ItemCategory.newAppGroup()
        group.name = "Messengers"
        settings.saveCategory(first)
        settings.saveCategory(group)
        settings.saveCategory(second)

        settings.moveCategory(id: second.id, by: -1)
        XCTAssertEqual(settings.itemCategories.filter { $0.kind == .regex }.map(\.name), ["Second", "First"])
        XCTAssertEqual(settings.itemCategories.last?.name, "First", "the app group keeps its slot")
        XCTAssertFalse(settings.canMoveCategory(id: second.id, by: -1), "first of its section")
        XCTAssertTrue(settings.canMoveCategory(id: second.id, by: 1))

        settings.moveCategory(id: "ocr", by: -1)
        XCTAssertEqual(settings.itemCategories.first { $0.orderGroup == .imageBuiltIn }?.id, "ocr",
                       "image built-ins don't move into the text ones")
        settings.moveCategory(id: "link", by: 100)
        XCTAssertEqual(settings.itemCategories.filter { $0.orderGroup == .textBuiltIn }.last?.id, "link")

        let reloaded = SettingsManager(defaults: defaults)
        XCTAssertEqual(reloaded.itemCategories.map(\.id), settings.itemCategories.map(\.id))

        settings.resetBuiltInCategories()
        XCTAssertEqual(Array(settings.itemCategories.prefix(ItemCategory.builtIns.count)), ItemCategory.builtIns)
    }

    func testRestoreOneBuiltInKeepsItsPlaceAndSwitch() {
        let settings = SettingsManager(defaults: defaults)
        var email = settings.itemCategories.first { $0.id == "email" }!
        email.colorHex = "#000000"
        email.pattern = "@"
        email.isEnabled = false
        settings.saveCategory(email)
        var phone = settings.itemCategories.first { $0.id == "phone" }!
        phone.colorHex = "#111111"
        settings.saveCategory(phone)
        settings.moveCategory(id: "email", by: 2)
        let order = settings.itemCategories.map(\.id)

        settings.restoreCategory(id: "email")
        let restored = settings.itemCategories.first { $0.id == "email" }!
        XCTAssertFalse(restored.differsFromDefault)
        XCTAssertFalse(restored.isEnabled)
        XCTAssertEqual(settings.itemCategories.map(\.id), order)
        XCTAssertEqual(settings.itemCategories.first { $0.id == "phone" }?.colorHex, "#111111")
    }

    func testOneUnreadableCategoryDoesNotLoseTheOthers() throws {
        var rule = ItemCategory.newRegex()
        rule.name = "Documents"
        rule.pattern = "№"
        let good = String(decoding: try JSONEncoder().encode(rule), as: UTF8.self)
        let json = """
            [\(good), {"id": "future", "kind": "somethingNew"}, {"id": "screenshot", "kind": "builtIn"},
             {"id": "lenient", "kind": "regex", "pattern": "x", "matchMode": "fuzzy", "icon": {"sticker": {}}}]
            """
        defaults.set(Data(json.utf8), forKey: SettingsManager.itemCategoriesKey)

        let settings = SettingsManager(defaults: defaults)

        XCTAssertTrue(settings.itemCategories.contains(rule))
        let lenient = try XCTUnwrap(settings.itemCategories.first { $0.id == "lenient" })
        XCTAssertEqual(lenient.matchMode, .contains, "an unknown match mode falls back")
        XCTAssertEqual(lenient.icon, .symbol("tag"), "an unknown icon falls back")
        XCTAssertFalse(settings.itemCategories.contains { $0.id == "future" || $0.id == "screenshot" })

        // Editing writes the unreadable ones back, so a newer version finds them.
        settings.deleteCategory(id: rule.id)
        let saved = try XCTUnwrap(defaults.data(forKey: SettingsManager.itemCategoriesKey))
        let ids = try XCTUnwrap(JSONSerialization.jsonObject(with: saved) as? [[String: Any]]).compactMap { $0["id"] as? String }
        XCTAssertTrue(ids.contains("future"))
        XCTAssertTrue(ids.contains("screenshot"))
        XCTAssertFalse(ids.contains(rule.id))
        XCTAssertTrue(SettingsManager(defaults: defaults).itemCategories.contains { $0.id == "lenient" })

        // What this version couldn't represent survives the round trip...
        let lenientJSON = try XCTUnwrap(
            (JSONSerialization.jsonObject(with: saved) as? [[String: Any]])?.first { $0["id"] as? String == "lenient" })
        XCTAssertEqual(lenientJSON["matchMode"] as? String, "fuzzy")
        XCTAssertNotNil(lenientJSON["icon"] as? [String: Any])

        // ...until the user changes that field here.
        let reloaded = SettingsManager(defaults: defaults)
        var edited = try XCTUnwrap(reloaded.itemCategories.first { $0.id == "lenient" })
        edited.matchMode = .entireText
        edited.name = "Renamed"
        reloaded.saveCategory(edited)
        let after = try XCTUnwrap(defaults.data(forKey: SettingsManager.itemCategoriesKey))
        let editedJSON = try XCTUnwrap(
            (JSONSerialization.jsonObject(with: after) as? [[String: Any]])?.first { $0["id"] as? String == "lenient" })
        XCTAssertEqual(editedJSON["matchMode"] as? String, "entireText")
        XCTAssertEqual(editedJSON["name"] as? String, "Renamed")
        XCTAssertNotNil(editedJSON["icon"] as? [String: Any], "the untouched unknown icon stays")
    }

    func testCorruptCategoryDataFallsBackToBuiltIns() {
        defaults.set(Data("nonsense".utf8), forKey: SettingsManager.itemCategoriesKey)
        XCTAssertEqual(SettingsManager(defaults: defaults).itemCategories, ItemCategory.builtIns)
    }
}
