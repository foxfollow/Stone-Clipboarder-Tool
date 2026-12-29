//
//  QuickPickerView.swift
//  StoneClipboarderTool
//
//  Created by Heorhii Savoiskyi on 13.08.2025.
//

import AppKit
import ApplicationServices
import SwiftData
import SwiftUI

/// A Quick Picker tab. Raw values are stored in
/// `SettingsManager.quickPickerTabOrder`: never rename them.
enum QPTab: String, Hashable, CaseIterable, Identifiable {
    case all
    case favorites
    case text
    case images
    case files
    /// The encrypted vault (VaultManager), not history items.
    case passwords

    var id: Self { self }

    var title: String {
        switch self {
        case .all: return "All"
        case .favorites: return "Favs"
        case .text: return "Text"
        case .images: return "Images"
        case .files: return "Files"
        case .passwords: return "Passwords"
        }
    }

    /// The tabs in the user's order: stored ids first (unknown ones
    /// dropped), then any tab the stored order doesn't name yet, in the
    /// default order.
    static func ordered(_ stored: [String]) -> [QPTab] {
        var result: [QPTab] = []
        for id in stored {
            if let tab = QPTab(rawValue: id), !result.contains(tab) {
                result.append(tab)
            }
        }
        result += allCases.filter { !result.contains($0) }
        return result
    }

    /// The tab after this one among `tabs` (the ones shown), wrapping.
    func next(in tabs: [QPTab]) -> QPTab {
        guard let i = tabs.firstIndex(of: self), !tabs.isEmpty else { return .all }
        return tabs[(i + 1) % tabs.count]
    }

    func previous(in tabs: [QPTab]) -> QPTab {
        guard let i = tabs.firstIndex(of: self), !tabs.isEmpty else { return .all }
        return tabs[(i - 1 + tabs.count) % tabs.count]
    }

    /// Favs and Passwords are short, hand-kept lists: ↑ on the first row
    /// wraps to the last, and ⌃9 pastes the last row instead of the ninth.
    var isShortList: Bool { self == .favorites || self == .passwords }

    /// The row ⌃`number` (1…9) pastes in a list of `count` rows.
    func row(forPasteNumber number: Int, count: Int) -> Int? {
        guard (1...9).contains(number), count > 0 else { return nil }
        if number == 9, isShortList { return count - 1 }
        return number - 1 < count ? number - 1 : nil
    }

    /// The ⌃ number shown on row `index`, if one pastes it.
    func pasteNumber(forRow index: Int, count: Int) -> Int? {
        guard index >= 0, index < count else { return nil }
        if index < 8 { return index + 1 }
        if isShortList { return index == count - 1 ? 9 : nil }
        return index == 8 ? 9 : nil
    }

    /// Item types listed on the tab; nil = every type (All, Favorites) or
    /// no history items at all (Passwords).
    var itemTypes: Set<CBItemType>? {
        switch self {
        case .all, .favorites, .passwords: return nil
        case .text: return [.text, .combined]
        case .images: return [.image, .combined]
        case .files: return [.file]
        }
    }
}

/// The Passwords preview, run by QuickPickerWindowManager the way the
/// Quick Look setting says: Apple Quick Look (a decrypted copy in an
/// owner-only `Previews/Secret_` folder, deleted when the preview closes)
/// or the custom panel (from memory).
struct QPVaultPreviewActions {
    /// Opens the preview of the entry, or closes it; `expanded` (⌥Space)
    /// opens it large, or switches size when it is open.
    var toggle: (VaultPayload, _ expanded: Bool) -> Void = { _, _ in }
    /// Shows another entry in an open preview.
    var update: (VaultPayload) -> Void = { _ in }
    var hide: () -> Void = {}
    var isVisible: () -> Bool = { false }
}

struct QuickPickerView: View {
    @ObservedObject var viewModel: CBViewModel
    @ObservedObject var pinManager: PinManager
    @StateObject private var tabInterceptor = TabKeyInterceptor()
    @State private var activeTab: QPTab = .all
    @State private var searchText = ""
    @State private var selectedIndex = 0
    // Shift+Arrow multi-select. nil = single-selection; otherwise the selected
    // range is min(anchor, selectedIndex)...max(anchor, selectedIndex).
    @State private var selectionAnchor: Int? = nil
    @State private var quickPickerItems: [CBItem] = []
    @State private var isLoadingItems = false
    @State private var hasMoreItems = true
    @State private var searchTask: Task<Void, Never>?
    @State private var typeCounts = CBViewModel.ItemTypeCounts()
    /// The chip picked in the category bar; nil = no category filter.
    @State private var chipSelection = ChipSelection()
    /// Category, language and app counts for the active tab's chips.
    @State private var facets = FacetCounts()
    @State private var countsReloadTask: Task<Void, Never>?
    /// The open ⌥E editor, nil when closed.
    @State private var itemEditor: QPItemEditorModel?
    @ObservedObject var vaultManager: VaultManager
    /// Cursor on the Passwords tab.
    @State private var vaultIndex = 0
    /// The Passwords entry whose content is shown (Space / →).
    @State private var revealedVaultID: UUID?
    /// The open ⌥E editor on the Passwords tab.
    @State private var vaultEditor: QPVaultEditorModel?
    /// The folder chips that are on, on the Passwords tab (none = All).
    @State private var vaultFolderSelection = VaultFolderSelection()
    /// The folder card (⌥F edit, ⌥N new), nil when closed.
    @State private var vaultFolderEditor: QPVaultFolderEditorModel?
    /// The selected Passwords hit above another tab's search results; nil =
    /// the cursor is on the history list.
    @State private var vaultHitIndex: Int?
    /// The Passwords password, typed where the search field usually is.
    @State private var vaultPasswordInput = ""
    @FocusState private var isSearchFocused: Bool
    /// Whether the picker panel is the key window (QPWindowKeyObserver).
    @State private var isWindowKey = true
    /// Typing no longer reaches the search field: orange frame and a hint.
    @State private var isInputLost = false
    @State private var inputLostCheck: Task<Void, Never>?
    /// ⌘ or ⌃ held alone: show the ⌘1…⌘9 tab or ⌃1…⌃9 row hints.
    @State private var heldHint: HeldHint?
    @State private var heldHintTask: Task<Void, Never>?

    private enum HeldHint { case command, control }

    /// The row ⌥S shows in the whole list, until that list is loaded.
    @State private var pendingReveal: PendingReveal?
    /// Goes up when the lists have to scroll to the selected row.
    @State private var revealCount = 0

    private struct PendingReveal {
        enum Target {
            /// `position`: its row in the whole history.
            case item(PersistentIdentifier, position: Int?)
            case password(UUID)
        }
        let target: Target
        /// Search text, chips and tab each reset the cursor when they
        /// change; the row is selected after every one of them.
        var changesLeft: Int
    }

    let onClose: () -> Void
    let onPreviewToggle: (CBItem) -> Void
    let onPreviewUpdate: (CBItem) -> Void
    let isPreviewVisible: () -> Bool
    // Type the given text out character by character (⌘⇧Return). Handled by
    // the window manager's TypePaster so it survives the picker closing and
    // stays cancellable.
    let onTypePaste: (String) -> Void
    /// Closes the picker and opens Settings at what kept a copy out.
    let onOpenSettings: (SkippedCopy) -> Void
    /// The Touch ID prompt is gone: take the focus back.
    let onVaultAuthenticationEnded: () -> Void
    let vaultPreview: QPVaultPreviewActions
    /// The tab to open on instead of the first one (the screenshot tour).
    let initialTab: QPTab?
    private let settingsManager: SettingsManager?

    init(
        viewModel: CBViewModel,
        pinManager: PinManager,
        settingsManager: SettingsManager? = nil,
        vaultManager: VaultManager? = nil,
        onClose: @escaping () -> Void,
        onPreviewToggle: @escaping (CBItem) -> Void = { _ in },
        onPreviewUpdate: @escaping (CBItem) -> Void = { _ in },
        isPreviewVisible: @escaping () -> Bool = { false },
        onTypePaste: @escaping (String) -> Void = { _ in },
        onVaultAuthenticationEnded: @escaping () -> Void = {},
        onOpenSettings: @escaping (SkippedCopy) -> Void = { _ in },
        vaultPreview: QPVaultPreviewActions = QPVaultPreviewActions(),
        initialTab: QPTab? = nil
    ) {
        self.viewModel = viewModel
        self.pinManager = pinManager
        self.settingsManager = settingsManager
        self.onClose = onClose
        self.onPreviewToggle = onPreviewToggle
        self.onPreviewUpdate = onPreviewUpdate
        self.isPreviewVisible = isPreviewVisible
        self.onTypePaste = onTypePaste
        self.onVaultAuthenticationEnded = onVaultAuthenticationEnded
        self.onOpenSettings = onOpenSettings
        self.vaultPreview = vaultPreview
        self.initialTab = initialTab
        // Previews and a missing manager get an inert in-memory vault, never
        // a second one on the real Keychain.
        self.vaultManager = vaultManager ?? VaultManager.makeInert()
    }

    /// The tabs shown, in the order set in Settings; Passwords can be hidden.
    private var visibleTabs: [QPTab] {
        let showPasswords = settingsManager?.showPasswordsTab ?? true
        return QPTab.ordered(settingsManager?.quickPickerTabOrder ?? [])
            .filter { $0 != .passwords || showPasswords }
    }

    private var isPasswordsTab: Bool { activeTab == .passwords }

    /// A locked vault with a Passwords password: the search field takes it.
    private var isTypingVaultPassword: Bool {
        isPasswordsTab && !vaultManager.isUnlocked && vaultManager.usesPassword
    }

    private var filteredItems: [CBItem] {
        // Apply tab filter in-memory too so ⌥Space (unfavorite while on
        // Favorites) and other state changes update the view without an
        // extra disk fetch.
        let base: [CBItem]
        if activeTab == .favorites {
            base = quickPickerItems.filter { $0.isFavorite }
        } else if let types = activeTab.itemTypes {
            base = quickPickerItems.filter { types.contains($0.itemType) }
        } else {
            base = quickPickerItems
        }

        let filter = itemFilter
        return filter.isEmpty ? base : base.filter(filter.matches)
    }

    // MARK: - Categories

    private var categories: [ItemCategory] {
        settingsManager?.itemCategories ?? ItemCategory.builtIns
    }

    /// The chip plus the search field (is:/app:/lang: tokens and text).
    private var itemFilter: ItemFilter {
        ItemFilter(
            categories: categories, selections: chipSelection.selected, query: .parse(searchText),
            searchImageText: settingsManager?.searchImageText ?? true)
    }

    private var categoryChips: [QPCategoryChip] {
        guard settingsManager?.showCategoryBar ?? true, activeTab != .passwords else { return [] }
        return QPCategoryChip.chips(for: categories, facets: facets, forImages: activeTab == .images)
    }

    /// Content and regex categories shown as row badges.
    private var badgeCategories: [ItemCategory] {
        categories.filter { $0.isEnabled && $0.kind != .apps && $0.builtIn != .language }
    }

    private var showsLanguageBadge: Bool {
        categories.contains { $0.builtIn == .language && $0.isEnabled }
    }

    /// ⌥← / ⌥→ move to one chip; with ⇧ they extend a run of chips.
    private func moveChipSelection(by step: Int, extending: Bool) {
        let chips = categoryChips.map(\.selection)
        if extending {
            chipSelection.extend(step, in: chips)
        } else {
            chipSelection.step(step, in: chips)
        }
    }

    /// Drops chips the active tab doesn't show (no items of its types).
    private func dropUnavailableCategory() {
        chipSelection.keep(only: categoryChips.map(\.selection))
    }

    var body: some View {
        // The editor is a sibling of the list, not a child: the list's key
        // handlers below (Space, arrows, ⏎) must not fire while typing a title.
        ZStack {
            pickerContent
            if let itemEditor {
                QPItemEditorView(
                    model: itemEditor,
                    onSave: { closeItemEditor(saving: true) },
                    onCancel: { closeItemEditor(saving: false) },
                    onMoveToVault: visibleTabs.contains(.passwords) ? { moveEditedItemToVault() } : nil
                )
            }
            if let vaultEditor {
                QPVaultEditorView(
                    model: vaultEditor,
                    onSave: { closeVaultEditor(saving: true) },
                    onCancel: { closeVaultEditor(saving: false) },
                    onDelete: { deleteInVaultEditor() }
                )
            }
            if let vaultFolderEditor {
                QPVaultFolderEditorView(
                    model: vaultFolderEditor,
                    onSave: { closeVaultFolderEditor(saving: true) },
                    onCancel: { closeVaultFolderEditor(saving: false) },
                    onDelete: { deleteInVaultFolderEditor() }
                )
            }
        }
        .onChange(of: vaultManager.isUnlocked) { _, isUnlocked in
            // Locked behind the picker (screen lock, timeout): nothing of the
            // vault may stay on screen.
            vaultPasswordInput = ""
            guard !isUnlocked else { return }
            vaultPreview.hide()
            revealedVaultID = nil
            vaultIndex = 0
            if vaultEditor != nil { closeVaultEditor(saving: false) }
            if vaultFolderEditor != nil { closeVaultFolderEditor(saving: false) }
            vaultFolderSelection = VaultFolderSelection()
        }
        .onChange(of: vaultManager.folders.map(\.id)) { _, ids in
            // An open folder was deleted.
            var kept = vaultFolderSelection
            kept.keep(only: Array(kept.selected).filter { chip in
                if case .folder(let id) = chip { return ids.contains(id) }
                return true
            })
            if kept != vaultFolderSelection { setVaultFolderSelection(kept) }
        }
        .onChange(of: vaultEntries.count) { _, newCount in
            if vaultIndex >= newCount { vaultIndex = max(0, newCount - 1) }
        }
        .onChange(of: vaultSearchHits.count) { _, newCount in
            if let index = vaultHitIndex, index >= newCount {
                vaultHitIndex = newCount == 0 ? nil : newCount - 1
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .clipboardItemDeleted)) { note in
            let deletedID = note.object as? PersistentIdentifier
            // The rows must let go of the item before it leaves the context
            // on the next turn ("backing data was detached").
            if let deletedID {
                quickPickerItems.removeAll { $0.persistentModelID == deletedID }
            } else {
                quickPickerItems = []
            }
            // The item is about to leave the context: close without saving.
            guard let editor = itemEditor else { return }
            if deletedID == nil || deletedID == editor.itemID {
                closeItemEditor(saving: false)
            }
        }
    }

    private var pickerContent: some View {
        mainContent
            .onKeyPress(.escape) {
                if isPasswordsTab || vaultHitIndex != nil, vaultPreview.isVisible() {
                    vaultPreview.hide()
                    return .handled
                }
                if isPreviewVisible() {
                    // The list may be empty (only a Passwords hit matched).
                    if let item = filteredItems[safe: selectedIndex] ?? filteredItems.first {
                        onPreviewToggle(item)
                    } else {
                        vaultPreview.hide()
                    }
                } else {
                    onClose()
                }
                return .handled
            }
            .onKeyPress(keys: [.upArrow]) { keyPress in
                if isPasswordsTab {
                    moveVaultSelection(by: -1, wrapping: true)
                    return .handled
                }
                if moveVaultHitSelection(by: -1) { return .handled }
                moveSelection(by: -1, extendingWith: keyPress.modifiers.contains(.shift))
                return .handled
            }
            .onKeyPress(keys: [.downArrow]) { keyPress in
                if isPasswordsTab {
                    moveVaultSelection(by: 1, wrapping: true)
                    return .handled
                }
                if moveVaultHitSelection(by: 1) { return .handled }
                moveSelection(by: +1, extendingWith: keyPress.modifiers.contains(.shift))
                return .handled
            }
            .onKeyPress(keys: [.return]) { keyPress in
                // ⌘⌥⇧⏎ → type out what is on the pasteboard right now (e.g.
                // copied from a password manager and never saved here).
                if keyPress.modifiers.isSuperset(of: [.command, .option, .shift]) {
                    typeOutPasteboard()
                    return .handled
                }
                // ⌘⇧⏎ → type the selected text out character by character
                // instead of the normal pasteboard + ⌘V.
                if keyPress.modifiers.contains(.command) && keyPress.modifiers.contains(.shift) {
                    if isPasswordsTab {
                        typeOutVaultEntry()
                    } else if let hit = selectedVaultHit {
                        useVaultHit(hit, typeOut: true)
                    } else {
                        performTypePaste()
                    }
                    return .handled
                }
                if isPasswordsTab {
                    performVaultAction()
                    return .handled
                }
                if keyPress.modifiers.contains(.option) {
                    performOptionReturn()
                } else {
                    // ⇧⏎ pastes the other way: plain text instead of
                    // formatted (or formatted, when ⏎ is set to plain).
                    performAction(shift: keyPress.modifiers.contains(.shift))
                }
                return .handled
            }
            .onKeyPress(keys: [.space]) { keyPress in
                // Spaces are part of a password.
                if isTypingVaultPassword { return .ignored }
                // ⌥Space toggles favorite on the selected item.
                if keyPress.modifiers.contains(.option) {
                    // Passwords have no favorites: ⌥Space is the large
                    // preview there, as in Finder.
                    if isPasswordsTab {
                        toggleVaultPreview(expanded: true)
                    } else if let hit = selectedVaultHit {
                        vaultPreview.toggle(hit, true)
                    } else {
                        toggleFavoriteForSelected()
                    }
                    return .handled
                }
                guard triggerKey == .space else { return .ignored }
                return handlePreviewTrigger()
            }
            .onKeyPress(keys: [.rightArrow]) { keyPress in
                if isTypingVaultPassword { return .ignored }
                // ⌥→ / ⌘→ move the cursor (by word, to the end); only a
                // plain → opens the preview.
                guard triggerKey == .arrowRight, keyPress.modifiers.isDisjoint(with: [.option, .command, .control])
                else { return .ignored }
                // Only open QL when cursor is at the end of search text
                if isSearchFocused && !searchText.isEmpty,
                   let fieldEditor = NSApp.keyWindow?.firstResponder as? NSTextView {
                    let sel = fieldEditor.selectedRange()
                    let cursorEnd = sel.location + sel.length
                    if cursorEnd < fieldEditor.string.count {
                        return .ignored // Let cursor move normally
                    }
                }
                return handlePreviewTrigger()
            }
            .onChange(of: searchText) { _, newValue in
                selectedIndex = 0
                selectionAnchor = nil
                // A label typed on another tab: its Passwords hit comes first.
                vaultHitIndex = vaultSearchHits.isEmpty ? nil : 0
                // Passwords are filtered in memory (vaultEntries).
                if isPasswordsTab {
                    vaultIndex = 0
                    revealedVaultID = nil
                    searchTask?.cancel()
                    revealPendingRow()
                    return
                }

                // Cancel previous search task
                searchTask?.cancel()

                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    // Favorites tab: all favorites are already in memory,
                    // so filteredItems handles search synchronously.
                    if activeTab == .favorites { return }

                    // Debounce search with 300ms delay
                    searchTask = Task {
                        try? await Task.sleep(nanoseconds: 300_000_000)
                        if !Task.isCancelled {
                            await performSearch()
                        }
                    }
                } else {
                    // Reset to showing all items when search is cleared
                    reloadForActiveTab()
                }
            }
            .onChange(of: activeTab) { oldTab, newTab in
                selectedIndex = 0
                selectionAnchor = nil
                vaultIndex = 0
                revealedVaultID = nil
                vaultPasswordInput = ""
                vaultHitIndex = vaultSearchHits.isEmpty ? nil : 0
                // Neither a decrypted entry nor a history item stays in
                // the preview across the Passwords boundary.
                if (oldTab == .passwords || newTab == .passwords),
                   vaultPreview.isVisible() || isPreviewVisible() {
                    vaultPreview.hide()
                }
                if newTab == .passwords {
                    // Opening the tab counts as use; an expired vault locks.
                    vaultManager.checkExpiry()
                    vaultManager.noteUse()
                    applyStartFolder()
                }
                searchTask?.cancel()
                loadTabCounts()
                dropUnavailableCategory()
                reloadForActiveTab()
                isSearchFocused = true
            }
            .onChange(of: viewModel.countsRevision) { _, _ in
                // A capture or a background rescan while the picker is open.
                // Counting scans the whole history, so a burst of changes
                // (a rescan, favorites toggled in a row) recounts once.
                countsReloadTask?.cancel()
                countsReloadTask = Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    guard !Task.isCancelled else { return }
                    loadTabCounts()
                    dropUnavailableCategory()
                }
            }
            .onChange(of: chipSelection.selected) { _, _ in
                selectedIndex = 0
                selectionAnchor = nil
                searchTask?.cancel()
                reloadForActiveTab()
            }
            .onChange(of: filteredItems.count) { _, newCount in
                if selectedIndex >= newCount {
                    selectedIndex = max(0, newCount - 1)
                }
                // Drop anchor if it now points past the list.
                if let anchor = selectionAnchor, anchor >= newCount {
                    selectionAnchor = nil
                }
            }
    }

    /// Above the newest items, where the missing copy would be: not among
    /// search results or favorites.
    private var showsSkippedCopy: Bool {
        settingsManager?.showSkippedCopyNotice ?? true
            && activeTab != .favorites && searchText.isEmpty && chipSelection.isEmpty
    }

    @ViewBuilder
    private var mainContent: some View {
        VStack(spacing: 0) {
            dragHandle
            searchBar
            tabBar
            if !categoryChips.isEmpty {
                QPCategoryBar(chips: categoryChips, selection: chipSelection) { chip, adding in
                    chipSelection.click(chip, adding: adding)
                    // Same focus re-grab as the tab pills.
                    isSearchFocused = false
                    DispatchQueue.main.async {
                        isSearchFocused = true
                    }
                }
            } else if showsVaultFolderBar {
                QPVaultFolderBar(
                    folders: vaultManager.folders,
                    entries: vaultManager.entries,
                    selection: vaultFolderSelection,
                    defaultFolderID: vaultManager.defaultFolderID,
                    onClick: { chip, adding in
                        var changed = vaultFolderSelection
                        if let chip {
                            changed.click(chip, adding: adding)
                        } else {
                            changed = VaultFolderSelection()
                        }
                        setVaultFolderSelection(changed)
                        isSearchFocused = false
                        DispatchQueue.main.async {
                            isSearchFocused = true
                        }
                    },
                    onEdit: { folder in openVaultFolderEditor(for: folder) },
                    onNew: { openVaultFolderEditor(for: nil) },
                    onDrop: { id, chip in
                        refilingVaultEntry {
                            switch chip {
                            case .folder(let folderID): vaultManager.addToFolder(folderID, entry: id)
                            case .unfiled: vaultManager.setFolders(id, to: [])
                            }
                        }
                    }
                )
            }
            Divider()
            if isPasswordsTab {
                QPVaultPane(
                    vaultManager: vaultManager,
                    entries: vaultEntries,
                    selectedIndex: $vaultIndex,
                    revealedID: revealedVaultID,
                    searchText: searchText,
                    onUnlock: { performVaultAction() },
                    onPaste: { performVaultAction() },
                    onEdit: { _ in openVaultEditor() },
                    onToggleReveal: { entry in toggleVaultReveal(entry.id) },
                    showsPasteNumbers: heldHint == .control,
                    folders: vaultManager.folders,
                    folderSelection: vaultFolderSelection,
                    onToggleFolder: { entry, folderID in
                        refilingVaultEntry { vaultManager.toggleFolder(folderID, of: entry.id) }
                    },
                    onClearFolders: { entry in
                        refilingVaultEntry { vaultManager.setFolders(entry.id, to: []) }
                    },
                    onShowInList: canShowInList ? { index in
                        vaultIndex = index
                        showInList()
                    } : nil,
                    revealCount: revealCount
                )
            } else {
            if showsSkippedCopy {
                QPSkippedCopyBanner(
                    clipboardManager: viewModel.getClipboardManager(),
                    onOpenSettings: onOpenSettings,
                    onDisable: { settingsManager?.showSkippedCopyNotice = false },
                    onDone: {
                        isSearchFocused = false
                        DispatchQueue.main.async { isSearchFocused = true }
                    })
            }
            if !vaultSearchHits.isEmpty {
                vaultHitsSection
            }
            QPItemList(
                filteredItems: filteredItems,
                // No history row is highlighted while a Passwords hit is.
                selectedIndex: Binding(
                    get: { vaultHitIndex == nil ? selectedIndex : Int.max },
                    set: { selectedIndex = $0; vaultHitIndex = nil }),
                searchText: $searchText,
                isLoading: isLoadingItems,
                hasMoreItems: hasMoreItems,
                ocrEnabled: settingsManager?.enableOCROptionKey == true,
                isItemPinned: { item in pinManager.isPinned(item) },
                onTogglePin: { item in pinManager.togglePin(item) },
                multiSelectionRange: selectedRange(),
                onClearMultiSelection: {
                    selectionAnchor = nil
                },
                onLoadMore: {
                    loadMoreItems()
                },
                performAction: {
                    performAction()
                },
                onOpenPreview: { item in
                    viewModel.openInPreview(item)
                },
                onOpenTextEdit: { item in
                    viewModel.openInTextEdit(item)
                },
                onEdit: { item in
                    openItemEditor(for: item)
                },
                badgeCategories: badgeCategories,
                showLanguage: showsLanguageBadge,
                showBadges: settingsManager?.showRowBadges ?? true,
                showImageText: settingsManager?.showImageTextInRows ?? true,
                showFormatting: settingsManager?.keepTextFormatting ?? true,
                pasteNumber: { [activeTab, heldHint] index, count in
                    heldHint == .control ? activeTab.pasteNumber(forRow: index, count: count) : nil
                },
                onShowInList: canShowInList ? { index in
                    vaultHitIndex = nil
                    selectedIndex = index
                    showInList()
                } : nil,
                revealCount: revealCount
            )
            }
            footerBar
        }
        .frame(width: 500, height: 460)
        .background(Color(NSColor.windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isInputLost ? Color.orange : Color.gray.opacity(0.2), lineWidth: isInputLost ? 2 : 1)
        )
        .overlay(alignment: .bottom) {
            if isInputLost {
                inputLostHint
                    .padding(.bottom, 44)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: isInputLost)
        .background(QPWindowKeyObserver(isKey: $isWindowKey))
        .onChange(of: isWindowKey) { _, isKey in
            scheduleInputLostCheck()
            // Clicking back into the picker puts the cursor in the search.
            if isKey, isInputLost { refocusSearch() }
        }
        .onChange(of: isSearchFocused) { _, _ in scheduleInputLostCheck() }
        .onChange(of: itemEditor == nil) { _, _ in scheduleInputLostCheck() }
        .onChange(of: vaultEditor == nil) { _, closed in
            scheduleInputLostCheck()
            // The editor's color well is gone; so is the panel it opened.
            if closed { NSColorPanel.closeIfOpen() }
        }
        .onChange(of: vaultFolderEditor == nil) { _, closed in
            scheduleInputLostCheck()
            if closed { NSColorPanel.closeIfOpen() }
        }
        .clipped()
        .onAppear {
            // The picker opens on the first tab of the user's order (or the
            // one asked for, if it is shown).
            let opening = initialTab.flatMap { visibleTabs.contains($0) ? $0 : nil } ?? visibleTabs.first
            if let opening, opening != activeTab {
                activeTab = opening
            }
            loadInitialItems()
            loadTabCounts()
            vaultManager.checkExpiry()
            if activeTab == .passwords { applyStartFolder() }

            // Forward-Tab and Shift-Tab cycle tabs. We intercept at the
            // NSEvent layer because AppKit's field editor consumes Shift-Tab
            // for focus traversal before SwiftUI's .onKeyPress runs.
            //
            // Toggle focus false→true on the next tick: AppKit's responder
            // can desync from SwiftUI's @FocusState during the Tab event,
            // and re-assigning `true` to an already-`true` state is a no-op
            // that won't re-grab focus from the field editor.
            tabInterceptor.onTab = {
                // Lost focus: Tab only brings the cursor back.
                if isInputLost {
                    refocusSearch()
                    return
                }
                activeTab = activeTab.next(in: visibleTabs)
                isSearchFocused = false
                DispatchQueue.main.async {
                    isSearchFocused = true
                }
            }
            tabInterceptor.onShiftTab = {
                activeTab = activeTab.previous(in: visibleTabs)
                isSearchFocused = false
                DispatchQueue.main.async {
                    isSearchFocused = true
                }
            }
            tabInterceptor.onOptionP = {
                // Passwords are never pinned: a pin is stored in plaintext.
                guard !isPasswordsTab, vaultHitIndex == nil else { return }
                togglePinForSelection()
            }
            // ⌥⏎ is intercepted too: with the search field focused, the field
            // editor takes it as insertNewlineIgnoringFieldEditor:, SwiftUI
            // submits the field and onSubmit pastes the image instead of OCR.
            tabInterceptor.onOptionReturn = {
                performOptionReturn()
            }
            // ⇧⏎ likewise: the field editor submits it as a plain ⏎, and
            // onSubmit can't tell the paste to go the other way.
            tabInterceptor.onShiftReturn = {
                performAction(shift: true)
            }
            tabInterceptor.onOptionArrow = { step, extending in
                if showsVaultFolderBar {
                    stepVaultFolder(by: step, extending: extending)
                } else {
                    moveChipSelection(by: step, extending: extending)
                }
            }
            // Without chips, ⌥←/→ keep moving the cursor by word.
            tabInterceptor.hasChips = { !categoryChips.isEmpty || showsVaultFolderBar }
            // ⌥F edits the open folder (or makes one under All / No Folder),
            // ⌥N always makes one.
            tabInterceptor.onOptionF = {
                guard showsVaultFolderBar else { return }
                let open = vaultFolderSelection.singleFolderID.flatMap { id in
                    vaultManager.folders.first { $0.id == id }
                }
                openVaultFolderEditor(for: open)
            }
            // ⌥1…⌥9: the selected password into folder 1…9, or out of it.
            tabInterceptor.onOptionDigit = { number in
                guard showsVaultFolderBar, let entry = vaultEntries[safe: vaultIndex],
                      let folder = vaultManager.folders[safe: number - 1] else { return }
                refilingVaultEntry { vaultManager.toggleFolder(folder.id, of: entry.id) }
            }
            tabInterceptor.onOptionN = {
                guard showsVaultFolderBar else { return }
                openVaultFolderEditor(for: nil)
            }
            // ⌥S: leave the search, keep the row.
            tabInterceptor.onOptionS = { showInList() }
            tabInterceptor.canShowInList = { canShowInList }
            tabInterceptor.isPasswordsTab = { isPasswordsTab && vaultManager.isUnlocked }
            // ⌥ letters can be part of a password: let them type.
            tabInterceptor.passesOptionKeys = { isTypingVaultPassword }
            tabInterceptor.onOptionL = {
                vaultManager.lock()
            }
            tabInterceptor.onOptionR = {
                toggleVaultReveal()
            }
            // ⌃⌥⌫ opens the selected row's editor already asking: ⏎
            // deletes, Esc keeps it. Passwords entry or history item.
            tabInterceptor.onDeleteEntry = {
                if isPasswordsTab {
                    openVaultEditor()
                    vaultEditor?.isConfirmingDelete = true
                } else if vaultHitIndex == nil, let item = filteredItems[safe: selectedIndex] {
                    openItemEditor(for: item)
                    itemEditor?.requestDelete()
                }
            }
            // ⌘1…⌘9: the tab at that place in the bar.
            tabInterceptor.onCommandDigit = { number in
                guard let tab = visibleTabs[safe: number - 1] else { return }
                activeTab = tab
                isSearchFocused = false
                DispatchQueue.main.async {
                    isSearchFocused = true
                }
            }
            // ⌃1…⌃9: paste that row (⌃9 = the last one on Favs and Passwords).
            tabInterceptor.onControlDigit = { number in
                pasteRow(number: number)
            }
            tabInterceptor.onModifiersChanged = { flags in
                updateHeldHint(flags)
            }
            tabInterceptor.onOptionE = {
                if isPasswordsTab {
                    openVaultEditor()
                    return
                }
                guard vaultHitIndex == nil, let item = filteredItems[safe: selectedIndex] else { return }
                openItemEditor(for: item)
            }
            tabInterceptor.start()

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                isSearchFocused = true
            }
        }
        .onDisappear {
            tabInterceptor.stop()
            countsReloadTask?.cancel()
            inputLostCheck?.cancel()
            heldHintTask?.cancel()
            heldHint = nil
        }
    }

    // MARK: - Held ⌘ / ⌃ hints

    /// ⌘ or ⌃ held on its own shows its number hints after a short delay
    /// (so a quick ⌘⇧⏎ or ⌃⌥⌫ doesn't flash them); any other combination
    /// or the release hides them.
    private func updateHeldHint(_ flags: NSEvent.ModifierFlags) {
        let held = flags.intersection([.command, .control, .option, .shift])
        let wanted: HeldHint?
        switch held {
        case .command: wanted = .command
        case .control: wanted = .control
        default: wanted = nil
        }
        heldHintTask?.cancel()
        guard let wanted, itemEditor == nil, vaultEditor == nil, vaultFolderEditor == nil else {
            if heldHint != nil {
                withAnimation(.easeOut(duration: 0.12)) { heldHint = nil }
            }
            return
        }
        guard wanted != heldHint else { return }
        heldHintTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, isWindowKey else { return }
            withAnimation(.easeIn(duration: 0.15)) { heldHint = wanted }
        }
    }

    /// The ⌘ number over a tab pill while ⌘ is held.
    @ViewBuilder
    private func tabNumberBadge(_ tab: QPTab) -> some View {
        if heldHint == .command, let index = visibleTabs.firstIndex(of: tab), index < 9 {
            Text("⌘\(index + 1)")
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(Capsule().fill(Color.black.opacity(0.75)))
                .offset(x: 6, y: -8)
                .transition(.opacity)
                .allowsHitTesting(false)
        }
    }

    // MARK: - Lost keyboard focus

    /// Shown while typing doesn't reach the search field.
    private var inputLostHint: some View {
        Button {
            refocusSearch()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "keyboard")
                    .font(.system(size: 11, weight: .semibold))
                Text(isWindowKey ? "Typing isn't going to the search. Press ⇥ or click here" : "Typing isn't going here. Click here to focus")
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.orange))
            .shadow(color: .black.opacity(0.2), radius: 4, y: 1)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help("Put the cursor back in the search field")
    }

    /// Re-checks a moment later, so the false→true focus toggles of a tab
    /// switch and a Quick Look preview (which takes key while open) don't
    /// flash the frame.
    private func scheduleInputLostCheck() {
        inputLostCheck?.cancel()
        inputLostCheck = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            isInputLost = computeInputLost()
        }
    }

    private func computeInputLost() -> Bool {
        // An editor owns the keyboard; the Touch ID prompt and previews
        // take key on purpose.
        if itemEditor != nil || vaultEditor != nil || vaultFolderEditor != nil { return false }
        if vaultManager.isAuthenticating || isPreviewVisible() || vaultPreview.isVisible() { return false }
        return !isWindowKey || !isSearchFocused
    }

    private func refocusSearch() {
        if !isWindowKey {
            NSApp.windows.first { $0 is KeyCapturingPanel && $0.isVisible }?.makeKey()
        }
        isSearchFocused = false
        DispatchQueue.main.async {
            isSearchFocused = true
            isInputLost = false
        }
    }

    // MARK: - ⌃1…⌃9

    private func pasteRow(number: Int) {
        if isPasswordsTab {
            vaultManager.checkExpiry()
            let entries = vaultEntries
            guard vaultManager.isUnlocked,
                  let index = activeTab.row(forPasteNumber: number, count: entries.count),
                  vaultManager.copyToPasteboard(entries[index].id) else { return }
            vaultIndex = index
            onClose()
            PasteSimulator.paste()
            return
        }
        let items = filteredItems
        guard let index = activeTab.row(forPasteNumber: number, count: items.count) else { return }
        vaultHitIndex = nil
        selectionAnchor = nil
        selectedIndex = index
        guard viewModel.copyAndUpdateItem(items[index], formatted: pastesFormatting()) else { return }
        onClose()
        PasteSimulator.paste()
    }

    /// Whether a paste keeps the text's formatting: ⏎ (and clicks, ⌃1…⌃9)
    /// with `shift` false, ⇧⏎ with it true.
    private func pastesFormatting(shift: Bool = false) -> Bool {
        settingsManager?.quickPickerPastesFormatting(shift: shift) ?? !shift
    }

    @ViewBuilder
    private var dragHandle: some View {
        HStack {
            Spacer()
            RoundedRectangle(cornerRadius: 2)
                .fill(Color.gray.opacity(0.4))
                .frame(width: 36, height: 4)
            Spacer()
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(Color.clear)
    }

    @ViewBuilder
    private var searchBar: some View {
        if isTypingVaultPassword {
            vaultPasswordBar
        } else {
            historySearchBar
        }
    }

    /// Where the search field is, so the cursor is already there.
    private var vaultPasswordBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill")
                .foregroundColor(.accentColor)
                .font(.system(size: 14, weight: .medium))
            SecureField("Passwords password, then ⏎", text: $vaultPasswordInput)
                .textFieldStyle(.plain)
                .focused($isSearchFocused)
                .onSubmit { performVaultAction() }
                .disabled(vaultManager.isAuthenticating)
            if vaultManager.isAuthenticating {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(NSColor.controlBackgroundColor))
    }

    @ViewBuilder
    private var historySearchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(.accentColor)
                .font(.system(size: 14, weight: .medium))

            TextField(
                isPasswordsTab
                    ? "Search passwords by title…"
                    : activeTab == .favorites
                    ? "Search favorites… (is:link, app:Safari, lang:uk)"
                    : "Search clipboard… (is:link, app:Safari, lang:uk)",
                text: $searchText
            )
                .textFieldStyle(.plain)
                .focused($isSearchFocused)
                .onSubmit {
                    performAction()
                }

            if !searchText.isEmpty {
                Button(action: { searchText = "" }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
            if isPasswordsTab && vaultManager.isUnlocked {
                vaultLockButton(compact: true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(NSColor.controlBackgroundColor))
    }

    @ViewBuilder
    private var tabBar: some View {
        // Six tabs don't fit 500 pt at full size: the first layout that fits
        // wins, each a little tighter, so no pill is ever cut off.
        ViewThatFits(in: .horizontal) {
            tabRow(density: 0)
            tabRow(density: 1)
            tabRow(density: 2)
            tabRow(density: 3)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(NSColor.controlBackgroundColor))
    }

    /// 0: full pills and the ⇥ hint. 1: tighter, no hint. 2: an inactive
    /// Passwords pill shows only its lock. 3: inactive pills drop their counts.
    private func tabRow(density: Int) -> some View {
        HStack(spacing: density == 0 ? 8 : 5) {
            ForEach(visibleTabs) { tab in
                tabPill(tab, density: density)
            }
            Spacer(minLength: 0)
            if density == 0 {
                tabSwitchHint
            }
        }
    }

    // Discoverability hint: Tab cycles forward, Shift+Tab cycles backward.
    private var tabSwitchHint: some View {
        HStack(spacing: 4) {
            Text("⇥")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.primary.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
                )
            Text("switch")
                .font(.system(size: 10))
        }
        .foregroundStyle(.tertiary)
        .help("Tab to switch tabs forward, Shift+Tab backward")
    }

    private func tabPill(_ tab: QPTab, density: Int) -> some View {
        let isActive = activeTab == tab
        let showsTitle = isActive || tab != .passwords || density < 2
        let showsCount = (isActive || density < 3) && (tab != .passwords || vaultManager.isUnlocked)
        return Button {
            activeTab = tab
            // Click must NOT steal focus from the search field — otherwise
            // shortcuts like Tab/Space/⏎ would stop working. Toggle to force
            // SwiftUI to re-grab focus if AppKit's responder desynced.
            isSearchFocused = false
            DispatchQueue.main.async {
                isSearchFocused = true
            }
        } label: {
            HStack(spacing: 5) {
                if tab == .favorites {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(isActive ? Color.white : .red)
                }
                if tab == .passwords {
                    Image(systemName: vaultManager.isUnlocked ? "lock.open.fill" : "lock.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(isActive ? Color.white : Color.accentColor)
                }
                if showsTitle {
                    Text(tab.title)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                }
                // A locked vault doesn't say how much it holds.
                if showsCount {
                    Text("\(tabCount(tab))")
                        .font(.system(size: 10))
                        .lineLimit(1)
                        .foregroundStyle(
                            isActive ? Color.white.opacity(0.85) : Color.secondary
                        )
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(isActive ? Color.white : Color.primary)
            .padding(.horizontal, density == 0 ? 10 : 7)
            .padding(.vertical, 4)
            .background(
                Capsule()
                    .fill(isActive ? Color.accentColor : Color.clear)
            )
            .overlay(
                Capsule()
                    .stroke(
                        isActive ? Color.clear : Color.secondary.opacity(0.35),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .focusable(false)
        .overlay(alignment: .topTrailing) { tabNumberBadge(tab) }
        .help(tabHelp(tab))
    }

    private func tabHelp(_ tab: QPTab) -> String {
        guard let index = visibleTabs.firstIndex(of: tab), index < 9 else { return tab.title }
        return "\(tab.title) (⌘\(index + 1))"
    }

    private func tabCount(_ tab: QPTab) -> Int {
        switch tab {
        case .all:
            // "All" is everything on disk, favorites included.
            return viewModel.totalItemCount + viewModel.favoriteItemCount
        case .favorites:
            return viewModel.favoriteItemCount
        case .text:
            return typeCounts.text
        case .images:
            return typeCounts.images
        case .files:
            return typeCounts.files
        case .passwords:
            return vaultManager.entries.count
        }
    }

    @ViewBuilder
    private var footerBar: some View {
        if isPasswordsTab {
            vaultFooterBar
        } else {
            historyFooterBar
        }
    }

    @ViewBuilder
    private var vaultFooterBar: some View {
        Divider()
        HStack(spacing: 6) {
            Label(
                vaultManager.isUnlocked ? "Encrypted · locks when idle" : "Encrypted · locked",
                systemImage: "lock.shield")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            Spacer()
            shortcutBadge("ESC", label: "Close")
            if vaultManager.isUnlocked {
                if vaultEntries[safe: vaultIndex]?.typeableText != nil {
                    typePasteBadge()
                }
                shortcutBadge(triggerKey == .space ? "⎵" : "→", label: "Preview")
                shortcutBadge("⌥R", label: "Show")
                vaultLockButton(compact: false)
            } else {
                shortcutBadge("⏎", label: "Unlock")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(NSColor.windowBackgroundColor))
    }

    @ViewBuilder
    private var historyFooterBar: some View {
        Divider()
        HStack(spacing: 0) {
            // Left side: disk counts (non-favorites + favorites). No "in memory"
            // — that's an internal detail, not useful at-a-glance.
            HStack(spacing: 4) {
                Text("\(viewModel.totalItemCount)")
                if viewModel.favoriteItemCount > 0 {
                    Text("+")
                    Text("\(viewModel.favoriteItemCount)")
                    Image(systemName: "heart.fill")
                        .font(.system(size: 8))
                        .foregroundStyle(.red)
                }
                Text("on Disk")
            }
            .font(.system(size: 10))
            .foregroundStyle(.tertiary)

            Spacer()

            // Right side: only the shortcuts that aren't shown in the row
            // (Paste/OCR live on the selected row now) or in the tab bar.
            HStack(spacing: 6) {
                if let range = selectedRange(), range.count > 1 {
                    Text("\(range.count) selected")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                    shortcutBadge("⇧↑↓", label: "Extend")
                } else {
                    shortcutBadge("⇧↑↓", label: "Multi-select")
                }
                shortcutBadge("ESC", label: "Close")
                if selectionHasFormatting {
                    shortcutBadge("⇧⏎", label: pastesFormatting(shift: true) ? "Formatted" : "Plain")
                        .help(pastesFormatting(shift: true)
                              ? "Paste with the formatting (Shift-Return)"
                              : "Paste as plain text, without the formatting (Shift-Return)")
                }
                if selectionIsTypeable {
                    typePasteBadge()
                }
                favoriteToggleBadge()
                pinToggleBadge()

                if settingsManager?.quickLookMode != .disabled {
                    let key = settingsManager?.quickLookTriggerKey ?? .space
                    shortcutBadge(key == .space ? "⎵" : "→", label: "Preview")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(NSColor.windowBackgroundColor))
    }

    private func pinToggleBadge() -> some View {
        HStack(spacing: 3) {
            Text("⌥P")
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.primary.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
                )
            Image(systemName: "pin")
                .font(.system(size: 9))
        }
        .foregroundStyle(.tertiary)
        .help("Pin / unpin the selected item to the screen")
    }

    private func typePasteBadge() -> some View {
        HStack(spacing: 3) {
            Text("⌘⇧⏎")
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.primary.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
                )
            Image(systemName: "keyboard")
                .font(.system(size: 9))
        }
        .foregroundStyle(.tertiary)
        .help("Type the selected text character by character (⌘⇧Return); ⌘⌥⇧Return types what is on the clipboard now")
    }

    private func favoriteToggleBadge() -> some View {
        HStack(spacing: 3) {
            Text("⌥⎵")
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.primary.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
                )
            Image(systemName: "heart")
                .font(.system(size: 9))
        }
        .foregroundStyle(.tertiary)
        .help("Toggle favorite on the selected item")
    }

    private func shortcutBadge(_ key: String, label: String) -> some View {
        HStack(spacing: 3) {
            Text(key)
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.primary.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
                )
            Text(label)
                .font(.system(size: 9))
        }
        .foregroundStyle(.tertiary)
    }

    /// Favorites count comes live from the view model; per-type counts need
    /// a full scan, which the view model caches until the history changes.
    private func loadTabCounts() {
        typeCounts = viewModel.itemTypeCounts()
        guard activeTab != .passwords else {
            facets = FacetCounts()
            return
        }
        facets = activeTab == .favorites
            ? FacetCounts(items: viewModel.favoriteItems)
            : viewModel.facetCounts(ofTypes: activeTab.itemTypes)
    }

    private func togglePinForSelection() {
        // If there's a Shift-extended range, pin each item in it; otherwise
        // toggle on the cursor row. Already-pinned items inside a range get
        // toggled off, which mirrors the single-item behavior.
        if let range = selectedRange(), range.count > 1 {
            let items = range.compactMap { filteredItems[safe: $0] }
            items.forEach { pinManager.togglePin($0) }
            return
        }
        guard selectedIndex < filteredItems.count else { return }
        pinManager.togglePin(filteredItems[selectedIndex])
    }

    private func toggleFavoriteForSelected() {
        guard selectedIndex < filteredItems.count else { return }
        let item = filteredItems[selectedIndex]
        viewModel.toggleFavorite(item)
        // Toggling favorite can re-filter the list (Favorites tab) — drop
        // the multi-select anchor so the range doesn't reference stale rows.
        selectionAnchor = nil

        if activeTab == .favorites {
            let newCount = filteredItems.count
            if selectedIndex >= newCount {
                selectedIndex = max(0, newCount - 1)
            }
        }
    }

    // MARK: - ⌥E item editor

    private func openItemEditor(for item: CBItem) {
        guard itemEditor == nil, vaultEditor == nil, vaultFolderEditor == nil else { return }
        if isPreviewVisible() {
            onPreviewToggle(item)
        }
        if let index = filteredItems.firstIndex(where: { $0.persistentModelID == item.persistentModelID }) {
            selectedIndex = index
        }
        selectionAnchor = nil

        let editor = QPItemEditorModel(item: item, viewModel: viewModel) { [self] in
            favoritesChangedInEditor()
        }
        tabInterceptor.onEditorKey = { [weak editor] key in
            guard let editor else { return }
            switch key {
            case .save:
                if editor.isConfirmingDelete {
                    editor.confirmDelete()
                } else if editor.isConfirmingUnfavorite {
                    editor.confirmUnfavorite()
                } else {
                    closeItemEditor(saving: true)
                }
            case .cancel:
                if editor.isConfirmingDelete {
                    editor.isConfirmingDelete = false
                } else if editor.isConfirmingUnfavorite {
                    editor.isConfirmingUnfavorite = false
                } else {
                    closeItemEditor(saving: false)
                }
            case .moveUp:
                guard !editor.isConfirmingDelete else { return }
                editor.moveFavorite(by: -1)
            case .moveDown:
                guard !editor.isConfirmingDelete else { return }
                editor.moveFavorite(by: 1)
            case .toggleFavorite:
                guard !editor.isConfirmingDelete else { return }
                if editor.isConfirmingUnfavorite {
                    editor.confirmUnfavorite()
                } else {
                    editor.requestFavoriteToggle()
                }
            case .delete:
                // Never confirms: a repeated key press mustn't delete.
                editor.requestDelete()
            case .moveToVault:
                if !editor.isConfirmingUnfavorite, !editor.isConfirmingDelete, visibleTabs.contains(.passwords) {
                    moveEditedItemToVault()
                }
            case .reveal, .folderNumber:
                break
            }
        }
        isSearchFocused = false
        itemEditor = editor
    }

    private func closeItemEditor(saving: Bool) {
        guard let editor = itemEditor else { return }
        if saving {
            editor.saveTitle()
        }
        tabInterceptor.onEditorKey = nil
        itemEditor = nil
        // Same false→true toggle as the tab switch: AppKit's responder may
        // still point at the editor's (now gone) field.
        DispatchQueue.main.async {
            isSearchFocused = true
        }
    }

    /// ⌥K / Move to Passwords: unlock if needed, seal a copy into the vault
    /// (or find the same content there already), delete the history item,
    /// then show it on the Passwords tab.
    private func moveEditedItemToVault() {
        guard let editor = itemEditor, !editor.isMovingToVault,
              let item = quickPickerItems.first(where: { $0.persistentModelID == editor.itemID })
        else { return }
        editor.vaultMessage = nil
        if !vaultManager.isUnlocked, vaultManager.usesPassword {
            editor.vaultMessage = "Unlock the Passwords tab with your password first."
            return
        }
        editor.isMovingToVault = true
        Task { @MainActor in
            let unlocked = await vaultManager.unlock(reason: "move this item to your passwords")
            onVaultAuthenticationEnded()
            editor.isMovingToVault = false
            // The editor closed, or the item was deleted, while Touch ID was up.
            guard itemEditor === editor,
                  quickPickerItems.contains(where: { $0.persistentModelID == editor.itemID })
            else { return }
            guard unlocked else {
                editor.vaultMessage = "Passwords stayed locked."
                return
            }
            guard var payload = VaultPayload(item: item) else {
                editor.vaultMessage = "This item has nothing to save."
                return
            }
            let typedTitle = editor.title.trimmingCharacters(in: .whitespacesAndNewlines)
            payload.title = typedTitle.isEmpty ? nil : typedTitle

            let vaultID: UUID
            switch vaultManager.add(payload, intoDefaultFolder: true) {
            case .added(let id):
                vaultID = id
            case .duplicate(let id):
                // Same content already there: keep that one, name it if it has no name.
                if vaultManager.entry(withID: id)?.title == nil, !typedTitle.isEmpty {
                    vaultManager.rename(id, to: typedTitle)
                }
                vaultID = id
            case .nothingToAdd:
                editor.vaultMessage = "This item has nothing to save."
                return
            case .locked, .failed:
                editor.vaultMessage = "Couldn't save it to Passwords."
                return
            }

            closeItemEditor(saving: false)
            viewModel.deleteItem(item)
            searchText = ""
            activeTab = .passwords
            // After the tab switch has reset the cursor.
            DispatchQueue.main.async { selectVaultEntry(vaultID) }
        }
    }

    /// The Favorites tab lists a copy of `favoriteItems`; re-read it so a
    /// move or (un)favorite shows behind the editor, and keep the cursor on
    /// the edited item.
    private func favoritesChangedInEditor() {
        loadTabCounts()
        guard activeTab == .favorites, let editor = itemEditor else { return }
        quickPickerItems = viewModel.favoriteItems
        if let index = filteredItems.firstIndex(where: { $0.persistentModelID == editor.itemID }) {
            selectedIndex = index
        }
    }

    // MARK: - ⌥S Show in List

    /// Something filters the list: a search or chips. The folders of the
    /// Passwords tab don't count, they are where an entry is.
    private var canShowInList: Bool {
        let isSearching = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return isPasswordsTab ? isSearching && vaultManager.isUnlocked : isSearching || !chipSelection.isEmpty
    }

    /// Drops the search and the chips and keeps the selected row, now among
    /// its neighbors. A password found on another tab opens on its own.
    private func showInList() {
        guard canShowInList else { return }
        let textChanges = searchText.isEmpty ? 0 : 1
        if let entry = isPasswordsTab ? vaultEntries[safe: vaultIndex] : selectedVaultHit {
            pendingReveal = PendingReveal(
                target: .password(entry.id), changesLeft: textChanges + (isPasswordsTab ? 0 : 1))
            activeTab = .passwords
        } else if !isPasswordsTab, let item = filteredItems[safe: selectedIndex] {
            pendingReveal = PendingReveal(
                target: .item(item.persistentModelID, position: viewModel.historyPosition(of: item)),
                changesLeft: textChanges + (chipSelection.isEmpty ? 0 : 1))
            chipSelection = ChipSelection()
        } else {
            return
        }
        searchText = ""
        // A click on the button took the cursor out of the search field.
        isSearchFocused = false
        DispatchQueue.main.async { isSearchFocused = true }
    }

    /// Selects the row ⌥S asked for, after the list was loaded without the
    /// search.
    private func revealPendingRow() {
        guard var reveal = pendingReveal else { return }
        reveal.changesLeft -= 1
        pendingReveal = reveal.changesLeft > 0 ? reveal : nil
        switch reveal.target {
        case .password(let id):
            guard isPasswordsTab else { return }
            selectVaultEntry(id)
        case .item(let id, _):
            guard let index = filteredItems.firstIndex(where: { $0.persistentModelID == id }) else { return }
            selectedIndex = index
        }
        revealCount += 1
    }

    /// Loads the active tab's rows from the start.
    private func reloadForActiveTab() {
        loadActiveTab()
        revealPendingRow()
    }

    private func loadActiveTab() {
        if activeTab == .passwords {
            searchTask?.cancel()
            quickPickerItems = []
            hasMoreItems = false
            isLoadingItems = false
            return
        }
        // Switching tabs keeps an active search (or chip) instead of listing
        // the tab's newest rows and filtering only those.
        if !itemFilter.isEmpty && activeTab != .favorites {
            searchTask?.cancel()
            searchTask = Task { await performSearch() }
            return
        }

        switch activeTab {
        case .all:
            loadInitialItems()
        case .favorites:
            quickPickerItems = viewModel.favoriteItems
            hasMoreItems = false
            isLoadingItems = false
        case .text, .images, .files:
            quickPickerItems = viewModel.items(ofTypes: activeTab.itemTypes ?? [])
            hasMoreItems = false
            isLoadingItems = false
        case .passwords:
            break  // handled above
        }
    }

    private func performAction(shift: Bool = false) {
        if isPasswordsTab {
            performVaultAction()
            return
        }
        if let hit = selectedVaultHit {
            useVaultHit(hit, typeOut: false)
            return
        }
        let formatted = pastesFormatting(shift: shift)
        if let range = selectedRange(), range.count > 1 {
            performMultiPaste(range: range, formatted: formatted)
            return
        }

        guard selectedIndex < filteredItems.count else { return }

        let item = filteredItems[selectedIndex]
        guard viewModel.copyAndUpdateItem(item, formatted: formatted) else { return }

        onClose()
        PasteSimulator.paste()
    }

    // Resolved Shift+Arrow selection range, clamped to current items.
    // Returns nil when no anchor (= single selection on `selectedIndex`).
    private func selectedRange() -> ClosedRange<Int>? {
        guard let anchor = selectionAnchor, !filteredItems.isEmpty else { return nil }
        let lastValid = filteredItems.count - 1
        let lo = max(0, min(anchor, selectedIndex))
        let hi = min(lastValid, max(anchor, selectedIndex))
        guard hi >= lo else { return nil }
        return lo...hi
    }

    private func moveSelection(by delta: Int, extendingWith extending: Bool) {
        var newIndex = selectedIndex + delta
        // Favs go round: ↑ on the first row to the last, ↓ on the last to the first.
        if !extending, activeTab.isShortList, filteredItems.count > 1 {
            if newIndex < 0 { newIndex = filteredItems.count - 1 }
            if newIndex >= filteredItems.count { newIndex = 0 }
        }
        guard newIndex >= 0, newIndex < filteredItems.count else { return }

        if extending {
            if selectionAnchor == nil { selectionAnchor = selectedIndex }
        } else {
            selectionAnchor = nil
        }

        selectedIndex = newIndex
        if let item = filteredItems[safe: selectedIndex] {
            onPreviewUpdate(item)
        }
    }

    // Multi-paste strategy:
    //   - All text/combined items → join `content` with newlines and paste
    //     once (snappy, no flicker, works in any text field).
    //   - Anything else (images, files, mixed) → paste each item sequentially:
    //     copy to clipboard, ⌘V, wait, repeat. The receiving app sees a
    //     separate paste per item, so images come through as images and files
    //     as files. Apps that don't support a given type ignore that step.
    // Multi-OCR (⌥⏎) is handled separately in performOCRAction.
    private func performMultiPaste(range: ClosedRange<Int>, formatted: Bool? = nil) {
        let formatted = formatted ?? pastesFormatting()
        let items = range.compactMap { filteredItems[safe: $0] }
        guard !items.isEmpty else { return }

        let allTextLike = items.allSatisfy { item in
            (item.itemType == .text || item.itemType == .combined)
                && (item.content?.isEmpty == false)
        }

        if allTextLike {
            let joined = items.compactMap { $0.content }.joined(separator: "\n")
            // One RTF document keeps each item's formatting.
            let rich = formatted
                ? RichText.joined(items.map { (text: $0.content ?? "", rich: $0.richText) })
                : nil
            items.forEach { viewModel.markItemAccessed($0) }

            // Through ClipboardManager, so the monitor doesn't save the joined
            // text as yet another history item.
            viewModel.getClipboardManager().copyToClipboard(joined, rich: rich)

            onClose()
            PasteSimulator.paste()
        } else {
            items.forEach { viewModel.markItemAccessed($0) }
            onClose()
            // One permission alert up front rather than one per item.
            guard PasteSimulator.ensurePasteAccess() else { return }
            pasteSequentially(items, formatted: formatted)
        }
    }

    /// Queues one paste per item. Each item is written only after the
    /// previous ⌘V was posted (which waits for ⇧ of ⇧⏎ to be let go), then
    /// 0.3 s later, so the receiving app has read the pasteboard before it
    /// changes. An image goes on the pasteboard as a promise and the next
    /// item waits until the app has read it: a terminal app like Claude Code
    /// reads it on its own, sometimes later than 0.3 s, and got the next
    /// image twice instead. The first waits for focus to return to that app.
    private func pasteSequentially(_ items: [CBItem], formatted: Bool) {
        let viewModel = viewModel
        for (index, item) in items.enumerated() {
            let readWatch = item.itemType == .image ? PasteboardReadWatch() : nil
            PasteSimulator.paste(after: index == 0 ? PasteSimulator.defaultDelay : 0.3, readWatch: readWatch) {
                item.isAlive && viewModel.copyAndUpdateItem(item, formatted: formatted, readWatch: readWatch)
            }
        }
    }

    private var triggerKey: QuickLookTriggerKey {
        settingsManager?.quickLookTriggerKey ?? .space
    }

    private func handlePreviewTrigger() -> KeyPress.Result {
        if triggerKey == .space {
            // Space trigger: allow QL when search is empty OR ends with a space
            let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || searchText.hasSuffix(" ") {
                // Don't modify searchText — just consume the key and toggle preview
                togglePreview()
                return .handled
            }
            return .ignored
        } else {
            // Arrow right trigger: always toggle
            togglePreview()
            return .handled
        }
    }

    private func togglePreview() {
        if isPasswordsTab {
            toggleVaultPreview(expanded: false)
            return
        }
        if let hit = selectedVaultHit {
            vaultManager.noteUse()
            vaultPreview.toggle(hit, false)
            return
        }
        guard selectedIndex < filteredItems.count else { return }
        onPreviewToggle(filteredItems[selectedIndex])
    }

    // ⌥⏎ on a Shift-extended range is always OCR intent — bypass the
    // per-user `enableOCROptionKey` toggle, which only gates the single-item
    // shortcut.
    private func performOptionReturn() {
        if isPasswordsTab {
            performVaultAction()
            return
        }
        if let hit = selectedVaultHit {
            useVaultHit(hit, typeOut: false)
            return
        }
        let hasMultiSelection = (selectedRange()?.count ?? 0) > 1
        if hasMultiSelection || settingsManager?.enableOCROptionKey == true {
            performOCRAction()
        } else {
            performAction()
        }
    }

    private func performOCRAction() {
        // Multi-select: combine text from text items + OCR'd text from
        // images, preserving order.
        if let range = selectedRange(), range.count > 1 {
            let items = range.compactMap { filteredItems[safe: $0] }
            performMultiOCR(items: items, range: range)
            return
        }

        guard selectedIndex < filteredItems.count else { return }

        let item = filteredItems[selectedIndex]

        // Determine the image to OCR based on item type
        let imageToProcess: NSImage?
        switch item.itemType {
        case .image:
            imageToProcess = item.image
        case .combined:
            imageToProcess = item.image
        case .file where item.isImageFile:
            imageToProcess = item.filePreviewImage
        default:
            // Not an image item — fall through to normal paste
            performAction()
            return
        }

        guard let image = imageToProcess,
              let cgImage = TextRecognizer.cgImage(from: image) else {
            // Couldn't get CGImage — fall through to normal paste
            performAction()
            return
        }

        // Close the picker immediately (same UX as normal Enter)
        viewModel.markItemAccessed(item)
        let itemID = item.persistentModelID
        onClose()

        // Run OCR on background thread
        DispatchQueue.global(qos: .userInitiated).async {
            guard let recognizedText = TextRecognizer.recognizeText(in: cgImage),
                  !recognizedText.isEmpty else { return }

            DispatchQueue.main.async {
                // The image keeps its text, so search finds it later.
                viewModel.rememberRecognizedText(recognizedText, forItemWithID: itemID)
                // Straight to the pasteboard on purpose: the clipboard monitor
                // then saves the recognized text as a history item, honoring
                // pause and excluded apps.
                let pasteboard = NSPasteboard.general
                ClipboardManager.write(to: pasteboard) {
                    pasteboard.clearContents()
                    pasteboard.setString(recognizedText, forType: .string)
                }
                PasteSimulator.paste()
            }
        }
    }

    // Each item contributes one chunk to the final paste: text items use
    // their `content` verbatim, image items get OCR'd via Vision, image
    // files use their preview image. Non-image files contribute nothing.
    // Order matches the visible selection (top-to-bottom). Bails to
    // performMultiPaste if nothing in the range yields OCR-able input
    // (e.g. all non-image files), so ⌥⏎ always does something useful.
    private func performMultiOCR(items: [CBItem], range: ClosedRange<Int>) {
        enum OCRSource {
            case text(String)
            case image(CGImage, PersistentIdentifier)
        }

        let sources: [OCRSource] = items.compactMap { item -> OCRSource? in
            switch item.itemType {
            case .text, .combined:
                // Prefer existing text. For combined items the text portion
                // is already the user's intent — skip OCR on its image.
                if let c = item.content, !c.isEmpty { return .text(c) }
                if item.itemType == .combined,
                   let img = item.image,
                   let cg = TextRecognizer.cgImage(from: img) {
                    return .image(cg, item.persistentModelID)
                }
                return nil
            case .image:
                guard let img = item.image,
                      let cg = TextRecognizer.cgImage(from: img) else {
                    return nil
                }
                return .image(cg, item.persistentModelID)
            case .file:
                guard item.isImageFile,
                      let img = item.filePreviewImage,
                      let cg = TextRecognizer.cgImage(from: img) else {
                    return nil
                }
                return .image(cg, item.persistentModelID)
            }
        }

        guard !sources.isEmpty else {
            // Nothing OCR-able (e.g. all non-image files) — fall back to
            // the regular multi-paste behavior.
            performMultiPaste(range: range)
            return
        }

        items.forEach { viewModel.markItemAccessed($0) }
        onClose()

        // Process sources off the main thread, preserving order. Each image
        // gets its own request + handler (no shared mutable state). We use
        // a serial loop on a background queue — Vision is heavy enough that
        // parallelism wouldn't help much and pulls in Sendable headaches.
        DispatchQueue.global(qos: .userInitiated).async {
            var parts: [String] = []
            var recognizedByItem: [(PersistentIdentifier, String)] = []
            for source in sources {
                switch source {
                case .text(let s):
                    parts.append(s)
                case .image(let cg, let id):
                    if let recognized = TextRecognizer.recognizeText(in: cg) {
                        parts.append(recognized)
                        recognizedByItem.append((id, recognized))
                    }
                }
            }

            let combined = parts.joined(separator: "\n")
            guard !combined.isEmpty else { return }

            DispatchQueue.main.async {
                for (id, text) in recognizedByItem {
                    viewModel.rememberRecognizedText(text, forItemWithID: id)
                }
                // Straight to the pasteboard on purpose, like single OCR: the
                // monitor saves the recognized text as a history item.
                let pb = NSPasteboard.general
                ClipboardManager.write(to: pb) {
                    pb.clearContents()
                    pb.setString(combined, forType: .string)
                }
                PasteSimulator.paste()
            }
        }
    }

    // Whether the current selection is something performTypePaste can act on:
    // a single text/combined item with content, or a Shift-extended range
    // that's entirely text/combined. Drives the footer hint's visibility.
    private var selectionIsTypeable: Bool {
        if let range = selectedRange(), range.count > 1 {
            let items = range.compactMap { filteredItems[safe: $0] }
            return !items.isEmpty && items.allSatisfy { isTextLikeWithContent($0) }
        }
        guard let item = filteredItems[safe: selectedIndex] else { return false }
        return isTextLikeWithContent(item)
    }

    /// The selection holds formatted text and formatting is kept: ⇧⏎ then
    /// pastes differently from ⏎. One row reads only the inline flag; a
    /// range is joined as RTF, so only RTF counts there (HTML-only items,
    /// as Chrome copies them, paste plain either way).
    private var selectionHasFormatting: Bool {
        guard settingsManager?.keepTextFormatting ?? true else { return false }
        if let range = selectedRange(), range.count > 1 {
            return range.contains { index in
                guard let item = filteredItems[safe: index], item.hasFormatting else { return false }
                return item.rtfData != nil
            }
        }
        return filteredItems[safe: selectedIndex]?.hasFormatting == true
    }

    private func isTextLikeWithContent(_ item: CBItem) -> Bool {
        (item.itemType == .text || item.itemType == .combined)
            && (item.content?.isEmpty == false)
    }

    // "Type" paste (both ⌘ keys + Return): instead of writing to the pasteboard
    // and simulating ⌘V, emit the text as synthetic keystrokes so it lands in
    // apps that block programmatic paste (some password/secure fields, remote
    // desktops, terminals). Text-only — images/files have nothing to type.
    private func performTypePaste() {
        let targetText: String?
        let typedItems: [CBItem]

        if let range = selectedRange(), range.count > 1 {
            let items = range.compactMap { filteredItems[safe: $0] }
            guard !items.isEmpty, items.allSatisfy({ isTextLikeWithContent($0) }) else { return }
            typedItems = items
            targetText = items.compactMap { $0.content }.joined(separator: "\n")
        } else {
            guard let item = filteredItems[safe: selectedIndex],
                  isTextLikeWithContent(item),
                  let content = item.content else { return }
            typedItems = [item]
            targetText = content
        }

        guard let text = targetText, !text.isEmpty else { return }

        guard PasteSimulator.ensurePasteAccess() else { return }
        // Typed out counts as used: up to the top like a paste, but the
        // pasteboard stays as it was.
        viewModel.moveToTop(typedItems)

        onClose()
        // Let focus return to the previously-active window before typing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            onTypePaste(text)
        }
    }

    /// ⌘⌥⇧⏎: types out the text on the pasteboard now, once. It doesn't
    /// become a history item and isn't kept anywhere by this path.
    private func typeOutPasteboard() {
        let pasteboard = NSPasteboard.general
        guard let text = ClipboardManager.withPasteboardLock({ pasteboard.string(forType: .string) }),
              !text.isEmpty else {
            AlertSound.beep(settingsManager)
            return
        }
        guard PasteSimulator.ensurePasteAccess() else { return }
        onClose()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            onTypePaste(text)
        }
    }

    // MARK: - Passwords tab

    /// Locks the vault now (also ⌥L here, and the global Lock Passwords
    /// hotkey, ⌃⌥L by default).
    private func vaultLockButton(compact: Bool) -> some View {
        Button {
            vaultManager.lock()
        } label: {
            if compact {
                Image(systemName: "lock.fill")
                    .foregroundColor(.accentColor)
            } else {
                HStack(spacing: 3) {
                    Text("⌥L")
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color.accentColor.opacity(0.15))
                        )
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9))
                    Text("Lock")
                        .font(.system(size: 9, weight: .medium))
                }
                .foregroundStyle(Color.accentColor)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help(lockHelp)
    }

    private var lockHelp: String {
        "Lock Passwords (⌥L here; the Lock Passwords hotkey in Settings → Hotkeys, ⌃⌥L by default, works anywhere)"
    }

    /// Searching another tab: Passwords entries whose label or file name
    /// matches, listed above the history results. Only while unlocked (the
    /// labels are sealed too), never by the secret itself.
    private var vaultSearchHits: [VaultPayload] {
        guard !isPasswordsTab, visibleTabs.contains(.passwords), vaultManager.isUnlocked,
              !searchText.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        return Array(vaultManager.entries.filter { $0.matchesLabel(searchText) }.prefix(Self.maxVaultSearchHits))
    }

    private static let maxVaultSearchHits = 5

    /// The Passwords hit under the cursor; nil when it is on the history.
    private var selectedVaultHit: VaultPayload? {
        vaultHitIndex.flatMap { vaultSearchHits[safe: $0] }
    }

    /// The hits above the history list: a heading, then masked rows.
    private var vaultHitsSection: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "key.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(Color.accentColor)
                Text("Passwords")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if let index = visibleTabs.firstIndex(of: .passwords), index < 9 {
                    Button {
                        activeTab = .passwords
                    } label: {
                        Text("All in Passwords  ⌘\(index + 1)")
                            .font(.system(size: 10))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .focusable(false)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, 2)
            ForEach(Array(vaultSearchHits.enumerated()), id: \.element.id) { index, entry in
                QPVaultRow(
                    entry: entry, isSelected: vaultHitIndex == index, isRevealed: false, showsEye: false,
                    onShowInList: {
                        vaultHitIndex = index
                        showInList()
                    })
                    .contentShape(Rectangle())
                    .onTapGesture {
                        vaultHitIndex = index
                        performAction()
                    }
            }
            Divider()
                .padding(.top, 4)
        }
    }

    /// ↑ / ↓ across the hits and into or out of the history list. True when
    /// the key was used here.
    private func moveVaultHitSelection(by delta: Int) -> Bool {
        let hits = vaultSearchHits
        guard !hits.isEmpty else { return false }
        if let index = vaultHitIndex {
            let next = index + delta
            if next < 0 { return true }
            if next >= hits.count {
                vaultHitIndex = nil
                selectedIndex = 0
                selectionAnchor = nil
                if vaultPreview.isVisible() { vaultPreview.hide() }
                return true
            }
            vaultHitIndex = next
            if vaultPreview.isVisible() { vaultPreview.update(hits[next]) }
            return true
        }
        guard delta < 0, selectedIndex == 0 else { return false }
        vaultHitIndex = hits.count - 1
        selectionAnchor = nil
        if isPreviewVisible() { vaultPreview.hide() }
        return true
    }

    /// ⏎ / ⌘⇧⏎ on a hit. The lock is checked again first: an expired or
    /// locked vault pastes nothing.
    private func useVaultHit(_ entry: VaultPayload, typeOut: Bool) {
        vaultManager.checkExpiry()
        guard vaultManager.isUnlocked else {
            vaultHitIndex = nil
            return
        }
        if typeOut {
            guard let text = vaultManager.typeableText(of: entry.id),
                  PasteSimulator.ensurePasteAccess() else { return }
            onClose()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { onTypePaste(text) }
        } else {
            guard vaultManager.copyToPasteboard(entry.id) else { return }
            onClose()
            PasteSimulator.paste()
        }
    }

    /// Unlocked entries matching the search; empty while locked.
    /// The open folder's entries that match the search.
    private var vaultEntries: [VaultPayload] {
        let searching = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let everyFolder = searching && (settingsManager?.vaultSearchAllFolders ?? true)
        return vaultManager.entries.filter {
            (everyFolder || vaultFolderSelection.matches($0)) && $0.matches(searchText)
        }
    }

    private func moveVaultSelection(by delta: Int, wrapping: Bool = false) {
        var newIndex = vaultIndex + delta
        if wrapping, vaultEntries.count > 1 {
            if newIndex < 0 { newIndex = vaultEntries.count - 1 }
            if newIndex >= vaultEntries.count { newIndex = 0 }
        }
        guard vaultEntries.indices.contains(newIndex) else { return }
        vaultIndex = newIndex
        revealedVaultID = nil
        if vaultPreview.isVisible(), let entry = vaultEntries[safe: newIndex] {
            vaultPreview.update(entry)
        }
    }

    /// ⌥R or the eye: shows or hides the content in the row. `id` defaults
    /// to the selected entry; another row's eye also selects it.
    private func toggleVaultReveal(_ id: UUID? = nil) {
        guard vaultManager.isUnlocked,
              let target = id ?? vaultEntries[safe: vaultIndex]?.id else { return }
        if let index = vaultEntries.firstIndex(where: { $0.id == target }) {
            vaultIndex = index
        }
        revealedVaultID = revealedVaultID == target ? nil : target
        vaultManager.noteUse()
    }

    /// Space / → (preview beside the picker) and ⌥Space (large).
    private func toggleVaultPreview(expanded: Bool) {
        vaultManager.checkExpiry()
        guard vaultManager.isUnlocked, let entry = vaultEntries[safe: vaultIndex] else { return }
        vaultManager.noteUse()
        vaultPreview.toggle(entry, expanded)
    }

    private func unlockVaultWithPassword() {
        let password = vaultPasswordInput
        guard !password.isEmpty, !vaultManager.isAuthenticating else { return }
        Task { @MainActor in
            let unlocked = await vaultManager.unlock(password: password)
            vaultPasswordInput = ""
            if unlocked { applyStartFolder() }
            DispatchQueue.main.async { isSearchFocused = true }
        }
    }

    /// Touch ID (or the password) while the picker stays open.
    private func unlockVault() {
        Task { @MainActor in
            let unlocked = await vaultManager.unlock()
            onVaultAuthenticationEnded()
            if unlocked { applyStartFolder() }
        }
    }

    /// ⏎: unlock (Touch ID, or the typed password), or paste the selected entry.
    private func performVaultAction() {
        vaultManager.checkExpiry()
        guard vaultManager.isUnlocked else {
            if vaultManager.usesPassword {
                unlockVaultWithPassword()
            } else {
                unlockVault()
            }
            return
        }
        guard let entry = vaultEntries[safe: vaultIndex],
              vaultManager.copyToPasteboard(entry.id) else { return }
        onClose()
        PasteSimulator.paste()
    }

    /// ⌘⇧⏎: type a text entry out, for fields that block pasting.
    private func typeOutVaultEntry() {
        vaultManager.checkExpiry()
        guard let entry = vaultEntries[safe: vaultIndex],
              let text = vaultManager.typeableText(of: entry.id),
              PasteSimulator.ensurePasteAccess() else { return }
        onClose()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            onTypePaste(text)
        }
    }

    private func openVaultEditor() {
        vaultManager.checkExpiry()
        guard itemEditor == nil, vaultEditor == nil, vaultFolderEditor == nil, vaultManager.isUnlocked,
              let entry = vaultEntries[safe: vaultIndex] else { return }
        let editor = QPVaultEditorModel(entry: entry, vaultManager: vaultManager) { [self] in
            vaultEntries.map(\.id)
        }
        tabInterceptor.editorTakesOptionDigits = !vaultManager.folders.isEmpty
        tabInterceptor.onEditorKey = { [weak editor] key in
            guard let editor else { return }
            switch key {
            case .save:
                if editor.isConfirmingDelete {
                    deleteInVaultEditor()
                } else {
                    closeVaultEditor(saving: true)
                }
            case .cancel:
                if editor.isConfirmingDelete {
                    editor.isConfirmingDelete = false
                } else {
                    closeVaultEditor(saving: false)
                }
            case .moveUp:
                editor.move(by: -1)
                selectVaultEntry(editor.entryID)
            case .moveDown:
                editor.move(by: 1)
                selectVaultEntry(editor.entryID)
            case .delete:
                // Never confirms: a repeated key press mustn't delete an entry.
                editor.isConfirmingDelete = true
            case .reveal:
                editor.isRevealed.toggle()
            case .folderNumber(let number):
                guard !editor.isConfirmingDelete else { return }
                editor.toggleFolder(number: number)
            case .toggleFavorite, .moveToVault:
                break  // passwords have no favorites and are in the vault already
            }
        }
        revealedVaultID = nil
        vaultPreview.hide()
        isSearchFocused = false
        vaultEditor = editor
    }

    private func closeVaultEditor(saving: Bool) {
        guard let editor = vaultEditor else { return }
        if saving {
            editor.save()
        }
        tabInterceptor.onEditorKey = nil
        tabInterceptor.editorTakesOptionDigits = false
        vaultEditor = nil
        DispatchQueue.main.async {
            isSearchFocused = true
        }
    }

    private func deleteInVaultEditor() {
        guard let editor = vaultEditor else { return }
        if editor.confirmDelete() {
            closeVaultEditor(saving: false)
        }
    }

    /// Selects an entry, opening its folder (or All) when the open one
    /// doesn't list it.
    private func selectVaultEntry(_ id: UUID) {
        if let index = vaultEntries.firstIndex(where: { $0.id == id }) {
            vaultIndex = index
            return
        }
        guard let entry = vaultManager.entry(withID: id) else { return }
        let home = entry.folderIDs?.first.map { VaultFolderSelection.only(.folder($0)) } ?? VaultFolderSelection()
        setVaultFolderSelection(home)
        if let index = vaultEntries.firstIndex(where: { $0.id == id }) {
            vaultIndex = index
        }
    }

    // MARK: - Passwords folders

    /// Runs a change of an entry's folders, which can take a row out of the
    /// open folder. The selection stays on its entry, or moves to the one
    /// that took its place, and an open preview follows: it must never show
    /// another password than the one ⏎ pastes.
    private func refilingVaultEntry(_ change: () -> Void) {
        let selected = vaultEntries[safe: vaultIndex]?.id
        change()
        let entries = vaultEntries
        vaultIndex = Self.vaultIndex(keeping: selected, at: vaultIndex, in: entries.map(\.id))
        let now = entries[safe: vaultIndex]
        guard now?.id != selected, vaultPreview.isVisible() else { return }
        if let now {
            vaultPreview.update(now)
        } else {
            vaultPreview.hide()
        }
    }

    /// Where `id` is in `ids` now; when it left, `index` kept in range.
    nonisolated static func vaultIndex(keeping id: UUID?, at index: Int, in ids: [UUID]) -> Int {
        id.flatMap(ids.firstIndex(of:)) ?? min(index, max(0, ids.count - 1))
    }

    /// The folder chips show on the unlocked Passwords tab.
    private var showsVaultFolderBar: Bool {
        isPasswordsTab && vaultManager.isUnlocked
    }

    private func setVaultFolderSelection(_ selection: VaultFolderSelection) {
        let changed = selection.selected != vaultFolderSelection.selected
        vaultFolderSelection = selection
        vaultManager.lastFolderSelection = selection
        guard changed else { return }
        vaultIndex = 0
        revealedVaultID = nil
        if vaultPreview.isVisible() { vaultPreview.hide() }
    }

    /// ⌥← / ⌥→ on the Passwords tab; with ⇧ they open a run of folders.
    private func stepVaultFolder(by step: Int, extending: Bool) {
        let chips = VaultFolderChip.chips(
            folders: vaultManager.folders, entries: vaultManager.entries, keeping: vaultFolderSelection.selected)
        var changed = vaultFolderSelection
        if extending {
            changed.extend(step, in: chips)
        } else {
            changed.step(step, in: chips)
        }
        setVaultFolderSelection(changed)
        vaultManager.noteUse()
    }

    /// The folder the tab opens in (Settings → Passwords).
    private func applyStartFolder() {
        guard vaultManager.isUnlocked else { return }
        let start = settingsManager?.vaultStartFolder ?? .all
        let selection = start.selection(
            folders: vaultManager.folders, defaultFolderID: vaultManager.defaultFolderID,
            last: vaultManager.lastFolderSelection)
        vaultFolderSelection = selection
        vaultManager.lastFolderSelection = selection
        vaultIndex = 0
    }

    private func openVaultFolderEditor(for folder: VaultFolder?) {
        vaultManager.checkExpiry()
        guard itemEditor == nil, vaultEditor == nil, vaultFolderEditor == nil, vaultManager.isUnlocked else { return }
        let editor = QPVaultFolderEditorModel(folder: folder, vaultManager: vaultManager)
        tabInterceptor.onEditorKey = { [weak editor] key in
            guard let editor else { return }
            switch key {
            case .save:
                if editor.isConfirmingDelete {
                    deleteInVaultFolderEditor()
                } else {
                    closeVaultFolderEditor(saving: true)
                }
            case .cancel:
                if editor.isConfirmingDelete {
                    editor.isConfirmingDelete = false
                } else {
                    closeVaultFolderEditor(saving: false)
                }
            case .moveUp:
                guard !editor.isConfirmingDelete else { return }
                editor.move(by: -1)
            case .moveDown:
                guard !editor.isConfirmingDelete else { return }
                editor.move(by: 1)
            case .delete:
                editor.requestDelete()
            case .toggleFavorite, .folderNumber, .moveToVault, .reveal:
                break
            }
        }
        revealedVaultID = nil
        vaultPreview.hide()
        isSearchFocused = false
        vaultFolderEditor = editor
    }

    /// Saving a new folder opens it.
    private func closeVaultFolderEditor(saving: Bool) {
        guard let editor = vaultFolderEditor else { return }
        if saving {
            let wasNew = editor.isNew
            guard let id = editor.save() else {
                // A new folder needs a name: the card stays with a message.
                if wasNew { return }
                return closeVaultFolderEditor(saving: false)
            }
            if wasNew { setVaultFolderSelection(.only(.folder(id))) }
        }
        tabInterceptor.onEditorKey = nil
        vaultFolderEditor = nil
        DispatchQueue.main.async {
            isSearchFocused = true
        }
    }

    private func deleteInVaultFolderEditor() {
        guard let editor = vaultFolderEditor else { return }
        if editor.confirmDelete() {
            closeVaultFolderEditor(saving: false)
        }
    }

    private static let initialPageSize = 30
    private static let pageSize = 50

    private func loadInitialItems() {
        var limit = Self.initialPageSize
        // ⌥S on an old item: load down to it, and some rows below.
        if case .item(_, let position?) = pendingReveal?.target {
            limit = max(limit, position + Self.pageSize)
        }
        quickPickerItems = viewModel.historyPage(offset: 0, limit: limit)
        hasMoreItems = quickPickerItems.count == limit
        isLoadingItems = false
    }

    private func loadMoreItems() {
        guard !isLoadingItems, hasMoreItems else { return }
        isLoadingItems = true

        // Next turn, so the appearing row's callback doesn't mutate the list.
        // Everything loaded stays: the old 150-row window re-fetched and
        // discarded the same page forever, so rows past 150 never showed.
        Task {
            let page = viewModel.historyPage(offset: quickPickerItems.count, limit: Self.pageSize)
            let loaded = Set(quickPickerItems.map(\.persistentModelID))
            quickPickerItems.append(contentsOf: page.filter { !loaded.contains($0.persistentModelID) })
            hasMoreItems = page.count == Self.pageSize
            isLoadingItems = false
        }
    }

    /// Searches the whole history (limited to the tab's types), not just the
    /// newest 300 rows as before. Runs inside `searchTask`; a newer search,
    /// chip or tab switch cancels it. A chip or tokens alone check only
    /// inline columns, so they list every match; free text stops at 300.
    private func performSearch() async {
        guard activeTab != .passwords else { return }
        let filter = itemFilter
        let limit = filter.isCheap ? Int.max : 300
        let found = await viewModel.searchItems(filter: filter, types: activeTab.itemTypes, limit: limit)
        guard !Task.isCancelled else { return }
        quickPickerItems = found
        hasMoreItems = false
        isLoadingItems = false
    }
}

// MARK: - Safe Array Access

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - Tab key interception
//
// SwiftUI's `.onKeyPress(.tab)` is not reliable on macOS when a TextField has
// focus: the field editor (NSTextView) consumes Shift-Tab for backward focus
// traversal before SwiftUI sees it. We catch the raw key event ourselves so
// both directions work consistently while typing in the search field.
@MainActor
final class TabKeyInterceptor: ObservableObject {
    var onTab: (() -> Void)?
    var onShiftTab: (() -> Void)?
    // ⌥P pin toggle. Matched by physical key code, not character, so it works
    // on non-Latin layouts (e.g. Ukrainian ЙЦУКЕН, where the P key types "з").
    var onOptionP: (() -> Void)?
    // ⌥⏎ OCR paste. The search field's editor would otherwise turn it into a
    // submit (plain paste) before SwiftUI's .onKeyPress sees it.
    var onOptionReturn: (() -> Void)?
    /// ⇧⏎ alone: paste the other way (plain / formatted).
    var onShiftReturn: (() -> Void)?
    // ⌥E opens the item editor. By key code: ⌥E is a dead key (´) on the US
    // layout and would start a composed character in the search field.
    var onOptionE: (() -> Void)?
    // ⌥← / ⌥→ step through the category chips, ⌥⇧← / ⌥⇧→ extend the chip
    // selection (-1 / +1, extending). Swallowed, so the search field
    // doesn't move or select by word.
    var onOptionArrow: ((Int, Bool) -> Void)?
    /// Asked synchronously: ⌥←/→ are only taken while there are chips.
    var hasChips: (() -> Bool)?

    /// ⌥F / ⌥N on the unlocked Passwords tab: edit the open folder, new folder.
    var onOptionF: (() -> Void)?
    var onOptionN: (() -> Void)?
    /// ⌥S: show the selected row in the list without the search; taken only
    /// while `canShowInList`, asked synchronously.
    var onOptionS: (() -> Void)?
    var canShowInList: (() -> Bool)?
    /// ⌥1…⌥9 on the unlocked Passwords tab: the selected entry into folder N.
    var onOptionDigit: ((Int) -> Void)?
    /// Set while the Passwords editor is open: ⌥1…⌥9 are its folder keys
    /// instead of characters in the title.
    var editorTakesOptionDigits = false

    enum EditorKey {
        case save, cancel, moveUp, moveDown, toggleFavorite
        /// ⌥1…⌥9 in the Passwords editor: folder N in or out.
        case folderNumber(Int)
        /// ⌃⌥⌫ in the Passwords editor: asks to delete; only ⏎ confirms.
        case delete
        /// ⌥K in the history editor: Move to Passwords.
        case moveToVault
        /// ⌥R in the Passwords editor: show or hide the content.
        case reveal
    }

    /// ⌥L locks the vault, ⌥R shows the selected entry in its row; taken
    /// only while the Passwords tab is active.
    var onOptionL: (() -> Void)?
    var onOptionR: (() -> Void)?
    /// True while a password is typed: ⌥ letters reach the field.
    var passesOptionKeys: (() -> Bool)?
    /// ⌃⌥⌫: delete the selected Passwords entry or history item (asks).
    var onDeleteEntry: (() -> Void)?
    /// ⌘1…⌘9 with the number.
    var onCommandDigit: ((Int) -> Void)?
    /// ⌃1…⌃9 with the number: paste that row.
    var onControlDigit: ((Int) -> Void)?
    /// Every modifier change (⌘ / ⌃ held shows number hints).
    var onModifiersChanged: ((NSEvent.ModifierFlags) -> Void)?
    /// Key codes of 1…9 on the main row (ANSI positions, any layout).
    private static let digitKeyCodes: [UInt16: Int] = [18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9]
    var isPasswordsTab: (() -> Bool)?

    /// Set while the ⌥E editor is open. The picker's own shortcuts stand
    /// down; ⏎, Esc, ⌥E, ⌥↑, ⌥↓ and ⌥F go here instead, and the rest of the
    /// typing reaches the title field.
    var onEditorKey: ((EditorKey) -> Void)?

    private var monitor: Any?
    private static let tabKeyCode: UInt16 = 48
    private static let pKeyCode: UInt16 = 35
    private static let eKeyCode: UInt16 = 14
    private static let fKeyCode: UInt16 = 3
    private static let lKeyCode: UInt16 = 37
    private static let kKeyCode: UInt16 = 40
    private static let rKeyCode: UInt16 = 15
    private static let nKeyCode: UInt16 = 45
    private static let sKeyCode: UInt16 = 1
    /// Delete (⌫) and forward delete (⌦).
    private static let deleteKeyCodes: Set<UInt16> = [51, 117]
    private static let escapeKeyCode: UInt16 = 53
    private static let upArrowKeyCode: UInt16 = 126
    private static let downArrowKeyCode: UInt16 = 125
    private static let leftArrowKeyCode: UInt16 = 123
    private static let rightArrowKeyCode: UInt16 = 124
    private static let returnKeyCodes: Set<UInt16> = [36, 76]  // Return, keypad Enter

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            // NOTE: must NOT use `intercept(event) ?? event` — that turns a
            // deliberate nil (swallow) back into the event, so the keystroke
            // (e.g. the "p" in ⌥P) would leak into the search field.
            guard let self else { return event }
            return self.intercept(event)
        }
    }

    func stop() {
        if let m = monitor {
            NSEvent.removeMonitor(m)
            monitor = nil
        }
        onTab = nil
        onShiftTab = nil
        onOptionP = nil
        onOptionReturn = nil
        onShiftReturn = nil
        onOptionE = nil
        onOptionArrow = nil
        hasChips = nil
        onOptionF = nil
        onOptionN = nil
        onOptionS = nil
        canShowInList = nil
        onOptionDigit = nil
        editorTakesOptionDigits = false
        onEditorKey = nil
        onOptionL = nil
        onOptionR = nil
        isPasswordsTab = nil
        passesOptionKeys = nil
        onCommandDigit = nil
        onControlDigit = nil
        onModifiersChanged = nil
        onDeleteEntry = nil
    }

    /// nil when the event is taken. Not private for the tests.
    func intercept(_ event: NSEvent) -> NSEvent? {
        let flags = event.modifierFlags

        if event.type == .flagsChanged {
            DispatchQueue.main.async { [weak self] in
                self?.onModifiersChanged?(flags)
            }
            return event
        }

        // The monitor sees the whole app. Keys typed in the Colors panel
        // (the Passwords editor's color well) are the panel's: Esc closes
        // it, ⏎ confirms a hex value, ⌘1… stay out of the tabs.
        if event.window is NSColorPanel {
            return event
        }

        if let onEditorKey {
            return interceptForEditor(event, flags: flags, handler: onEditorKey)
        }

        // ⌘1…⌘9 (no other modifier) switch tabs, also while typing a password.
        if let number = Self.digitKeyCodes[event.keyCode],
           flags.intersection([.command, .option, .control, .shift]) == .command {
            DispatchQueue.main.async { [weak self] in
                self?.onCommandDigit?(number)
            }
            return nil
        }

        // ⌃1…⌃9 (no other modifier) paste a row.
        if let number = Self.digitKeyCodes[event.keyCode],
           flags.intersection([.command, .option, .control, .shift]) == .control {
            DispatchQueue.main.async { [weak self] in
                self?.onControlDigit?(number)
            }
            return nil
        }

        if passesOptionKeys?() == true, event.keyCode != Self.tabKeyCode {
            return event
        }

        // ⌥S (⌥ alone). A held key's repeats come when the search is gone
        // already and would type "ß" into it.
        if event.keyCode == Self.sKeyCode,
           flags.intersection([.command, .option, .control, .shift]) == .option {
            if event.isARepeat { return nil }
            if canShowInList?() == true {
                DispatchQueue.main.async { [weak self] in
                    self?.onOptionS?()
                }
                return nil
            }
        }

        // ⌥1…⌥9 (⌥ alone) on the unlocked Passwords tab: folders.
        if let number = Self.digitKeyCodes[event.keyCode],
           flags.intersection([.command, .option, .control, .shift]) == .option,
           isPasswordsTab?() ?? false {
            // Held down: the row that left the folder makes room for the
            // next, and every repeat would take out one more.
            guard !event.isARepeat else { return nil }
            DispatchQueue.main.async { [weak self] in
                self?.onOptionDigit?(number)
            }
            return nil
        }

        // ⌃⌥⌫ / ⌃⌥⌦: delete the selected row, after confirming.
        if Self.deleteKeyCodes.contains(event.keyCode),
           flags.contains([.control, .option]), !flags.contains(.command) {
            DispatchQueue.main.async { [weak self] in
                self?.onDeleteEntry?()
            }
            return nil
        }

        // ⌥← / ⌥→, with or without ⇧ (no Control/Command).
        if event.keyCode == Self.leftArrowKeyCode || event.keyCode == Self.rightArrowKeyCode,
           flags.contains(.option),
           !flags.contains(.control),
           !flags.contains(.command),
           hasChips?() ?? false {
            let step = event.keyCode == Self.leftArrowKeyCode ? -1 : 1
            let extending = flags.contains(.shift)
            DispatchQueue.main.async { [weak self] in
                self?.onOptionArrow?(step, extending)
            }
            return nil
        }

        // ⌥L / ⌥R on the Passwords tab (no Control/Command).
        if event.keyCode == Self.lKeyCode || event.keyCode == Self.rKeyCode,
           flags.contains(.option),
           !flags.contains(.control),
           !flags.contains(.command),
           isPasswordsTab?() ?? false {
            let isLock = event.keyCode == Self.lKeyCode
            DispatchQueue.main.async { [weak self] in
                if isLock {
                    self?.onOptionL?()
                } else {
                    self?.onOptionR?()
                }
            }
            return nil
        }

        // ⌥F / ⌥N on the Passwords tab (no Control/Command): folders.
        if event.keyCode == Self.fKeyCode || event.keyCode == Self.nKeyCode,
           flags.contains(.option),
           !flags.contains(.control),
           !flags.contains(.command),
           isPasswordsTab?() ?? false {
            let isEdit = event.keyCode == Self.fKeyCode
            DispatchQueue.main.async { [weak self] in
                if isEdit {
                    self?.onOptionF?()
                } else {
                    self?.onOptionN?()
                }
            }
            return nil
        }

        // ⌥E (no Control/Command).
        if event.keyCode == Self.eKeyCode,
           flags.contains(.option),
           !flags.contains(.control),
           !flags.contains(.command) {
            DispatchQueue.main.async { [weak self] in
                self?.onOptionE?()
            }
            return nil
        }

        // ⌥P (Option held, no Control/Command — the latter is the global pin
        // hotkey handled elsewhere). Key code is layout-independent.
        if event.keyCode == Self.pKeyCode,
           flags.contains(.option),
           !flags.contains(.control),
           !flags.contains(.command) {
            DispatchQueue.main.async { [weak self] in
                self?.onOptionP?()
            }
            return nil  // swallow so no character is typed into the search field
        }

        // ⌥⏎ (no Control/Command — ⌘⇧⏎ type-paste stays with .onKeyPress).
        if Self.returnKeyCodes.contains(event.keyCode),
           flags.contains(.option),
           !flags.contains(.control),
           !flags.contains(.command) {
            DispatchQueue.main.async { [weak self] in
                self?.onOptionReturn?()
            }
            return nil  // swallow so the field editor doesn't submit or insert a newline
        }

        // ⇧⏎ (Shift alone; ⌘⇧⏎ type-out stays with .onKeyPress).
        if Self.returnKeyCodes.contains(event.keyCode),
           flags.intersection([.shift, .option, .control, .command]) == .shift {
            DispatchQueue.main.async { [weak self] in
                self?.onShiftReturn?()
            }
            return nil  // swallow so the field editor doesn't submit it as ⏎
        }

        guard event.keyCode == Self.tabKeyCode else { return event }

        let shift = flags.contains(.shift)
        // Defer to next runloop tick — mutating SwiftUI state directly inside
        // an event-dispatch callback can fight with the active event cycle.
        DispatchQueue.main.async { [weak self] in
            if shift {
                self?.onShiftTab?()
            } else {
                self?.onTab?()
            }
        }
        return nil  // swallow so the field editor doesn't move focus
    }

    private func interceptForEditor(
        _ event: NSEvent, flags: NSEvent.ModifierFlags, handler: @escaping (EditorKey) -> Void
    ) -> NSEvent? {
        let option = flags.contains(.option)
        let commandOrControl = flags.contains(.command) || flags.contains(.control)

        if editorTakesOptionDigits, let number = Self.digitKeyCodes[event.keyCode],
           flags.intersection([.command, .option, .control, .shift]) == .option {
            guard !event.isARepeat else { return nil }
            DispatchQueue.main.async { handler(.folderNumber(number)) }
            return nil
        }

        let key: EditorKey?
        switch event.keyCode {
        case Self.escapeKeyCode:
            key = .cancel
        case _ where Self.returnKeyCodes.contains(event.keyCode) && !commandOrControl:
            key = .save
        case Self.eKeyCode where option && !commandOrControl:
            key = .save
        case Self.fKeyCode where option && !commandOrControl:
            key = .toggleFavorite
        case Self.upArrowKeyCode where option && !commandOrControl:
            key = .moveUp
        case Self.downArrowKeyCode where option && !commandOrControl:
            key = .moveDown
        // ⌃⌥⌫ / ⌃⌥⌦ ask to delete (⏎ confirms, Esc goes back); ⌥⌫ alone
        // stays word-delete in the title field.
        case _ where Self.deleteKeyCodes.contains(event.keyCode)
            && option && flags.contains(.control) && !flags.contains(.command):
            key = .delete
        case Self.kKeyCode where option && !commandOrControl:
            key = .moveToVault
        case Self.rKeyCode where option && !commandOrControl:
            key = .reveal
        case Self.tabKeyCode:
            return nil  // the title field is the only field; keep focus in it
        default:
            key = nil
        }
        guard let key else { return event }
        DispatchQueue.main.async { handler(key) }
        return nil
    }

    deinit {
        if let m = monitor {
            NSEvent.removeMonitor(m)
        }
    }
}


#Preview {
    QuickPickerView(viewModel: CBViewModel(), pinManager: PinManager()) { /* preview: no-op close */ }
}
