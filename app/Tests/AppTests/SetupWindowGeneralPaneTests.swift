import AppKit
import Core
import XCTest
@testable import App

final class SetupWindowGeneralPaneTests: XCTestCase {
    private var savedResources: String?
    private var savedTagOverride: String?

    override func setUp() {
        super.setUp()
        savedResources = AppLocalization.resourcesPath
        savedTagOverride = AppLocalization.tagOverrideForTesting
        AppLocalization.resourcesPath = SetupWindowLayoutTests.sourceResources
        AppLocalization.tagOverrideForTesting = "en"
    }

    override func tearDown() {
        AppLocalization.resourcesPath = savedResources
        AppLocalization.tagOverrideForTesting = savedTagOverride
        super.tearDown()
    }

    func testExplanatoryTextFitsInEveryLanguageAndRestartState() throws {
        let savedTerminal = Settings.terminal
        let restoreMachine = SetupWindowTestSupport.installHealthyMachine()
        defer {
            Settings.terminal = savedTerminal
            restoreMachine()
        }
        Settings.terminal = .cmux
        for tag in supportedLocales {
            AppLocalization.tagOverrideForTesting = tag
            let result = SetupWindowGeneralTerminalTestResult.failed(.cmux, TerminalError.cmuxSocketDenied)
            let controller = SetupWindowTestSupport.onRoomyScreen(SetupWindowController(
                slackHotKey: StubSlackThreadHotKey(), loginItem: StubLoginItem(),
                manifestStatusProvider: { .registered }, extensionFolderStatusProvider: { .present }
            ))
            let pane = controller.generalPaneForTesting
            let window = try XCTUnwrap(controller.window)
            for change: SetupWindowGeneralLanguageChange in [.changed, .restartBlocked, .restartFailed, .unchanged] {
                pane.update(makeState(terminal: .cmux, tabActivation: .background, languageChange: change, terminalTestResult: result))
                _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
                let labels = pane.wrappingStatusLabelsForTesting
                let note = pane.languageNoteLabel
                XCTAssertEqual(note.isHiddenOrHasHiddenAncestor, change == .unchanged, tag)
                XCTAssertEqual(note.stringValue, change.message ?? "", tag)
                if change != .unchanged {
                    try SetupWindowTestSupport.assertFullWrappingHeight(note, context: "\(tag) \(change)")
                }
                for message in [pane.terminalTestResultTextForTesting, pane.previewCaptionForTesting] {
                    let label = try XCTUnwrap(labels.first { $0.stringValue == message })
                    try SetupWindowTestSupport.assertFullWrappingHeight(label, context: tag)
                }
            }
        }
    }

    func testRequestRecordIsTheSameInFooterAndHelp() throws {
        let waiting = makePane(state: makeState())
        let waitingWindow = makeWindow(for: waiting.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(waitingWindow))
        XCTAssertEqual(waiting.pane.requestStatusTextForTesting, localized("app.setup.general.request.waiting"))

        XCTAssertEqual(waiting.pane.requestStatusTextForTesting, waiting.pane.helpRequestTextForTesting)
        XCTAssertEqual(waiting.pane.helpVersionForTesting, "Pull Tab v1.2.3")

        let recorded = makePane(state: makeState(requestRecorded: true))
        let recordedWindow = makeWindow(for: recorded.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(recordedWindow))
        XCTAssertEqual(
            recorded.pane.requestStatusTextForTesting,
            localized("app.setup.general.request.recorded", "3 hours ago")
        )
        XCTAssertEqual(recorded.pane.requestStatusTextForTesting, recorded.pane.helpRequestTextForTesting)
        XCTAssertFalse(recorded.pane.guideButton.isHidden)
    }

    func testGeneralUsesHelpAndTerminalSpecificTestLabels() {
        for terminal in Terminal.allCases {
            for activation in [TabActivation.foreground, .background] {
                let pane = makePane(state: makeState(terminal: terminal, tabActivation: activation)).pane
                XCTAssertEqual(pane.helpButton.title, "Help")
                XCTAssertFalse(pane.helpButton.isBordered)
                let workspace = terminal.cmuxChannel != nil
                let foreground = activation == .foreground || terminal == .warp
                let destination = terminal == .rex ? "session" : workspace ? "workspace" : "terminal tab"
                let testDestination = terminal == .rex ? "session" : workspace ? "workspace" : "tab"
                XCTAssertEqual(pane.terminalTestButton.title, "Open test \(testDestination)")
                let effect = foreground ? "and comes to the front." : "while you stay on the current screen."
                XCTAssertEqual(pane.previewCaptionForTesting, "A new \(destination) opens \(effect)")
                XCTAssertEqual(pane.warpHintIsHiddenForTesting, terminal != .warp)
                XCTAssertEqual(pane.activationSegment.isEnabled, terminal != .warp)
            }
        }
    }

    func testRefreshUpdatesTheSameControlsAndPopover() throws {
        let fixture = makePane(state: makeState())
        let window = makeWindow(for: fixture.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let identities = controlIdentities(fixture.pane)
        let popoverIdentity = ObjectIdentifier(fixture.pane.generalHelpPopover)
        let menuItemIdentities = fixture.pane.terminalPopup.itemArray.map(ObjectIdentifier.init)

        fixture.pane.update(makeState(terminal: .warp, tabActivation: .background))

        XCTAssertEqual(controlIdentities(fixture.pane), identities)
        XCTAssertEqual(ObjectIdentifier(fixture.pane.generalHelpPopover), popoverIdentity)
        XCTAssertEqual(fixture.pane.terminalPopup.itemArray.map(ObjectIdentifier.init), menuItemIdentities)
    }

    func testWarpDisablesActivationSegmentAndShowsForegroundWithoutChangingSavedValue() throws {
        let fixture = makePane(state: makeState(terminal: .warp, tabActivation: .background))
        let window = makeWindow(for: fixture.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        XCTAssertFalse(fixture.pane.activationSegment.isEnabled)
        XCTAssertEqual(fixture.pane.activationSegment.accessibilityHelp(), fixture.pane.hintTextForTesting)
        XCTAssertEqual(fixture.pane.activationSegment.selectedSegment, 0)
        XCTAssertEqual(fixture.pane.activationSegment.label(forSegment: 0), localized("app.setup.general.afterAction.terminal"))
        XCTAssertEqual(fixture.pane.savedTabActivationForTesting, .background)
    }

    func testLeavingWarpRestoresTheSelectedTerminalSavedActivation() throws {
        let fixture = makePane(state: makeState(terminal: .warp, tabActivation: .background))
        let window = makeWindow(for: fixture.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        fixture.pane.update(makeState(terminal: .iterm, tabActivation: .background))

        XCTAssertTrue(fixture.pane.activationSegment.isEnabled)
        XCTAssertNil(fixture.pane.activationSegment.accessibilityHelp())
        XCTAssertEqual(fixture.pane.activationSegment.selectedSegment, 1)
    }

    func testMissingTerminalIsDisabledAndMarkedInThePopup() throws {
        let fixture = makePane(state: makeState(terminal: .warp, installed: [.warp: false]))
        let window = makeWindow(for: fixture.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let item = try XCTUnwrap(fixture.pane.terminalPopup.itemArray.first {
            ($0.representedObject as? String) == Terminal.warp.rawValue
        })

        XCTAssertFalse(item.isEnabled)
        XCTAssertEqual(item.title, localized("app.terminal.notInstalled", "Warp"))
    }

    func testLanguageRestartNoteAppearsOnlyAfterAChoiceAndRetainsBlockedOrFailedState() throws {
        let fixture = makePane(state: makeState(languageChange: .unchanged))
        let window = makeWindow(for: fixture.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        XCTAssertTrue(fixture.pane.languageNoteLabel.isHidden)
        XCTAssertTrue(fixture.pane.languageRestartButton.isHidden)

        fixture.pane.update(makeState(languageChange: .changed))
        XCTAssertFalse(fixture.pane.languageNoteLabel.isHidden)
        XCTAssertFalse(fixture.pane.languageRestartButton.isHidden)
        XCTAssertEqual(fixture.pane.languageNoteLabel.stringValue, localized("app.language.note"))
        let warning = fixture.pane.languageNoteLabel.superview?.subviews.compactMap { $0 as? SetupStatusGlyph }.first
        XCTAssertEqual(warning?.tone, .warning)
        XCTAssertEqual(warning?.isHidden, false)

        fixture.pane.update(makeState(languageChange: .restartBlocked))
        XCTAssertEqual(fixture.pane.languageNoteLabel.stringValue, localized("app.language.restartDeferred"))
        fixture.pane.update(makeState(languageChange: .restartFailed))
        XCTAssertEqual(fixture.pane.languageNoteLabel.stringValue, localized("app.language.restartFailed"))
    }

    func testControllerActionControlsUseRolesDerivedFromTheirSelectors() throws {
        let fixture = makePane(state: makeState())
        let window = makeWindow(for: fixture.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let expected: [(NSControl, SetupWindowGeneralAction)] = [
            (fixture.pane.terminalPopup, .terminalChanged),
            (fixture.pane.activationSegment, .tabActivationChanged),
            (fixture.pane.terminalTestButton, .testTerminal),
            (fixture.pane.languagePopup, .languageChanged),
            (fixture.pane.languageRestartButton, .restartForLanguage),
            (fixture.pane.guideButton, .reshowInstall),
        ]

        for (control, action) in expected {
            let selector = try XCTUnwrap(fixture.selectors[action])
            XCTAssertEqual(control.action, selector)
            XCTAssertEqual(control.identifier, setupWindowControlRole(selector))
        }
    }

    func testPreviewAccessibilityDescriptionFollowsDestinationAndFrontmostScreen() throws {
        let fixture = makePane(state: makeState())
        let window = makeWindow(for: fixture.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let tabFront = fixture.pane.previewView.effectDescription

        fixture.pane.update(makeState(terminal: .cmux, tabActivation: .background))

        let workspaceBack = fixture.pane.previewView.effectDescription
        XCTAssertNotEqual(tabFront, workspaceBack)
        XCTAssertEqual(workspaceBack, fixture.pane.previewView.accessibilityLabel())
        XCTAssertEqual(
            workspaceBack,
            localized("app.setup.preview.general.workspace.currentFront")
        )
    }

    /// The request line grows as its relative time does ("just now", then "12 minutes ago"). With
    /// room left in its row the longer line must still fit on one line; it used to wrap inside the
    /// width the shorter line had left.
    func testRequestStatusGetsTheRoomALongerLineNeeds() throws {
        AppLocalization.tagOverrideForTesting = "ko"
        let fixture = makePane(state: makeState(requestRecorded: true, requestRelativeTime: "방금"))
        let window = makeWindow(for: fixture.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let label = fixture.pane.requestStatusLabel
        let initialWidth = label.frame.width
        XCTAssertEqual(label.alignmentRect(forFrame: label.frame).maxX + 8,
                       fixture.pane.helpButton.alignmentRect(forFrame: fixture.pane.helpButton.frame).minX, accuracy: 0.5)
        let oneLine = try XCTUnwrap(SetupWindowTestSupport.wrappedTextHeight(label))

        fixture.pane.update(makeState(requestRecorded: true, requestRelativeTime: "12분 전"))
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        XCTAssertEqual(label.frame.width, initialWidth, accuracy: 0.5)
        XCTAssertEqual(label.stringValue, localized("app.setup.general.request.recorded", "12분 전"))
        XCTAssertEqual(
            try XCTUnwrap(SetupWindowTestSupport.wrappedTextHeight(label)), oneLine, accuracy: 0.5,
            "the longer line wraps at the width it was given although its row has room"
        )
    }

    func testWrappingLabelRegrowsInAnUnconstrainedRow() throws {
        let frame = NSRect(x: 0, y: 0, width: 2400, height: 100)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        let scroll = NSScrollView(frame: frame)
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        let stack = FittedContentStackView(frame: frame)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.distribution = .fill
        stack.widthAnchor.constraint(equalToConstant: frame.width).isActive = true
        let labels = (0..<4).map { _ in SetupWindowWrappingLabel() }
        for label in labels {
            label.translatesAutoresizingMaskIntoConstraints = false
            stack.addArrangedSubview(label)
            label.leadingAnchor.constraint(equalTo: stack.leadingAnchor).isActive = true
            label.trailingAnchor.constraint(lessThanOrEqualTo: stack.trailingAnchor).isActive = true
        }
        scroll.documentView = stack
        window.contentView = scroll
        for tag in supportedLocales {
            AppLocalization.tagOverrideForTesting = tag
            for size: CGFloat in [11, 11.5, 12] {
                let texts = [
                    localized("app.setup.general.request.recorded", "12 minutes"),
                    localized("app.language.restartDeferred"),
                    localized("app.setup.general.terminalTest.success.workspace"),
                    localized("app.slack.error.appendedPromptUnavailable"),
                ]
                for label in labels {
                    label.font = Theme.ui(size, .medium)
                    label.stringValue = "OK"
                }
                _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
                for (label, text) in zip(labels, texts) { label.stringValue = text }
                _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
                for (label, text) in zip(labels, texts) {
                    let cell = try XCTUnwrap(label.cell)
                    let natural = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: 100_000, height: 100_000))
                    let wrapped = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: label.frame.width, height: 100_000))
                    XCTAssertEqual(wrapped.height, natural.height, accuracy: 0.5,
                        "\(tag) \(text), font \(size), frame \(label.frame), alignment width \(label.alignmentRect(forFrame: label.frame).width), intrinsic \(label.intrinsicContentSize), cell unlimited \(natural), cell current \(wrapped), preferred width \(label.preferredMaxLayoutWidth), scale \(window.backingScaleFactor)")
                }
            }
        }
    }

    func testTerminalTestSuccessUsesACompleteLocalizedSentenceForItsDestination() throws {
        let fixture = makePane(state: makeState(terminalTestResult: .succeeded(.iterm)))
        let window = makeWindow(for: fixture.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertEqual(
            fixture.pane.terminalTestResultTextForTesting,
            localized("app.setup.general.terminalTest.success.tab")
        )

        fixture.pane.update(makeState(terminal: .cmux, terminalTestResult: .succeeded(.cmux)))
        XCTAssertEqual(
            fixture.pane.terminalTestResultTextForTesting,
            localized("app.setup.general.terminalTest.success.workspace")
        )

        fixture.pane.update(makeState(terminal: .rex, terminalTestResult: .succeeded(.rex)))
        XCTAssertEqual(
            fixture.pane.terminalTestResultTextForTesting,
            "Opened a new Rex session. This test does not verify the Chrome extension or claude input."
        )
    }

    func testConnectionDetailsPopoverIsTransientAndCmuxActionsAreActionDerived() throws {
        let fixture = makePane(state: makeState(terminal: .cmux))
        let window = makeWindow(for: fixture.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        XCTAssertEqual(fixture.pane.generalHelpPopover.behavior, .transient)
        XCTAssertEqual(fixture.pane.cmuxActionButtonRolesForTesting.count, 2)
        XCTAssertEqual(
            fixture.pane.cmuxActionButtonRolesForTesting,
            [
                setupWindowControlRole(
                    try XCTUnwrap(fixture.selectors[.openCmuxConfig]), "connection-details.cmux-config"
                ),
                setupWindowControlRole(
                    try XCTUnwrap(fixture.selectors[.refreshCmuxStatus]), "connection-details.cmux-refresh"
                ),
            ]
        )
    }

    func testConnectionDetailsUpdatesCmuxFeedbackWithoutReplacingThePane() throws {
        let fixture = makePane(state: makeState(terminal: .cmux))
        let window = makeWindow(for: fixture.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let pane = fixture.pane
        let popover = pane.generalHelpPopover

        pane.update(makeState(
            terminal: .cmux,
            cmuxFeedback: .fileOpened
        ))

        XCTAssertTrue(popover === pane.generalHelpPopover)
        XCTAssertFalse(pane.cmuxFeedbackIsHiddenForTesting)
        XCTAssertEqual(pane.cmuxFeedbackTextForTesting, localized("app.status.cmux.configOpened"))

        pane.update(makeState(terminal: .cmux))
        XCTAssertTrue(pane.cmuxFeedbackIsHiddenForTesting)
    }

    func testTerminalDetailTitleUsesOneLocalizedSentenceWithTerminalName() throws {
        let fixture = makePane(state: makeState(terminal: .cmux))
        let window = makeWindow(for: fixture.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        XCTAssertEqual(
            fixture.pane.terminalDetailTitleForTesting,
            localized("app.setup.general.connection.terminal", "cmux")
        )
    }

    func testCmuxConnectionDetailsReadsTheTypedSocketState() throws {
        let expected = localized("app.setup.general.status.cmux.accessDenied")
        let fixture = makePane(state: makeState(
            terminal: .cmux,
            terminalStatus: .init(text: expected, tone: .error)
        ))
        let window = makeWindow(for: fixture.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        XCTAssertEqual(fixture.pane.terminalDetailTitleForTesting, localized("app.setup.general.connection.terminal", "cmux"))
        XCTAssertEqual(fixture.pane.terminalDetailValueForTesting, expected)
    }

    func testRexConnectionDetailsShowTheSelectedStatusAndOnlyRefresh() throws {
        let fixture = makePane(state: makeState(terminal: .rex))
        let window = makeWindow(for: fixture.pane)
        let states: [(StaticString, SetupWindowGeneralStatusTone)] = [
            ("app.setup.general.status.rex.notInstalled", .error),
            ("app.setup.general.status.rex.notRunning", .warning),
            ("app.setup.general.status.rex.remoteControlOff", .warning),
            ("app.setup.general.status.reachable", .success),
        ]
        for (key, tone) in states {
            fixture.pane.update(makeState(
                terminal: .rex, terminalStatus: .init(text: localized(key), tone: tone)
            ))
            _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
            XCTAssertEqual(fixture.pane.terminalDetailTitleForTesting, localized("app.setup.general.connection.terminal", "Rex"))
            XCTAssertEqual(fixture.pane.terminalDetailValueForTesting, localized(key))
            XCTAssertEqual(fixture.pane.rexRefreshButtonForTesting.title, localized("app.setup.action.refreshRexStatus"))
            XCTAssertEqual(fixture.pane.rexRefreshButtonForTesting.action, fixture.selectors[.refreshRexStatus])
            XCTAssertFalse(fixture.pane.rexRefreshButtonForTesting.isHidden)
        }
        fixture.pane.update(makeState(terminal: .iterm))
        XCTAssertTrue(fixture.pane.rexRefreshButtonForTesting.isHidden)
    }

    func testNightlyCmuxConnectionDetailsKeepsItsChannelNameAndStatus() throws {
        let expected = localized("app.setup.general.status.reachable")
        let fixture = makePane(state: makeState(
            terminal: .cmuxNightly,
            terminalStatus: .init(text: expected, tone: .success)
        ))
        let window = makeWindow(for: fixture.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        XCTAssertEqual(
            fixture.pane.terminalDetailTitleForTesting,
            localized("app.setup.general.connection.terminal", "cmux NIGHTLY")
        )
        XCTAssertEqual(fixture.pane.terminalDetailValueForTesting, expected)
    }

    func testHintUsesACompleteSentenceForTabsOrCmuxWorkspace() throws {
        let fixture = makePane(state: makeState(terminal: .iterm))
        let window = makeWindow(for: fixture.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let tabsHint = fixture.pane.helpInputHintForTesting

        fixture.pane.update(makeState(terminal: .cmux))

        XCTAssertEqual(tabsHint, localized("app.setup.general.hint.tabs"))
        XCTAssertEqual(fixture.pane.helpInputHintForTesting, localized("app.setup.general.hint.workspace"))
        fixture.pane.update(makeState(terminal: .warp))
        XCTAssertFalse(fixture.pane.warpHintIsHiddenForTesting)
        XCTAssertEqual(fixture.pane.hintTextForTesting, localized("app.setup.general.hint.warp"))
    }

    private func makePane(state: SetupWindowGeneralPaneState) -> (
        pane: SetupWindowGeneralPane,
        target: GeneralPaneActionTarget,
        selectors: [SetupWindowGeneralAction: Selector]
    ) {
        let target = GeneralPaneActionTarget()
        let selectors: [SetupWindowGeneralAction: Selector] = [
            .terminalChanged: #selector(GeneralPaneActionTarget.terminalChanged),
            .tabActivationChanged: #selector(GeneralPaneActionTarget.tabActivationChanged),
            .testTerminal: #selector(GeneralPaneActionTarget.testTerminal),
            .languageChanged: #selector(GeneralPaneActionTarget.languageChanged),
            .restartForLanguage: #selector(GeneralPaneActionTarget.restartForLanguage),
            .reshowInstall: #selector(GeneralPaneActionTarget.reshowInstall),
            .openCmuxConfig: #selector(GeneralPaneActionTarget.openCmuxConfig),
            .refreshCmuxStatus: #selector(GeneralPaneActionTarget.refreshCmuxStatus),
            .refreshRexStatus: #selector(GeneralPaneActionTarget.refreshRexStatus),
        ]
        let pane = SetupWindowGeneralPane(state: state, target: target, selectors: selectors)
        return (pane, target, selectors)
    }

    private func makeState(
        requestRecorded: Bool = false,
        requestRelativeTime: String = "3 hours ago",
        terminal: Terminal = .iterm,
        tabActivation: TabActivation = .foreground,
        installed: [Terminal: Bool] = Dictionary(uniqueKeysWithValues: Terminal.allCases.map { ($0, true) }),
        languageChange: SetupWindowGeneralLanguageChange = .unchanged,
        cmuxFeedback: SetupWindowCmuxActionResult? = nil,
        terminalStatus: SetupWindowGeneralIndicator = .init(text: "Ready", tone: .success),
        terminalTestResult: SetupWindowGeneralTerminalTestResult = .notRun
    ) -> SetupWindowGeneralPaneState {
        let requestDate = requestRecorded ? Date(timeIntervalSince1970: 1_791_000_000) : nil
        let installations = Terminal.allCases.map {
            SetupWindowTerminalInstallation(terminal: $0, isInstalled: installed[$0] ?? true)
        }
        let snapshot = SetupWindowSnapshot(
            lastRequestAt: requestDate,
            selectedTerminal: terminal,
            terminalInstallations: installations,
            tabActivation: tabActivation
        )
        return SetupWindowGeneralPaneState(
            presentation: SetupWindowPresentationModel.make(from: snapshot),
            appVersion: "v1.2.3",
            requestRelativeTime: requestRecorded ? requestRelativeTime : nil,
            terminalInstallations: installations,
            nativeHostStatus: .init(text: localized("app.status.manifest.registered"), tone: .success),
            appSocketStatus: .init(text: "Listening", tone: .success),
            terminalStatus: terminalStatus,
            tools: SetupWindowToolResults(
                available: ["zoxide": true, "gh": true, "claude": true],
                executable: ["claude": true]
            ),
            savedTabActivation: tabActivation,
            terminalTestResult: terminalTestResult,
            storedLanguage: automaticLocalePreference,
            resolvedLanguage: "en",
            languageChange: languageChange,
            cmuxFeedback: cmuxFeedback
        )
    }

    /// Assert horizontal facts only in this window: nothing fits the document stack, so the pane
    /// has no height (measured zero height) and labels are squeezed vertically. Vertical geometry needs
    /// the controller's window.
    private func makeWindow(for pane: SetupWindowGeneralPane) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: SetupWindowGeometry.windowWidth, height: 430),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: SetupWindowGeometry.windowWidth, height: 430))
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .noBorder
        let stack = FittedContentStackView(frame: NSRect(x: 0, y: 0, width: SetupWindowGeometry.windowWidth, height: 0))
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.distribution = .fill
        stack.addArrangedSubview(pane)
        scrollView.documentView = stack
        window.contentView = scrollView
        return window
    }

    private func controlIdentities(_ pane: SetupWindowGeneralPane) -> [ObjectIdentifier] {
        [
            ObjectIdentifier(pane.helpButton),
            ObjectIdentifier(pane.terminalPopup),
            ObjectIdentifier(pane.activationSegment),
            ObjectIdentifier(pane.terminalTestButton),
            ObjectIdentifier(pane.languagePopup),
            ObjectIdentifier(pane.languageRestartButton),
            ObjectIdentifier(pane.guideButton),
            ObjectIdentifier(pane.previewView),
        ]
    }
}

private final class GeneralPaneActionTarget: NSObject {
    @objc func terminalChanged() {}
    @objc func tabActivationChanged() {}
    @objc func testTerminal() {}
    @objc func languageChanged() {}
    @objc func restartForLanguage() {}
    @objc func reshowInstall() {}
    @objc func openCmuxConfig() {}
    @objc func refreshCmuxStatus() {}
    @objc func refreshRexStatus() {}
}
