//
//  QuickPickerWindowManager.swift
//  StoneClipboarderTool
//
//  Created by Heorhii Savoiskyi on 13.08.2025.
//

import AppKit
import QuickLookUI
import SwiftUI

class QuickPickerHostingView: NSHostingView<QuickPickerView> {
    override var acceptsFirstResponder: Bool {
        return true
    }

    // No becomeFirstResponder override here. A previous version re-asserted
    // self as first responder on the next runloop tick, which fired *after*
    // SwiftUI's @FocusState routed focus to the search TextField's field
    // editor — kicking the cursor out of the search box. SwiftUI's onKeyPress
    // handlers fire on the parent view regardless of which child is focused,
    // so we don't need to force the hosting view to stay first responder.

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        return true
    }
}

class KeyCapturingPanel: NSPanel {
    weak var quickPickerDelegate: QuickPickerWindowManager?

    /// Not while the Touch ID / password prompt is up: that prompt must keep
    /// the keyboard, or ⏎ / typing goes to the picker behind it.
    override var canBecomeKey: Bool {
        return !(quickPickerDelegate?.isVaultAuthenticating ?? false)
    }
    // canBecomeMain intentionally not overridden — NSPanel's default is false,
    // which is what we want so .nonactivatingPanel + canJoinAllSpaces can
    // render over another app's fullscreen Space without triggering activation.

    override var acceptsFirstResponder: Bool {
        return canBecomeKey
    }

    override func sendEvent(_ event: NSEvent) {
        super.sendEvent(event)

        // Force focus for any keyboard events — except while the Touch ID
        // prompt is up: the ⏎ that opened it is released after it appears,
        // and taking key back on that keyUp left the prompt unfocused.
        if (event.type == .keyDown || event.type == .keyUp), !self.isKeyWindow,
           !(quickPickerDelegate?.isVaultAuthenticating ?? false) {
            self.makeKey()
        }
    }

    override func orderFrontRegardless() {
        super.orderFrontRegardless()
        self.makeKey()
    }

    override func mouseDown(with event: NSEvent) {
        self.makeKey()
        self.performDrag(with: event)
    }
}

@MainActor
class QuickPickerWindowManager: NSObject, ObservableObject, QuickPickerDelegate {
    private var window: NSPanel?
    /// The open picker's panel (the screenshot tour captures it).
    var pickerWindow: NSWindow? { window }
    private let quickLookCoordinator = QPQuickLookCoordinator()
    private let customPreviewManager = QPCustomPreviewManager()
    // Runs the Quick Picker's ⌘⇧Return type-out. Lives here (not in the
    // SwiftUI view) so an in-flight type-out survives the picker closing and
    // can be cancelled by Escape or by reopening the picker.
    private let typePaster = TypePaster()
    private weak var cbViewModel: CBViewModel?
    private weak var settingsManager: SettingsManager?
    private weak var pinManager: PinManager?
    private weak var vaultManager: VaultManager?
    nonisolated(unsafe) private var eventMonitor: Any?
    nonisolated(unsafe) private var keyMonitor: Any?
    nonisolated(unsafe) private var localKeyMonitor: Any?
    private var previousApp: NSRunningApplication?
    /// A Settings window was on screen when the picker opened. Then closing
    /// the picker (a paste above all) goes back to the app the user was in,
    /// not to that window.
    private var settingsWasVisibleAtOpen = false
    /// The user turned to Settings (⌘, or a click) while the picker was open.
    private var settingsBecameKey = false
    private var settingsKeyObserver: NSObjectProtocol?
    /// The user clicked the app's Dock icon since the picker opened.
    private var appWasReopened = false
    private var menuBarRefreshCallback: (() -> Void)?
    /// Where the user last left the picker. Kept for this session only: the
    /// picker opens centered after every launch.
    private var lastOrigin: NSPoint?
    // Debounced dismiss used when QL panel is open — avoids frame-check fragility
    // and double-scheduling when the user clicks twice on the QL panel.
    nonisolated(unsafe) private var pendingQLDismiss: DispatchWorkItem?
    // Observes app resign-active so QuickPicker closes when an external app activates
    // (e.g. "Open with TextEdit" in QL, whether TextEdit was already running or not).
    private var resignActiveObserver: NSObjectProtocol?
    // Gives key back to the picker when the Colors panel closes.
    private var colorPanelCloseObserver: NSObjectProtocol?

    func setCBViewModel(_ viewModel: CBViewModel) {
        self.cbViewModel = viewModel
    }

    func setSettingsManager(_ manager: SettingsManager) {
        self.settingsManager = manager
    }

    func setPinManager(_ manager: PinManager) {
        self.pinManager = manager
    }

    func setVaultManager(_ manager: VaultManager) {
        self.vaultManager = manager
    }

    /// The Touch ID / password prompt is up (asked by the picker's panel).
    var isVaultAuthenticating: Bool {
        vaultManager?.isAuthenticating == true
    }

    /// A window outside the picker is in use on its behalf: the Touch ID /
    /// password prompt, or the Colors panel of the Passwords editor's color
    /// well. Losing focus, outside clicks (the panel's eyedropper clicks in
    /// other apps) and Esc then don't close the picker.
    private var keepsPickerOpen: Bool {
        isVaultAuthenticating || NSColorPanel.isOpen
    }

    func setMenuBarRefreshCallback(_ callback: @escaping () -> Void) {
        self.menuBarRefreshCallback = callback
    }

    /// Opens the picker on `tab` (when shown) instead of the first tab.
    func showQuickPicker(on tab: QPTab) {
        nextInitialTab = tab
        showQuickPicker()
    }

    /// Used by the next `showQuickPicker()` only.
    private var nextInitialTab: QPTab?

    private func takeInitialTab() -> QPTab? {
        defer { nextInitialTab = nil }
        return nextInitialTab
    }

    func showQuickPicker() {
        // Opening (or toggling) the Quick Picker stops any in-flight type-out.
        typePaster.cancel()

        // If already visible, hide it (toggle behavior)
        if window?.isVisible == true {
            hideQuickPicker()
            return
        }

        guard let cbViewModel = cbViewModel else {
            ErrorLogger.shared.log("CBViewModel is nil — QuickPicker cannot start", category: "QuickPicker")
            return
        }

        appWasReopened = false
        // Store the currently active app so we can return focus to it later
        previousApp = NSWorkspace.shared.frontmostApplication
        settingsWasVisibleAtOpen = NSApp.windows.contains { Self.isSettingsWindow($0) && $0.isVisible }

        // Hide our other windows so the QuickPicker is the only one visible.
        // orderOut on its own does NOT trigger a Space switch — only NSApp.activate
        // and activation-policy changes do. Safe to do this in any context.
        //
        // Exceptions:
        //  - Pinned windows (PinPanel) are meant to stay on top; only hide them
        //    if the user opted in via the Pins setting.
        //  - The Settings window is never auto-hidden, so opening Settings from
        //    the picker doesn't make it vanish.
        // A Colors panel left open elsewhere (Settings) would keep the
        // picker from closing, and it points at another color well.
        NSColorPanel.closeIfOpen()
        if settingsManager?.closeOtherWindowsOnQuickPicker ?? true {
            let dismissPins = settingsManager?.pinQuickPickerDismissesPins ?? false
            for window in NSApp.windows {
                if window is PinPanel {
                    if dismissPins { window.orderOut(nil) }
                    continue
                }
                if Self.isSettingsWindow(window) { continue }
                window.orderOut(nil)
            }
        }

        // Create a borderless non-activating panel. .nonactivatingPanel is
        // required for the picker to render over another app's fullscreen
        // Space without forcing a Space switch; SwiftUI @FocusState is
        // unreliable in this configuration, so focusSearchField() below
        // pushes the cursor into the search field directly via the
        // responder chain instead of relying on @FocusState.
        let panel = KeyCapturingPanel(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 430),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        panel.quickPickerDelegate = self

        panel.isFloatingPanel = true
        // Keep .floating so QuickLook (which uses ~floating level) can render
        // above the picker when the user previews an item. A higher level like
        // .popUpMenu would shove QL behind the picker.
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        panel.ignoresMouseEvents = false
        panel.worksWhenModal = true
        panel.isMovableByWindowBackground = true
        panel.isMovable = true
        // canJoinAllSpaces + fullScreenAuxiliary lets the panel render on top
        // of another app's fullscreen Space without triggering a Space switch.
        panel.collectionBehavior = [
            .canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle,
            .transient
        ]

        // Create content view
        guard let pinManager = pinManager else {
            ErrorLogger.shared.log("PinManager is nil — QuickPicker cannot start", category: "QuickPicker")
            return
        }
        let contentView = QuickPickerView(
            viewModel: cbViewModel,
            pinManager: pinManager,
            settingsManager: settingsManager,
            vaultManager: vaultManager,
            onClose: { [weak self] in
                self?.hideQuickPicker()
            },
            onPreviewToggle: { [weak self] item in
                self?.togglePreviewPanel(for: item)
            },
            onPreviewUpdate: { [weak self] item in
                self?.updatePreviewPanel(for: item)
            },
            isPreviewVisible: { [weak self] in
                self?.isPreviewPanelVisible() ?? false
            },
            onTypePaste: { [weak self] text in
                guard let self else { return }
                self.typePaster.type(text, charDelayMs: self.settingsManager?.typePasteCharDelayMs ?? 5)
            },
            onVaultAuthenticationEnded: { [weak self] in
                self?.reclaimFocusAfterAuthentication()
            },
            onOpenSettings: { [weak self] copy in
                self?.openSettings(for: copy)
            },
            vaultPreview: QPVaultPreviewActions(
                toggle: { [weak self] entry, expanded in self?.toggleVaultPreview(for: entry, expanded: expanded) },
                update: { [weak self] entry in self?.updateVaultPreview(for: entry) },
                hide: { [weak self] in self?.hideVaultPreview() },
                isVisible: { [weak self] in self?.isVaultPreviewVisible ?? false }
            ),
            initialTab: takeInitialTab()
        )

        let hostingView = QuickPickerHostingView(rootView: contentView)
        panel.contentView = hostingView

        // Set position (saved position or center)
        if let screen = NSScreen.main {
            let screenFrame = screen.visibleFrame

            let origin: NSPoint
            if let lastOrigin, isPositionValid(lastOrigin, screenFrame: screenFrame) {
                origin = lastOrigin
            } else {
                // Default to center
                origin = NSPoint(
                    x: screenFrame.midX - 250,
                    y: screenFrame.midY - 200
                )
            }
            panel.setFrameOrigin(origin)
        }

        // Show the panel and activate our app so it becomes the OS-level
        // active app. macOS routes key events to the active app first, so
        // without this the trigger key (space / →) for QuickLook leaks
        // through to whichever app was frontmost before the picker opened
        // and types the literal character there.
        //
        // We deliberately do NOT toggle activation policy
        // (.regular ↔ .accessory) — that's what previously caused a Space
        // switch out of another app's fullscreen Space. NSApp.activate by
        // itself is safe here because the orderOut() loop above already
        // hid every other window of ours, and the panel itself lives on the
        // current Space (canJoinAllSpaces + fullScreenAuxiliary), so macOS
        // has nothing to switch Spaces *to*.
        panel.orderFrontRegardless()
        panel.makeKey()
        NSApp.activate(ignoringOtherApps: true)

        // Push the cursor straight into the search TextField. SwiftUI renders
        // the TextField as an NSTextField inside the hosting view; we walk
        // the subview tree to find it and make it first responder. The small
        // delay lets SwiftUI finish its initial render so the NSTextField
        // actually exists. Doing this via the AppKit responder chain works
        // reliably even when @FocusState misfires (which it does inside a
        // borderless .nonactivatingPanel).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.focusSearchField()
        }

        self.window = panel

        // Setup click-outside monitoring and key monitoring
        setupEventMonitoring()
        setupKeyMonitoring()
        setupLocalKeyMonitoring()
        setupResignActiveObserver()
        setupColorPanelCloseObserver()
        setupSettingsKeyObserver()
    }

    /// `focusMovedAway`: another app took the focus (a click on it, Quick
    /// Look's "Open with…" launching an app). Then nothing is activated:
    /// handing the focus back to the app from before the picker would put
    /// it over the app the user just went to.
    ///
    /// `confirmFocusAfter`: the close came from a click outside, which may
    /// activate no app (the Dock, a menu bar extra, Notification Center). If
    /// this app is still active that long after, the focus goes where it
    /// would have gone without `focusMovedAway`, so the keyboard isn't left
    /// with a hidden app. Not when the click brought up a window of this app
    /// (its Dock icon): that one keeps the focus.
    private func openSettings(for copy: SkippedCopy) {
        guard let settingsManager else { return }
        cbViewModel?.getClipboardManager().dismissSkippedCopy()
        // Settings take the focus, not the app the picker was opened over.
        hideQuickPicker(focusMovedAway: true)
        SettingsWindow.open(at: copy.settingsEntryID, settingsManager: settingsManager)
    }

    func hideQuickPicker(focusMovedAway: Bool = false, confirmFocusAfter delay: TimeInterval? = nil) {
        pendingQLDismiss?.cancel()
        pendingQLDismiss = nil
        removeResignActiveObserver()
        removeColorPanelCloseObserver()
        removeSettingsKeyObserver()
        NSColorPanel.closeIfOpen()
        hidePreviewPanel()
        removeEventMonitoring()
        removeKeyMonitoring()
        removeLocalKeyMonitoring()

        if let window = window {
            // Remember the position for the next open in this session
            lastOrigin = window.frame.origin
            window.orderOut(nil)
            window.close()
        }

        self.window = nil

        let settingsVisible = NSApp.windows.contains { Self.isSettingsWindow($0) && $0.isVisible }
        let previousAppIsSelf = previousApp?.processIdentifier == ProcessInfo.processInfo.processIdentifier
        let focus = Self.focusAfterClosing(
            settingsVisible: settingsVisible,
            settingsWasVisibleAtOpen: settingsWasVisibleAtOpen,
            previousAppIsSelf: previousAppIsSelf,
            settingsBecameKey: settingsBecameKey,
            focusMovedAway: focusMovedAway
        )
        if focus == .unchanged, let delay {
            let fallback = Self.focusAfterClosing(
                settingsVisible: settingsVisible,
                settingsWasVisibleAtOpen: settingsWasVisibleAtOpen,
                previousAppIsSelf: previousAppIsSelf,
                settingsBecameKey: settingsBecameKey
            )
            let previous = previousApp
            // Closing the picker can make an open window behind the previous
            // app key by itself; only one that becomes key later is the user's.
            DispatchQueue.main.async { [weak self] in
                let keyAfterClosing = NSApp.keyWindow
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self, Self.returnsFocusAfterClick(
                        appIsActive: NSApp.isActive,
                        pickerIsOpen: self.window != nil,
                        ownWindowCameForward: self.appWasReopened
                            || (NSApp.keyWindow != nil && NSApp.keyWindow !== keyAfterClosing))
                    else { return }
                    self.moveFocus(to: fallback, previousApp: previous)
                }
            }
        } else {
            moveFocus(to: focus, previousApp: previousApp)
        }
        previousApp = nil
        settingsWasVisibleAtOpen = false
        settingsBecameKey = false

        // Refresh menubar after operations to fix any state issues
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            self.menuBarRefreshCallback?()
        }
    }

    // MARK: - Preview Panel Management

    private func togglePreviewPanel(for item: CBItem) {
        guard settingsManager?.quickLookMode != .disabled else { return }

        if isPreviewPanelVisible() {
            hidePreviewPanel()
            // QLPreviewPanel.orderOut leaves first responder unset, so arrow
            // keys / trigger key would do nothing in the picker afterwards.
            // Re-key our panel so the search field regains the cursor and
            // SwiftUI's onKeyPress handlers wake up again.
            reclaimKeyFocus()
        } else {
            showPreviewPanel(for: item)
        }
    }

    private func showPreviewPanel(for item: CBItem) {
        let configuredMode = settingsManager?.quickLookMode ?? .native
        // QLPreviewPanel.shared() is system-managed and ignores the
        // .canJoinAllSpaces / .fullScreenAuxiliary collection-behavior tweaks
        // we'd need to render it in another app's fullscreen Space, so when
        // the user is inside such a Space we transparently fall back to the
        // custom preview (which uses an NSPanel we own and therefore *can*
        // be shown over fullscreen content). Outside fullscreen, .native
        // keeps using Apple's Quick Look as configured.
        let mode: QuickLookMode
        if configuredMode == .native && Self.isInOtherAppFullscreenSpace() {
            mode = .custom
        } else {
            mode = configuredMode
        }

        switch mode {
        case .native:
            guard quickLookCoordinator.prepareItem(
                item, formatted: settingsManager?.quickPickerPreviewsFormatting ?? true) else { return }
            quickLookCoordinator.showPreview()
        case .custom:
            customPreviewManager.allowsExpanding = false
            let triggerKey = settingsManager?.quickLookTriggerKey ?? .space
            customPreviewManager.triggerKeyHint = triggerKey == .space ? "⎵ to close" : "→ to close"
            customPreviewManager.showPreview(
                for: item, formatted: settingsManager?.quickPickerPreviewsFormatting ?? true, relativeTo: window)
        case .disabled:
            break
        }
        // Re-take key focus on our QuickPicker panel after showing the preview.
        // QLPreviewPanel.makeKeyAndOrderFront steals key, and with
        // .nonactivatingPanel our app is not "active", so without this the
        // trigger key (space / →) and escape would be delivered to whichever
        // app was frontmost before the picker opened — typing the literal
        // character there instead of toggling the preview off.
        reclaimKeyFocus()
    }

    // MARK: - Passwords preview

    /// Space / → on the Passwords tab use their own setting
    /// (`vaultPreviewMode`); "Preview mode: Disabled" turns them off too.
    /// Apple Quick Look needs a file, so the entry is decrypted into an
    /// owner-only folder that goes as soon as the preview closes; the custom
    /// panel shows it from memory. `expanded` (⌥Space) opens it large, or
    /// switches size when it is open.
    private func toggleVaultPreview(for entry: VaultPayload, expanded: Bool) {
        if isVaultPreviewVisible {
            if expanded {
                if quickLookCoordinator.isPreviewVisible {
                    quickLookCoordinator.toggleFullScreen()
                } else {
                    customPreviewManager.toggleExpanded()
                }
            } else {
                hideVaultPreview()
            }
            return
        }
        showVaultPreview(for: entry, expanded: expanded)
    }

    private var isVaultPreviewVisible: Bool {
        quickLookCoordinator.isPreviewVisible || customPreviewManager.isPreviewVisible
    }

    private func showVaultPreview(for entry: VaultPayload, expanded: Bool) {
        let content = QPPreviewContent(entry: entry)
        let mode = Self.vaultPreviewPanel(
            quickLookMode: settingsManager?.quickLookMode ?? .native,
            vaultPreviewMode: settingsManager?.vaultPreviewMode ?? .quickLook,
            inOtherAppFullscreenSpace: Self.isInOtherAppFullscreenSpace())
        switch mode {
        case .native:
            customPreviewManager.hidePreview()
            guard quickLookCoordinator.prepareSecret(content) else { return }
            quickLookCoordinator.showPreview()
            if expanded {
                DispatchQueue.main.async { [weak self] in self?.quickLookCoordinator.toggleFullScreen() }
            }
        case .custom:
            let triggerKey = settingsManager?.quickLookTriggerKey ?? .space
            customPreviewManager.triggerKeyHint = triggerKey == .space ? "⎵ to close" : "→ to close"
            customPreviewManager.allowsExpanding = true
            customPreviewManager.showPreview(content: content, relativeTo: window, expanded: expanded)
        case .disabled:
            return
        }
        reclaimKeyFocus()
    }

    /// The panel a Passwords preview opens in. Apple's panel can't show over
    /// another app's fullscreen Space, so the custom one stands in there.
    static func vaultPreviewPanel(
        quickLookMode: QuickLookMode, vaultPreviewMode: VaultPreviewMode, inOtherAppFullscreenSpace: Bool
    ) -> QuickLookMode {
        guard quickLookMode != .disabled else { return .disabled }
        if vaultPreviewMode == .custom || inOtherAppFullscreenSpace { return .custom }
        return .native
    }

    private func updateVaultPreview(for entry: VaultPayload) {
        if quickLookCoordinator.isPreviewVisible {
            guard quickLookCoordinator.prepareSecret(QPPreviewContent(entry: entry)) else { return }
            quickLookCoordinator.showPreview()
            reclaimKeyFocus()
        } else if customPreviewManager.isPreviewVisible {
            customPreviewManager.showPreview(content: QPPreviewContent(entry: entry), relativeTo: window)
        }
    }

    private func hideVaultPreview() {
        hidePreviewPanel()
        customPreviewManager.allowsExpanding = false
        reclaimKeyFocus()
    }

    /// After the Touch ID prompt the picker is no longer key, and the app
    /// may not be active: take both back and put the cursor in the search.
    private func reclaimFocusAfterAuthentication() {
        guard window?.isVisible == true else { return }
        NSApp.activate(ignoringOtherApps: true)
        reclaimKeyFocus()
    }

    private func reclaimKeyFocus() {
        // Re-take key on our panel after QuickLook steals it and put the
        // cursor back into the search field. Without this, arrow keys and
        // the trigger key go nowhere after closing QL.
        DispatchQueue.main.async { [weak self] in
            guard let window = self?.window else { return }
            window.makeKey()
            self?.focusSearchField()
        }
    }

    /// Walk the hosting view's subview tree to find the search NSTextField
    /// (rendered by SwiftUI's TextField) and make it first responder so the
    /// cursor lands in it. Falls back to the hosting view if no field is
    /// found yet (rare — would mean SwiftUI hasn't rendered).
    private func focusSearchField() {
        guard let window = window, let contentView = window.contentView else { return }
        if let textField = Self.findFirstTextField(in: contentView) {
            window.makeFirstResponder(textField)
        } else {
            window.makeFirstResponder(contentView)
        }
    }

    private static func findFirstTextField(in view: NSView) -> NSView? {
        if view is NSTextField {
            return view
        }
        // SwiftUI on macOS sometimes wraps text input in a private subclass
        // whose class name contains "TextField" — match by name as a fallback
        // so we don't miss it on future macOS versions.
        let className = String(describing: type(of: view))
        if className.contains("TextField"), view.acceptsFirstResponder {
            return view
        }
        for subview in view.subviews {
            if let found = findFirstTextField(in: subview) {
                return found
            }
        }
        return nil
    }

    private func updatePreviewPanel(for item: CBItem) {
        guard isPreviewPanelVisible() else { return }
        showPreviewPanel(for: item)
    }

    func isPreviewPanelVisible() -> Bool {
        // Check both: when configured mode is .native but the user is in
        // another app's fullscreen Space, showPreviewPanel transparently
        // routes to the custom preview, so a strict mode-based switch would
        // miss it and toggle/escape would think nothing is open.
        guard settingsManager?.quickLookMode != .disabled else { return false }
        return quickLookCoordinator.isPreviewVisible || customPreviewManager.isPreviewVisible
    }

    func hidePreviewPanel() {
        quickLookCoordinator.hidePreview()
        // A decrypted Passwords entry never outlives its preview.
        quickLookCoordinator.removeSecretFiles()
        customPreviewManager.hidePreview()
    }

    private func setupEventMonitoring() {
        removeEventMonitoring()

        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [
            .leftMouseDown, .rightMouseDown,
        ]) { [weak self] event in
            guard let self = self,
                let window = self.window,
                window.isVisible
            else { return }

            let clickLocation = NSEvent.mouseLocation

            // Never dismiss for clicks inside the QuickPicker window itself
            if window.frame.contains(clickLocation) {
                return
            }

            // Nor for clicks on the Touch ID / password prompt or while the
            // Colors panel is up (its eyedropper clicks other apps).
            if self.keepsPickerOpen {
                return
            }

            // When native QL is visible, ANY click outside the QuickPicker could be on
            // the QL panel body OR its detached toolbar/HUD ("Open with" button lives there).
            // Frame-checking is unreliable because that button is in a separate NSWindow.
            // Instead, debounce: cancel any previous pending dismiss and schedule a new one
            // so the button's mouseUp action fires before we tear everything down.
            if self.isPreviewPanelVisible() {
                self.pendingQLDismiss?.cancel()
                let work = DispatchWorkItem { [weak self] in
                    self?.pendingQLDismiss = nil
                    // Maybe "Open with…": the app it launches comes forward.
                    // Launching can take a moment, so wait longer before
                    // deciding that no app took the focus.
                    self?.hideQuickPicker(focusMovedAway: true, confirmFocusAfter: 1.5)
                }
                self.pendingQLDismiss = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
                return
            }

            // Don't dismiss for clicks inside the custom preview panel
            if self.customPreviewManager.isPreviewVisible {
                return
            }

            // The clicked app takes the focus itself, unless it was the
            // Dock, a menu bar extra or another place that activates nothing.
            self.hideQuickPicker(focusMovedAway: true, confirmFocusAfter: 0.4)
        }
    }

    private func removeEventMonitoring() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }

    private func setupKeyMonitoring() {
        removeKeyMonitoring()

        // Only monitor escape key globally, let SwiftUI handle everything else
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self = self,
                let window = self.window,
                window.isVisible,
                event.keyCode == 53,  // Only handle escape key
                // Esc in the Touch ID prompt cancels only the prompt.
                !self.keepsPickerOpen
            else { return }

            self.hideQuickPicker()
        }
    }

    private func removeKeyMonitoring() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    private func setupLocalKeyMonitoring() {
        removeLocalKeyMonitoring()

        // Local monitor catches all keyDowns dispatched in our process,
        // regardless of which window is key. We use it as a safety net for
        // QLPreviewPanel: when QL opens via makeKeyAndOrderFront it steals key
        // status, and the async reclaimKeyFocus() may not run before the user
        // presses the next key. Without this, an arrow press while QL is key
        // would be consumed by QL (which navigates between its own preview
        // items — we only ever supply one, so the press appears to do
        // nothing) and never reach SwiftUI's onKeyPress in QuickPickerView.
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) {
            [weak self] event in
            guard let self = self,
                  let window = self.window,
                  window.isVisible
            else { return event }

            if !window.isKeyWindow, self.quickLookCoordinator.isPreviewVisible {
                // Take key back from QL, put cursor in the search field, and
                // re-deliver this event to our window so SwiftUI's onKeyPress
                // handlers fire (arrow up/down → select prev/next item →
                // QL reloads with the new item).
                window.makeKey()
                self.focusSearchField()
                window.sendEvent(event)
                return nil
            }

            // Otherwise let the event propagate normally.
            return event
        }
    }

    private func removeLocalKeyMonitoring() {
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
    }

    // MARK: - Resign Active Observer

    private func setupResignActiveObserver() {
        removeResignActiveObserver()
        // Delay registration briefly so the NSApp.activate() call in showQuickPicker
        // doesn't immediately fire the observer on app launch / re-show.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self = self else { return }
            MainActor.assumeIsolated {
                guard self.window?.isVisible == true else { return }
                self.resignActiveObserver = NotificationCenter.default.addObserver(
                    forName: NSApplication.willResignActiveNotification,
                    object: nil,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self = self, self.window?.isVisible == true else { return }
                        // The Touch ID / password prompt is another process:
                        // the picker waits for it.
                        if self.isVaultAuthenticating { return }
                        let resigned = self.window
                        // Delay slightly so "Open with" button action fires and temp files survive.
                        // Checked then, not now: the Colors panel hides once
                        // the app is really inactive (another app was
                        // clicked), and the picker closes with it.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                            // The user is back already, or that picker is
                            // gone: closing now would leave the keyboard
                            // with a hidden app.
                            guard !self.keepsPickerOpen, !NSApp.isActive, self.window === resigned else { return }
                            self.hideQuickPicker(focusMovedAway: true)
                        }
                    }
                }
            }
        }
    }

    private func removeResignActiveObserver() {
        if let observer = resignActiveObserver {
            NotificationCenter.default.removeObserver(observer)
            resignActiveObserver = nil
        }
    }

    // MARK: - Colors panel

    /// When the Colors panel closes, the picker takes key back (and the app
    /// activation, if the eyedropper lent it to another app). The cursor
    /// stays where it was: the editor's field, not the search.
    private func setupColorPanelCloseObserver() {
        removeColorPanelCloseObserver()
        // object: nil, so observing doesn't create the shared panel.
        colorPanelCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard note.object is NSColorPanel else { return }
            MainActor.assumeIsolated {
                guard let window = self?.window, window.isVisible else { return }
                NSApp.activate(ignoringOtherApps: true)
                DispatchQueue.main.async { window.makeKey() }
            }
        }
    }

    private func removeColorPanelCloseObserver() {
        if let observer = colorPanelCloseObserver {
            NotificationCenter.default.removeObserver(observer)
            colorPanelCloseObserver = nil
        }
    }

    // MARK: - Window Position Management

    private func isPositionValid(_ position: NSPoint, screenFrame: NSRect) -> Bool {
        // Only if the whole picker fits on the current screen (no corner hanging)
        let windowSize = NSSize(width: 500, height: 430)
        let windowRect = NSRect(origin: position, size: windowSize)

        return screenFrame.contains(windowRect)
    }

    deinit {
        // Clean up on deinit
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    private func moveFocus(to focus: FocusAfterClosing, previousApp: NSRunningApplication?) {
        switch focus {
        case .settings:
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.first { Self.isSettingsWindow($0) && $0.isVisible }?.makeKeyAndOrderFront(nil)
        case .previousApp:
            previousApp?.activate(options: [])
        case .unchanged:
            break
        }
    }

    enum FocusAfterClosing: Equatable {
        case settings
        case previousApp
        /// Another app has the focus already: leave it there.
        case unchanged
    }

    /// Where focus goes when the picker closes. Settings keeps it when the
    /// user was in Settings, opened them from the picker, or turned to them
    /// while it was open (⌘, or a click). Settings merely open behind
    /// another app don't: a paste goes to that app. When another app took
    /// the focus (`focusMovedAway`) nothing changes, or the app from before
    /// the picker would cover the one the user just went to.
    nonisolated static func focusAfterClosing(
        settingsVisible: Bool, settingsWasVisibleAtOpen: Bool, previousAppIsSelf: Bool,
        settingsBecameKey: Bool = false, focusMovedAway: Bool = false
    ) -> FocusAfterClosing {
        if focusMovedAway { return .unchanged }
        guard settingsVisible else { return .previousApp }
        return previousAppIsSelf || !settingsWasVisibleAtOpen || settingsBecameKey ? .settings : .previousApp
    }

    /// Whether the focus goes back after a click outside closed the picker:
    /// only when this app still has it and shows nothing the user asked for.
    nonisolated static func returnsFocusAfterClick(
        appIsActive: Bool, pickerIsOpen: Bool, ownWindowCameForward: Bool
    ) -> Bool {
        appIsActive && !pickerIsOpen && !ownWindowCameForward
    }

    /// The Dock icon was clicked: a window of this app comes forward, and
    /// closing the picker must not put the previous app over it.
    func noteAppReopened() {
        appWasReopened = true
    }

    private static func isSettingsWindow(_ window: NSWindow) -> Bool {
        SettingsWindow.isSettingsWindow(window)
    }

    /// Notes when a Settings window becomes key while the picker is open.
    private func setupSettingsKeyObserver() {
        removeSettingsKeyObserver()
        settingsBecameKey = false
        settingsKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                guard let window = notification.object as? NSWindow, Self.isSettingsWindow(window) else { return }
                self?.settingsBecameKey = true
            }
        }
    }

    private func removeSettingsKeyObserver() {
        if let settingsKeyObserver {
            NotificationCenter.default.removeObserver(settingsKeyObserver)
        }
        settingsKeyObserver = nil
    }

    // MARK: - Fullscreen Detection

    /// True when the user is currently inside another app's native macOS
    /// "Entire Screen" fullscreen Space (the green-button → Full Screen → Entire
    /// Screen mode). Detected by scanning on-screen windows that don't belong
    /// to us and looking for one whose CG-coordinate bounds exactly match a
    /// screen's full frame (origin AND size).
    ///
    /// macOS "Fill" / "Fill & Arrange" modes size windows to `visibleFrame`
    /// (screen minus menu bar/dock), so their height differs from `frame.height`
    /// and origin.y is the menu bar height — they won't match here. Only true
    /// Entire-Screen fullscreen, which has its own Space and hides the menu
    /// bar, produces a window whose bounds equal the full screen frame.
    ///
    /// Used to fall back from Apple's QLPreviewPanel (which is system-managed
    /// and refuses to render in another app's fullscreen Space) to our own
    /// custom preview panel, which is configured to render anywhere.
    static func isInOtherAppFullscreenSpace() -> Bool {
        let ourPID = ProcessInfo.processInfo.processIdentifier

        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }

        // Convert each NSScreen frame into CG window coordinates (origin at
        // top-left of the screen with the menu bar, Y increases downward).
        // NSScreen uses Cocoa coordinates (origin bottom-left, Y up), so we
        // flip Y against the menu-bar screen's height.
        guard let menuBarScreen = NSScreen.screens.first else { return false }
        let menuBarScreenHeight = menuBarScreen.frame.height
        let cgScreenFrames: [CGRect] = NSScreen.screens.map { screen in
            let nsFrame = screen.frame
            let cgY = menuBarScreenHeight - nsFrame.origin.y - nsFrame.height
            return CGRect(x: nsFrame.origin.x, y: cgY, width: nsFrame.width, height: nsFrame.height)
        }

        for window in windows {
            // Skip our own windows.
            if let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid == ourPID {
                continue
            }
            // Only normal-layer windows; menu bar, dock, status items live on
            // higher layers and would falsely match.
            if let layer = window[kCGWindowLayer as String] as? Int, layer != 0 {
                continue
            }
            guard let bounds = window[kCGWindowBounds as String] as? [String: CGFloat] else {
                continue
            }
            let rect = CGRect(
                x: bounds["X"] ?? 0,
                y: bounds["Y"] ?? 0,
                width: bounds["Width"] ?? 0,
                height: bounds["Height"] ?? 0
            )
            for screenFrame in cgScreenFrames {
                if abs(rect.origin.x - screenFrame.origin.x) < 2, 
                   abs(rect.origin.y - screenFrame.origin.y) < 2,
                   abs(rect.width - screenFrame.width) < 2,
                   abs(rect.height - screenFrame.height) < 2 {
                    return true
                }
            }
        }
        return false
    }
}
