# Stone Clipboarder Tool

<div align="leading">

[![CodeQL](https://github.com/foxfollow/Stone-Clipboarder-Tool/actions/workflows/codeql.yml/badge.svg)](https://github.com/foxfollow/Stone-Clipboarder-Tool/actions/workflows/codeql.yml)
[![Quality Gate Status](https://sonarcloud.io/api/project_badges/measure?project=foxfollow_Stone-Clipboarder-Tool&metric=alert_status)](https://sonarcloud.io/summary/new_code?id=foxfollow_Stone-Clipboarder-Tool)

![from macOS 15](https://img.shields.io/badge/macOS-15.0+-blue.svg) <br>
![database](https://img.shields.io/badge/local%20DB-SwiftData-blue)

</div>

<div align="center">

<img src="docs/resources/index/StoneClipboarderIcon2-iOS-Default-1024x1024@1x.png" width="128" height="128">

</div>

**Never lose anything you copy again.** Stone Clipboarder Tool is a free, open-source clipboard manager for macOS that automatically saves your entire copy-paste history. Access previously copied text and images instantly with global hotkeys, a Spotlight-like Quick Picker, or menu bar—all while keeping your data 100% private and stored locally on your device.

## Links

- **Live Preview**: [Visit site on GitHub Pages](https://foxfollow.github.io/Stone-Clipboarder-Tool/)
- **Latest Release**: [Download from GitHub](https://github.com/foxfollow/Stone-Clipboarder-Tool/releases/latest)
- **Installation Guide**: [Step-by-step installation instructions](https://foxfollow.github.io/Stone-Clipboarder-Tool/installation)


## Installation

### Homebrew (macOS)
```bash
brew tap foxfollow/stone
brew trust foxfollow/stone
brew install stone-clipboarder-tool
```

Newer Homebrew refuses to load casks from untrusted third-party taps (`Refusing to load cask ... from untrusted tap`), so `brew trust` is needed once after tapping. The app will be automatically configured to run without security warnings.

[Homebrew tap](https://github.com/foxfollow/homebrew-stone)

### Manual Download
Download the latest `.zip` from [Releases](https://github.com/foxfollow/Stone-Clipboarder-Tool/releases)

If macOS blocks the app on first launch (common for non-App Store apps):
```bash
xattr -d com.apple.quarantine /Applications/StoneClipboarderTool.app
```
*See the [Installation Guide](https://foxfollow.github.io/Stone-Clipboarder-Tool/installation) for detailed steps.*

## Features

### 🆕 New in Version 1.11.3
- **🪟 Save Clipboard to History**: ⌃⌥M saves what is on the clipboard to the history: text or a picture copied on your iPhone (Universal Clipboard), also while capture is paused. Switch it off or change it in Settings → Hotkeys
- **✨ Reorder Categories**: The arrows on a category (or right-click) move it within its section in Settings → Categories, and the Quick Picker's chips follow that order
- **✨ Your Own Regex for Built-ins**: Link, Email, Phone, Address, Date, Code, JSON and Path can use your own regular expression instead of the built-in detection. Restore Default, in the editor or on right-click, brings back one category at a time
- **✨ Alert Sounds Setting**: "Play alert sounds" in Settings → General silences the beep when a hotkey has nothing to do
- **🛠️ Safari's Copy Image**: Copy Image in Safari is saved to the history: it was skipped when only text is captured (the default)
- **🛠️ Several Images in a Row**: Pasting several images at once (into Claude Code, for example) no longer pastes one image twice: each waits until the app has taken the previous one
- **🐛 Crash Fix**: A rare crash when the clipboard changed while the formatting of a copy was being read
- **🛠️ Paste with Settings Open**: With Settings open behind another app, the Quick Picker pastes into that app instead of Settings
- **⌨️ Settings in the Dock**: While Settings are open, the app shows in the Dock and ⌘Tab, also with "Show Main Window" off, so Settings behind another app are easy to bring back. Settings you open or click while the Quick Picker is up stay in front

**📖 [See the full changelog →](https://foxfollow.github.io/Stone-Clipboarder-Tool/version-history.html)**

### Core Features
- **Automatic Clipboard Monitoring**: Captures everything you copy while the app is running
- **Clipboard Capture Modes**: Choose to capture only text, only images, or both (useful for Microsoft Word text-only paste)
- **Keep Text Formatting**: Bold, fonts, colors and links copied from Pages, Notes, Mail or a browser are saved and pasted back (on by default; off pastes plain text). ⇧Return in the Quick Picker pastes plain text, or the other way round if you prefer
- **OCR Text Recognition**: Extract text from images using Apple Vision framework (Added in v1.2.0)
- **Says What It Skipped**: When the last copy wasn't saved, too large (you set the limit, 10 to 500 MB) or a password marked as confidential, the Quick Picker says so and leads to the setting
- **Combined Clipboard Items**: Save text and image as a single item (BETA - Added in v1.2.0)
- **Global Hotkeys**: System-wide keyboard shortcuts for instant clipboard access (⌃⌥1-0, ⌃⇧1-0, ⌃⌥L locks Passwords, ⌃⌥M saves the clipboard, e.g. a copy from your iPhone)
- **Quick Picker Window**: Spotlight-like floating panel (⌃⌥Space) for fast item selection; ⌘1…⌘6 switch tabs, in an order you choose
- **Passwords**: ⌥E then ⌥K moves an item (text, image, file) into an encrypted vault on your Mac (AES-256, key in your Keychain) and out of the history. Unlocks with Touch ID or an optional password of its own, locks with the screen, on sleep, when idle or with ⌃⌥L; pasting clears the clipboard after 30 seconds. Sort them into your own encrypted folders, one password in as many as you like: ⌥←/⌥→ switch, ⌥1…⌥9 or drag-and-drop file a password, new ones go into the folder you pick (Settings → Passwords → Folders). Extra local storage, not a replacement for your password manager: it is never synced or backed up
- **Favorites System**: Keep frequently-used items; favorites are never auto-deleted. Reorder them with ⌥E in the Quick Picker
- **Show in List**: Found it with the search? ⌥S in the Quick Picker drops the search and shows the item among what was copied around it
- **Item Titles**: Name any item (⌥E in the Quick Picker) so items that start the same way are easy to tell apart
- **Categories**: The Quick Picker sorts items into chips: links, emails, phone numbers, addresses, dates, code, JSON, file paths, languages, text/QR codes/faces/transparency in images (Apple Vision, and the text in images is searchable), your own regex rules and groups of source apps. ⌥←/⌥→ switch chips (⇧ for several); `is:link`, `app:Safari` and `lang:uk` work in the search field. Icons, colors, order, on/off and your own regex for the built-ins in Settings → Categories; detection runs on your Mac
- **Pinned Windows**: Pin any item to the screen as a floating, always-on-top window (⌃⌥P pins the latest item)
- **Type-Out Paste**: ⌘⇧Return in the Quick Picker types text key by key, for fields and remote desktops that block pasting
- **Menu Bar Integration**: Quick access to your most recent items (5–50, configurable) from the menu bar
- **Native Settings**: Access settings through macOS app menu (⌘,) or menu bar; pages grouped under General, Quick Picker, Security and About, with a search that finds any setting
- **Persistent Storage**: Uses SwiftData to store clipboard history locally; Passwords are separate AES-GCM sealed files that history cleanup never touches
- **Easy Access**: Browse and search your clipboard history in a clean interface
- **Quick Copy**: Click any item to copy it back to your clipboard
- **Smart Timestamp Update**: Reused items move to the top with updated timestamp
- **Smart Deduplication**: Copying something that's already in your history moves it to the top instead of saving it twice
- **Bulk Operations**: Delete all clipboard history with confirmation dialog
- **Flexible UI Options**: Show/hide main window and menu bar independently

## How It Works

1. **Start the app** - Clipboard monitoring begins automatically
2. **Copy anything** - Text copied to your clipboard is automatically saved
3. **Browse history** - View all your clipboard items in chronological order
4. **Reuse content** - Click any item to copy it back to your clipboard
5. **Manage items** - Delete unwanted items using the edit mode

## Interface

### App Screenshots

<table>
  <tr>
    <td align="center">
      <img src="docs/resources/index/sct-dark-basicwindow.png" width="250" alt="Main Window"><br>
      <sub><b>Main Window</b><br>Clipboard history with preview</sub>
    </td>
    <td align="center">
      <img src="docs/resources/index/sct-dark-quickpicker.png" width="250" alt="Quick Picker"><br>
      <sub><b>Quick Picker</b><br>Spotlight-like access (⌃⌥Space)</sub>
    </td>
    <td align="center">
      <img src="docs/resources/index/sct-dark-passwords.png" width="250" alt="Passwords"><br>
      <sub><b>Passwords</b><br>Encrypted, unlocked with Touch ID</sub>
    </td>
    <td align="center">
      <img src="docs/resources/index/sct-dark-menubar.png" width="250" alt="Menu Bar"><br>
      <sub><b>Menu Bar</b><br>Quick access to recent items</sub>
    </td>
  </tr>
</table>

### Main Window
- **Left Panel**: List of all clipboard items with preview and timestamp
- **Right Panel**: Detailed view of selected item with copy/delete actions
- **Toolbar**: Settings, edit mode toggle, and manual add button
- **Status Indicator**: Green dot shows clipboard monitoring is active

### Menu Bar
- **Quick Access**: Shows last 10 clipboard items
- **One-Click Copy**: Click any item to copy and move it to the top
- **Settings Menu**: Toggle main window and menu bar visibility
- **Direct Actions**: Show main window or quit from menu bar

## Usage Tips

- Items are automatically saved when you copy text from any application
- The most recent items appear at the top
- Use the search bar to quickly find specific clipboard items
- Use the monospaced font preview to quickly identify content
- Delete unwanted items by enabling edit mode
- The app continues monitoring clipboard changes while it's running
- Exclude sensitive apps like password managers in Settings > Excluded Apps (v1.3.0+)
- Filter the Quick Picker by what an item is or where it came from: pick a chip (⌥←/⌥→) or type `is:code`, `app:Telegram`, `lang:en` in the search field
- Pause monitoring temporarily when working with sensitive data (v1.3.0+)

## What is protected, and how

- **On your Mac only.** No account, sync or analytics; the app goes online only to check for its own updates.
- **Copies marked as confidential aren't saved**, unless you turn that on in Settings → Excluded Apps. Password managers mark what they copy (`org.nspasteboard.ConcealedType`); the app skips it, and what is marked as temporary. The mark is voluntary, so also exclude such apps: exclusion goes by the app in front, and can't recognize one that copies from the background.
- **The history isn't encrypted by the app.** It is a database only your user account can open. FileVault protects it while the Mac is off or locked out; other programs running as you can read it. Deleting an item, or moving it to Passwords, removes it from the history but doesn't wipe the disk or your backups.
- **Passwords are encrypted** (AES-256), with the key in your Keychain. By default Touch ID is asked by the app before it uses the key; the key itself isn't bound to your fingerprint. With "Require a Password" the key is also encrypted with your password, which nothing but the password opens: choose that for stronger protection.
- **A pasted password** leaves the clipboard after 30 seconds (your choice), and always when Passwords locks or the app quits. Until then any program can read the clipboard.
- **Releases** aren't signed with a paid Apple certificate or sandboxed. They use Apple's hardened runtime, and every update must carry the developer's signature.

## Requirements

- macOS 15.0+
- Xcode 26+ (for building from source: the project uses an Icon Composer app icon and macOS 26 APIs behind availability checks)

## Paste permission

The app asks macOS for one thing: to send ⌘V (or type the text) to the app you paste into. History, hotkeys and copying work without it: press ⌘V yourself. Settings → Permissions shows the status and these steps.

**macOS 27.3 and later**

1. Open System Settings → Privacy & Security → System & App Protection Override
2. Click **+** and pick StoneClipboarder under *Recently Requested*, or *Choose App…* → Applications
3. Click **Choose Apps**, add the apps you paste into and set each to **Always** (with *Ask First* macOS may drop the paste without asking). Pasting into an app that isn't on the list does nothing; add it later with ⓘ

To paste into every app without a list, click **Override System Protections** instead and confirm the warnings. That is the wider access: macOS then lets the app control the whole Mac.

**Earlier versions**: turn on StoneClipboarder in System Settings → Privacy & Security → Accessibility.

Already listed, but pasting stopped after an update? Remove the app with **−** and add it again.

## Building

1. Open `StoneClipboarderTool.xcodeproj` in Xcode
2. Build and run the project
3. Allow pasting when asked, see [Paste permission](#paste-permission)

The app uses SwiftUI and SwiftData for a modern, native macOS experience.

Unit tests run inside the app but against in-memory stores and throwaway settings, so they never touch your real history:

```bash
xcodebuild test -project StoneClipboarderTool.xcodeproj -scheme StoneClipboarderTool -destination "platform=macOS"
```

`make demo` opens the app with a made-up history (it runs next to your installed copy and never touches your data); `make screenshots` re-renders the landing page screenshots from it. See [docs/DEMO_MODE.md](docs/DEMO_MODE.md).

Manual checks per feature are in [TESTING_GUIDE.md](TESTING_GUIDE.md); contributor and agent notes are in [AGENTS.md](AGENTS.md) and [docs/CODEMAP.md](docs/CODEMAP.md).

## Version History

[View Full Version History](https://foxfollow.github.io/Stone-Clipboarder-Tool/version-history.html)

## License
The MIT License (MIT)

Copyright © 2025 Heorhii Savoiskyi d3f0ld@proton.me