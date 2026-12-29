# Code map

Where things live and how they connect. Rules are in
[AGENTS.md](../AGENTS.md). Paths are relative to `StoneClipboarderTool/`.

## Startup and wiring

```text
StoneClipboarderToolApp (App)
├── @StateObject CBViewModel ............ owns ClipboardManager
├── @StateObject SettingsManager
├── @StateObject MenuBarManager
├── @StateObject HotkeyManager
├── @StateObject QuickPickerWindowManager  owns TypePaster, QPQuickLookCoordinator, QPCustomPreviewManager
├── @StateObject PinManager ............. one PinWindowController (NSPanel) per pin
├── @StateObject VaultManager ........... the Passwords vault (VaultManager.makeForApp)
├── clipboardContainer / settingsContainer (ModelContainerFactory)
└── body → registerWithAppDelegate() → AppDelegate.performSetup()  (runs once)
```

`performSetup()` hands out the contexts and dependencies:

| Object | Gets |
| --- | --- |
| CBViewModel | clipboard `mainContext` (also given to its ClipboardManager), SettingsManager |
| ClipboardManager | settings `mainContext`, for excluded-app lookups |
| HotkeyManager | settings `mainContext`, CBViewModel, SettingsManager, PinManager; its `quickPickerDelegate` is QuickPickerWindowManager |
| QuickPickerWindowManager | CBViewModel, SettingsManager, PinManager, a menu bar refresh callback |
| PinManager | CBViewModel, SettingsManager, settings `mainContext`; then observes deletes and restores saved pins |
| VaultManager | SettingsManager, ClipboardManager (for pasting); then observes screen lock / sleep; handed to QuickPickerWindowManager |

Then it cleans old Quick Look sessions, loads hotkeys, applies menu bar and
window visibility, installs the ⌘Q monitor, and on the next main-queue turn
loads the first history rows. Under unit tests it returns before all of
this (`AppEnvironment.isRunningUnitTests`). In demo mode (`--demo`,
`--screenshots`) it calls `setUpDemo` instead: in-memory stores filled by
`DemoData`, a separate UserDefaults suite, no monitoring, hotkeys, menu bar
item or pins, and the `ScreenshotTour` when asked (docs/DEMO_MODE.md).

## Files

### Manager/

| File | Owns / does | Talks to |
| --- | --- | --- |
| ClipboardManager | 0.5 s pasteboard poll; capture rules (`captureKinds`); the frontmost app as `CaptureSource` (when `recordSourceApp`); size check and background read of copied files; the text's formatting (`RichText.read` off the main thread, only when the text is captured and `keepTextFormatting`; dropped if the pasteboard changed meanwhile); writes items back to the pasteboard (text with its formatting when asked), recording `changeCount` so its own writes aren't captured; takes its pasteboard in `init` so tests use a private one; pause timer; Save to File; `write(to:)` / `withPasteboardLock` serialize every write the app makes with background reads (NSPasteboard isn't thread-safe), `holdsOwnWrite` keeps reads of its own promises on the main thread; `captureCurrentClipboard` (⌃⌥M) saves the pasteboard on request, read off the main thread (Universal Clipboard content from a phone is fetched on that read), also while paused or from an excluded app, concealed content only with `saveConfidentialCopies`, no source app for content from another device; `mayCapture` is the one rule about types for both paths (from Passwords never, concealed only with `saveConfidentialCopies`, transient only on request); `isExcluded` checks every app in front since the last poll (`FrontAppTrail`) and says yes when the list can't be read (`exclusionListUnreadable`, shown in Settings → Excluded Apps); `maxCopySizeMB` limits files, text and images; `skippedCopy` (reason and size only, never content) says why the latest copy wasn't saved, for the Quick Picker's notice; `clearSecret` / `clearLeftovers` take a pasted password back at lock, quit and the next launch | CBViewModel via `onClipboardChange`; SettingsManager; `ExcludedApp` |
| HotkeyManager | Loads `HotkeyConfig`, registers Carbon hotkeys through `HotkeyShortcut`, runs the actions | CBViewModel (`copyAndUpdateItem`), PasteSimulator, QuickPickerDelegate, PinManager |
| QuickPickerWindowManager | The non-activating `KeyCapturingPanel` hosting QuickPickerView; focus and key routing; click-outside/Esc; Quick Look vs custom preview; session-only position | CBViewModel, SettingsManager, PinManager, TypePaster |
| TypePaster | ⌘⇧⏎ type-out: `KeyboardLayoutTables` maps characters to real key codes (active layout plus ASCII fallback, no keypad keys) and presses modifiers as real keys (SyntheticKeyboard); Esc cancels | CGEvent |
| PinManager | Pin lifecycle: FIFO cap, persistence to `PinnedItemConfig`, restore at launch with a link back to the history item by content, closes pins on `.clipboardItemDeleted`; publishes `pinnedItemIds` and `activePinSnapshots` | CBViewModel (`existingItem(matching:)`), PinWindowController |
| PinWindowController | One floating `PinPanel`: lock, click-through (⌘-hold), opacity, collapse, edge snap; debounced saves of its config | PinManager, PasteboardFileStore, ExternalOpener |
| MenuBarManager | NSStatusItem and the popover hosting MenuBarView; icon follows pause state | CBViewModel, SettingsManager, ClipboardManager |
| SettingsManager | Every user setting (`@Published` + `didSet` → injected UserDefaults); visibility invariant; migrations; login item | — |
| VaultManager | The Passwords vault: lock state, decrypted entries (`VaultPayload`), add with dedupe / rename / move (among the ids a folder shows) / delete / delete all, folders (`folders`, `defaultFolderID` for ⌥K's `add(_:intoDefaultFolder:)`, create / update / move / delete, `setFolders` / `toggleFolder` / `addToFolder` (an entry can be in several), `lastFolderSelection`; a `folders.sctv` that won't open blocks folder changes), sliding unlock window (`VaultLockPolicy`, `vaultRelockMinutes`), locks on screen lock, screen saver, sleep, display sleep, session switch; paste through `ClipboardManager.copySecret`; Touch ID or the Passwords password (`unlock(password:)`, `setPassword`, `removePassword`); fingerprints for `isStoredSecret` (CBViewModel skips such captures; `vaultCopyDetection`: never, while unlocked (default), always) and `onUnlocked` / `onEntryUsed` (every history copy of an entry is deleted at unlock and after a paste, when `vaultRemoveHistoryCopies`); `lockGeneration` drops an unlock a lock overtook; refuses to create a key while entries exist | VaultStore, VaultKeyProvider, VaultAuthenticator, ClipboardManager, SettingsManager |
| VaultKeyProvider | One blob per Keychain item (read / write / delete): the vault key, raw or wrapped (account `vault-key`), the fingerprint key (account `vault-fingerprint-key`) and the Passwords password's hint (account `vault-password-hint`), service `d3f0ld.StoneClipboarderTool.vault`, login keychain; `InMemoryVaultKeyProvider` for tests and demo | Security |
| VaultAuthenticator | `LocalAuthenticationAuthenticator`: Touch ID with password fallback before the key is read | LocalAuthentication |
| ErrorLogger | The only singleton: unified log, optional plaintext file with 5 MB rotation | — |

### Model/

| File | What |
| --- | --- |
| CBItem | `@Model`, clipboard container. External storage: `content`, `imageData`, `fileData`, `thumbnailData`, `rtfData` / `htmlData` (the text's formatting; `setRichText`, `richText`). Inline formatting flags: `hasFormatting` (row badge, skip loading) and `formattingHash` (dedup when each formatting is its own item; `ContentKey.formatting` is `.any` for pins and Passwords). Inline: `timestamp`, `itemType`, `fileName`, `fileUTI`, `isFavorite`, `orderIndex`, `title` (user-given, optional), `contentPreview` (first 100 characters), `imageSize` ("W×H"), `fileSize`, `categoryKeys` (",link,link.full,…"), `languageCode`, `classificationStamp`, `sourceAppBundleID` / `sourceAppName`, `recognizedText` (what OCR read in an image, ≤10,000 characters) and `barcodeText` (QR / barcode contents from the visual pass), both searched by `matchesSearch`, `textRecognitionState` (OCR not requested / pending for a new image / queued by "Recognize Text in All Images" / no text / found / failed), `visualAnalysisVersion` (the visual pass, apart from the rules stamp; negative = failed; `visualNotApplicable` for items without an image), `imageAnalysisFailures` (failed Vision runs; `retryFailedImageAnalysis` retries failures at launch up to `ImageClassifier.maxRetries`). `classify(with:image:)` holds all image bookkeeping. Also the thumbnail cache (never written during render), `ContentKey` / `hasSameContent` for deduplication, `matchesSearch`, `classify(with:)` |
| ContentClassifier | Finds links, emails, phones, addresses, dates (NSDataDetector), code, JSON, paths, the language (NaturalLanguage) and regex-rule matches in the first 4000 characters; `key` for a match, `key.full` when it covers the whole text. A rule with `replacesBuiltIn` stands in for that built-in's detector. `Ruleset` compiles the rules once and carries the `stamp` |
| ImageClassifier | Vision on a downscaled (2048 px) image, two independent parts: the visual pass (QR codes and barcodes with payloads, faces, transparency) and OCR. `CBItem.classify(with:image:)` stores the text and runs it through ContentClassifier. Synchronous, off the main thread only |
| ItemCategory | A chip: built-in (stable ids `link` … `language`, image ones `ocr`, `barcode`, `face`, `transparent`), regex rule or app group, with match mode, SF Symbol or emoji, color. A built-in found in the text can carry the user's own regex in `pattern` instead of its detector (`hasCustomPattern`, `starterPattern`); `restoredToDefault` / `differsFromDefault`. `orderGroup` is the Settings section it moves in (SettingsManager `moveCategory`, `restoreCategory`); chips keep the stored order. `builtIns`, `merged(stored:)`, `matches(_:)`, `count(in:)`. JSON in UserDefaults, not a `@Model` |
| ItemFilter | `QPSearchQuery` (is:/app:/lang: tokens + free text, which keeps its spacing), `CategorySelection` and `ChipSelection` (the chips that are on, cursor and anchor for ⌥⇧←/→ and ⇧-click), `ItemFilter.matches`, `FacetCounts` (per-key / language / app counts) |
| HotkeyConfig | `@Model` per `HotkeyAction` (25 actions and their default shortcuts; Lock Passwords ⌃⌥L, Save Clipboard to History ⌃⌥M), settings container |
| HotkeyShortcut | Parses and formats shortcut strings; the key table; reserved system shortcuts; Carbon modifier mask |
| PinnedItemConfig | `@Model` pin: content snapshot plus layout and flags, settings container; `contentKey` |
| ExcludedApp | `@Model` bundle id whose copies are ignored, settings container |
| FrontAppTrail | The apps in front since the last clipboard poll |
| SkippedCopy | Why the latest copy wasn't saved, and the Settings row that changes it |
| Vault/ | `VaultPayload` (one entry: type, title, content, image, file, `folderIDs`; dedupe, search, order), `VaultFolder` + `VaultFolderIndex` (the sealed folder list and the default folder) + `VaultFolderChip` / `VaultFolderSelection` (= `ChipSelectionOf<VaultFolderChip>`, the category chips' selection logic; none on = All), `VaultCrypto` ("SCTV" + version + AES-GCM, header and entry id authenticated), `VaultStore` (`<root>/<uuid>.sctv`, owner-only, atomic writes; a file that won't open is counted and kept), `VaultLockPolicy` (sliding unlock window), `VaultFingerprint` (HMAC of an entry's content under its own Keychain key: recognizes a copy of a saved entry while locked), `VaultKeyWrapper` (the vault key wrapped with the optional Passwords password: PBKDF2-HMAC-SHA256 600 000 rounds + AES-GCM), `VaultPasswordRules` (10 characters for a new one), `VaultPasswordAttempts` (wrong passwords have to wait) |
| Types/ | Persisted enums (`CBItemType`, `ClipboardCaptureMode`, `QuickLookMode`, `QuickLookTriggerKey`, `FormattedTextPreview`, `TimeUnit`), `ClipboardContent`, the ClipboardManager → CBViewModel handoff (text carries its `RichText`), and `RichText`: RTF / HTML bytes read from and written to the pasteboard, RTF joins and the formatting hash. HTML is never decoded (WebKit could load remote resources) |

### ViewModel/CBViewModel.swift

The `CBItem` data path. `items` holds the newest rows (30 at first, 100 per
scroll page, a refresh keeps the loaded depth); `favoriteItems` and the
counts are published too. Inserts go through `insertOrBump`, which finds
duplicates anywhere in the store. It also handles edits, favorites,
two-step deletes, cleanup (item cap and memory), the read-only queries used
by the Quick Picker and search, and opening items in other apps.
Categories: new items are classified in `insertOrBump`, which also stores
the source app; `reclassifyIfNeeded` rescans items whose
`classificationStamp` differs from the current rules (at launch and when a
regex rule changes; images also when "Find QR codes, faces and
transparency" is switched or `ImageClassifier.visualVersion` bumps) in
pages of 100; images go to
`ImageClassifier` four at a time on a utility thread through a throwaway
`ModelContext`, and a new image is left unstamped for that pass; `facetCounts(ofTypes:)` shares the
cached count scan; `searchItems(filter:types:limit:)` applies an
`ItemFilter`; `recognizeTextInAllImages` / `stopTextRecognition` queue or drop OCR for
older images (`pendingTextRecognitionCount` for the progress);
`clearSourceApps` forgets every source app; `rememberRecognizedText` keeps the
user's OCR result (⌥⏎, Extract Text) on the image.

### Helper/

| File | What |
| --- | --- |
| AppEnvironment | `isRunningUnitTests`; `isDemo`, `screenshotsDirectory` and `settingsDefaults` for demo mode (docs/DEMO_MODE.md) |
| DemoData | The made-up history, categories and settings of demo mode |
| ScreenshotTour | `--screenshots`: shows each screen in dark and light and waits for `scripts/screenshots.sh` to capture it |
| AppIconCache | App icons by bundle id for source-app badges |
| AppNotifications | Every `Notification.Name` the app posts |
| SettingsSearchIndex | Every setting the Settings search finds (page, heading, keywords, the `.settingsAnchor` id of its row), plus each hotkey action and category; `search` ranks title matches first |
| AlertSound | The system beep for a hotkey with nothing to do, unless "Play alert sounds" is off |
| ExternalOpener | Temp file + open in Preview / TextEdit / the default app |
| MainWindow | Find and bring forward the "Clipboard History" window |
| SettingsWindow | Recognizes the Settings windows; while one is open (or minimized) the app is regular (Dock, ⌘Tab) even with "Show Main Window" off. AppDelegate watches them and sends a Dock click to Settings. `open(at:)` opens Settings at a search-index entry's row (`SettingsManager.requestedSettingsEntry`) |
| NSColorPanel+Open | `isOpen` / `closeIfOpen()` for the shared Colors panel without creating it |
| PasteSimulator | ⌘V after a delay, or the missing-permission alert (PasteAccess) |
| PasteAccess | The app's one macOS permission: posting key events (`CGPreflightPostEventAccess` / `CGRequestPostEventAccess`), never the Accessibility API, except reading `AXIsProcessTrusted()` on 27.3+, where chosen apps ("Choose Apps") don't show in the event-posting check. Where macOS lists it (System & App Protection Override from 27.3, Accessibility before), the steps for both (also in Settings → Permissions, `PasteAccessSteps`), the alert, opening the list |
| TransientHotkey | A Carbon hotkey that lives only while something runs (Esc during type-out): no permission needed, and the key doesn't reach the target app |
| SyntheticKeyboard | Key events as a keyboard makes them, for PasteSimulator and TypePaster: modifiers as their own `flagsChanged` keys with device bits, a short hold per key, waiting for the shortcut's modifiers to be released. Remote desktops (Windows App) and web consoles need this. `releaseModifiers` first tells the target app every modifier is up: it saw the picker shortcut's ⌃⌥ go down, never up |
| PasteboardFileStore | Temp files behind file items on the pasteboard; `writeSecret` for Passwords files, in a folder of their own |
| PasteboardReadWatch | An image put on the pasteboard as a promise (PNG, TIFF); tells when another app read it, so a multi-paste writes the next image only then (`PasteSimulator.paste(readWatch:)`) |
| TextRecognizer | Vision OCR |

### View/

| Folder / file | What |
| --- | --- |
| ContentView | Main window: Recent / Favorites, whole-history search, `DetailedCardView` rows, `ClipboardHeader` |
| ZoomView/, Small/ActionsBottomButtonView | Detail pane: text/image/file preview, zoom, copy, edit, open, OCR, delete |
| Menu/ | MenuBarView (popover list of `SwipeableRow`s), MenuBarItemView, PauseTimerView |
| QuickPicker/ | QuickPickerView (keys, tabs, multi-select, paste / OCR / type-out, ⌘⌥⇧⏎ types out the current pasteboard), QPItemList, QPItemRow, QPSkippedCopyBanner (the notice above the newest items, on any history tab but Favs while nothing filters), QPShowInListButton (⌥S on the selected row of a filtered list: `showInList` drops the search and chips and selects the row in the whole list, loading the history down to it with `historyPosition(of:)`), QPItemEditorView + QPItemEditorModel (⌥E: title, favorite, favorite order, ⌥K Move to Passwords, Delete… / ⌃⌥⌫ with ⏎ to confirm; renders from a snapshot); Passwords hits above another tab's search results (`vaultSearchHits`, by label only, while unlocked), QPVaultPane + QPVaultRow (the Passwords tab: lock screen, masked rows, the eye), QPVaultFolderBar (the folder chips of the unlocked Passwords tab; a dragged row (`VaultEntryDrag`, its id only) dropped on a chip joins that folder), QPVaultFolderEditorView + QPVaultFolderEditorModel (⌥F edit the open folder, ⌥N new: name, icon, color, "new passwords go here" (on for the first folder), ⌥↑/⌥↓ place, Make First, ⌃⌥⌫ delete; entries stay; also behind Settings' VaultFolderSheet), QPVaultEditorView + QPVaultEditorModel (⌥E on an entry: rename, ⌥1…⌥9 / chips folders, ⌥↑/⌥↓ among the listed entries, ⌃⌥⌫ delete (⏎ confirms), ⌥R the eye), `QPTab` (raw values stored in `quickPickerTabOrder`, `ordered(_:)`, ⌃1…⌃9 row mapping `row(forPasteNumber:)` / `pasteNumber(forRow:)`), QPWindowKeyObserver (panel key state for the orange "lost focus" frame), QPCategoryBar + `QPCategoryChip.chips` (category chips of the active tab), QPQuickLookCoordinator (native Quick Look through temp files; a Passwords entry goes to an owner-only `Secret_<uuid>` folder deleted when its preview closes; Passwords previews pick their panel with `vaultPreviewMode` through `QuickPickerWindowManager.vaultPreviewPanel`, default Apple Quick Look), QPCustomPreviewPanel (own panel from a `QPPreviewContent` snapshot, also used over full-screen apps; nothing on disk; ⌥Space makes it 85 % of the screen, or Quick Look full screen) |
| Pins/ | PinContentView, PinChromeView (+ PinDragArea to move the pin), PinImageView, PinLiveText (VisionKit Live Text over an image pin: analyzed in memory on first hover, a bottom-right toggle; its overlay lets clicks through while off); all render from `PinViewState` |
| Settings/ | `SettingsGroup` headings with `SettingsSection` pages: General (General, Hotkeys, Permissions), Quick Picker (Quick Picker with QuickPickerTabOrderSection, Categories, Pins), Security (Passwords: PasswordsSettingsView + VaultPasswordSheet, PasswordFoldersSettingsSection (start folder, search every folder, default folder, the folder list; unlocks for it) + VaultFolderSheet, Excluded Apps), About. The sidebar's search field lists `SettingsSearchResults`; a pick scrolls the page (SettingsDetailContainer) to the row's `.settingsAnchor` and highlights it. Pages: Categories (CategoriesSettingsView, CategorySettingsRow, CategoryEditorView sheet, CategoryIconPicker), Pins, Excluded Apps (`@Query` is fine here), Permissions (AccessibilitySettingsView: login item, paste permission), About. AppPickerView is shared by Excluded Apps and app groups |
| Components/, Small/, Cells/ | Shared pieces: search bar, swipeable row, alerts, buttons, list cell, CategoryIconView, CategoryChipView |

## Cross-cutting

### Notifications (Helper/AppNotifications.swift)

| Name | Posted by | Observed by |
| --- | --- | --- |
| `.clipboardItemDeleted` | CBViewModel delete paths and cleanup; `object` is the item's `PersistentIdentifier`, `nil` for a wipe | PinManager (closes pins), ContentView (drops search results) |
| `.clearClipboardSelection` | CBViewModel, when the selected item is deleted | ContentView |
| `.selectClipboardItem` | `MainWindow.show(selecting:)` | ContentView |
| `.pinBehaviorSettingsChanged` | SettingsManager (full screen, shadow, corner radius) | PinWindowController |

QuickPickerWindowManager also observes `NSApplication.willResignActiveNotification`
to close the picker when another app takes over, except while the Touch ID
prompt is up (`VaultManager.isAuthenticating`) or the Colors panel of the
Passwords editor's color well is open (`keepsPickerOpen`). It observes
`NSWindow.willCloseNotification` to take key back when that panel closes,
and closes the panel when the picker or the editor closes.

### Persistent state

All under `~/Library/Application Support/StoneClipboarderTool/` (0700; inside the
app's container for sandboxed Debug builds).

| What | Where |
| --- | --- |
| Clipboard history | `ClipboardHistory.store`, blobs in `.ClipboardHistory_SUPPORT/` |
| Hotkeys, excluded apps, pins | `Settings.store`; one that couldn't be opened is kept as `Settings.store.damaged` (AppDelegate warns, and pauses capturing if exclusion was on). A damaged history is deleted |
| Passwords | `Vault/<uuid>.sctv`, sealed; `Vault/folders.sctv` (the folders and the default folder, sealed with the same key; only `vaultStartFolder` and `vaultSearchAllFolders` are in UserDefaults); `Vault/fingerprints` (one HMAC per entry); the keys in the login keychain (service `d3f0ld.StoneClipboarderTool.vault`, accounts `vault-key`, raw or password-wrapped, `vault-fingerprint-key` and `vault-password-hint`); never in UserDefaults |
| Settings | UserDefaults through SettingsManager; keys are the property names. `enableErrorFileLogging` is also read by ErrorLogger; `itemCategories` is a JSON array of `ItemCategory` (fields a newer version wrote are written back unless edited here) |
| Error log | `StoneClipboarder_errors.log` (+ `.old.log`) |

### Temp files

| Purpose | Location | Lifetime |
| --- | --- | --- |
| File items put on the pasteboard | `$TMPDIR/StoneClipboarderTool/Pasteboard/<uuid>/` | until the next file copy; at launch all but the one still on the pasteboard are removed |
| A pasted Passwords file | `$TMPDIR/StoneClipboarderTool/PasteboardSecrets/<uuid>/` (0700, file 0600) | until the clipboard holds something else, is cleared, Passwords locks or the app quits; any left over at launch |
| Open in Preview / TextEdit / default app | `$TMPDIR/StoneClipboarderTool/Open/<uuid>/` | 60 s; all removed at launch and quit |
| Quick Look previews | `Application Support/StoneClipboarderTool/Previews/Session_<uuid>/` | 10 min (timer, next preview or launch); all removed at quit |
| Quick Look of a Passwords entry | `…/Previews/Secret_<uuid>/` (0700, file 0600) | until the preview closes, the picker closes or the next entry shows; any left over at launch and quit |

### Timers

| Timer | Owner | Interval |
| --- | --- | --- |
| Clipboard poll | ClipboardManager | 0.5 s |
| End of a pause | ClipboardManager | the pause length |
| Memory cleanup | CBViewModel | `memoryCleanupInterval` minutes |
| Activation-policy re-checks | AppDelegate | 1, 3, 6, 10 and 20 s after launch |
| ⌘Q hold / double tap | AppDelegate | 1.0 s / 0.4 s |
| Pin save debounce | PinWindowController | 0.25 s |
| Pin image zoom commit / zoom badge fade | PinImageView | 0.3 s after the last zoom step / 1.4 s (2.5 s for the first-hover hint) |
| Vault expiry check | VaultManager | 30 s, while unlocked |
| Clear a pasted password | ClipboardManager | `vaultClipboardClearSeconds` (30 s) |
| Open-in-app temp copy | ExternalOpener | 60 s after writing |
| Quick Look preview copy sweep | QPQuickLookCoordinator | 10 min + 1 s after each preview |
| Paste permission status refresh | AccessibilitySettingsView | 2 s, while shown |

### Event monitors

| Monitor | Where | Installed |
| --- | --- | --- |
| ⌘Q down / up (local) | AppDelegate | app lifetime / while ⌘Q is held |
| Esc cancels type-out (TransientHotkey + local) | TypePaster | while typing |
| Click outside, Esc (global; both ignored while `keepsPickerOpen`); key re-routing (local) | QuickPickerWindowManager | while the picker is open |
| ⌘ / ⌃ held alone (flagsChanged: number hints), Tab, ⇧Tab (Tab only refocuses the search while it lost focus), ⌘1…⌘9 (tabs), ⌃1…⌃9 (paste that row; ⌃9 = last on Favs and Passwords), ⌥P, ⌥⏎, ⇧⏎, ⌥E, ⌥S (only while a search or chip filters the list), ⌥L, ⌥R and ⌃⌥⌫ (unlocked Passwords tab; ⌥ letters pass through while its password is typed), ⌥←/⌥→ and ⌥⇧←/⌥⇧→ (category chips, only while there are chips; folders on the unlocked Passwords tab), ⌥F / ⌥N / ⌥1…⌥9 (Passwords folders; ⌥1…⌥9 also in its ⌥E editor); in the ⌥E editors ⏎, Esc, ⌥F, ⌥K, ⌥R, ⌥↑/⌥↓, ⌃⌥⌫ (local; keys typed in the Colors panel pass through) | QuickPickerView `TabKeyInterceptor` | while the picker is open |
| Screen lock, screen saver (distributed); sleep, display sleep, session switch (workspace) | VaultManager | app lifetime |
| ⌘ held over click-through pins (global + local) | PinWindowController | while click-through is on |
| ⌘C / ⌘W in a pin (local; ⌘C copies a text selection first, else the whole pin) | PinContentView `CommandKeyHandler` | while the pin is in a window |
| Pinch, two-finger double-tap, ⌘+ / ⌘− / ⌘0 (local; ⌘-scroll via PinScrollView) | PinImageView | image pins |
| Shortcut recording (local) | HotkeySettingsView | while recording |
| Two-finger swipe (local) | SwipeableRow | while the row is in a window |

## Where to change…

- **A setting.** Property in SettingsManager (default read in `init`) →
  control in the matching Settings view, with `.settingsAnchor("page.name")`
  → an entry with that anchor in `SettingsSearchIndex` (title, heading,
  keywords) → the code that uses it, reading SettingsManager. Test it with
  `IsolatedDefaults`.
- **A Settings page.** `SettingsSection` case (group, title, subtitle,
  symbol; cases are in sidebar order) → `SettingsDetail` → its entries in
  `SettingsSearchIndex`.
- **A clipboard item type.** `CBItemType` case (symbol, color) →
  `ClipboardManager` capture and `copyItemToClipboard` → CBItem
  (`hasSameContent`, `ContentKey`, `matchesSearch`, `displayContent`,
  `thumbnail`) → rows (QPItemRow, BarNavigationCellView, MenuBarItemView)
  and the detail pane → `PinnedItemConfig` / `PinViewState` if pinnable.
- **A hotkey action.** `HotkeyAction` case (raw value, `displayName`,
  `defaultShortcut`, `index`) → the switch in
  `HotkeyManager.registerHotkey(_:for:)` → a row in HotkeySettingsView.
  Existing installs get the new row from `ensureMissingHotkeyConfigs`.
- **The Passwords vault.** Format in `VaultCrypto` (bump `version` and keep
  reading the old one), entry fields in `VaultPayload` (optional, so old
  files decode), behavior in `VaultManager`, keys in QuickPickerView's
  Passwords section and `TabKeyInterceptor`. Test with
  `InMemoryVaultKeyProvider`, a stub `VaultAuthenticator` and a scratch
  `VaultStore(root:)`.
- **A Quick Picker tab.** `QPTab` case (new raw value, `itemTypes`, title, count; stored orders get it at the end; the landing's hero demo in `docs/resources/motion.js` mirrors the tab row) →
  `QuickPickerView.reloadForActiveTab` → a CBViewModel query if the tab
  needs one.
- **A built-in category.** `ItemCategory.BuiltIn` case and an entry in
  `builtIns` (new installs and old ones get it via `merged(stored:)`) →
  detection in `ContentClassifier.classify` → bump
  `ContentClassifier.version` so stored items are rescanned →
  `CategorySettingsRow.builtInDescription`.
- **The landing screenshots.** Data in `DemoData`, screens in
  `ScreenshotTour` → `make screenshots` (`scripts/screenshots.sh`) →
  `docs/resources/index/sct-*.png` → the App Preview cards in
  `docs/index*.html`. See docs/DEMO_MODE.md.
- **A pin option.** Default in SettingsManager (`pin…`) → per-pin field in
  `PinnedItemConfig` → `PinViewState` → PinChromeView / PinWindowController →
  PinSettingsView.
- **A `@Model`.** Add it to the right `Schema` in `ModelContainerFactory`
  and hand that container's context to whoever uses it.
