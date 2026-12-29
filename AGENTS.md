# AGENTS.md

Rules and orientation for anyone — person or coding agent — changing this
repository. Where things live and how they connect:
[docs/CODEMAP.md](docs/CODEMAP.md). Manual checks:
[TESTING_GUIDE.md](TESTING_GUIDE.md).

## What this is

Stone Clipboarder Tool is a macOS 15+ clipboard history manager written in
SwiftUI and SwiftData. It watches the pasteboard and keeps the history on
the Mac. People reach it through the menu bar, a main window, global
hotkeys, a floating Quick Picker and floating pinned windows. Sparkle 2.11
(Swift Package) handles updates, Vision does on-device OCR, Carbon registers
global hotkeys and CGEvent posts the paste keystrokes.

## Iron rules

1. **On-device only.** No cloud sync, telemetry, analytics or network calls
   besides Sparkle's update feed. This is the product's promise and part of
   the shipped privacy policy. The `network.client` entitlement exists for
   Sparkle; keep it.
2. **Never log clipboard content.** The ErrorLogger file is plaintext. Log
   metadata only: item type, counts, error descriptions.
3. **Never commit Sparkle keys.** CI signs updates with the
   `SPARKLE_PRIVATE_KEY` secret.
4. **A new `@Model` goes into the right container's `Schema`** in
   `ModelContainerFactory` (StoneClipboarderToolApp.swift). `CBItem` lives in
   the clipboard container; `HotkeyConfig`, `ExcludedApp` and
   `PinnedItemConfig` live in the settings container. The wrong container
   fails at runtime (crash or silently empty fetches), not at compile time.
5. **Every SwiftData save rolls back on failure:**
   `do { try context.save() } catch { context.rollback(); ErrorLogger.shared.log(…) }`.
   A failed save that isn't rolled back poisons every later save.
6. **CBViewModel is the only data path for `CBItem`.** Views read its
   published `items` / `favoriteItems` and its queries (`historyPage`,
   `items(ofTypes:)`, `searchItems`, `existingItem(matching:)`,
   `itemTypeCounts()`). Mutations end with `fetchItems(reset: true)`. No
   `@Query` for `CBItem` and no fetches in views; `@Query` is fine for
   settings-container models in settings views.
7. **Deleting is two steps.** Post `.clipboardItemDeleted`, drop the item
   from every array a view renders, and only on the next main-queue turn
   delete it from the context (see `CBViewModel.deleteItem`). A view that
   still holds a deleted model crashes with "backing data was detached".
8. **Passwords stay sealed.** Vault content (`VaultPayload`) never becomes a
   `CBItem`, never goes through CBViewModel, pins, Quick Look, OCR,
   categories, the log or any file except its sealed `Vault/<uuid>.sctv`
   (folder names: the sealed `Vault/folders.sctv`, never UserDefaults),
   the pasteboard temp file of a pasted file entry and the `Secret_` Quick
   Look copy that lives only while its preview is open (`Vault/fingerprints`
   holds only keyed HMACs). The vault is not
   SwiftData on purpose: `ModelContainerFactory` deletes a store it can't
   open. Its key lives only in the Keychain (`KeychainVaultKeyProvider`),
   wrapped when the user sets a Passwords password (its hint is a Keychain
   item too, never UserDefaults); nothing can recover a
   forgotten one, so never add a "reset" that claims to;
   tests and demo mode use `InMemoryVaultKeyProvider` and a scratch folder.
   History cleanup, Delete All and the corrupt-store recovery
   (`ModelContainerFactory.recoveryFiles`) never touch `Vault/`.
   A locked vault answers nothing about its content by default
   (`vaultCopyDetection` = while unlocked); a lock always wins over an
   unlock in flight (`lockGeneration`); a key is never created while
   entry files or `folders.sctv` exist.
   A lock and a quit also take a pasted entry off the pasteboard
   (`ClipboardManager.clearSecret`), and the next launch clears what a
   crash left (`clearLeftovers`).
9. **Pins render from snapshots.** Never read `PinnedItemConfig`'s
   external-storage fields in a SwiftUI body; `PinViewState` copies them
   once.

## Build and test

Prefer the XcodeBuildMCP tools when they are connected (`build_macos` to
compile, `test_macos` to test). Otherwise:

```bash
xcodebuild -project StoneClipboarderTool.xcodeproj -scheme StoneClipboarderTool \
  -configuration Debug -destination "platform=macOS" build

xcodebuild test -project StoneClipboarderTool.xcodeproj -scheme StoneClipboarderTool \
  -destination "platform=macOS"

# a single class or test
xcodebuild test -project StoneClipboarderTool.xcodeproj -scheme StoneClipboarderTool \
  -destination "platform=macOS" -only-testing:StoneClipboarderToolTests/CBViewModelListTests
```

- Local test builds: `make run` builds Release with Xcode signing into the
  default DerivedData and swaps the running app for it (sandboxed data);
  `make install` builds like CI into /Applications (the release's data).
  Both quit the running app. See `scripts/local-build.sh`.
- Demo and landing screenshots: `make demo` opens the app with made-up
  data (`--demo`), `make screenshots` re-renders the App Preview images
  (`docs/resources/index/sct-*.png`) from the running demo and needs
  Screen Recording for the terminal. Both run next to the installed app.
  Never put real clipboard history on the site. See
  [docs/DEMO_MODE.md](docs/DEMO_MODE.md).
- Building needs Xcode 26: the app icon is an Icon Composer file and some
  views use macOS 26 APIs behind `#available`.
- Don't quit or relaunch a running copy of the app without asking its
  owner.
- Tests run inside the app (TEST_HOST). `AppEnvironment.isRunningUnitTests`
  keeps that host inert: in-memory stores, no clipboard monitoring,
  hotkeys, menu bar item, pins or Sparkle. In tests, create your own
  in-memory `ModelContainer`, use `IsolatedDefaults` with
  `SettingsManager(defaults:)`, and pass a scratch `root` to
  `PasteboardFileStore`. Never write `UserDefaults.standard` or real
  Application Support / temp folders: an unsigned test run is unsandboxed
  and would change the installed app's data.
- Unit tests cover models and enums, `HotkeyShortcut`, the capture rules,
  CBViewModel (list paging, deduplication, queries, cleanup, categories),
  the content classifier and category filters, pin linking, settings and
  the type-out key tables, text formatting (`RichText`, ClipboardManager on
  a private pasteboard, its dedup), and the Passwords vault (format, store, lock
  policy, VaultManager with a stub authenticator). Clipboard, windows, hotkeys and
  synthetic key events are checked by hand with TESTING_GUIDE.md.

## Architecture in one screen

- `StoneClipboarderToolApp` creates the shared objects as `@StateObject`s
  and hands them to `AppDelegate` while SwiftUI evaluates `App.body`.
  `AppDelegate.performSetup()` runs once, wires everything with `set*`
  calls and starts it. That is the single wiring point: no singletons
  besides `ErrorLogger`.
- Views receive four shared objects through `.environmentObject`:
  `CBViewModel`, `SettingsManager`, `HotkeyManager`, `PinManager`; the
  Settings windows also get `VaultManager`.
- Two SwiftData containers: clipboard history (high churn, reset if the
  store is corrupt) and settings (must survive). Passwords are a third
  store outside SwiftData: one AES-GCM sealed file per entry.
- The Dock icon follows "Show Main Window", and shows while a Settings
  window is open (`SettingsWindow.activationPolicy`), so Settings behind
  another app can be found again. `applicationDidFinishLaunching`
  re-applies the activation policy and `startGuardingActivationPolicy`
  undoes late LaunchServices resets during login-item launches. Keep both,
  or the Dock icon comes back after a restart.

## Conventions

- **Concurrency.** Everything UI-facing is `@MainActor`: CBViewModel, every
  manager, AppDelegate, helpers that touch AppKit. SwiftData's
  `mainContext` is main-thread only. Timers on the main run loop enter with
  `MainActor.assumeIsolated`; background work returns with
  `Task { @MainActor in }` or by awaiting a main-actor method. Timers and
  event monitors owned by `@MainActor` classes are `nonisolated(unsafe)` so
  `deinit` can release them.
- **Settings.** Add `@Published var foo: T { didSet { defaults.set(…) } }` to
  `SettingsManager` and read the default in `init`, always through the
  injected `defaults`. Every control in Settings gets `.settingsAnchor(…)`
  and an entry in `SettingsSearchIndex`, so the Settings search finds it. No `@AppStorage` for app settings: the managers
  observe `SettingsManager` and wouldn't see the change.
- **Persisted enums** (`Model/Types/`) have raw `String` values and a
  `displayName`. Never rename or reorder a shipped raw value.
- **Hotkeys.** Shortcut strings (`HotkeyConfig.shortcutKeys`) go through
  `HotkeyShortcut`, the one key table shared by recording and registration.
- **Permissions.** The app asks macOS for one thing: posting key events
  (`PasteAccess`, `CGRequestPostEventAccess`). Don't call the Accessibility
  API (`AXIsProcessTrustedWithOptions`, `AXUIElement`), which puts the app
  under "control your entire Mac". The one exception is
  `AXIsProcessTrusted()` in `PasteAccess.isGranted`: it never prompts, and
  on macOS 27.3+ it alone tells that the user allowed only chosen apps
  (`CGPreflightPostEventAccess` says no then). A key needed while another app is in
  front goes through a Carbon hotkey (`TransientHotkey`). Esc in the Quick
  Picker and ⌘ over click-through pins still use global key monitors, which
  macOS feeds only once the app is allowed to paste.
- **What may be captured.** Every path that reads the pasteboard for the
  history asks `ClipboardManager.mayCapture` about its types first, reads
  under the same lock, and drops the data if `changeCount` moved
  meanwhile. Concealed copies are saved only with `saveConfidentialCopies`
  (off by default), copies from Passwords (`ownSecretType`) never. App
  exclusion fails closed: a list that can't be read means nothing is saved.
- **Logging.** `ErrorLogger.shared.log(_:category:error:)` for errors
  (unified log, plus the file when enabled) and `.debug(_:category:)` for
  diagnostics. No `print`.
- **Views.** One `struct Foo: View` per file in its feature folder under
  `View/`; no `func makeFoo() -> some View` helpers for standalone views.
  Shared pieces go in `View/Components` or `View/Small`, non-view helpers
  in `Helper/`.
- **Notifications.** Names live in `Helper/AppNotifications.swift`.
- **Temp files.** Files put on the pasteboard go through
  `PasteboardFileStore`, "open in another app" through `ExternalOpener`,
  previews through `QPQuickLookCoordinator`. Don't write clipboard content
  anywhere else.
- **Text formatting.** RTF / HTML ride along with the plain text, which
  stays the item's identity. Never decode HTML (`NSAttributedString(html:)`
  goes through WebKit and can load remote resources). Type-out and
  Passwords are always plain text. Tests write a private
  `NSPasteboard(name:)`, never `.general`.
- **Pasteboard and threads.** NSPasteboard isn't thread-safe. Every write
  the app makes goes through `ClipboardManager.write(to:)` (also writes
  the monitor should capture, like OCR text), and a read off the main
  thread runs inside `ClipboardManager.withPasteboardLock`. The app's own
  write is read on the main thread (`holdsOwnWrite`): its data may be a
  promise only the main thread answers.
- **The 0.5 s poll.** `ClipboardManager.checkClipboard()` must stay cheap
  until `changeCount` changes. Decode images, run OCR or read files only
  after a confirmed change, and read large files off the main thread.

## Repo traps

- `.gitignore` ignores root-level `test*` (anchored on purpose: macOS
  clones compare case-insensitively). `*.xcscheme` is ignored, so CI builds
  with xcodebuild's generated scheme.
- `CLAUDE.md`, `CLAUDE.local.md`, `GEMINI.md`, `*hint-note.md` and
  `buildServer.json` are gitignored local notes. Rules everyone needs go
  here.
- **Sandbox differs between builds.** Debug builds signed by Xcode apply
  the entitlements: sandboxed, data under
  `~/Library/Containers/d3f0ld.StoneClipboarderTool/`. Release builds are
  compiled unsigned in CI and signed ad hoc by `scripts/sign-adhoc.sh`
  (also `make install`): hardened runtime, one entitlement
  (`Release.entitlements`, so Sparkle.framework loads), not
  sandboxed, data in `~/Library/Application Support/StoneClipboarderTool/`.
  Changing signing or entitlements moves user data and needs a migration
  plan.
- **Categories.** Definitions are `ItemCategory` values in UserDefaults
  (`SettingsManager.itemCategories`), not a `@Model`. Built-in ids and
  regex/app-group UUIDs are written into `CBItem.categoryKeys`: never
  rename them. Detection results are stored, not computed per render;
  change `ContentClassifier` → bump `ContentClassifier.version` (the visual
  pass: `ImageClassifier.visualVersion`), and the launch-time
  `reclassifyIfNeeded` rescans. Toggling, icons and colors
  must not change the stamp. `ImageClassifier` (Vision) is slow: only the
  background pass calls it, off the main thread, reading image bytes
  through its own `ModelContext`. OCR runs once per image (new images by
  default, older ones only when the user asks); rescans reuse
  `recognizedText`.
- Favorites have had no drag-to-reorder UI since Dec 2025. A new favorite
  goes last; the Quick Picker's ⌥E editor moves one (`CBViewModel.moveFavorite`
  renumbers `orderIndex` 0…n-1). ⌃⇧1…0 follow that order.

## Releasing

A new Sparkle version goes into the project, `Package.resolved` and
`release.yml` (`SPARKLE_VERSION`, `SPARKLE_SHA256`) together. Actions in the
workflows are pinned to commits; Dependabot moves them.

1. Bump `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in both build
   configurations of `project.pbxproj`.
2. Write the release bullets once, as `<li>` lines inside a `<new>…</new>`
   block right after `</language>` in `docs/appcast.xml` (template:
   `docs/next_appcast.md`). Mirror them in README's "New in Version" block
   (latest release only) and a new top card in `docs/version-history.html`.
3. Merge, then push the tag `vX.Y.Z`. `.github/workflows/release.yml`
   builds, signs, publishes the GitHub release, turns the `<new>` block into
   the appcast item and updates the Homebrew tap. It refuses a tag that
   differs from `MARKETING_VERSION` or isn't on `main`, or a build number that isn't above the
   newest one in the appcast.
