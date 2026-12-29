# Manual Testing Guide

Unit tests cover models, settings and the view model's data path
(`xcodebuild test …`, see the README). Everything that needs the real
clipboard, windows, global hotkeys or synthetic key events is checked by
hand with this list.

## Before you start

1. Build and run the app. A Debug build signed by Xcode runs sandboxed and
   keeps its own data; an unsigned build shares the installed app's history.
2. Allow pasting: Settings → Permissions → Allow Pasting. macOS 27.3 and
   later list it under Privacy & Security → System & App Protection
   Override, earlier versions under Accessibility. Without it hotkeys
   still copy, but pasting (⌘V and type-out) shows an alert with the steps
   instead. On 27.3+ try both ways, since they answer differently:
   - Choose Apps with TextEdit set to Always: Settings → Permissions says
     Granted, ⏎ and ⌘⇧⏎ reach TextEdit; in an app that isn't chosen
     nothing arrives, and ⌘V by hand pastes the item.
   - Override System Protections: pasting works everywhere.
   Allow Pasting… and Choose Apps in System Settings… open that list.
3. Have some text, an image (a screenshot copied with ⌃⇧⌘4) and a file
   (copy one in Finder) ready.

## Capture

- [ ] Copied text appears at the top of Recent within a second.
- [ ] A copied screenshot appears as an image with a thumbnail.
- [ ] A file copied in Finder appears as a file item (not as its path).
- [ ] A folder or a file over 100 MB copied in Finder is skipped, and the
      app stays responsive while it's checked.
- [ ] Capture modes (Settings → General): with Word-style content (text +
      picture), "Text Only" saves the text, "Image Only" the image, "Both"
      two items, "Both as One" one combined item.
- [ ] Re-copying something already in the history, even an old item far
      down the list, moves that item to the top instead of adding a second
      one.
- [ ] Keep text formatting (Settings → General, on by default): copy
      bold / italic / colored text from TextEdit, Pages, Notes, Safari and
      Chrome. The row shows the "textformat" badge; ⏎ in the Quick Picker
      pastes it formatted into TextEdit (rich), Pages, Notes, Mail and a
      web editor, and as plain text into Terminal. ⇧⏎ pastes plain text
      (also with the cursor in the search field);
      "Return pastes plain text" (Settings → Quick Picker) swaps them.
      "Formatted text previews as" Plain text: Quick Look, the custom
      preview and Quick Look's "Open with" get .txt.
      Hotkeys and the menu bar paste formatted. Switched off: no badge,
      every paste is plain.
- [ ] The same text copied again with other formatting updates the item
      (the latest wins, a plain copy drops it); with "Keep each formatting
      as its own item" each formatting is a separate item.
- [ ] Formatted text: the detail pane, the custom preview and Quick Look
      show the formatting (readable in Dark Mode); Open in TextEdit and
      Save to File give an .rtf. Editing the text warns and saves plain
      text. A pin of it copies formatted until its text is edited. Moving
      it to Passwords keeps only the text.
- [ ] Pause (menu bar → pause timer): nothing is captured until it ends or
      you resume; the menu bar icon changes while paused.
- [ ] Excluded apps (Settings → Excluded Apps): nothing copied in an
      excluded app is saved, also when you switch to another app right
      after ⌘C.
- [ ] Copy a password in a password manager (or the Passwords app): it isn't
      saved, with exclusion off too. With "Save copies marked as
      confidential" (Settings → Excluded Apps, off by default) it is; a
      password pasted from the app's own Passwords tab never is.
- [ ] After that copy, and after copying a file over "Largest copy to save"
      (Settings → General, 100 MB by default), the Quick Picker shows an
      orange notice above the first item with the reason. It isn't there
      while searching, on Favs or Passwords, and goes once something else is
      saved. "Change in Settings…" closes the picker and opens Settings at
      the row, lit up, also with the main window open or hidden; "Don't Show
      Again" turns off "Say when the last copy wasn't saved"; ✕ closes it.
      The arrows and ⏎ ignore it.

## Main window

- [ ] Recent and Favorites tabs; the heart toggles a favorite.
- [ ] Scroll far down, copy something new in another app: the list keeps
      its length and the new item shows on top.
- [ ] Search finds items that were never scrolled into view.
- [ ] While searching, deleting a result deletes that result (not another
      item).
- [ ] Detail pane: copy, edit text, "Open in Preview" for images and image
      files, "Extract Text" (OCR) adds a text item.
- [ ] Settings → General → "Show Main Window" off: the window hides and
      the Dock icon goes away; menu bar → "Show Main Window" brings both
      back. Quit and relaunch with it off (also as a login item): no Dock
      icon.

## Global hotkeys

Defaults: ⌃⌥1…0 last items, ⌃⇧1…0 favorites (in Favorites order: as
favorited, or as moved with ⌥E), ⌃⌥Space Quick Picker, ⌃⌥P pin the latest item, ⌃⌥⇧P dismiss
all pins, ⌃⌥M save the clipboard to the history.

- [ ] ⌃⌥M after copying text and a photo on an iPhone (Universal
      Clipboard): macOS shows "Pasting from …", the app stays responsive,
      and the item lands on top of the history without a source-app icon.
      Also works while capture is paused and in an excluded app; an
      already saved item moves to the top. A password copied from a
      password manager or from Passwords isn't saved (beep). Switched off
      in Settings → Hotkeys → Clipboard: ⌃⌥M does nothing.
- [ ] Settings → General → "Play alert sounds" off: ⌃⌥M on an empty
      clipboard and ⌘⌥⇧⏎ without text stay silent; on: both beep.

- [ ] Each hotkey pastes into TextEdit, Notes and a browser field, and the
      pasted item moves to the top. Pasting an image by hotkey doesn't add
      a duplicate image.
- [ ] Settings → Hotkeys: record new shortcuts, including Return, arrows,
      F-keys and punctuation (⌃⌥-); they work after recording and after a
      relaunch.
- [ ] System shortcuts (⌘C, ⇧⌘Z, ⌘Space…) are refused while recording.
- [ ] Recording a shortcut used by another action clears it there.
- [ ] "Enable Global Hotkeys" off: none fire.

## Quick Picker (⌃⌥Space)

- [ ] Opens centered on first use, then where you left it (until relaunch);
      also over a full-screen app without switching Spaces.
- [ ] ↑/↓ select, ⏎ pastes into the previous app, Esc closes, clicking
      outside closes. On Favs and Passwords the list goes round: ↑ on the
      first row jumps to the last, ↓ on the last to the first.
- [ ] Holding ⌘ alone fades in ⌘1…⌘9 over the tab pills, holding ⌃ alone
      fades in ⌃1…⌃9 on the rows (after ~0.15 s; a quick ⌘⇧⏎ or ⌃⌥⌫
      doesn't flash them); releasing hides them.
- [ ] ⌃1…⌃9 paste that row at once; on
      Favs and Passwords ⌃9 pastes the last row. Also on a Ukrainian
      layout; ⌃⇧1…0 still paste favorites globally.
- [ ] When typing stops reaching the search (focus moved, the panel lost
      key), an orange frame and hint appear after a moment; ⇥ (without
      switching tabs) or a click brings the cursor back and clears it. No
      flash on tab switches, Quick Look, the ⌥E editors or Touch ID.
- [ ] Tab / ⇧Tab cycle All, Favs, Text, Images, Files, Passwords; counts
      are right (Passwords shows no count while locked). No pill is cut
      off; with six tabs they get tighter and an inactive Passwords pill
      shows only its lock.
- [ ] ⌘1…⌘6 jump to the tabs (also on a Ukrainian layout); tooltips name
      the shortcut. Settings → Quick Picker → Tabs: moving a tab changes the
      pills, ⌘ numbers, Tab cycling and the tab the picker opens on; Reset
      Order restores it.
- [ ] Scrolling All keeps loading past 150 items.
- [ ] Search finds old items; switching tabs keeps the search.
- [ ] ⇧↑/⇧↓ multi-select: ⏎ pastes texts joined by newlines (and doesn't
      save the joined text as a new item); mixed items paste one by one.
      Three or more different images into Claude Code (⌘V in the
      terminal), Slack and TextEdit: each image arrives once, in order,
      none twice. An app that takes no images just slows the run (≤3 s
      per image).
- [ ] With Settings open behind another app, ⏎ in the picker pastes into
      that app, not into Settings. Opened from inside Settings, it pastes
      into Settings (its search field). Settings behind another app, then
      ⌃⌥Space, ⌘, (or a click on Settings): Settings stay in front.
- [ ] "Show Main Window" off: opening Settings puts the icon in the Dock
      and ⌘Tab; ⌘Tab and a Dock click bring Settings back (also when
      minimized), without opening the main window; closing Settings
      removes the icon. Still right after a restart (login item).
- [ ] ⌥⏎ on an image pastes its recognized text (OCR).
- [ ] ⌘⇧⏎ types text out key by key; Esc stops it and doesn't reach the
      target app (a dialog there stays open), also in the middle of a long
      run of capitals or !@#, while ⇧ is held for them. Try a terminal, a
      remote desktop, a vSphere web console in Safari and in Chrome, and a
      Ukrainian keyboard layout: Latin letters, capitals and !@# arrive
      correctly. The typed item moves to the top of the history, but the
      pasteboard keeps what it had.
- [ ] vSphere web console in Safari: open the picker with its shortcut
      over the console, type out with ⌘⇧⏎, then type by hand: both reach
      the console (the shortcut's ⌃⌥ isn't left held there).
- [ ] Pasting into a Windows remote desktop (Windows App): ⏎ in the
      Quick Picker, ⌃⌥1 and ⌃⇧1 paste the text in Windows, not a "v".
      Also when the hotkey's keys are released slowly.
- [ ] ⌘⌥⇧⏎ types out the text on the clipboard now (e.g. copied from a
      password manager or an excluded app), whatever row is selected; with
      no text on the clipboard it beeps and the picker stays open.
- [ ] Space (or →, per settings) toggles Quick Look / the custom preview;
      "Open with…" from Quick Look works. `Previews/Session_…` is gone about
      10 minutes later without another preview; `$TMPDIR/StoneClipboarderTool/Open/`
      (Open in TextEdit / Preview) is gone after 60 s, and both at quit and
      the next launch.
- [ ] The preview stays above the picker: open it, click a row, arrow
      through items, also with the picker on a second display. Quick Look's
      "Open with Preview" (with a browser frontmost before the picker):
      the picker closes and Preview comes to the front, the browser stays
      behind it. A click on another app closes the picker and leaves that
      app in front; Esc or a paste still returns to the app from before.
      A click on the Dock background or another app's menu bar icon closes
      the picker and, a moment later, the app from before has the keyboard
      again (typing reaches it).
- [ ] With Settings open behind another app, open the picker and click this
      app's Dock icon: Settings come to the front and stay there. ⌘Tab away
      from the picker and back at once: the keyboard works, in the picker
      or in the app in front.
- [ ] ⌥Space toggles favorite, ⌥P pins the selection.
- [ ] Search for something old, select a match, ⌥S (also on a Ukrainian
      layout; or the list button on the row, or "Show in List" in its
      context menu): the search and the category chips are gone, the same
      row is selected in the middle of the list with its neighbors around
      it, ↑/↓ and typing go on from there. Same tab as before. On
      Passwords the entry shows in the open folder, or its own; a password
      found on another tab opens on the Passwords tab. Without a search or
      chip ⌥S does nothing special.
- [ ] ⌥E (also on a Ukrainian layout, and from the row's context menu)
      opens the editor over the list: type a title with spaces and arrows
      (the list and preview don't react), ⏎ saves, Esc discards. The title
      shows above the content in the picker, menu bar and main window, and
      search finds it. Clearing it removes it.
- [ ] In the editor, Delete… (or ⌃⌥⌫, also straight from the list) asks
      first: ⏎ or Delete removes the item, Esc or Cancel keeps it, a second
      ⌃⌥⌫ only asks again; ⌥⌫ still deletes a word of the title.
- [ ] In the editor on a favorite, ⌥↑/⌥↓ move it (the Favs list behind
      follows, and so do ⌃⇧1…0); ⌥F asks before removing, ⏎ confirms, Esc
      keeps it. On a non-favorite ⌥F adds it at once.

## Passwords (Quick Picker tab, Settings → Quick Picker)

- [ ] Fresh launch: the Passwords tab is locked. ⏎ or the button shows
      Touch ID (password fallback); the picker stays open behind it and the
      cursor is back in the search afterwards. Cancel keeps it locked.
      Press and release ⏎ slowly several times: the prompt keeps the
      keyboard every time (typing the login password goes into it).
- [ ] ⌥E on a history item, then ⌥K (or Move to Passwords): asks Touch ID
      if locked, the item disappears from the history (and its pin closes)
      and shows on the Passwords tab with the typed title.
- [ ] Moving the same content again adds no second entry; the history copy
      still goes.
- [ ] Text rows are masked; the eye (or ⌥R) reveals a row, moving the
      cursor hides it again. Images stay hidden until revealed. The ⌥E
      editor has the eye too.
- [ ] Space / → previews the entry with Settings → Passwords → Preview
      passwords with: Apple Quick Look (default; ⌥Space: full screen) or the
      custom panel (⌥Space or its button: 85 % of the screen); nothing when
      Settings → Quick Picker → Preview mode is Disabled. Someone whose
      Preview mode was Custom before this setting gets Custom. ↑/↓ follow;
      Esc, locking, leaving the tab or closing the picker closes it. With
      Apple Quick Look, `Previews/Secret_…` exists only while the preview is
      open; the custom panel writes nothing.
- [ ] Settings → Passwords → Keep copies of saved passwords out of the
      history: While unlocked (default) skips a copied-again password only
      while the tab is unlocked; Always also while locked; Never never. No
      Keychain prompt at launch unless Always.
- [ ] Remove history copies (on by default): after an unlock, and after
      pasting or typing an entry from Passwords, every history copy of it
      is gone, older duplicates included. Off: they stay.
- [ ] Clean Up Now, auto-cleanup and Delete All History leave Passwords
      as they were; the Passwords page shows the "Not your main password
      manager" notice.
- [ ] Settings → Security → Passwords → Require a Password: Save stays off
      until the passwords match, are 10+ characters, the hint doesn't contain
      it and the warning is confirmed. Then the locked tab's search field
      asks for the password (spaces and ⌥ letters type into it), shows the
      hint, Touch ID isn't offered; a wrong password says so, and
      from the fifth on the next try has to wait (5, 10, 20 … 60 s). A
      shorter password set in an earlier version still unlocks. Change and
      Remove ask to unlock first; Remove brings Touch ID back. Delete All
      clears it.
- [ ] ⏎ pastes text, an image, a file and text + image; nothing of it shows
      up in the history. After 30 s the clipboard is empty, unless something
      else was copied in the meantime. With "Never", ⌃⌥L, locking the screen
      and quitting still empty it.
- [ ] Paste a file entry, force-quit the app (Activity Monitor) and open it
      again: the clipboard is empty and
      `$TMPDIR/StoneClipboarderTool/PasteboardSecrets` is gone.
- [ ] ⌘⇧⏎ types a password into a field that blocks paste.
- [ ] The lock button next to the search field and "⌥L Lock" in the footer
      lock the tab. ⌃⌥L locks it from any app with the picker closed; it
      can be changed or turned off in Settings → Hotkeys → Passwords, and
      an existing install gets the new row.
- [ ] Searching on another tab (vault unlocked) lists matching Passwords
      entries (by title or file name, never by the secret) above the
      history, the first one selected: ⏎ pastes it, ⌘⇧⏎ types it, Space /
      ⌥Space preview it, ↑/↓ move between them and the history; ⌥E, ⌥P and
      ⌥Space-favorite do nothing on them. Locked or expired: no hits, and a
      paste after the vault locked does nothing. Esc with only a hit and its
      preview open closes the preview without a crash.
- [ ] ⌥E on an entry: the icon button opens SF Symbols / emoji, the color
      well changes the color, Default goes back; the row shows it after ⏎
      and after a relaunch. Entries from before keep the type's icon.
- [ ] The color well opens the Colors panel and the picker stays open:
      drag in the wheel, use the eyedropper on another app, type a hex
      value and ⏎ (the editor doesn't save), Esc in the panel (closes only
      the panel). Closing the panel gives the editor its keys back; ⏎
      saves the color. Closing the editor or the picker closes the panel.
      A click in another app closes the picker and the panel (also while
      the panel is open), and the panel doesn't come back when the picker
      opens again.
- [ ] Folders: the unlocked tab shows All, the folders and (while some
      entry is in none) No Folder, with counts; a dot marks the folder new
      passwords go into. ⌥←/⌥→ and clicks open one, ⌥⇧←/⌥⇧→ and ⇧-click
      several (an entry in any of them shows). ⌃1…⌃9, ⏎ and ⌥↑/⌥↓ in ⌥E
      work on what is listed. Typing searches every folder; with "Search
      every folder" off, only the open ones.
- [ ] ⌥N (or +) makes a folder and opens it; an empty name keeps the card.
      The first folder's "New passwords go into this folder" is checked,
      later ones aren't. ⌥F edits the open folder: rename, icon, color,
      ⌥↑/⌥↓ and Make First move it in the bar, ⌃⌥⌫ asks, ⏎ deletes; its
      entries keep their other folders or go to No Folder.
- [ ] One entry in several folders: ⌥1…⌥9 on a selected row put it into
      folder 1…9 or take it out (also on a Ukrainian layout); in ⌥E the
      folder chips and ⌥1…⌥9 toggle, saved with ⏎, Esc keeps the old ones;
      the row's context menu → Folders has checkmarks and No Folder.
      Dragging a row onto a folder chip adds it there, onto No Folder takes
      it out of every folder; nothing of the secret is dragged (dropping a
      row into TextEdit gives only an id). Rows show tags of their folders
      (not the one open), "+n" past two.
- [ ] In an open folder with a preview showing, ⌥1…⌥9 takes the selected
      password out: the preview changes to the row that is selected now, the
      one ⏎ pastes. Holding the key takes out one password, not the next
      ones too. A long folder name is cut in the row's tag; the title, the
      eye and the key hints stay visible.
- [ ] ⌥K from another tab puts the new password into the default folder
      and the tab switches to show it.
- [ ] Settings → Passwords → Folders: "Open the Passwords tab in" (All,
      first folder, the folder for new passwords, the one used last,
      forgotten on lock), "Search every folder", and, locked, an unlock
      button (Touch ID, or the password field in password mode). Unlocked:
      "New passwords go into", the list with ⌥ numbers, counts, the
      default button, up/down, Edit… (sheet), delete (asks). Changes show
      in an open Quick Picker. Locking closes the sheet and the
      delete question and hides the list. Every row is found by the Settings search.
- [ ] Lock and unlock: folders, the default and every entry's folders come
      back; the vault folder has `folders.sctv` and no plaintext names.
- [ ] ⌥E on an entry: rename, ⌥↑/⌥↓ reorder, ⌃⌥⌫ (or ⌃⌥⌦; also straight from the list) asks, ⏎ deletes, Esc keeps it; pressing it twice only asks again, ⌥⌫ deletes a word of the title. ⌥L locks.
- [ ] Locking the screen (⌃⌘Q), sleep and the screen saver lock the tab.
      Reopening the picker within the relock time (default 1 h after the
      last use) needs no Touch ID; after it, it does. Quit and relaunch:
      locked.
- [ ] ⌥P, ⌥Space and OCR do nothing on the Passwords tab.
- [ ] Settings: hiding the tab removes it from the Tab cycle and the ⌥K
      option; Delete All Passwords empties it and asks Touch ID for a new
      key next time.
- [ ] After installing an update, macOS may ask once to let the new build
      use the "Stone Clipboarder Passwords" Keychain item; Always Allow.
- [ ] Keychain Access shows the item `d3f0ld.StoneClipboarderTool.vault`;
      `Application Support/StoneClipboarderTool/Vault/*.sctv` files contain
      no readable text.

## Settings

- [ ] The sidebar shows General, Quick Picker, Security and About headings
      with their pages; Passwords and Excluded Apps sit under Security.
- [ ] The search field filters to settings: "shadow", "touch id", "dock",
      "regex", "security", a hotkey name, a category name. ⏎ opens the first
      result. A pick opens the page, scrolls to the row and highlights it;
      a row behind an off toggle brings the toggle into view.

## Categories (Quick Picker chips, Settings → Categories)

- [ ] Copy a bare URL, a sentence with a URL, an email, a phone number, a
      date, JSON, Swift/shell code, a path (/Users/…, ~/…) and long
      Ukrainian and English sentences. The chip row under the tabs shows
      Link, Email, Phone, Date, Code, JSON, Path, Ukrainian, English with
      the right counts; a chip lists only its items, clicking it again
      clears it.
- [ ] Chips follow the tab: Images/Files show only categories they have
      items for; a chip the new tab lacks is cleared.
- [ ] ⌥←/⌥→ step through the chips and back to none (also on a Ukrainian
      layout); the search field doesn't move by a word. ⌥⇧←/→ select a
      run of chips, ⇧-click adds or removes one; items in any selected
      chip show. In the ⌥E editor ⌥←/→ move the cursor.
- [ ] Image chips (Text in Image, QR & Barcode, People, Transparent) show
      only on the Images tab, first in the row.
- [ ] Search: is:link, is:email, is:fav, app:safari, app:"Visual Studio
      Code", lang:uk, lang:ukrainian, and tokens with text (is:link
      invoice) on All and Favs.
- [ ] Rows show up to three category icons, the language code and the
      source app's icon; hovering names them.
- [ ] Settings → Categories: turning a built-in off hides its chip and
      badges at once (no rescan); Edit changes its icon (symbol from the
      grid, a typed name, or an emoji via "Emoji & Symbols…") and color.
      Link set to "Entire text" counts only bare URLs. Reset… restores
      the built-ins (order too) and keeps custom ones.
- [ ] ↑/↓ on a category (or right-click → Move to Top / Bottom) moves it
      within its section only; the Quick Picker's chips follow the order
      after reopening it. The order survives a relaunch.
- [ ] Edit a built-in (Link, Code, Path…) → Detection → Regular
      expression: the field starts with a pattern to adjust, the test
      field says Matches / No match; after Save the row shows "Regex: …"
      and the chip counts change within seconds (rescan). Restore Default
      (in the editor or on right-click) brings the detector, icon and
      color back, keeps the switch and the position.
- [ ] Add Rule…: an invalid pattern can't be saved; the test field says
      Matches / No match. Saving №\s*\d+/\d{4} gives existing document
      numbers a chip within seconds (background rescan).
- [ ] OCR: a new screenshot gets its text read right away; older images
      don't until Settings → Categories → "Recognize Text in All
      Images…", which shows "N images left" and stops on Stop (a new
      screenshot waiting for its own OCR still gets it). "Recognize text
      in new images" off: new images get no text (QR/faces still), and the
      "N images not read yet" count updates at once.
- [ ] Images: a screenshot with text gets Text in Image (and Link/Email
      when they're in it, plus a language), a QR code gets QR & Barcode
      (and Link for a URL), a photo of a person gets People, a PNG icon
      with a clear background gets Transparent. A capture doesn't stall
      the picker; badges appear within seconds. "Find QR codes, faces and
      transparency" off removes QR & Barcode, People and Transparent
      after the rescan (text from OCR stays); on brings them back.
- [ ] Searching a word that is only inside a screenshot finds the
      screenshot; its row shows the text under "[Image - W×H]". After ⌥⏎
      (or Extract Text) on an image, the image is found by that text too.
      The three switches (find by text, text in rows, row icons) each
      take effect on the next Quick Picker open.
- [ ] Add App Group… (e.g. Telegram + Slack): items copied in those apps
      show under its chip and with app:.
- [ ] "Remember the source app" off: new copies get no app icon.
      "Forget Recorded Apps…" removes every app icon and empties app
      groups.
- [ ] "Show the category bar" off hides the row; is:/app:/lang: still work,
      and ⌥←/⌥→ move the cursor by word again (⌥→ doesn't open the
      preview).
- [ ] `make demo` with the installed app running: the demo opens with the
      made-up history; the installed app's hotkeys, clipboard capture and
      history are unaffected, and its settings unchanged after quitting
      the demo.
- [ ] Updating from 1.9.0: existing items (hundreds of images too) get
      categories after launch without a freeze or a memory spike; titles, favorites and their order are unchanged.

## Pins

- [ ] ⌃⌥P and "Pin to Screen" open floating pins; they stay on top and
      appear over full-screen apps when enabled.
- [ ] Pin controls: opacity, lock, click-through (hold ⌘ to reach the
      controls), collapse, copy (⌘C), close (⌘W / Esc).
- [ ] An unlocked pin moves by dragging its header (and a fit image by
      dragging the image); a locked pin doesn't move or resize.
- [ ] Image pin: the image is centered and grows/shrinks with the window;
      pinch (also with another app active) and ⌘-scroll zoom toward the
      cursor, a zoomed image pans on drag (the image follows the pointer),
      double-click fits it again. ⌘+ / ⌘− / ⌘0 zoom and fit (also on a
      German or Ukrainian layout, and quick repeats step evenly), a
      two-finger double-tap toggles fit / 2×, a badge shows the zoom, and
      the first hover shows a zoom hint.
- [ ] Image pin with text: after the first hover a Live Text button shows
      at the bottom right (none on an image without text). On: text is
      highlighted, dragging selects it, ⌘C copies only the selection, right
      click offers Translate / Look Up; it stays aligned after zooming and
      scrolling. Off: dragging moves or pans the pin again, ⌘C copies the
      image.
- [ ] Text pin with editing off: ⌘C with a selection copies only the
      selection; ⌘C without one copies the whole pin (also on a Ukrainian
      layout).
- [ ] Copying a pinned file and pasting it in Finder a minute later works.
- [ ] Settings → Pins → Active Pins lists every open pin, including pins of
      items no longer in the history, and updates immediately.
- [ ] With "Persist pins across launches" on, pins come back after a
      relaunch, the pinned rows show the pin badge again, and deleting such
      an item closes its pin.
- [ ] Limit (e.g. 2 pins): a third pin closes the oldest.

## Menu bar

- [ ] Shows the configured number of recent items (Settings → General).
- [ ] Click copies; two-finger swipe left deletes, right opens the item in
      the main window; context menu offers the same.
- [ ] Copying a file from history and pasting it in Finder later than five
      seconds afterwards still works.

## Cleanup and memory

- [ ] "Keep maximum items" (e.g. 100): the oldest non-favorites are removed
      as new items arrive; favorites are never removed.
- [ ] "Clean Up Now" and "Delete All" ask first and do what they say.
- [ ] With memory cleanup on, leaving the app idle past "Max inactive
      time" and coming back: the main list is back to its first rows and
      scrolling loads more again.

## Quit

- [ ] "Hold or double-tap ⌘Q to quit" on: a single short ⌘Q shows the HUD
      and doesn't quit; holding 1 s or double-tapping quits.

## Reporting issues

Include steps to reproduce, expected vs. actual behavior, the macOS and app
version, and — with Settings → General → "Save errors to log file" on —
the log from `~/Library/Application Support/StoneClipboarderTool/`. The log
holds no clipboard content.
