import AppKit
import Carbon.HIToolbox
import Core

enum SetupWindowGeometry {
    static let inset: CGFloat = 25
    static let paneTopInset: CGFloat = 16
    static let controlsWidth: CGFloat = 390
    static let columnGap: CGFloat = 28
    static let previewWidth: CGFloat = 292
    static let contentWidth = controlsWidth + columnGap + previewWidth
    static let windowWidth = contentWidth + 2 * inset
}

/// The settings stack, which sizes its window to itself.
///
/// Why the stack and not the window controller: the size has three preconditions a caller has to
/// get right *every* time — apply the visibility changes, let the constraint pass settle, then
/// measure — and one that forgets leaves the window shorter than its content, at which point the
/// panes overlap instead of merely clipping. Measuring at the end of this view's own `layout()`
/// satisfies all three by construction: that runs after the pass, and any change to a pane, label
/// or section's `isHidden` already dirties this view. A section added later is covered without
/// anyone remembering the rule.
///
/// Why not hook the enclosing scroll view instead: flipping `isHidden` deep in the tree never
/// marks *it* dirty — its own frame does not change — so its `layout()` simply would not run
/// (measured: exactly one call, at construction). The dirty view is the one whose arrangement
/// changed, so that is the one that has to do the measuring.
///
/// The screen matters as much as the content: this window is `isMovableByWindowBackground`, so it
/// is easy to leave near the bottom edge, and a window that grows past the edge gets its frame
/// clamped by AppKit — handing the stack less height than it asked for. So growth is paired with
/// moving the window back inside the visible frame; and when the content genuinely cannot fit the
/// screen, the enclosing scroll view takes over rather than the layout being squeezed.
final class FittedContentStackView: NSStackView {
    /// The size we last asked the window for. Without it, a clamped request (content taller than
    /// the screen) would be re-issued on every pass and layout would never settle.
    private var lastRequestedSize: NSSize?
    private var lastVisibleFrame: NSRect?
    private var windowUpdateScheduled = false
    private var deferredWindowUpdateAllowed = true
    /// The window controller owns this decision because rebuilding the document creates a new
    /// stack without creating a new window. The callbacks are configured by `buildContent()` and
    /// keep the stack from mistaking its first update for the window's first measured placement.
    var shouldCenterAfterFirstWindowUpdate: (() -> Bool)?
    var didCenterAfterFirstWindowUpdate: (() -> Void)?
    private var afterWindowUpdate: (() -> Void)?
    /// Stands in for the visible frame used for both clamp measurement and window placement, so a
    /// test can exercise one complete layout cycle without depending on whichever display it runs
    /// on. The value captured by `layout()` is the rect passed to both center and clamp.
    /// Setting the stand-in after the first layout must schedule the pass that consumes it; a plain
    /// stored property would leave a clean tree measuring the real display until another change.
    var visibleFrameOverride: NSRect? {
        didSet { needsLayout = true }
    }

    /// Geometry can be unchanged while the main-queue update or a rebuild's restore callback is
    /// still waiting. The shared test settle reads these two and the view's own `needsLayout`
    /// before declaring a fixed point — a new deferred mechanism has to join that set, because
    /// unchanged geometry has already been mistaken for a settled tree once per signal.
    var deferredWindowUpdatePendingForTesting: Bool { windowUpdateScheduled }
    var deferredWindowCompletionPendingForTesting: Bool { afterWindowUpdate != nil }

    override func layout() {
        super.layout()
        guard let window, window.contentView != nil else { return }
        var target = fittingSize
        // Do not read NSScreen.main here. init uses it once to put the window on its launch
        // screen; after that, a nil window.screen means the window is not currently on any
        // display. There is no cycle-owned visible rect to capture in this pass, and choosing
        // another main screen here would reintroduce the split-screen decision this path removes.
        // The deferred application has a separate recovery fallback for that transient state.
        let visible = visibleFrameOverride ?? window.screen?.visibleFrame
        if let visible {
            target.height = min(target.height, maximumContentHeight(target, visibleHeight: visible.height, window: window))
        }
        // A screen can change without changing the clamped size; placement still has to consume
        // the new visible rect rather than letting the size early return discard it.
        let visibleFrameChanged = lastVisibleFrame != visible
        guard lastRequestedSize != target || visibleFrameChanged else {
            if !windowUpdateScheduled, let completion = afterWindowUpdate {
                afterWindowUpdate = nil
                completion()
            }
            return
        }
        lastRequestedSize = target
        lastVisibleFrame = visible
        scheduleWindowUpdate()
    }

    /// Apply the measured size after this layout pass has returned. At the point where `layout()`
    /// runs, the scroll view has already laid itself out against the old window size; applying a
    /// 155pt shrink there produced `win=702` with `clip=547`. `enclosingScrollView?.tile()` and
    /// `needsLayout = true` were both measured and left that stale clip unchanged, so the window
    /// update has to happen on the next main-queue turn instead.
    private func scheduleWindowUpdate() {
        guard !windowUpdateScheduled else { return }
        windowUpdateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.windowUpdateScheduled = false
            guard self.deferredWindowUpdateAllowed else {
                self.lastRequestedSize = nil
                self.lastVisibleFrame = nil
                return
            }
            guard let window = self.window,
                  window.contentView != nil,
                  let requestedTarget = self.lastRequestedSize
            else {
                self.afterWindowUpdate = nil
                return
            }

            let visible: NSRect?
            if let override = self.visibleFrameOverride {
                visible = override
            } else if let screen = window.screen {
                let currentVisibleFrame = screen.visibleFrame
                if let captured = self.lastVisibleFrame, captured != currentVisibleFrame {
                    // A display can disappear after measurement and before this block runs. Do
                    // not apply a rect that no longer describes the window's screen; the screen
                    // parameter observer has already made the next layout responsible for a new
                    // cycle, and this guard covers the interval before that layout is delivered.
                    self.lastVisibleFrame = nil
                    self.needsLayout = true
                    return
                }
                if self.lastVisibleFrame == nil { self.lastVisibleFrame = currentVisibleFrame }
                visible = currentVisibleFrame
            } else {
                // A window can be between displays while the screen-parameter notification is
                // being delivered. Recover it using the current main screen only at application
                // time; init's launch-screen choice remains a one-time decision.
                self.lastVisibleFrame = nil
                visible = NSScreen.main?.visibleFrame
            }

            let centerAfterUpdate = self.shouldCenterAfterFirstWindowUpdate?() == true
            let originBeforeResize = window.frame.origin
            var target = requestedTarget
            if let visible {
                target.height = min(
                    target.height,
                    self.maximumContentHeight(target, visibleHeight: visible.height, window: window)
                )
            }
            window.setContentSize(target)
            if centerAfterUpdate, let visible {
                Self.centerInside(visible, window)
                self.didCenterAfterFirstWindowUpdate?()
            } else {
                // AppKit preserves the top edge when setContentSize changes height. After the
                // window's first measured placement, keep its origin and let only the visible-frame
                // clamp move it if the resized window would otherwise leave the screen.
                window.setFrameOrigin(originBeforeResize)
            }
            if let visible { Self.moveInside(visible, window) }

            let completion = self.afterWindowUpdate
            self.afterWindowUpdate = nil
            if let completion {
                // The replacement scroll view must answer to its new clip size before the
                // language-change anchor and first responder are restored.
                window.contentView?.layoutSubtreeIfNeeded()
                completion()
            }
        }
    }

    /// A closed window may still be retained by its controller while a queued update is waiting.
    /// Drop that update's state so reopening the same controller measures a fresh window.
    func suspendDeferredWindowUpdates() {
        deferredWindowUpdateAllowed = false
        lastRequestedSize = nil
        lastVisibleFrame = nil
        afterWindowUpdate = nil
    }

    func resumeDeferredWindowUpdates() {
        deferredWindowUpdateAllowed = true
        lastRequestedSize = nil
        lastVisibleFrame = nil
        needsLayout = true
    }

    /// A screen-parameter change invalidates the visible rect captured by the previous layout
    /// cycle. The next cycle must ask `window.screen` again instead of applying coordinates from a
    /// display that may no longer exist.
    func invalidateVisibleFrame() {
        lastVisibleFrame = nil
        needsLayout = true
    }

    /// Run after the next stack measurement. If the window size changes, wait for the deferred
    /// resize and clip layout; if not, the measurement confirms the current size first.
    func afterNextWindowUpdate(_ completion: @escaping () -> Void) {
        afterWindowUpdate = completion
        needsLayout = true
    }

    /// `setContentSize` keeps the top-left corner fixed, so growing pushes the bottom edge down
    /// and off the screen. Slide the window back rather than letting AppKit clamp the height.
    /// Centering and clamping both consume the visible rect captured by the same layout pass.
    /// Calling `NSWindow.center()` here would choose `NSScreen.main` again and could place the
    /// window on a different display before `moveInside` reads the captured rect.
    static func centerInside(_ visible: NSRect, _ window: NSWindow) {
        var frame = window.frame
        frame.origin.x = visible.midX - frame.width / 2
        frame.origin.y = visible.midY - frame.height / 2
        if frame.origin != window.frame.origin { window.setFrameOrigin(frame.origin) }
    }

    static func moveInside(_ visible: NSRect, _ window: NSWindow) {
        var frame = window.frame
        frame.origin.y = max(visible.minY, min(frame.origin.y, visible.maxY - frame.height))
        frame.origin.x = max(visible.minX, min(frame.origin.x, visible.maxX - frame.width))
        if frame.origin != window.frame.origin { window.setFrameOrigin(frame.origin) }
    }

    private func maximumContentHeight(_ contentSize: NSSize, visibleHeight: CGFloat, window: NSWindow) -> CGFloat {
        let contentRect = NSRect(origin: .zero, size: contentSize)
        let frameHeight = window.frameRect(forContentRect: contentRect).height
        let chromeHeight = frameHeight - contentSize.height
        return max(0, visibleHeight - chromeHeight)
    }
}

/// The frame is wider than its alignment rect, so wrapping uses the alignment width.
final class SetupWindowWrappingLabel: NSTextField {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureWrapping()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureWrapping()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        let width = alignmentRect(forFrame: NSRect(origin: .zero, size: newSize)).width
        guard width > 0, abs(preferredMaxLayoutWidth - width) > 0.5 else { return }
        preferredMaxLayoutWidth = width
        invalidateIntrinsicContentSize()
    }

    /// Ask for the unwrapped width and keep AppKit's height. AppKit caps the width it reports at the
    /// last wrap width, so a label sized by its own content could never grow: a longer text wrapped
    /// inside the width its shorter predecessor had left ("Running…", then a sentence one word wide).
    override var intrinsicContentSize: NSSize {
        var size = super.intrinsicContentSize
        guard let cell, preferredMaxLayoutWidth > 0 else { return size }
        let unbounded = NSRect(x: 0, y: 0, width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        let natural = alignmentRect(forFrame: NSRect(origin: .zero, size: cell.cellSize(forBounds: unbounded)))
        // Rounded up: a width a fraction short of the text sends its last word to a second line.
        size.width = max(size.width, natural.width.rounded(.up))
        return size
    }

    private func configureWrapping() {
        usesSingleLineMode = false
        cell?.wraps = true
        cell?.isScrollable = false
        lineBreakStrategy = .standard
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        maximumNumberOfLines = 0
        isBezeled = false
        isBordered = false
        isEditable = false
        isSelectable = false
        drawsBackground = false
    }
}

func makeSetupWindowWrappingLabel(_ text: String = "") -> SetupWindowWrappingLabel {
    let label = SetupWindowWrappingLabel(frame: .zero)
    label.stringValue = text
    return label
}

func languagePickerIndex(stored: String, drawn: String, entries: [String?]) -> Int {
    entries.firstIndex { $0 == stored } ?? entries.firstIndex { $0 == drawn } ?? 0
}

func scrollOrigin(anchorTop: CGFloat, offset: CGFloat, clip: CGFloat) -> CGFloat {
    max(0, anchorTop - offset - clip)
}

enum SetupWindowPane: String, CaseIterable {
    case general
    case github
    case slack

    var toolbarIdentifier: NSToolbarItem.Identifier {
        NSToolbarItem.Identifier("setup.pane.\(rawValue)")
    }

    var title: String {
        switch self {
        case .general: return localized("app.setup.toolbar.general")
        case .github: return localized("app.setup.toolbar.github")
        case .slack: return localized("app.setup.toolbar.slack")
        }
    }
}

private struct SetupWindowEnvironment {
    let manifest: SetupWindowManifestStatus
    let snapshot: SetupWindowSnapshot
    let presentation: SetupWindowPresentation
}

func makeSetupFolderPanel(message: String?, allowsCreation: Bool) -> NSOpenPanel {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canCreateDirectories = allowsCreation
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.prompt = localized("app.panel.choosePrompt")
    if let message { panel.message = message }
    return panel
}

struct SetupWindowControllerEffects {
    let writeClipboard: (String) -> Bool
    let fileExists: (URL) -> Bool
    let openURL: (URL) -> Bool
    let openApplication: (String) -> Bool
    let runTerminal: (String, Terminal, TabActivation) throws -> Void
    let relaunch: () throws -> Void
    let terminate: () -> Void
    let installExtensionCopyIfNeeded: () throws -> Void
    let openInChrome: (String, @escaping (Bool) -> Void) -> Void
    // Folder contents in iCloud or on slow storage can take time to check.
    var directoryExistsInBackground: (String, @escaping (Bool) -> Void) -> Void = { path, completion in
        DispatchQueue.global(qos: .userInitiated).async {
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
            DispatchQueue.main.async { completion(exists) }
        }
    }
    var chooseFolder: (NSWindow?, String?, Bool, @escaping (String) -> Void) -> Void = { window, message, allowsCreation, completion in
        let panel = makeSetupFolderPanel(message: message, allowsCreation: allowsCreation)
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            if response == .OK, let url = panel.url { completion(url.path) }
        }
        if let window { panel.beginSheetModal(for: window, completionHandler: finish) }
        else { finish(panel.runModal()) }
    }
    var announceGuideStep: (NSApplication, String) -> Void = { application, message in
        NSAccessibility.post(element: application, notification: .announcementRequested, userInfo: [
            .announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }
    var beep: () -> Void = { NSSound.beep() }
    var showWarning: (NSWindow?, String, String) -> Void = { window, title, message in
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        if let window { alert.beginSheetModal(for: window) } else { alert.runModal() }
    }
    var showTerminalMenu: (NSMenu, NSView) -> Void = { menu, source in
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: source.bounds.maxY), in: source)
    }

    static let live = SetupWindowControllerEffects(
        writeClipboard: { value in
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            return pasteboard.setString(value, forType: .string)
        },
        fileExists: { FileManager.default.fileExists(atPath: $0.path) },
        openURL: { NSWorkspace.shared.open($0) },
        openApplication: { bundleID in
            let workspace = NSWorkspace.shared
            guard let url = workspace.urlForApplication(withBundleIdentifier: bundleID) else { return false }
            return workspace.open(url)
        },
        runTerminal: { command, terminal, activation in
            _ = try runInTerminal(command: command, terminal: terminal, activation: activation)
        },
        relaunch: {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/bin/sh")
            task.arguments = ["-c", "sleep 1; /usr/bin/open -n \"$1\"", "sh", Bundle.main.bundlePath]
            try task.run()
        },
        terminate: { NSApp.terminate(nil) },
        installExtensionCopyIfNeeded: {
            if Installer.extensionCopyNeedsUpdate() { try Installer.installExtensionCopy() }
        },
        openInChrome: { urlString, completion in
            guard let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome"),
                  let url = URL(string: urlString) else { completion(false); return }
            NSWorkspace.shared.open([url], withApplicationAt: chrome, configuration: NSWorkspace.OpenConfiguration()) {
                application, error in
                DispatchQueue.main.async { completion(application != nil && error == nil) }
            }
        }
    )
}

final class SetupWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSTextFieldDelegate {
    private var slackHotKey: SlackThreadHotKeyManaging!
    private var slackLoginItem: LoginItemManaging!
    private var hotKeyRecordingMonitor: Any?
    private var isRecordingHotKey = false
    private var hotKeyNeedsModifier = false
    private var lastSlackLoginItemFailure: Error?
    private var lastSlackRequestFailure: Error?
    private var slackRequestFailuresByOrder: [Int: Error] = [:]
    private var slackRecoveryByOrder: [Int: SetupWindowSlackRecovery] = [:]
    private var openingReasons: [SetupWindowOpeningReason] = []
    private var nextReasonOrder = 0
    private var selectedPane: SetupWindowPane = .general
    private var languageChange = SetupWindowGeneralLanguageChange.unchanged
    private var terminalTestResult = SetupWindowGeneralTerminalTestResult.notRun
    private var terminalTestAttempt = 0
    private var chromeCompletions: [String: [(Bool) -> Void]] = [:]
    private var guideChromeOpened = false
    private var guideChromeFallback = false
    var setupGuideCandidate: SetupGuidePresentation.Candidate?
    private(set) var guidePane: SetupGuidePane!
    private var appSocketRestartFeedback: SetupWindowActionFeedback?
    private var feedbackTerminal = Settings.terminal
    private var cmuxFeedback: SetupWindowCmuxActionResult?
    private var effects = SetupWindowControllerEffects.live
    private var isRebuildingForLanguageChange = false
    private var hasCenteredMeasuredWindow = false
    private var repositoryCheck: (folder: String, id: UUID)?
    private var windowHasClosed = false
    private var manifestStatusProvider: (() -> SetupWindowManifestStatus)?
    private var extensionFolderStatusProvider: (() -> SetupWindowExtensionFolderStatus)?

    private var languageObserver: NSObjectProtocol?
    private var screenParametersObserver: NSObjectProtocol?
    private var requestObserver: NSObjectProtocol?
    private var guideSuccessObserver: NSObjectProtocol?
    private var toolsObserver: NSObjectProtocol?
    private var toolbar: NSToolbar!
    private var slackToolbarItem: NSToolbarItem?
    private var helpPopover: NSPopover?

    private(set) var rootStack: FittedContentStackView!
    private(set) var sharedPanel: SetupWindowSharedPanel!
    private(set) var generalPane: SetupWindowGeneralPane!
    private(set) var githubPane: SetupWindowGitHubPane!
    private(set) var slackPane: SetupWindowSlackPane!

    var onClose: (() -> Void)?
    var selectedPaneForTesting: String { selectedPane.rawValue }
    var isRecordingHotKeyForTesting: Bool { isRecordingHotKey }
    var sharedPanelForTesting: SetupWindowSharedPanel { sharedPanel }
    var generalPaneForTesting: SetupWindowGeneralPane { generalPane }
    var githubPaneForTesting: SetupWindowGitHubPane { githubPane }
    var slackPaneForTesting: SetupWindowSlackPane { slackPane }
    var wrappingStatusLabelsForTesting: [NSTextField] {
        sharedPanel.wrappingStatusLabelsForTesting
            + generalPane.wrappingStatusLabelsForTesting
            + githubPane.wrappingStatusLabelsForTesting
            + slackPane.wrappingStatusLabelsForTesting
    }
    var cmuxPlacementNameFieldForTesting: NSTextField { githubPane.workspaceNameField }

    private var loginShellPathProvider: () -> String = Core.loginShellPath

    private var workDrain = WorkDrain.app
    private let testCommand: ShellPayload = "echo 'Pull Tab: connection OK'"

    convenience init(
        slackHotKey: SlackThreadHotKeyManaging,
        loginItem: LoginItemManaging,
        openingBlocker: ClaudeInputBlocker? = nil,
        slackRequestFailure: Error? = nil,
        manifestStatusProvider: (() -> SetupWindowManifestStatus)? = nil,
        extensionFolderStatusProvider: (() -> SetupWindowExtensionFolderStatus)? = nil,
        effects: SetupWindowControllerEffects = .live,
        workDrain: WorkDrain = .app,
        loginShellPathProvider: @escaping () -> String = Core.loginShellPath,
        setupGuideCandidate: SetupGuidePresentation.Candidate? = nil
    ) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: SetupWindowGeometry.windowWidth, height: 620),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        let launchVisibleFrame = NSScreen.main?.visibleFrame
        window.title = "Pull Tab"
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = Theme.bg
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        self.init(window: window)
        self.setupGuideCandidate = setupGuideCandidate
        self.slackHotKey = slackHotKey
        self.slackLoginItem = loginItem
        self.manifestStatusProvider = manifestStatusProvider
        self.extensionFolderStatusProvider = extensionFolderStatusProvider
        self.effects = effects
        self.workDrain = workDrain
        self.loginShellPathProvider = loginShellPathProvider
        if let openingBlocker { appendOpeningReason(.claudeInputRejected(blocker: openingBlocker, arrivalOrder: nextArrival())) }
        if let slackRequestFailure {
            lastSlackRequestFailure = slackRequestFailure
            let arrivalOrder = nextArrival()
            slackRequestFailuresByOrder[arrivalOrder] = slackRequestFailure
            appendOpeningReason(.slackThreadRequestFailed(
                detail: slackThreadRequestErrorMessage(slackRequestFailure), arrivalOrder: arrivalOrder
            ))
            selectedPane = .slack
        } else if openingBlocker != nil {
            selectedPane = .general
        }
        slackHotKey.onStateChange = { [weak self] _ in
            DispatchQueue.main.async { self?.refresh() }
        }
        window.delegate = self
        if let launchVisibleFrame {
            FittedContentStackView.centerInside(launchVisibleFrame, window)
            FittedContentStackView.moveInside(launchVisibleFrame, window)
        }
        configureToolbar()
        let environment = currentEnvironment()
        window.contentView = buildContent(using: environment)
        refresh()
        observeScreenParameters()
        window.contentView?.layoutSubtreeIfNeeded()
        requestObserver = NotificationCenter.default.addObserver(
            forName: .terminalCheckoutRequestHandled, object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }
        toolsObserver = NotificationCenter.default.addObserver(
            forName: .terminalCheckoutToolsChecked, object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }
        guideSuccessObserver = NotificationCenter.default.addObserver(
            forName: .terminalCheckoutGuideCommandSucceeded, object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }
        languageObserver = NotificationCenter.default.addObserver(
            forName: .terminalCheckoutLanguageChanged, object: nil, queue: .main
        ) { [weak self] _ in self?.rebuildForLanguageChange() }
    }

    deinit {
        stopObservingScreenParameters()
        for observer in [requestObserver, toolsObserver, languageObserver, guideSuccessObserver].compactMap({ $0 }) {
            NotificationCenter.default.removeObserver(observer)
        }
        if let hotKeyRecordingMonitor { NSEvent.removeMonitor(hotKeyRecordingMonitor) }
    }

    private func configureToolbar() {
        toolbar = NSToolbar(identifier: "terminal-checkout.setup-window")
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        toolbar.allowsUserCustomization = false
        // From the macOS 15 SDK on, a right click on the toolbar could otherwise hide its icons or its labels.
        #if compiler(>=6.0)
        if #available(macOS 15.0, *) {
            toolbar.allowsDisplayModeCustomization = false
        }
        #endif
        toolbar.autosavesConfiguration = false
        window?.toolbar = toolbar
        window?.toolbarStyle = .preference
        toolbar.selectedItemIdentifier = selectedPane.toolbarIdentifier
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        SetupWindowPane.allCases.map(\.toolbarIdentifier)
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        SetupWindowPane.allCases.map(\.toolbarIdentifier)
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        SetupWindowPane.allCases.map(\.toolbarIdentifier)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let pane = SetupWindowPane.allCases.first(where: { $0.toolbarIdentifier == itemIdentifier }) else {
            return nil
        }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.label = pane.title
        item.paletteLabel = pane.title
        item.target = self
        item.action = #selector(selectToolbarPane(_:))
        switch pane {
        case .general:
            item.image = NSApp.applicationIconImage
        case .github:
            item.image = NSImage(systemSymbolName: "chevron.left.forwardslash.chevron.right", accessibilityDescription: pane.title)
        case .slack:
            slackToolbarItem = item
            item.image = slackToolbarImage(hasFailure: lastSlackRequestFailure != nil)
            item.toolTip = lastSlackRequestFailure == nil
                ? pane.title : localized("app.setup.toolbar.slack.failure")
        }
        return item
    }

    @objc private func selectToolbarPane(_ sender: NSToolbarItem) {
        guard let pane = SetupWindowPane.allCases.first(where: { $0.toolbarIdentifier == sender.itemIdentifier }) else { return }
        selectPane(pane)
    }

    private func selectPane(_ pane: SetupWindowPane) {
        let endedRecording = selectedPane == .slack && pane != .slack && isRecordingHotKey
        if endedRecording { endHotKeyRecording() }
        selectedPane = pane
        toolbar?.selectedItemIdentifier = pane.toolbarIdentifier
        applyPaneVisibility()
        refresh()
    }

    private func slackToolbarImage(hasFailure: Bool) -> NSImage? {
        let accessibility = hasFailure
            ? localized("app.setup.toolbar.slack.failure")
            : localized("app.setup.toolbar.slack")
        // NSToolbarItem.badge is macOS 26-only; the app targets macOS 13, so draw the status symbol into this image.
        guard let symbol = NSImage(
            systemSymbolName: "bubble.left.and.bubble.right",
            accessibilityDescription: accessibility
        ) else { return nil }
        guard hasFailure else { return symbol }
        let image = NSImage(size: NSSize(width: 24, height: 24), flipped: false) { rect in
            symbol.draw(in: rect.insetBy(dx: 2, dy: 2))
            SetupWindowGeneralStatusTone.error.drawSymbol(
                in: NSRect(x: rect.maxX - 10, y: rect.minY, width: 10, height: 10)
            )
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = accessibility
        return image
    }

    private func updateSlackToolbarIndicator(_ presentation: SetupWindowPresentation) {
        guard let item = slackToolbarItem else { return }
        item.image = slackToolbarImage(hasFailure: presentation.slackToolbarHasFailureDot)
        item.toolTip = presentation.slackToolbarHasFailureDot
            ? localized("app.setup.toolbar.slack.failure") : localized("app.setup.toolbar.slack")
    }

    private func observeScreenParameters() {
        guard screenParametersObserver == nil else { return }
        screenParametersObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, !self.windowHasClosed else { return }
            self.rootStack?.invalidateVisibleFrame()
        }
    }

    private func stopObservingScreenParameters() {
        if let screenParametersObserver {
            NotificationCenter.default.removeObserver(screenParametersObserver)
            self.screenParametersObserver = nil
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if windowHasClosed {
            windowHasClosed = false
            observeScreenParameters()
            rootStack?.resumeDeferredWindowUpdates()
        }
        refresh()
    }

    func windowDidResignKey(_ notification: Notification) {
        if isRecordingHotKey { endHotKeyRecording() }
    }

    func windowWillClose(_ notification: Notification) {
        if isRecordingHotKey { endHotKeyRecording() }
        windowHasClosed = true
        repositoryCheck = nil
        guideChromeFallback = false
        stopObservingScreenParameters()
        rootStack?.suspendDeferredWindowUpdates()
        if Settings.setupGuideReopenedAt != nil { guideChromeOpened = false }
        Settings.setupGuideReopenedAt = nil
        window?.level = .normal
        openingReasons.removeAll {
            if case .claudeInputRejected = $0 { return true }
            return false
        }
        onClose?()
    }

    private func currentEnvironment() -> SetupWindowEnvironment {
        let manifest = manifestStatusProvider?() ?? Installer.setupWindowManifestStatus()
        let folder = extensionFolderStatusProvider?() ?? Installer.setupWindowExtensionFolderStatus()
        let terminal = Settings.terminal
        let installations = Terminal.allCases.map { terminal in
            SetupWindowTerminalInstallation(
                terminal: terminal, isInstalled: PermissionChecker.terminalInstallationStatusProvider(terminal)
            )
        }
        let iTermStatus = terminal == .iterm ? PermissionChecker.iTermAutomationStatus() : nil
        let stableSocket = terminal == .cmux ? PermissionChecker.cmuxSocketStatus(channel: .stable) : nil
        let nightlySocket = terminal == .cmuxNightly ? PermissionChecker.cmuxSocketStatus(channel: .nightly) : nil
        let rexConnection = terminal == .rex ? PermissionChecker.rexConnectionStatus() : nil
        let baseDirectory = Settings.baseDirectoryStatus
        let tools = Settings.toolAvailability.map {
            SetupWindowToolResults(available: $0, executable: Settings.toolExecutables ?? [:])
        }
        let currentLanguageOpeningReasons = openingReasons.map { reason -> SetupWindowOpeningReason in
            guard case .slackThreadRequestFailed(_, let arrivalOrder) = reason,
                  let failure = slackRequestFailuresByOrder[arrivalOrder] else { return reason }
            return .slackThreadRequestFailed(
                detail: slackThreadRequestErrorMessage(failure), arrivalOrder: arrivalOrder
            )
        }
        let socket = PermissionChecker.appSocketStatusProvider()
        let snapshot = SetupWindowSnapshot(
            manifest: manifest,
            extensionFolder: folder,
            lastRequestAt: Settings.lastRequestAt,
            hasExtensionContact: Settings.extensionVersionEvidence != nil,
            warnsAboutExtensionVersion: shouldWarnAboutExtensionVersion(
                expected: Installer.bundledExtensionVersion, evidence: Settings.extensionVersionEvidence,
                lastRequestAt: Settings.lastRequestAt
            ),
            appSocket: socket,
            selectedTerminal: terminal,
            terminalInstallations: installations,
            iTermAutomation: iTermStatus,
            cmuxStableSocket: stableSocket,
            cmuxNightlySocket: nightlySocket,
            rexConnection: rexConnection,
            warpAccessibilityGranted: PermissionChecker.isAccessibilityGranted,
            tools: tools,
            baseDirectory: baseDirectory,
            openingReasons: currentLanguageOpeningReasons,
            slackRequestFailureIsActive: lastSlackRequestFailure != nil,
            tabActivation: Settings.tabActivation,
            cmuxIdentityMode: Settings.cmuxPlacementIdentityMode,
            cmuxFixedName: Settings.cmuxPlacementFixedName,
            cmuxArrangement: Settings.cmuxPlacementArrangement,
            rexArrangement: Settings.rexPlacementArrangement
        )
        return SetupWindowEnvironment(
            manifest: manifest,
            snapshot: snapshot,
            presentation: SetupWindowPresentationModel.make(from: snapshot)
        )
    }

    private func refresh() {
        guard sharedPanel != nil else { return }
        var environment = currentEnvironment()
        openingReasons.removeAll { reason in
            guard case .claudeInputRejected(let blocker, _) = reason else { return false }
            return !environment.snapshot.isClaudeBlockerActive(blocker) || !blocker.setupWindowCanHelp
        }
        if environment.snapshot.openingReasons.count != openingReasons.count {
            environment = currentEnvironment()
        }
        if environment.snapshot.appSocket == .listening { appSocketRestartFeedback = nil }
        let terminal = environment.snapshot.selectedTerminal
        if terminal != feedbackTerminal {
            cmuxFeedback = nil
            terminalTestResult = .notRun
            terminalTestAttempt += 1
            feedbackTerminal = terminal
        }
        let presentation = environment.presentation
        let guide = setupGuide(environment.snapshot)
        checkOwnRepository(for: guide, in: environment.snapshot.baseDirectory)
        let previousStep = guidePane.model?.expanded
        slackRecoveryByOrder = slackRequestFailuresByOrder.compactMapValues(slackRecovery(for:))
        sharedPanel.update(
            presentation,
            manifest: environment.manifest,
            cmuxActionResult: cmuxFeedback,
            guideProblems: guide.isVisible ? guide.problems : nil,
            appSocketRestart: appSocketRestartFeedback,
            slackRecovery: slackRecoveryByOrder
        )
        let generalState = makeGeneralState(environment)
        generalPane.update(generalState)
        if !guide.floatsWindow { guideChromeFallback = false }
        guidePane.update(guide, general: generalState, terminalMenu: makeGuideTerminalPopup(),
                         help: guideFolderHelp, chromeFallback: guideChromeFallback)
        if let previousStep, let next = guide.expanded, previousStep != next,
           let label = guidePane.expandedLabel, !isRebuildingForLanguageChange, !windowHasClosed {
            effects.announceGuideStep(NSApp, label)
        }
        githubPane.update(makeGitHubState(environment))
        var slackState = makeSlackState()
        if isRecordingHotKey, !slackState.canRecordHotKey {
            endHotKeyRecording()
            slackState.isRecordingHotKey = false
        }
        slackPane.update(slackState, revealInstruction: slackRecoveryByOrder.values.contains(.instruction))
        updateSlackToolbarIndicator(presentation)
        applyPaneVisibility()
    }

    private func checkOwnRepository(for guide: SetupGuidePresentation, in directory: SetupWindowBaseDirectoryStatus) {
        guard guide.expanded == .github, !windowHasClosed else { return }
        // The clone may have moved since the previous answer.
        guidePane.opensOwnRepository = false
        guard case .path(let path)? = SetupGuidePresentation.folderValue(directory, withoutFolder: false) else {
            repositoryCheck = nil
            return
        }
        guard repositoryCheck?.folder != path else { return }
        let id = UUID()
        repositoryCheck = (path, id)
        // A linked worktree keeps its .git file even after its clone moves. Git then refuses the folder.
        effects.directoryExistsInBackground(path + "/pull-tab/.git") { [weak self] exists in
            guard let self, self.repositoryCheck?.id == id else { return }
            self.repositoryCheck = nil
            // Updating the title avoids checking terminals and tools again.
            self.guidePane.opensOwnRepository = exists
        }
    }

    private func makeGeneralState(_ environment: SetupWindowEnvironment) -> SetupWindowGeneralPaneState {
        let snapshot = environment.snapshot
        let manifestStatus: SetupWindowGeneralIndicator
        switch snapshot.manifest {
        case .registered:
            manifestStatus = .init(text: localized("app.status.manifest.registered"), tone: .success)
        case .notRegistered:
            manifestStatus = .init(text: localized("app.setup.install.nativeHost.problem.notRegistered"), tone: .error)
        case .wrongRelayPath:
            manifestStatus = .init(text: localized("app.setup.install.nativeHost.problem.wrongPath"), tone: .warning)
        case .wrongExtensionID:
            manifestStatus = .init(text: localized("app.setup.install.nativeHost.problem.wrongExtensionID"), tone: .warning)
        }
        let socketStatus = snapshot.appSocket == .listening
            ? SetupWindowGeneralIndicator(text: localized("app.setup.severity.success"), tone: .success)
            : SetupWindowGeneralIndicator(text: localized("app.setup.problem.socket.cause"), tone: .error)
        return SetupWindowGeneralPaneState(
            presentation: environment.presentation,
            appVersion: appVersion,
            requestRelativeTime: snapshot.lastRequestAt.map(relative),
            terminalInstallations: snapshot.terminalInstallations,
            nativeHostStatus: manifestStatus,
            appSocketStatus: socketStatus,
            terminalStatus: terminalIndicator(snapshot),
            tools: snapshot.tools,
            savedTabActivation: Settings.tabActivation,
            terminalTestResult: terminalTestResult,
            storedLanguage: Settings.language,
            resolvedLanguage: AppLocalization.resolvedTag(),
            languageChange: languageChange,
            cmuxFeedback: cmuxFeedback
        )
    }

    private func terminalIndicator(_ snapshot: SetupWindowSnapshot) -> SetupWindowGeneralIndicator {
        let terminal = snapshot.selectedTerminal
        guard terminal == .rex || snapshot.isInstalled(terminal) != false else {
            if terminal.cmuxChannel != nil {
                return .init(text: localized("app.setup.general.status.cmux.notInstalled"), tone: .error)
            }
            return .init(text: localized("app.setup.general.status.terminalNotInstalled"), tone: .error)
        }
        switch terminal {
        case .iterm:
            guard let status = snapshot.iTermAutomation else {
                return .init(text: localized("app.setup.general.status.iterm.checkFailed"), tone: .warning)
            }
            switch status {
            case .granted:
                return .init(text: localized("app.setup.general.status.iterm.automationAllowed"), tone: .success)
            case .denied:
                return .init(text: localized("app.setup.general.status.iterm.permissionDenied"), tone: .error)
            case .notDetermined:
                return .init(text: localized("app.setup.general.status.iterm.permissionNeeded"), tone: .warning)
            case .targetNotRunning:
                return .init(text: localized("app.setup.general.status.iterm.cannotCheck"), tone: .warning)
            case .unknown:
                return .init(text: localized("app.setup.general.status.iterm.checkFailed"), tone: .warning)
            }
        case .wezterm:
            return .init(text: localized("app.setup.general.status.wezterm.noPermissionNeeded"), tone: .success)
        case .warp:
            return snapshot.warpAccessibilityGranted
                ? .init(text: localized("app.setup.general.status.warp.accessibilityAllowed"), tone: .success)
                : .init(text: localized("app.setup.general.status.warp.accessibilityMissing"), tone: .warning)
        case .rex:
            let status = snapshot.isInstalled(.rex) == false ? .notInstalled : snapshot.rexConnection ?? .notRunning
            switch status {
            case .notInstalled:
                return .init(text: localized("app.setup.general.status.rex.notInstalled"), tone: .error)
            case .notRunning:
                return .init(text: localized("app.setup.general.status.rex.notRunning"), tone: .warning)
            case .remoteControlOff:
                return .init(text: localized("app.setup.general.status.rex.remoteControlOff"), tone: .warning)
            case .reachable:
                return .init(text: localized("app.setup.general.status.reachable"), tone: .success)
            }
        case .cmux, .cmuxNightly:
            guard let channel = terminal.cmuxChannel,
                  let status = snapshot.cmuxSocketStatus(for: channel) else {
                return .init(text: localized("app.setup.general.status.cmux.checkFailed"), tone: .warning)
            }
            switch status {
            case .reachable:
                return .init(text: localized("app.setup.general.status.reachable"), tone: .success)
            case .notInstalled:
                return .init(text: localized("app.setup.general.status.cmux.notInstalled"), tone: .error)
            case .denied:
                return .init(text: localized("app.setup.general.status.cmux.accessDenied"), tone: .error)
            case .notRunning:
                return .init(text: localized("app.setup.general.status.cmux.notRunning"), tone: .warning)
            case .failed:
                return .init(text: localized("app.setup.general.status.cmux.checkFailed"), tone: .warning)
            }
        }
    }

    private func makeGitHubState(_ environment: SetupWindowEnvironment) -> SetupWindowGitHubPaneState {
        let draftProblem = baseDirectoryProblem(githubPane?.baseDirectoryField.stringValue ?? Settings.baseDirectory)
        let storedProblem = baseDirectoryProblem(Settings.baseDirectory)
        return SetupWindowGitHubPaneState(
            presentation: environment.presentation,
            baseDirectory: Settings.baseDirectory,
            baseDirectoryDraftProblem: draftProblem,
            storedBaseDirectoryProblem: storedProblem,
            cmuxIdentityMode: Settings.cmuxPlacementIdentityMode,
            cmuxFixedName: Settings.cmuxPlacementFixedName
        )
    }

    private func makeSlackState() -> SetupWindowSlackPaneState {
        let combination = slackHotKey.combination
        let display = combination?.displayString(keyLabel: hotKeyKeyLabel(combination!.keyCode))
        let status: Int32?
        if case .failed(_, let code) = slackHotKey.state { status = code } else { status = nil }
        return SetupWindowSlackPaneState(
            workDirectory: SetupWindowSlackField(Settings.slackThreadWorkDirectory) {
                try validatedSlackThreadWorkDirectory($0)
            },
            instruction: SetupWindowSlackField(Settings.slackThreadInstruction, validate: validatedSlackThreadInstruction),
            hotKeyDisplayString: display,
            isRecordingHotKey: isRecordingHotKey,
            needsModifierWarning: hotKeyNeedsModifier,
            registrationFailureStatus: status,
            loginItemStatus: slackLoginItem.status,
            loginItemFailureMessage: lastSlackLoginItemFailure.map(slackLoginItemFailureMessage),
            claudeIsExecutable: Settings.claudeIsExecutable
        )
    }

    private func baseDirectoryProblem(_ value: String) -> BaseDirectoryProblem? {
        do {
            _ = try normalizedBaseDirectory(value)
            return nil
        } catch CommandError.invalidBaseDirectory(let problem, _) {
            return problem
        } catch {
            return nil
        }
    }

    private func buildContent(using environment: SetupWindowEnvironment) -> NSView {
        let stack = FittedContentStackView()
        stack.shouldCenterAfterFirstWindowUpdate = { [weak self] in self.map { !$0.hasCenteredMeasuredWindow } ?? false }
        stack.didCenterAfterFirstWindowUpdate = { [weak self] in self?.hasCenteredMeasuredWindow = true }
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        // The document view is sized by its fitting content and these explicit scroll-content
        // constraints. Translating its initial zero frame would add a zero-height autoresizing
        // constraint and leave the window with only its title bar and toolbar.
        stack.translatesAutoresizingMaskIntoConstraints = false
        // A standard title bar and preference toolbar own the chrome above this document; 12pt is the content separation after them.
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 0, bottom: 16, right: 0)
        stack.wantsLayer = true
        stack.layer?.backgroundColor = Theme.bg.cgColor
        stack.visibleFrameOverride = rootStack?.visibleFrameOverride
        stack.widthAnchor.constraint(equalToConstant: SetupWindowGeometry.windowWidth).isActive = true

        sharedPanel = SetupWindowSharedPanel(
            presentation: environment.presentation,
            manifest: environment.manifest,
            cmuxActionResult: cmuxFeedback,
            target: self,
            selectors: sharedPanelSelectors
        )
        generalPane = SetupWindowGeneralPane(
            state: makeGeneralState(environment), target: self, selectors: generalPaneSelectors
        )
        guidePane = SetupGuidePane(
            target: self, languageChange: #selector(languageChanged), restart: #selector(restartForLanguage),
            selectors: guideSelectors, prepareDrag: { [weak self] in self?.prepareGuideDrag() ?? false }
        )
        githubPane = SetupWindowGitHubPane(
            state: makeGitHubState(environment), target: self, selectors: githubPaneSelectors
        )
        slackPane = SetupWindowSlackPane(
            state: makeSlackState(), target: self, selectors: slackPaneSelectors,
            loginShellPathProvider: loginShellPathProvider
        )
        for (identifier, view) in [
            ("panel.shared", sharedPanel as NSView),
            ("pane.general", generalPane as NSView),
            ("pane.guide", guidePane as NSView),
            ("pane.github", githubPane as NSView),
            ("pane.slack", slackPane as NSView),
        ] {
            view.identifier = NSUserInterfaceItemIdentifier(identifier)
            stack.addArrangedSubview(view)
        }
        rootStack = stack
        applyPaneVisibility()

        let scroll = NSScrollView()
        scroll.drawsBackground = true
        scroll.backgroundColor = Theme.bg
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.automaticallyAdjustsContentInsets = false
        scroll.documentView = stack
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
        ])
        return scroll
    }

    private var sharedPanelSelectors: [SetupWindowSharedPanelAction: Selector] {
        [
            .registerManifest: #selector(registerManifest),
            .installInChrome: #selector(installInChrome),
            .openExtensionsPage: #selector(openExtensionsPage),
            .requestPermission: #selector(requestPermission),
            .openAutomationSettings: #selector(openAutomationSettings),
            .requestAccessibility: #selector(requestAccessibility),
            .openAccessibilitySettings: #selector(openAccessibilitySettings),
            .openCmuxConfig: #selector(openCmuxConfig),
            .refreshCmuxStatus: #selector(refreshCmuxStatus),
            .refreshRexStatus: #selector(refreshRexStatus),
            .openRex: #selector(openRex),
            .restartApp: #selector(restartApp),
            .openTerminalSettings: #selector(openTerminalSettings),
            .recoverSlackRequest: #selector(recoverSlackRequest(_:)),
            .openBaseDirectorySettings: #selector(openBaseDirectorySettings),
            .showZoxideInstallHelp: #selector(showZoxideInstallHelp(_:)),
            .showGhInstallHelp: #selector(showGhInstallHelp(_:)),
            .showClaudeInstallHelp: #selector(showClaudeInstallHelp(_:)),
            .showAppInstallHelp: #selector(showAppInstallHelp(_:)),
            .dismissSetupGuide: #selector(dismissSetupGuide),
        ]
    }

    var guideSelectors: [SetupGuideAction: Selector] {
        [
            .changeTerminal: #selector(changeGuideTerminal),
            .changeFolder: #selector(changeGuideFolder),
            .chooseFolder: #selector(chooseGuideFolder),
            .skipFolder: #selector(skipGuideFolder),
            .useFolder: #selector(useGuideFolder),
            .openChrome: #selector(openGuideChrome),
            .copyGuideExtensionPath: #selector(copyGuideExtensionPath),
            .openGitHub: #selector(openGuideGitHub),
            .dismiss: #selector(dismissSetupGuide),
        ]
    }

    private var generalPaneSelectors: [SetupWindowGeneralAction: Selector] {
        [
            .terminalChanged: #selector(terminalChanged(_:)),
            .tabActivationChanged: #selector(tabActivationChanged(_:)),
            .testTerminal: #selector(testTerminal),
            .languageChanged: #selector(languageChanged(_:)),
            .restartForLanguage: #selector(restartForLanguage),
            .reshowInstall: #selector(reshowInstall),
            .openCmuxConfig: #selector(openCmuxConfig),
            .refreshCmuxStatus: #selector(refreshCmuxStatus),
            .refreshRexStatus: #selector(refreshRexStatus),
        ]
    }

    private var githubPaneSelectors: [SetupWindowGitHubAction: Selector] {
        [
            .openOptionsPage: #selector(openOptionsPage),
            .chooseBaseDirectory: #selector(chooseBaseDirectory),
            .baseDirectoryEdited: #selector(baseDirectoryEdited),
            .placementArrangementChanged: #selector(placementArrangementChanged(_:)),
            .cmuxPlacementNameEdited: #selector(cmuxPlacementNameEdited),
        ]
    }

    private var slackPaneSelectors: [SetupWindowSlackAction: Selector] {
        [
            .slackThreadSettingsEdited: #selector(slackThreadSettingsEdited),
            .chooseSlackWorkDirectory: #selector(chooseSlackWorkDirectory),
            .recordSlackHotKey: #selector(recordSlackHotKey),
            .clearSlackHotKey: #selector(clearSlackHotKey),
            .slackLoginItemToggled: #selector(slackLoginItemToggled),
        ]
    }

    private func applyPaneVisibility() {
        guard rootStack != nil else { return }
        let guideVisible = guidePane?.model?.isVisible == true && selectedPane == .general
        guidePane?.isHidden = !guideVisible
        guidePane?.updateProblemSpacing(sharedPanel?.isHidden == false)
        generalPane?.isHidden = selectedPane != .general || guideVisible
        sharedPanel?.guidePrimaryAction = guideVisible ? guidePane.primaryAction : nil
        window?.level = guideVisible && !windowHasClosed && guidePane.model?.floatsWindow == true ? .floating : .normal
        githubPane?.isHidden = selectedPane != .github
        slackPane?.isHidden = selectedPane != .slack
        sharedPanel?.panePrimaryAction = switch selectedPane {
        case .general: nil
        case .github: githubPane?.optionsButton
        case .slack: slackPane?.panePrimaryAction
        }
        window?.recalculateKeyViewLoop()
        rootStack?.needsLayout = true
    }

    private var appVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).map { "v\($0)" } ?? "dev"
    }

    private static var relativeFormatterCache: (tag: String, formatter: RelativeDateTimeFormatter)?

    static func relativeFormatter(for tag: String) -> RelativeDateTimeFormatter {
        if let cached = relativeFormatterCache, cached.tag == tag { return cached.formatter }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: tag)
        formatter.dateTimeStyle = .named
        relativeFormatterCache = (tag, formatter)
        return formatter
    }

    private func relative(_ date: Date) -> String {
        Self.relativeFormatter(for: AppLocalization.resolvedTag()).localizedString(for: date, relativeTo: Date())
    }

    private func nextArrival() -> Int {
        defer { nextReasonOrder += 1 }
        return nextReasonOrder
    }

    private func appendOpeningReason(_ reason: SetupWindowOpeningReason) {
        openingReasons.append(reason)
    }

    func presentCurrentProblems(in pane: SetupWindowPane) {
        selectPane(pane)
        refresh()
        rootStack.afterNextWindowUpdate { [weak self] in self?.scrollToProblems() }
    }

    func presentClaudeInputRejection(_ blocker: ClaudeInputBlocker) {
        guard blocker.setupWindowCanHelp else { return }
        appendOpeningReason(.claudeInputRejected(blocker: blocker, arrivalOrder: nextArrival()))
        presentCurrentProblems(in: .general)
    }

    func presentSlackThreadRequestFailure(_ error: Error) {
        lastSlackRequestFailure = error
        let arrivalOrder = nextArrival()
        slackRequestFailuresByOrder[arrivalOrder] = error
        appendOpeningReason(.slackThreadRequestFailed(
            detail: slackThreadRequestErrorMessage(error), arrivalOrder: arrivalOrder
        ))
        presentCurrentProblems(in: .slack)
    }

    private func scrollToProblems() {
        guard let window,
              let scrollView = window.contentView as? NSScrollView,
              let document = scrollView.documentView else { return }

        // Problems and opening reasons appear at the top of the document.
        let clipHeight = scrollView.contentView.bounds.height
        document.scroll(NSPoint(x: 0, y: document.isFlipped ? 0 : max(0, document.bounds.height - clipHeight)))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    func clearSlackThreadRequestFailure() {
        lastSlackRequestFailure = nil
        slackRequestFailuresByOrder.removeAll()
        openingReasons.removeAll {
            if case .slackThreadRequestFailed = $0 { return true }
            return false
        }
        refresh()
    }

    func refreshForTesting() { refresh() }

    func selectTerminalForTesting(_ terminal: Terminal) {
        Settings.terminal = terminal
        refresh()
    }

    private func anchorToRestore(_ role: NSUserInterfaceItemIdentifier) -> NSView? {
        let views = rootStack?.arrangedSubviews ?? []
        guard let index = views.firstIndex(where: { $0.identifier == role }) else { return nil }
        return views[index...].first(where: { !$0.isHidden && $0.frame.height > 0 })
            ?? views[..<index].last(where: { !$0.isHidden && $0.frame.height > 0 })
    }

    private struct SetupWindowPlace {
        var focusedRole: NSUserInterfaceItemIdentifier?
        var selection: NSRange?
        var anchorRole: NSUserInterfaceItemIdentifier?
        var anchorOffset: CGFloat = 0
    }

    private func capturePlace(in window: NSWindow) -> SetupWindowPlace {
        var place = SetupWindowPlace()
        let editor = window.firstResponder as? NSTextView
        let focused = (editor?.delegate as? NSView) ?? (window.firstResponder as? NSView)
        place.focusedRole = focused?.identifier
        place.selection = editor?.selectedRange
        guard let scroll = window.contentView as? NSScrollView,
              let rootStack else { return place }
        let top = scroll.documentVisibleRect.maxY
        let visible = rootStack.arrangedSubviews.filter { !$0.isHidden && $0.frame.height > 0 }
        let anchor = visible.filter { $0.frame.maxY >= top }.min { $0.frame.maxY < $1.frame.maxY }
            ?? visible.max { $0.frame.maxY < $1.frame.maxY }
        if let anchor {
            place.anchorRole = anchor.identifier
            place.anchorOffset = anchor.frame.maxY - top
        }
        return place
    }

    private func restore(_ place: SetupWindowPlace, in window: NSWindow) {
        if let scroll = window.contentView as? NSScrollView,
           let document = scroll.documentView,
           let role = place.anchorRole,
           let anchor = anchorToRestore(role) {
            let origin = scrollOrigin(anchorTop: anchor.frame.maxY, offset: place.anchorOffset,
                                      clip: scroll.contentView.bounds.height)
            document.scroll(NSPoint(x: 0, y: origin))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        // A control in a hidden pane does not take focus back: macOS 15 resigns a field editor that
        // is laid out inside a hidden view, and the end of editing commits the carried-over draft.
        guard let role = place.focusedRole,
              let control = window.contentView?.firstDescendant(withRole: role),
              !control.isHiddenOrHasHiddenAncestor,
              window.makeFirstResponder(control) else { return }
        guard let selection = place.selection,
              let editor = (control as? NSControl)?.currentEditor() else { return }
        let length = editor.string.utf16.count
        let location = min(selection.location, length)
        editor.selectedRange = NSRange(location: location, length: min(selection.length, length - location))
    }

    func rebuildForLanguageChange() {
        guard let window else { return }
        let place = capturePlace(in: window)
        let reopenHelp = generalPane.generalHelpPopover.isShown
        if reopenHelp {
            generalPane.generalHelpPopover.delegate = nil
            generalPane.generalHelpPopover.close()
        }
        let drafts = (githubPane.baseDirectoryField.stringValue,
                      githubPane.workspaceNameField.stringValue,
                      slackPane.workDirectoryField.stringValue,
                      slackPane.instructionField.stringValue)
        let oldStack = rootStack
        let environment = currentEnvironment()
        isRebuildingForLanguageChange = true
        defer { isRebuildingForLanguageChange = false }
        // End the edit while the rebuild guard holds, then cut the old controls loose: whatever ends
        // a replaced field's editing later must not commit the draft carried over to the new field.
        window.makeFirstResponder(nil)
        if let oldContent = window.contentView { detachControls(in: oldContent) }
        window.contentView = buildContent(using: environment)
        githubPane.baseDirectoryField.stringValue = drafts.0
        githubPane.workspaceNameField.stringValue = drafts.1
        slackPane.workDirectoryField.stringValue = drafts.2
        slackPane.instructionField.stringValue = drafts.3
        configureToolbar()
        refresh()
        window.contentView?.layoutSubtreeIfNeeded()
        rootStack.visibleFrameOverride = oldStack?.visibleFrameOverride
        rootStack.afterNextWindowUpdate { [weak self, weak window] in
            guard let self, let window, self.window === window else { return }
            self.restore(place, in: window)
            if reopenHelp, self.selectedPane == .general, !self.generalPane.isHidden {
                self.generalPane.showHelp()
            }
        }
    }

    /// A control from a replaced pane must not write settings: its action and delegate would read
    /// the new pane's fields, which hold carried-over drafts.
    private func detachControls(in view: NSView) {
        if let control = view as? NSControl {
            control.target = nil
            control.action = nil
        }
        if let field = view as? NSTextField { field.delegate = nil }
        for subview in view.subviews { detachControls(in: subview) }
    }

    @objc private func terminalChanged(_ sender: NSPopUpButton) {
        guard let raw = sender.selectedItem?.representedObject as? String else { return }
        Settings.terminal = Terminal(storedValue: raw)
        refresh()
    }

    @objc private func tabActivationChanged(_ sender: NSSegmentedControl) {
        guard Settings.terminal != .warp else { return }
        Settings.tabActivation = sender.selectedSegment == 1 ? .background : .foreground
        refresh()
    }

    @objc private func languageChanged(_ sender: NSPopUpButton) {
        guard let choice = sender.selectedItem?.representedObject as? String else { return }
        guard choice != Settings.language else { return }
        languageChange = .changed
        Settings.language = choice
    }

    @objc private func restartForLanguage() {
        relaunchThroughGate(
            onRefused: { languageChange = .restartBlocked },
            onFailed: { languageChange = .restartFailed }
        )
    }

    /// Every restart takes the delivery gate's admission first: relaunching while claude input is
    /// being delivered cuts that delivery off and orphans a Warp helper (`LocaleRestartGate`).
    private func relaunchThroughGate(onRefused: () -> Void, onFailed: () -> Void) {
        guard LocaleRestartGate.admitRestart() else {
            onRefused()
            refresh()
            return
        }
        do {
            try effects.relaunch()
        } catch {
            LocaleRestartGate.withdrawAdmission()
            checkoutLog("the relaunch could not be started, so the app is not restarting — \(errorMessage(error))")
            onFailed()
            refresh()
            return
        }
        effects.terminate()
    }

    @objc private func registerManifest() {
        do { try Installer.installManifest() }
        catch { showError(localized("app.alert.manifestFailed"), error) }
        refresh()
    }

    private func setupGuide(_ snapshot: SetupWindowSnapshot) -> SetupGuidePresentation {
        SetupGuidePresentation(
            snapshot: snapshot, pane: selectedPane, withoutFolder: Settings.setupGuideWithoutFolder,
            contact: Settings.extensionVersionEvidence?.observedAt,
            finished: Settings.setupGuideFinished, reopenedAt: Settings.setupGuideReopenedAt,
            chromeOpened: guideChromeOpened, candidate: setupGuideCandidate
        )
    }

    private var guideFolderHelp: String {
        Settings.toolAvailability?["zoxide"] == true
            ? localized("app.setup.github.baseDirectory.help") : localized("app.setup.guide.folder.help")
    }

    private func makeGuideTerminalPopup() -> NSPopUpButton {
        let popup = SetupPopUpButton(frame: .zero, pullsDown: false)
        popup.autoenablesItems = false
        popup.target = self
        popup.action = #selector(terminalChanged)
        popup.identifier = setupWindowControlRole(#selector(terminalChanged), "guide")
        for item in generalPane.terminalPopup.itemArray {
            let copy = NSMenuItem(title: item.title, action: nil, keyEquivalent: "")
            copy.representedObject = item.representedObject
            copy.isEnabled = item.isEnabled
            popup.menu?.addItem(copy)
        }
        popup.selectItem(at: generalPane.terminalPopup.indexOfSelectedItem)
        return popup
    }

    @objc private func changeGuideTerminal(_ sender: NSButton) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for item in generalPane.terminalPopup.itemArray {
            let choice = NSMenuItem(title: item.title, action: #selector(selectGuideTerminal), keyEquivalent: "")
            choice.target = self
            choice.representedObject = item.representedObject
            choice.state = item == generalPane.terminalPopup.selectedItem ? .on : .off
            choice.isEnabled = item.isEnabled
            menu.addItem(choice)
        }
        effects.showTerminalMenu(menu, sender)
    }

    @objc private func selectGuideTerminal(_ sender: NSMenuItem) {
        guard sender.isEnabled, let value = sender.representedObject as? String else { return }
        Settings.terminal = Terminal(storedValue: value)
        refresh()
    }

    @objc private func openExtensionsPage() { openChromeWithAudibleFailure("chrome://extensions") }

    private func openChromeWithAudibleFailure(_ url: String) {
        openChrome(url) { [beep = effects.beep] opened in
            if !opened { beep() }
        }
    }

    private func openChrome(_ url: String, completion: @escaping (Bool) -> Void) {
        chromeCompletions[url, default: []].append(completion)
        guard chromeCompletions[url]?.count == 1 else { return }
        effects.openInChrome(url) { [weak self] opened in
            let completions = self?.chromeCompletions.removeValue(forKey: url) ?? []
            completions.forEach { $0(opened) }
        }
    }

    @objc private func installInChrome() {
        guard prepareExtensionFolder() else { return }
        reopenSetupGuide(withoutFolder: true)
        openGuideExtensionsPage()
    }

    @objc private func openGuideChrome() {
        guard prepareExtensionFolder() else { return }
        openGuideExtensionsPage()
    }

    private func prepareExtensionFolder() -> Bool {
        do {
            try effects.installExtensionCopyIfNeeded()
            return true
        } catch {
            showError(localized("app.alert.extensionFolderFailed"), error)
            return false
        }
    }

    private func prepareGuideDrag() -> Bool {
        let folder = extensionFolderStatusProvider?() ?? Installer.setupWindowExtensionFolderStatus()
        return folder == .present || prepareExtensionFolder()
    }

    @objc private func copyGuideExtensionPath() {
        guard guidePane.model?.floatsWindow == true else { return }
        guideChromeFallback = false
        if prepareExtensionFolder() {
            guideChromeFallback = effects.writeClipboard(Installer.extensionDirectory)
            if !guideChromeFallback { effects.beep() }
        }
        refresh()
    }

    private func openGuideExtensionsPage() {
        let reportFailure = chromeFailure(for: .chrome)
        openChrome("chrome://extensions") { [weak self] opened in
            guard opened else { reportFailure(); return }
            guard let self, !self.windowHasClosed else { return }
            self.guidePane.clearFeedback()
            self.guideChromeOpened = true
            self.refresh()
        }
    }

    @objc private func dismissSetupGuide() {
        Settings.setupGuideFinished = true
        Settings.setupGuideReopenedAt = nil
        guideChromeOpened = false
        guidePane.clearFeedback()
        refresh()
    }

    @objc private func reshowInstall() {
        generalPane.generalHelpPopover.close()
        reopenSetupGuide(withoutFolder: false)
    }

    private func reopenSetupGuide(withoutFolder: Bool) {
        Settings.setupGuideWithoutFolder = withoutFolder
        Settings.setupGuideReopenedAt = Date()
        guideChromeOpened = false
        guideChromeFallback = false
        guidePane.clearFeedback()
        selectPane(.general)
    }

    @objc private func openOptionsPage() { openChromeWithAudibleFailure(Installer.optionsPageURL) }

    private func chromeFailure(for step: SetupGuideStep) -> () -> Void {
        { [weak self, beep = effects.beep] in
            guard let self, !self.windowHasClosed else { beep(); return }
            self.guidePane.setFeedback(localized("app.setup.guide.chrome.openFailed"), for: step)
            self.refresh()
            if self.guidePane.isHidden || self.guidePane.model?.expanded != step { beep() }
        }
    }

    @objc private func openGuideGitHub() {
        let slug = guidePane.opensOwnRepository ? SetupGuidePresentation.ownRepository : ""
        openChrome("https://github.com/" + slug) { [weak self, reportFailure = chromeFailure(for: .github)] opened in
            guard opened else { reportFailure(); return }
            self?.guidePane.setFeedback(nil, for: .github)
            self?.refresh()
        }
    }

    @objc private func useGuideFolder() {
        guard case .candidate(let candidate)? = guidePane.model?.folderCard else { return }
        if case .normalized(_, directoryExists: false) = Settings.directoryStatus(candidate.path) {
            setupGuideCandidate = nil
            guidePane.setFeedback(localized("app.baseDir.notSaved", localized("app.baseDir.reason.missing")), for: .folder)
            refresh()
            return
        }
        saveGuideFolder(candidate.path, opensChrome: true)
    }

    @objc private func skipGuideFolder() {
        Settings.setupGuideWithoutFolder = true
        advanceAfterGuideFolder()
        refresh()
    }

    private func advanceAfterGuideFolder() {
        guidePane.clearFeedback()
        if !guideChromeOpened, setupGuide(currentEnvironment().snapshot).expanded == .chrome { openGuideChrome() }
    }

    @objc private func chooseGuideFolder() { chooseGuideDirectory(opensChrome: true) }
    @objc private func changeGuideFolder() { chooseGuideDirectory(opensChrome: false) }

    private func chooseGuideDirectory(opensChrome: Bool) {
        effects.chooseFolder(window, guideFolderHelp, true) { [weak self] path in
            self?.saveGuideFolder(path, opensChrome: opensChrome)
        }
    }

    private func saveGuideFolder(_ path: String, opensChrome: Bool) {
        do {
            try saveBaseDirectory(path)
            Settings.setupGuideWithoutFolder = false
            if opensChrome { advanceAfterGuideFolder() } else { guidePane.clearFeedback() }
        } catch CommandError.invalidBaseDirectory(let problem, _) {
            let message = localized("app.baseDir.notSaved", setupWindowBaseDirectoryReason(problem))
            if guidePane.model?.expanded == .folder {
                guidePane.setFeedback(message, for: .folder)
            } else {
                effects.showWarning(window, localized("app.setup.github.baseDirectory.title"), message)
            }
        } catch {
            showError(localized("app.setup.github.baseDirectory.title"), error)
        }
        refresh()
    }

    private func saveBaseDirectory(_ path: String) throws {
        let normalized = try normalizedBaseDirectory(path) ?? ""
        Settings.baseDirectory = normalized
        githubPane.baseDirectoryField.stringValue = normalized
    }

    @objc private func baseDirectoryEdited() {
        guard !isRebuildingForLanguageChange else { return }
        let typed = githubPane.baseDirectoryField.stringValue
        do {
            try saveBaseDirectory(typed)
        } catch {
            refresh()
            return
        }
        refresh()
    }

    @objc private func chooseBaseDirectory() {
        chooseDirectory { [weak self] path in
            guard let self else { return }
            self.githubPane.baseDirectoryField.stringValue = path
            self.baseDirectoryEdited()
        }
    }

    @objc private func chooseSlackWorkDirectory() {
        chooseDirectory { [weak self] path in
            guard let self else { return }
            self.slackPane.workDirectoryField.stringValue = path
            Settings.slackThreadWorkDirectory = path
            self.refresh()
        }
    }

    private func chooseDirectory(_ completion: @escaping (String) -> Void) {
        effects.chooseFolder(window, nil, false, completion)
    }

    @objc private func placementArrangementChanged(_ sender: NSSegmentedControl) {
        let terminal = Settings.terminal
        if terminal == .rex {
            let values: [RexPlacementArrangement] = [.pane, .tab]
            guard values.indices.contains(sender.selectedSegment) else { return }
            Settings.rexPlacementArrangement = values[sender.selectedSegment].rawValue
        } else if terminal.cmuxChannel != nil {
            let values: [CmuxPlacementArrangement] = [.panePerItem, .tabPerItem, .workspacePerItem]
            guard values.indices.contains(sender.selectedSegment) else { return }
            Settings.cmuxPlacementArrangement = values[sender.selectedSegment].rawValue
        } else {
            return
        }
        refresh()
    }

    @objc private func cmuxPlacementNameEdited() {
        guard !isRebuildingForLanguageChange, let edited = githubPane.takeEditedWorkspaceName() else { return }
        let parsed = CmuxPlacementPreset.parse(rawIdentityMode: "fixed-name", rawFixedName: edited, rawArrangement: nil)
        // A list run reads both values on another queue. The mode that uses a name never exists
        // without the new name, so that run cannot open a workspace named by an old value.
        switch parsed.identityMode {
        case .alwaysNew:
            Settings.cmuxPlacementIdentityMode = "always-new"
            Settings.cmuxPlacementFixedName = ""
        case .fixedName(let name):
            Settings.cmuxPlacementFixedName = name
            Settings.cmuxPlacementIdentityMode = "fixed-name"
        }
        refresh()
    }

    @objc private func slackThreadSettingsEdited() {
        guard !isRebuildingForLanguageChange else { return }
        Settings.slackThreadWorkDirectory = slackPane.workDirectoryField.stringValue
        Settings.slackThreadInstruction = slackPane.instructionField.stringValue
        refresh()
    }

    func controlTextDidChange(_ notification: Notification) {
        guard !isRebuildingForLanguageChange, let field = notification.object as? NSTextField else { return }
        if field === slackPane.workDirectoryField {
            Settings.slackThreadWorkDirectory = field.stringValue
            refresh()
        } else if field === slackPane.instructionField {
            Settings.slackThreadInstruction = field.stringValue
            refresh()
        }
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard !isRebuildingForLanguageChange,
              notification.object as? NSTextField === slackPane.instructionField else { return }
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }

    @objc private func recordSlackHotKey() {
        guard !isRecordingHotKey else { endHotKeyRecording(); refresh(); return }
        guard makeSlackState().canRecordHotKey else { return }
        isRecordingHotKey = true
        hotKeyNeedsModifier = false
        slackHotKey.suspend()
        hotKeyRecordingMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleHotKeyRecordingEvent(event)
        }
        refresh()
    }

    func handleHotKeyRecordingEvent(_ event: NSEvent) -> NSEvent? {
        guard isRecordingHotKey else { return event }
        let modifiers = hotKeyModifiers(from: event.modifierFlags)
        if Int(event.keyCode) == kVK_Escape && modifiers.isEmpty {
            endHotKeyRecording()
            refresh()
            return nil
        }
        guard let combination = HotKeyCombination(keyCode: UInt32(event.keyCode), modifiers: modifiers) else {
            hotKeyNeedsModifier = true
            refresh()
            return nil
        }
        Settings.slackThreadHotKey = combination
        slackHotKey.apply(combination)
        endHotKeyRecording()
        refresh()
        return nil
    }

    private func endHotKeyRecording() {
        if let hotKeyRecordingMonitor { NSEvent.removeMonitor(hotKeyRecordingMonitor) }
        hotKeyRecordingMonitor = nil
        isRecordingHotKey = false
        slackHotKey.resume()
    }

    @objc private func clearSlackHotKey() {
        Settings.slackThreadHotKey = nil
        slackHotKey.apply(nil)
        refresh()
    }

    @objc private func slackLoginItemToggled() {
        do {
            try slackLoginItem.setEnabled(slackPane.loginItemCheckbox.state == .on)
            lastSlackLoginItemFailure = nil
        } catch {
            lastSlackLoginItemFailure = error
            checkoutLog("login item change failed — \((error as NSError).localizedDescription)")
        }
        refresh()
    }

    @objc private func requestPermission() {
        PermissionChecker.requestITermAutomation { [weak self] result in
            guard let self else { return }
            if case .failure(let error) = result { self.showError(localized("app.alert.permissionRequestFailed"), error) }
            self.refresh()
        }
    }

    @objc private func openAutomationSettings() { PermissionChecker.openAutomationSettings() }
    @objc private func requestAccessibility() { PermissionChecker.requestAccessibility(); refresh() }
    @objc private func openAccessibilitySettings() { PermissionChecker.openAccessibilitySettings() }
    @objc private func refreshCmuxStatus() {
        cmuxFeedback = nil
        refresh()
    }

    @objc private func refreshRexStatus() { refresh() }

    @objc private func openRex() {
        if !effects.openApplication(rexBundleID) { NSSound.beep() }
    }

    @objc private func openCmuxConfig() {
        guard effects.writeClipboard(CmuxConfigHelp.cmuxConfigClipboardFragment()) else {
            cmuxFeedback = .clipboardWriteFailed
            refresh()
            return
        }
        let configURL = CmuxConfigHelp.defaultConfigURL()
        let target = CmuxConfigHelp.cmuxConfigRevealTarget(
            configURL: configURL,
            fileExists: effects.fileExists(configURL),
            directoryExists: effects.fileExists(configURL.deletingLastPathComponent())
        )
        switch target {
        case .file(let url):
            cmuxFeedback = effects.openURL(url) ? .fileOpened : .openFailed
        case .directory(let url):
            cmuxFeedback = effects.openURL(url) ? .directoryOpened : .openFailed
        case .nothing:
            cmuxFeedback = .targetUnavailable
        }
        refresh()
    }

    @objc private func testTerminal() {
        let terminal = Settings.terminal
        let activation = Settings.tabActivation
        let command = testCommand.command
        let drain = workDrain
        guard drain.begin() else {
            terminalTestResult = .failed(terminal, TerminalError.goingAway)
            refresh()
            return
        }
        terminalTestAttempt += 1
        let attempt = terminalTestAttempt
        terminalTestResult = .running(terminal)
        refresh()
        let runTerminal = effects.runTerminal
        DispatchQueue.global().async { [weak self] in
            var failure: Error?
            do { try runTerminal(command, terminal, activation) } catch { failure = error }
            DispatchQueue.main.async {
                defer { drain.end() }
                guard let self, self.terminalTestAttempt == attempt else { return }
                if let failure { self.terminalTestResult = .failed(terminal, failure) }
                else { self.terminalTestResult = .succeeded(terminal) }
                self.refresh()
            }
        }
    }

    @objc private func openTerminalSettings() {
        selectPane(.general)
        if !guidePane.isHidden, let control = guidePane.terminalControl {
            revealSetting(control, in: guidePane, pane: .general)
        } else if guidePane.isHidden {
            revealSetting(generalPane.terminalPopup, in: generalPane.terminalRow, pane: .general)
        }
    }

    private func slackRecovery(for error: Error) -> SetupWindowSlackRecovery? {
        if let error = error as? SlackThreadRequestError {
            switch error {
            case .clipboardEmpty, .invalidSlackLink, .slackLinkTooLong, .appendedPromptUnavailable:
                return nil
            case .workDirectoryNotConfigured, .invalidWorkDirectory, .workDirectoryUnavailable:
                return .workDirectory
            case .invalidInstruction:
                return .instruction
            }
        }
        return nil
    }

    @objc private func recoverSlackRequest(_ sender: NSButton) {
        guard let recovery = slackRecoveryByOrder[sender.tag] else { return }
        if recovery == .workDirectory {
            revealSetting(slackPane.workDirectoryField, in: slackPane.workDirectorySection, pane: .slack)
        } else {
            revealSetting(slackPane.instructionField, in: slackPane.instructionSection, pane: .slack)
        }
    }

    @objc private func openBaseDirectorySettings() {
        revealSetting(githubPane.baseDirectoryField, in: githubPane.folderSection, pane: .github)
    }

    private func revealSetting(_ control: NSControl, in section: NSView, pane: SetupWindowPane) {
        selectPane(pane)
        window?.makeFirstResponder(control)
        rootStack.afterNextWindowUpdate { [weak self, weak control, weak section] in
            guard self?.selectedPane == pane, let control, let section,
                  let scroll = self?.window?.contentView as? NSScrollView,
                  let document = scroll.documentView else { return }
            let controlRect = control.convert(control.bounds, to: document)
            let group = section.convert(section.bounds, to: document).union(controlRect).insetBy(dx: 0, dy: -8)
            let target = group.height <= scroll.documentVisibleRect.height
                ? group : controlRect.insetBy(dx: 0, dy: -8)
            document.scrollToVisible(target)
        }
    }

    @objc private func restartApp() {
        relaunchThroughGate(
            onRefused: { appSocketRestartFeedback = .restartDeferred },
            onFailed: { appSocketRestartFeedback = .restartFailed }
        )
    }

    @objc private func showZoxideInstallHelp(_ sender: NSButton) {
        showInstallHelp(from: sender, command: "brew install zoxide",
                        detail: localized("app.setup.problem.zoxide.effect"))
    }

    @objc private func showGhInstallHelp(_ sender: NSButton) {
        showInstallHelp(from: sender, command: "brew install gh",
                        detail: localized("app.setup.problem.gh.effect"))
    }

    @objc private func showClaudeInstallHelp(_ sender: NSButton) {
        showInstallHelp(from: sender, command: "brew install --cask claude-code",
                        detail: localized("app.setup.problem.claudeUnavailable.cause"))
    }

    @objc private func showAppInstallHelp(_ sender: NSButton) {
        showInstallHelp(from: sender, command: "./install.sh",
                        detail: localized("app.setup.problem.warpHelperUnavailable.cause"))
    }

    private func showInstallHelp(from sender: NSButton, command: String, detail: String) {
        let controller = NSViewController()
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        let description = makeSetupWindowWrappingLabel(detail)
        description.font = Theme.ui(12)
        description.textColor = Theme.text
        description.maximumNumberOfLines = 0
        let commandLabel = NSTextField(labelWithString: command)
        commandLabel.font = Theme.mono(12)
        commandLabel.textColor = Theme.text
        stack.addArrangedSubview(description)
        stack.addArrangedSubview(commandLabel)
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 92))
        root.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -12),
        ])
        controller.view = root
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = controller
        popover.contentSize = root.frame.size
        helpPopover = popover
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
    }

    private func showError(_ title: String, _ error: Error) {
        effects.showWarning(window, title, localizedErrorMessage(error))
    }
}

extension NSView {
    func firstDescendant(withRole role: NSUserInterfaceItemIdentifier) -> NSView? {
        for view in subviews where !view.isHidden {
            if view.identifier == role { return view }
            if let found = view.firstDescendant(withRole: role) { return found }
        }
        return nil
    }
}
