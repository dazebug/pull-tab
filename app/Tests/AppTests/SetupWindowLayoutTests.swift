import AppKit
import Core
import TestSupport
import XCTest
@testable import App

final class SetupWindowLayoutTests: XCTestCase {
    static let populatedLocales = supportedLocales
    private let roomyScreen = NSRect(x: 0, y: 0, width: 1600, height: 2000)
    private var savedTerminal: Terminal!
    private var savedResources: String?
    private var savedTag: String?

    func testAppKitTestSourcesDoNotOrderWindowsOnScreen() throws {
        let testsRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let sources = try swiftFiles(under: testsRoot)
            .map { try auditSource($0.path, claim: .sourceStructure).text }
            .joined(separator: "\n")
        let forbiddenNames = ["makeKeyAndOrderFront", "orderFront", "activate"]
        let pattern = "\\b(?:" + forbiddenNames
            .map(NSRegularExpression.escapedPattern(for:))
            .joined(separator: "|") + ")\\s*\\("
        let matches = try NSRegularExpression(pattern: pattern)
            .numberOfMatches(in: sources, range: NSRange(sources.startIndex..., in: sources))

        XCTAssertEqual(matches, 0, "AppKit tests must keep windows off the developer's screen")
    }
    private var savedBaseDirectory: String!
    private var savedLastRequestAt: Date?
    private var savedTools: [String: Bool]?
    private var savedExecutables: [String: Bool]?

    private var restoreMachine: () -> Void = {}

    override func setUp() {
        super.setUp()
        savedTerminal = Settings.terminal
        savedBaseDirectory = Settings.baseDirectory
        savedLastRequestAt = Settings.lastRequestAt
        savedTools = Settings.toolAvailability
        savedExecutables = Settings.toolExecutables
        savedResources = AppLocalization.resourcesPath
        savedTag = AppLocalization.tagOverrideForTesting
        AppLocalization.resourcesPath = Self.sourceResources
        AppLocalization.tagOverrideForTesting = "en"
        Settings.lastRequestAt = nil
        Settings.toolAvailability = nil
        Settings.toolExecutables = nil
        restoreMachine = SetupWindowTestSupport.installHealthyMachine()
    }

    override func tearDown() {
        restoreMachine()
        Settings.terminal = savedTerminal
        Settings.baseDirectory = savedBaseDirectory
        Settings.lastRequestAt = savedLastRequestAt
        Settings.toolAvailability = savedTools
        Settings.toolExecutables = savedExecutables
        AppLocalization.resourcesPath = savedResources
        AppLocalization.tagOverrideForTesting = savedTag
        super.tearDown()
    }

    static var sourceResources: String {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/App/Resources").path
    }

    private func makeController(
        _ terminal: Terminal = .iterm,
        blocker: ClaudeInputBlocker? = nil,
        slackFailure: Error? = nil,
        manifest: SetupWindowManifestStatus = .registered,
        extensionFolder: SetupWindowExtensionFolderStatus = .present,
        hotKey: StubSlackThreadHotKey = StubSlackThreadHotKey()
    ) -> SetupWindowController {
        Settings.terminal = terminal
        return SetupWindowTestSupport.onRoomyScreen(SetupWindowController(
            slackHotKey: hotKey, loginItem: StubLoginItem(),
            openingBlocker: blocker, slackRequestFailure: slackFailure,
            manifestStatusProvider: { manifest },
            extensionFolderStatusProvider: { extensionFolder },
            loginShellPathProvider: { "/bin/zsh" }
        ))
    }

    private func contentHeight(_ window: NSWindow) -> CGFloat {
        window.contentRect(forFrameRect: window.frame).height
    }

    private func select(_ pane: String, in window: NSWindow) throws {
        let item = try XCTUnwrap(window.toolbar?.items.first { $0.itemIdentifier.rawValue == "setup.pane.\(pane)" })
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(item.action), to: item.target, from: item))
    }

    func testGitHubPrimaryButtonsHaveNoNativeSubviews() throws {
        Settings.lastRequestAt = Date()
        let controller = makeController()
        let window = try XCTUnwrap(controller.window)
        try select("github", in: window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        func primaryButtons(in view: NSView) -> [SetupPrimaryButton] {
            if let button = view as? SetupPrimaryButton, button.isPrimary {
                return [button]
            }
            return view.subviews.flatMap(primaryButtons(in:))
        }
        let buttons = primaryButtons(in: controller.rootStack)
        XCTAssertTrue(buttons.contains { $0 === controller.githubPane.optionsButton })
        for button in buttons {
            XCTAssertEqual(button.subviews.count, 0, button.title)
        }
    }

    func testBorderedButtonAndPopUpTitlesCenterInCompactBezels() throws {
        func checkButtons(in root: NSView, context: String) throws {
            let compactSetter = NSSelectorFromString("setPrefersCompactControlSizeMetrics:")
            var buttons: [NSButton] = []
            func collect(_ view: NSView) {
                if view.responds(to: compactSetter) {
                    view.setValue(true, forKey: "prefersCompactControlSizeMetrics")
                }
                if let button = view as? NSButton, button.isBordered {
                    buttons.append(button)
                }
                view.subviews.forEach(collect)
            }
            collect(root)
            XCTAssertFalse(buttons.isEmpty, context)
            for button in buttons {
                let cell = try XCTUnwrap(button.cell as? NSButtonCell)
                let insets = button.alignmentRectInsets
                let name = "\(context)/\(button.title)"
                if button is NSPopUpButton {
                    XCTAssertTrue(button is SetupPopUpButton, name)
                } else {
                    XCTAssertTrue(button is SetupButton, name)
                    if let guide = root as? SetupGuidePane {
                        XCTAssertEqual(button is SetupPrimaryButton, button === guide.primaryAction, name)
                    }
                }
                XCTAssertNotEqual(insets.top, insets.bottom, name)
                let bounds = NSRect(origin: .zero, size: button.fittingSize)
                let minYInset = button.isFlipped ? insets.top : insets.bottom
                let bezelMidY = bounds.minY + minYInset + (bounds.height - insets.top - insets.bottom) / 2
                XCTAssertEqual(cell.titleRect(forBounds: bounds).midY, bezelMidY, accuracy: 0.001, name)
            }
        }

        let controller = makeController(.cmux, manifest: .notRegistered)
        let window = try XCTUnwrap(controller.window)
        for pane in ["general", "github", "slack"] {
            try select(pane, in: window)
            try checkButtons(in: controller.rootStack, context: pane)
        }
        let popover = try XCTUnwrap(controller.generalPane.generalHelpPopover.contentViewController)
        try checkButtons(in: popover.view, context: "general help")

        for step in SetupGuideStep.allCases {
            let restore = SetupWindowTestSupport.seedGuide(step)
            defer { restore() }
            let effects = SetupWindowControllerEffectsStub()
            let guideController = SetupWindowTestSupport.onRoomyScreen(SetupWindowController(
                slackHotKey: StubSlackThreadHotKey(), loginItem: StubLoginItem(),
                manifestStatusProvider: { .registered }, extensionFolderStatusProvider: { .present },
                effects: effects.dependencies
            ))
            _ = try XCTUnwrap(guideController.window)
            XCTAssertEqual(guideController.guidePane.model?.expanded, step)
            let guide = try XCTUnwrap(guideController.guidePane)
            try checkButtons(in: guide, context: "guide/\(step)")
            if step == .folder {
                guideController.setupGuideCandidate = .init(path: "/repos", repositoryCount: 1)
                try checkButtons(in: guide, context: "guide/folder candidate")
            }
            if step == .chrome {
                let open = try XCTUnwrap(guide.primaryAction)
                XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(open.action), to: open.target, from: open))
                XCTAssertEqual(effects.openedInChrome.count, 1)
                XCTAssertEqual(guide.model?.chromeCard, .opened)
                try checkButtons(in: guide, context: "guide/chrome opened")
            }
        }
    }

    func testLongGitHubWorkspaceCaptionWrapsAndFieldsFitAcrossLocales() throws {
        let defaults = UserDefaults.standard
        let keys = [CmuxPlacementStorageKey.identityMode, CmuxPlacementStorageKey.fixedName,
                    CmuxPlacementStorageKey.arrangement]
        let original = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, original) { defaults.set(value, forKey: key) } }
        let name = String(repeating: "review", count: 10)
        let path = "/Users/example/" + String(repeating: "repository/", count: 12)
        Settings.cmuxPlacementIdentityMode = "fixed-name"
        Settings.cmuxPlacementFixedName = name
        Settings.cmuxPlacementArrangement = "pane"
        Settings.baseDirectory = path
        let controller = makeController(.cmux)
        let window = try XCTUnwrap(controller.window)
        for tag in Self.populatedLocales {
            AppLocalization.tagOverrideForTesting = tag
            controller.rebuildForLanguageChange()
            try select("github", in: window)
            _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
            let pane = controller.githubPaneForTesting
            XCTAssertEqual(pane.workspaceNameField.frame.width, 390, accuracy: 0.5, tag)
            XCTAssertEqual(pane.baseDirectoryField.stringValue, path)
            XCTAssertTrue(pane.previewCaptionForTesting.contains(name), tag)
            let caption = try XCTUnwrap(pane.wrappingStatusLabelsForTesting.last)
            XCTAssertEqual(caption.maximumNumberOfLines, 0, tag)
            let requiredHeight = try XCTUnwrap(SetupWindowTestSupport.wrappedTextHeight(caption))
            XCTAssertGreaterThanOrEqual(caption.frame.height + 0.75, requiredHeight, tag)
        }
    }

    func testGitHubEditActionOnlyHighlightsOnTheVisiblePaneAfterARequest() throws {
        let controller = makeController()
        let window = try XCTUnwrap(controller.window)
        try select("github", in: window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let edit = controller.githubPaneForTesting.optionsButton
        XCTAssertTrue(edit.isHidden)
        XCTAssertFalse(edit.isPrimary)
        XCTAssertFalse(edit.canBecomeKeyView)

        Settings.lastRequestAt = Date()
        controller.refreshForTesting()
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertFalse(edit.isHidden)
        XCTAssertTrue(edit.isPrimary)
        XCTAssertEqual(edit.keyEquivalent, "")
        try select("general", in: window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertFalse(edit.isPrimary)
        XCTAssertFalse(edit.canBecomeKeyView)
    }

    private func visibleWrappingLabels(in view: NSView) -> [NSTextField] {
        guard !view.isHidden else { return [] }
        var labels: [NSTextField] = []
        if let field = view as? NSTextField, field.cell?.wraps == true, !field.usesSingleLineMode {
            labels.append(field)
        }
        for child in view.subviews {
            labels.append(contentsOf: visibleWrappingLabels(in: child))
        }
        return labels
    }

    func testPreferenceToolbarHasThreePanesAndUsesAStandardTitlebar() throws {
        let controller = makeController()
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        XCTAssertEqual(window.toolbarStyle, .preference)
        #if compiler(>=6.0)
        if #available(macOS 15.0, *) {
            XCTAssertEqual(window.toolbar?.allowsDisplayModeCustomization, false)
        }
        #endif
        XCTAssertFalse(window.styleMask.contains(.fullSizeContentView))
        XCTAssertEqual(window.title, "Pull Tab")
        XCTAssertEqual(contentHeight(window), controller.rootStack.fittingSize.height, accuracy: 0.5)
        XCTAssertEqual(window.toolbar?.items.map(\.label), [
            localized("app.setup.toolbar.general"), localized("app.setup.toolbar.github"),
            localized("app.setup.toolbar.slack"),
        ])
        let toolbarItems = try XCTUnwrap(window.toolbar?.items)
        XCTAssertTrue(toolbarItems[0].image === NSApp.applicationIconImage)
        XCTAssertNotNil(toolbarItems[1].image)
        XCTAssertEqual(toolbarItems[2].image?.accessibilityDescription, localized("app.setup.toolbar.slack"))
        XCTAssertTrue(controller.sharedPanelForTesting.isHidden)
        XCTAssertTrue(controller.guidePane.isHidden)
        XCTAssertFalse(controller.generalPaneForTesting.isHidden)
        XCTAssertTrue(controller.githubPaneForTesting.isHidden)
        XCTAssertTrue(controller.slackPaneForTesting.isHidden)
    }

    func testSelectingAToolbarPaneFitsOnlyThatPaneBelowTheSharedPanel() throws {
        let controller = makeController(manifest: .notRegistered)
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        try select("github", in: window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertEqual(controller.selectedPaneForTesting, "github")
        XCTAssertEqual(window.title, "Pull Tab")
        XCTAssertEqual(window.toolbar?.selectedItemIdentifier?.rawValue, "setup.pane.github")
        XCTAssertFalse(controller.sharedPanelForTesting.isHidden)
        XCTAssertTrue(controller.generalPaneForTesting.isHidden)
        XCTAssertFalse(controller.githubPaneForTesting.isHidden)
        XCTAssertTrue(controller.slackPaneForTesting.isHidden)
        XCTAssertEqual(contentHeight(window), controller.rootStack.fittingSize.height, accuracy: 0.5)

        try select("slack", in: window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertEqual(controller.selectedPaneForTesting, "slack")
        XCTAssertFalse(controller.sharedPanelForTesting.isHidden)
        XCTAssertFalse(controller.slackPaneForTesting.isHidden)
        XCTAssertEqual(contentHeight(window), controller.rootStack.fittingSize.height, accuracy: 0.5)
    }

    func testOpeningReasonsChooseTheirPaneAndSlackFailureMarksItsToolbarItem() throws {
        let slack = SetupWindowTestSupport.onRoomyScreen(SetupWindowController(
            slackHotKey: StubSlackThreadHotKey(), loginItem: StubLoginItem(),
            slackRequestFailure: SlackThreadRequestError.invalidSlackLink,
            manifestStatusProvider: { .registered },
            extensionFolderStatusProvider: { .present }
        ))
        let slackWindow = try XCTUnwrap(slack.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(slackWindow))
        XCTAssertEqual(slack.selectedPaneForTesting, "slack")
        XCTAssertTrue(slack.sharedPanelForTesting.problemBlockViews.contains {
            if case .slackThreadRequestFailed = $0.problem.copy { return true }
            return false
        })
        let slackItem = try XCTUnwrap(slackWindow.toolbar?.items.first {
            $0.itemIdentifier.rawValue == "setup.pane.slack"
        })
        XCTAssertEqual(slackItem.toolTip, localized("app.setup.toolbar.slack.failure"))
        XCTAssertEqual(
            slackItem.image?.accessibilityDescription,
            localized("app.setup.toolbar.slack.failure")
        )

        let previousAccessibilityProvider = PermissionChecker.accessibilityStatusProvider
        PermissionChecker.accessibilityStatusProvider = { false }
        defer { PermissionChecker.accessibilityStatusProvider = previousAccessibilityProvider }
        let claude = makeController(.warp, blocker: .warpAccessibility)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(try XCTUnwrap(claude.window)))
        XCTAssertEqual(claude.selectedPaneForTesting, "general")
        XCTAssertTrue(claude.sharedPanelForTesting.problemBlockViews.contains {
            if case .claudeInputRejected(.warpAccessibility) = $0.problem.copy { return true }
            return false
        })
    }

    func testFittedStackClampsToItsVisibleFrameWithoutSqueezingTheDocument() throws {
        let controller = makeController()
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let needed = controller.rootStack.fittingSize.height
        controller.rootStack.visibleFrameOverride = NSRect(x: 0, y: 0, width: 1600, height: needed / 2)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        let scroll = try XCTUnwrap(window.contentView as? NSScrollView)
        XCTAssertEqual(window.frame.height, needed / 2, accuracy: 0.5)
        XCTAssertGreaterThan(controller.rootStack.frame.height, scroll.contentView.bounds.height)
        XCTAssertEqual(controller.rootStack.frame.height, controller.rootStack.fittingSize.height, accuracy: 0.5)
    }

    func testARefreshKeepsEveryPaneAndSharedPanelInstance() throws {
        let controller = makeController()
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let shared = controller.sharedPanelForTesting
        let general = controller.generalPaneForTesting
        let github = controller.githubPaneForTesting
        let slack = controller.slackPaneForTesting
        let generalPopup = general.terminalPopup
        let githubField = github.baseDirectoryField
        let slackField = slack.workDirectoryField

        controller.refreshForTesting()
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        XCTAssertTrue(shared === controller.sharedPanelForTesting)
        XCTAssertTrue(general === controller.generalPaneForTesting)
        XCTAssertTrue(github === controller.githubPaneForTesting)
        XCTAssertTrue(slack === controller.slackPaneForTesting)
        XCTAssertTrue(generalPopup === controller.generalPaneForTesting.terminalPopup)
        XCTAssertTrue(githubField === controller.githubPaneForTesting.baseDirectoryField)
        XCTAssertTrue(slackField === controller.slackPaneForTesting.workDirectoryField)
    }

    func testTheWindowFitsEveryPaneInEveryPopulatedLocale() throws {
        let savedStatus = PermissionChecker.rexConnectionStatusProvider
        let savedArrangement = UserDefaults.standard.object(forKey: RexPlacementStorageKey.arrangement)
        defer {
            PermissionChecker.rexConnectionStatusProvider = savedStatus
            UserDefaults.standard.set(savedArrangement, forKey: RexPlacementStorageKey.arrangement)
        }
        PermissionChecker.rexConnectionStatusProvider = { .reachable }
        for (terminal, arrangement): (Terminal, String?) in [(.iterm, nil), (.rex, "pane"), (.rex, "tab")] {
            UserDefaults.standard.set(arrangement, forKey: RexPlacementStorageKey.arrangement)
            AppLocalization.tagOverrideForTesting = "en"
            try assertWindowFitsEveryPaneInEveryPopulatedLocale(terminal: terminal)
        }
    }

    private func assertWindowFitsEveryPaneInEveryPopulatedLocale(terminal: Terminal) throws {
        let controller = makeController(terminal)
        let window = try XCTUnwrap(controller.window)
        controller.rootStack.visibleFrameOverride = roomyScreen
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        for tag in Self.populatedLocales {
            AppLocalization.tagOverrideForTesting = tag
            if tag != "en" {
                controller.rebuildForLanguageChange()
                _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
            }
            for pane in ["general", "github", "slack"] {
                try select(pane, in: window)
                _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
                let needed = controller.rootStack.fittingSize.height
                XCTAssertGreaterThan(needed, 0, "\(tag)/\(pane) measured no pane content")
                XCTAssertEqual(contentHeight(window), needed, accuracy: 0.5, "\(tag)/\(pane) did not fit")
                XCTAssertEqual(controller.rootStack.frame.height, needed, accuracy: 0.5, "\(tag)/\(pane) was squeezed")
                XCTAssertEqual(window.title, "Pull Tab")
            }
        }
    }

    func testEveryStatusLabelIsStyledToWrap() throws {
        let controller = makeController()
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let labels = controller.wrappingStatusLabelsForTesting
        XCTAssertGreaterThan(labels.count, 10, "the fixture found too few status and explanation labels")
        for label in labels {
            XCTAssertFalse(label.usesSingleLineMode, "single line: \(label)")
            XCTAssertEqual(label.cell?.wraps, true, "does not wrap: \(label)")
            XCTAssertTrue(
                label.maximumNumberOfLines == 0 || label.maximumNumberOfLines > 1,
                "cannot wrap to more than one line: \(label)"
            )
        }
    }

    func testEveryVisibleWrappedLabelFitsItsAssignedWidthInEveryLocaleAndPane() throws {
        Settings.lastRequestAt = nil
        let controller = makeController(
            .iterm,
            slackFailure: SlackThreadRequestError.invalidSlackLink,
            manifest: .wrongRelayPath
        )
        let window = try XCTUnwrap(controller.window)
        XCTAssertEqual(window.contentRect(forFrameRect: window.frame).width, 760, accuracy: 0.5)

        for tag in Self.populatedLocales {
            AppLocalization.tagOverrideForTesting = tag
            controller.rebuildForLanguageChange()
            _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
            XCTAssertTrue(controller.sharedPanelForTesting.problemBlockViews.contains {
                $0.problem.copy == .slackThreadRequestFailed
            })

            for pane in ["general", "github", "slack"] {
                try select(pane, in: window)
                _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
                let labels = visibleWrappingLabels(in: controller.rootStack)
                XCTAssertGreaterThan(labels.count, 0, "\(tag)/\(pane) exposed no wrapping labels")
                for label in labels {
                    let width = label.bounds.width
                    XCTAssertGreaterThan(width, 0, "\(tag)/\(pane) has an unmeasured wrapping label: \(label.stringValue)")
                    let needed = try XCTUnwrap(SetupWindowTestSupport.wrappedTextHeight(label))
                    XCTAssertGreaterThanOrEqual(
                        label.frame.height + 0.75,
                        needed,
                        "\(tag)/\(pane) clipped `\(label.stringValue)` at \(width)pt: frame \(label.frame.height), needed \(needed)"
                    )
                }
            }
        }
    }

    func testGuideFitsFourStepsInEveryLocaleAndScrollsOnAShortScreen() throws {
        for step in SetupGuideStep.allCases {
            let restore = SetupWindowTestSupport.seedGuide(step)
            defer { restore() }
            let automation = PermissionChecker.iTermAutomationStatusProvider
            defer { PermissionChecker.iTermAutomationStatusProvider = automation }
            if step == .github { PermissionChecker.iTermAutomationStatusProvider = { .notDetermined } }
            let effects = SetupWindowControllerEffectsStub()
            let controller = SetupWindowTestSupport.onRoomyScreen(SetupWindowController(
                slackHotKey: StubSlackThreadHotKey(), loginItem: StubLoginItem(),
                manifestStatusProvider: { .registered }, extensionFolderStatusProvider: { .present },
                effects: effects.dependencies
            ))
            let window = try XCTUnwrap(controller.window)
            if step == .folder {
                controller.setupGuideCandidate = .init(path: "/repos/" + String(repeating: "long/", count: 60), repositoryCount: 14)
            }
            if step == .chrome {
                let open = try XCTUnwrap(controller.guidePane.primaryAction)
                XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(open.action), to: open.target, from: open))
                XCTAssertEqual(controller.guidePane.model?.chromeCard, .opened)
            }
            for tag in Self.populatedLocales {
                if step == .chrome {
                    try select("github", in: window)
                    try select("general", in: window)
                }
                AppLocalization.tagOverrideForTesting = tag
                controller.rebuildForLanguageChange()
                let layout = try XCTUnwrap(SetupWindowTestSupport.settle(window))
                XCTAssertEqual(controller.guidePane.model?.expanded, step, tag)
                XCTAssertFalse(controller.guidePane.isHidden, tag)
                XCTAssertTrue(controller.generalPane.isHidden, tag)
                let rows = try XCTUnwrap(controller.guidePane.arrangedSubviews[1] as? NSStackView)
                XCTAssertEqual(rows.arrangedSubviews.count, 4)
                XCTAssertEqual(rows.arrangedSubviews.filter {
                    $0.accessibilityValue() as? String == localized("app.setup.guide.state.current")
                }.count, 1, tag)
                XCTAssertTrue(rows.arrangedSubviews.allSatisfy {
                    $0.accessibilityRole() == .group && !($0.accessibilityLabel() ?? "").isEmpty
                }, tag)
                for (index, row) in rows.arrangedSubviews.enumerated() {
                    let children = NSAccessibility.unignoredChildren(from: row.accessibilityChildren() ?? [])
                    let values = children.compactMap { ($0 as? NSAccessibilityProtocol)?.accessibilityValue() as? String }
                    XCTAssertFalse(values.contains(String(index + 1)), tag)
                }
                XCTAssertEqual(layout.contentSize.height, layout.fittingSize.height, accuracy: 0.5, tag)
                let fields = visibleWrappingLabels(in: controller.guidePane)
                let texts = fields.map(\.stringValue)
                XCTAssertFalse(texts.contains { $0.contains("。 ") }, tag)
                switch step {
                case .terminal:
                    XCTAssertTrue(texts.contains(localized("app.setup.problem.terminalNotInstalled.cause")), tag)
                    XCTAssertTrue(controller.guidePane.firstCardControl is NSPopUpButton, tag)
                case .folder:
                    XCTAssertTrue(texts.contains(localized("app.setup.guide.folder.help")), tag)
                    XCTAssertEqual(controller.guidePane.primaryAction?.title, localized("app.setup.guide.folder.use"), tag)
                    func checkSkip() throws {
                        let selector = try XCTUnwrap(controller.guideSelectors[.skipFolder])
                        let link = try XCTUnwrap(controller.guidePane.firstDescendant(
                            withRole: setupWindowControlRole(selector)
                        ) as? NSButton)
                        let hint = try XCTUnwrap(visibleWrappingLabels(in: controller.guidePane).first {
                            $0.stringValue == localized("app.setup.guide.folder.skipHint")
                        })
                        let card = rows.arrangedSubviews[1]
                        XCTAssertTrue(card.bounds.contains(link.convert(link.bounds, to: card)), tag)
                        XCTAssertGreaterThanOrEqual(link.bounds.width + 0.5, link.intrinsicContentSize.width, tag)
                        XCTAssertTrue(card.bounds.contains(hint.convert(hint.bounds, to: card)), tag)
                        try SetupWindowTestSupport.assertFullWrappingHeight(hint, context: tag)
                        XCTAssertNotNil(link.nextKeyView, tag)
                    }
                    try checkSkip()
                    let candidate = controller.setupGuideCandidate
                    controller.setupGuideCandidate = nil
                    controller.presentCurrentProblems(in: .general)
                    _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
                    try checkSkip()
                    controller.setupGuideCandidate = candidate
                    controller.presentCurrentProblems(in: .general)
                case .chrome:
                    let developerMode = localized("app.setup.install.chrome.step.developerMode")
                    let keepMode = localized("app.setup.install.chrome.step.keepMode")
                    let steps = [
                        developerMode + (developerMode.hasSuffix("。") ? "" : " ") + keepMode,
                        localized("app.setup.guide.chrome.drag"),
                    ]
                    for (index, text) in steps.enumerated() {
                        let instruction = try XCTUnwrap(fields.first { $0.stringValue == text })
                        let line = try XCTUnwrap(instruction.superview)
                        XCTAssertEqual(line.accessibilityValue() as? String, "\(index + 1). \(text)", tag)
                        XCTAssertTrue(NSAccessibility.unignoredChildren(from: line.accessibilityChildren() ?? []).isEmpty, tag)
                    }
                    let card = try XCTUnwrap(controller.guidePane.firstDescendant(
                        withRole: NSUserInterfaceItemIdentifier("guide.chrome.dragCard")
                    ))
                    let dragCard = try XCTUnwrap(card as? NSStackView)
                    let children = dragCard.arrangedSubviews
                    XCTAssertEqual(children.count, 2, tag)
                    for child in children {
                        XCTAssertFalse(child.hasAmbiguousLayout, "\(tag): \(type(of: child))")
                    }
                    let tallest = try XCTUnwrap(children.map { $0.frame.height }.max())
                    XCTAssertEqual(dragCard.frame.height, tallest + dragCard.edgeInsets.top + dragCard.edgeInsets.bottom,
                                   accuracy: 0.5, tag)
                    let dragInstruction = try XCTUnwrap(fields.first { $0.stringValue == steps.last })
                    let instructionText = dragInstruction.alignmentRect(forFrame: dragInstruction.frame)
                    let instructionRow = try XCTUnwrap(dragInstruction.superview)
                    XCTAssertEqual(card.convert(card.bounds, to: nil).minX,
                                   instructionRow.convert(instructionText, to: nil).minX, accuracy: 0.75, tag)
                    let selector = try XCTUnwrap(controller.guideSelectors[.copyGuideExtensionPath])
                    let role = setupWindowControlRole(selector)
                    func distanceFromTop(_ view: NSView) -> CGFloat {
                        window.frame.height - view.convert(view.bounds, to: nil).maxY
                    }
                    let initialLink = try XCTUnwrap(controller.guidePane.firstDescendant(withRole: role))
                    let initialDistance = distanceFromTop(initialLink)
                    let link = try XCTUnwrap(controller.guidePane.firstDescendant(withRole: role) as? NSButton)
                    XCTAssertTrue(NSApp.sendAction(selector, to: link.target, from: link))
                    let resized = try XCTUnwrap(SetupWindowTestSupport.settle(window))
                    XCTAssertEqual(resized.contentSize.height, resized.fittingSize.height, accuracy: 0.5, tag)
                    XCTAssertGreaterThan(resized.fittingSize.height, layout.fittingSize.height, tag)
                    let updatedLink = try XCTUnwrap(controller.guidePane.firstDescendant(withRole: role))
                    XCTAssertEqual(distanceFromTop(updatedLink), initialDistance, accuracy: 0.75, tag)
                    let currentFields = visibleWrappingLabels(in: controller.guidePane)
                    let pickerTexts = [
                        localized("app.setup.install.chrome.step.loadUnpacked"),
                        localized("app.setup.install.chrome.step.filePicker"),
                    ]
                    for text in pickerTexts {
                        XCTAssertTrue(currentFields.contains { $0.stringValue == text }, tag)
                    }
                    for field in currentFields {
                        try SetupWindowTestSupport.assertFullWrappingHeight(field, context: tag)
                    }
                    XCTAssertNil(controller.guidePane.primaryAction, tag)
                case .github:
                    let can = localized("app.setup.guide.github.can")
                    let canName = localized("app.setup.guide.github.canName")
                    let advice = try XCTUnwrap(fields.first {
                        $0.stringValue == localized("app.setup.guide.github.changed", can)
                    }, tag)
                    XCTAssertTrue(advice.stringValue.contains(can), tag)
                    XCTAssertTrue((advice.cell?.accessibilityValue() as? String)?.contains(canName) == true, tag)
                    XCTAssertTrue(texts.contains { $0.hasPrefix(localized("app.setup.guide.github.press")) &&
                        $0.hasSuffix(localized("app.setup.guide.github.iterm")) }, tag)
                    XCTAssertEqual(controller.guidePane.primaryAction?.title, localized("app.setup.guide.github.open"), tag)
                }
                for field in visibleWrappingLabels(in: controller.guidePane) {
                    try SetupWindowTestSupport.assertFullWrappingHeight(field, context: tag)
                }
            }
            controller.rootStack.visibleFrameOverride = NSRect(x: 0, y: 0, width: 1600, height: 210)
            let short = try XCTUnwrap(SetupWindowTestSupport.settle(window))
            XCTAssertGreaterThan(short.fittingSize.height, short.documentVisibleRect.height)
            try select("github", in: window)
            XCTAssertTrue(controller.guidePane.isHidden)
            XCTAssertFalse(controller.githubPane.isHidden)
            try select("slack", in: window)
            XCTAssertTrue(controller.guidePane.isHidden)
            XCTAssertFalse(controller.slackPane.isHidden)
        }
    }

    func testWindowMatchesContentAcrossEveryTerminalTransition() throws {
        let controller = makeController(.iterm)
        let window = try XCTUnwrap(controller.window)
        controller.rootStack.visibleFrameOverride = roomyScreen
        for terminal in [Terminal.warp, .wezterm, .cmux, .cmuxNightly, .iterm, .warp] {
            controller.selectTerminalForTesting(terminal)
            _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
            let needed = controller.rootStack.fittingSize.height
            XCTAssertEqual(contentHeight(window), needed, accuracy: 0.5, "\(terminal) did not fit")
            XCTAssertEqual(controller.rootStack.frame.height, needed, accuracy: 0.5, "\(terminal) was squeezed")
            XCTAssertEqual(
                controller.githubPaneForTesting.cmuxSectionIsHiddenForTesting,
                terminal.cmuxChannel == nil,
                "GitHub placement visibility did not follow \(terminal)"
            )
        }
    }

    func testGrowingNearTheBottomEdgeKeepsTheWindowOnScreen() throws {
        let controller = makeController(.wezterm)
        let window = try XCTUnwrap(controller.window)
        controller.rootStack.visibleFrameOverride = roomyScreen
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        window.setFrameOrigin(NSPoint(x: roomyScreen.minX + 20, y: roomyScreen.minY + 4))

        controller.selectTerminalForTesting(.warp)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        XCTAssertGreaterThanOrEqual(window.frame.minY, roomyScreen.minY - 0.5)
        XCTAssertLessThanOrEqual(window.frame.maxY, roomyScreen.maxY + 0.5)
        XCTAssertEqual(contentHeight(window), controller.rootStack.fittingSize.height, accuracy: 0.5)
    }

    func testCenteringAndClampingConsumeTheSameVisibleFrame() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: .borderless, backing: .buffered, defer: false
        )
        let visible = NSRect(x: 100, y: 200, width: 600, height: 600)
        FittedContentStackView.centerInside(visible, window)
        FittedContentStackView.moveInside(visible, window)
        XCTAssertEqual(window.frame.midX, visible.midX, accuracy: 0.5)
        XCTAssertEqual(window.frame.midY, visible.midY, accuracy: 0.5)

        let otherVisible = NSRect(x: 1000, y: 1200, width: 600, height: 600)
        FittedContentStackView.moveInside(otherVisible, window)
        XCTAssertEqual(window.frame.minX, otherVisible.minX, accuracy: 0.5)
        XCTAssertEqual(window.frame.minY, otherVisible.minY, accuracy: 0.5)
    }

    func testAccessibilityGrantRefreshConvergesWithFittedPlacement() throws {
        let previousAccessibilityProvider = PermissionChecker.accessibilityStatusProvider
        var granted = false
        PermissionChecker.accessibilityStatusProvider = { granted }
        defer { PermissionChecker.accessibilityStatusProvider = previousAccessibilityProvider }

        let controller = makeController(.warp)
        let window = try XCTUnwrap(controller.window)
        controller.rootStack.visibleFrameOverride = roomyScreen
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertTrue(controller.sharedPanelForTesting.problemBlockViews.contains {
            $0.problem.copy == .warpAccessibilityRequired
        })
        let deniedHeight = controller.rootStack.fittingSize.height

        granted = true
        controller.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertFalse(controller.sharedPanelForTesting.problemBlockViews.contains {
            $0.problem.copy == .warpAccessibilityRequired
        })
        XCTAssertLessThan(controller.rootStack.fittingSize.height, deniedHeight)
        XCTAssertEqual(contentHeight(window), controller.rootStack.fittingSize.height, accuracy: 0.5)

        let settled = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let repeated = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertTrue(settled.isStable(with: repeated))
    }

    func testCmuxLiveStatusComesFromRefreshAndStatusCheckClearsActionFeedback() throws {
        let sourcePath = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/App/SetupWindowController.swift").path
        let source = try auditSource(sourcePath, claim: .sourceStructure).text
        let refreshStart = try XCTUnwrap(source.range(of: "private func refresh() {")?.lowerBound)
        let refreshEnd = try XCTUnwrap(
            source.range(of: "\n    private func makeGeneralState", range: refreshStart..<source.endIndex)?.lowerBound
        )
        let refresh = String(source[refreshStart..<refreshEnd])
        XCTAssertTrue(refresh.contains("let generalState = makeGeneralState(environment)"))
        XCTAssertTrue(refresh.contains("generalPane.update(generalState)"))
        XCTAssertEqual(source.components(separatedBy: "makeGeneralState(environment)").count - 1, 2)
        XCTAssertEqual(source.components(separatedBy: "generalPane.update(generalState)").count - 1, 1)
        let buildStart = try XCTUnwrap(source.range(of: "private func buildContent(using environment:")?.lowerBound)
        let buildEnd = try XCTUnwrap(
            source.range(of: "\n    private func", range: buildStart..<source.endIndex)?.lowerBound
        )
        XCTAssertTrue(String(source[buildStart..<buildEnd]).contains("state: makeGeneralState(environment)"))

        let statusActionStart = try XCTUnwrap(source.range(of: "@objc private func refreshCmuxStatus() {")?.lowerBound)
        let statusActionEnd = try XCTUnwrap(
            source.range(of: "\n    }", range: statusActionStart..<source.endIndex)?.lowerBound
        )
        let statusAction = String(source[statusActionStart..<statusActionEnd])
        XCTAssertTrue(statusAction.contains("cmuxFeedback = nil"))
        XCTAssertTrue(statusAction.contains("refresh()"))
    }

    func testPaneLeftColumnsFitTheirContentAndLeaveSurplusBelow() throws {
        let controller = makeController()
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        func assertVerticalStacksFit(_ view: NSView, file: StaticString = #filePath, line: UInt = #line) {
            guard !view.isHidden else { return }
            if let stack = view as? NSStackView, stack.orientation == .vertical {
                XCTAssertEqual(
                    stack.frame.height,
                    stack.fittingSize.height,
                    accuracy: 1,
                    "vertical stack should stay at its content height: \(stack.identifier?.rawValue ?? String(describing: type(of: stack)))",
                    file: file,
                    line: line
                )
            }
            for child in view.subviews {
                assertVerticalStacksFit(child, file: file, line: line)
            }
        }

        assertVerticalStacksFit(controller.generalPaneForTesting.leftColumnForTesting)
        try select("github", in: window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        assertVerticalStacksFit(controller.githubPaneForTesting.leftColumnForTesting)
        try select("slack", in: window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        assertVerticalStacksFit(controller.slackPaneForTesting.leftColumnForTesting)
    }

    func testSlackFolderActionIsPrimaryOnlyWhileEmptyAndVisible() throws {
        let savedFolder = Settings.slackThreadWorkDirectory
        let savedMessage = Settings.slackThreadInstruction
        defer {
            Settings.slackThreadWorkDirectory = savedFolder
            Settings.slackThreadInstruction = savedMessage
        }
        Settings.slackThreadWorkDirectory = ""
        Settings.slackThreadInstruction = ""
        Settings.lastRequestAt = Date()
        let controller = makeController()
        let window = try XCTUnwrap(controller.window)
        try select("slack", in: window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let pane = controller.slackPaneForTesting
        XCTAssertTrue(pane.chooseWorkDirectoryButton.isPrimary)
        XCTAssertEqual(pane.chooseWorkDirectoryButton.keyEquivalent, "")
        XCTAssertFalse(pane.instructionField.canBecomeKeyView)
        XCTAssertFalse(pane.loginItemCheckbox.canBecomeKeyView)
        XCTAssertFalse(pane.hotKeyButton.isEnabled)
        XCTAssertEqual(pane.hotKeyButton.accessibilityHelp(), localized("app.slack.hotKey.needsFolder"))

        let field = pane.workDirectoryField
        field.stringValue = NSHomeDirectory()
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(field.action), to: field.target, from: field))
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertFalse(pane.chooseWorkDirectoryButton.isPrimary)
        XCTAssertTrue(pane.hotKeyButton.isEnabled)
    }

    func testRecoveryButtonsScrollTheirSettingsIntoView() throws {
        Settings.baseDirectory = ""
        Settings.toolAvailability = ["zoxide": false, "gh": false]
        Settings.lastRequestAt = Date()
        PermissionChecker.terminalInstallationStatusProvider = { _ in false }
        let controller = makeController(.wezterm, slackFailure: SlackThreadRequestError.workDirectoryUnavailable)
        controller.rootStack.visibleFrameOverride = NSRect(x: 0, y: 0, width: 1600, height: 420)
        let window = try XCTUnwrap(controller.window)
        let scroll = try XCTUnwrap(window.contentView as? NSScrollView)
        let document = try XCTUnwrap(scroll.documentView)
        let slack = controller.slackPaneForTesting
        let github = controller.githubPaneForTesting
        let general = controller.generalPaneForTesting
        for (selector, field, section): (String, NSControl, NSView) in [
            ("recoverSlackRequest:", slack.workDirectoryField, slack.workDirectorySection),
            ("openBaseDirectorySettings", github.baseDirectoryField, github.folderSection),
            ("openTerminalSettings", general.terminalPopup, general.terminalRow),
        ] {
            _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
            scroll.contentView.scroll(NSPoint(x: 0, y: document.isFlipped ? 0 : document.bounds.height - scroll.documentVisibleRect.height))
            scroll.reflectScrolledClipView(scroll.contentView)
            let button = try XCTUnwrap(controller.sharedPanelForTesting.problemBlockViews
                .flatMap(\.actionButtons).first { $0.action == NSSelectorFromString(selector) && !$0.isHidden })
            XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(button.action), to: button.target, from: button))
            _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
            XCTAssertTrue(scroll.documentVisibleRect.contains(field.convert(field.bounds, to: document)), selector)
            XCTAssertTrue(scroll.documentVisibleRect.contains(section.convert(section.bounds, to: document).union(field.convert(field.bounds, to: document)).insetBy(dx: 0, dy: -8)), selector)
        }

        Settings.setupGuideFinished = false
        controller.presentCurrentProblems(in: .github)
        let chooseTerminal = try XCTUnwrap(controller.sharedPanel.problemBlockViews.flatMap(\.actionButtons)
            .first { $0.action == NSSelectorFromString("openTerminalSettings") && !$0.isHidden })
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(chooseTerminal.action), to: chooseTerminal.target, from: chooseTerminal))
        let popup = try XCTUnwrap(controller.guidePane.firstCardControl as? NSPopUpButton)
        XCTAssertTrue(window.firstResponder === popup)

        let restoreGuide = SetupWindowTestSupport.seedGuide(.folder)
        defer { restoreGuide() }
        let wezTermGuide = makeController(.wezterm, blocker: .wezTermSessionUnavailable)
        let guideWindow = try XCTUnwrap(wezTermGuide.window)
        let changeRole = setupWindowControlRole(try XCTUnwrap(wezTermGuide.guideSelectors[.changeTerminal]))
        let change = try XCTUnwrap(wezTermGuide.guidePane.firstDescendant(withRole: changeRole) as? NSButton)
        XCTAssertTrue(wezTermGuide.guidePane.model?.expanded == .folder)
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(chooseTerminal.action), to: wezTermGuide, from: chooseTerminal))
        XCTAssertTrue(guideWindow.firstResponder === change, "Choose another terminal must focus the terminal row")
    }

    func testClearingSlackMessageKeepsTheEditorUntilEditingEnds() throws {
        let savedFolder = Settings.slackThreadWorkDirectory
        let savedMessage = Settings.slackThreadInstruction
        defer {
            Settings.slackThreadWorkDirectory = savedFolder
            Settings.slackThreadInstruction = savedMessage
        }
        Settings.slackThreadWorkDirectory = ""
        Settings.slackThreadInstruction = "Read this"
        let controller = makeController()
        let window = try XCTUnwrap(controller.window)
        try select("slack", in: window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let field = controller.slackPaneForTesting.instructionField
        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        func replaceMessage(_ message: String) {
            editor.insertText(message, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
            controller.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        }
        replaceMessage("")
        XCTAssertFalse(field.isHiddenOrHasHiddenAncestor)
        XCTAssertTrue(window.firstResponder === editor)
        replaceMessage("Rewritten")
        XCTAssertEqual(Settings.slackThreadInstruction, "Rewritten")
        replaceMessage("")
        XCTAssertTrue(window.makeFirstResponder(nil))
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertTrue(field.isHiddenOrHasHiddenAncestor)
    }

    func testSlackPreviewAndFieldNoticesUseIndependentValidation() throws {
        let savedFolder = Settings.slackThreadWorkDirectory
        let savedMessage = Settings.slackThreadInstruction
        defer {
            Settings.slackThreadWorkDirectory = savedFolder
            Settings.slackThreadInstruction = savedMessage
        }
        let home = NSHomeDirectory()
        let missing = home + "/" + UUID().uuidString
        for (folder, message, showsFolderNotice, showsMessageNotice, showsPreview) in [
            ("", "one\ntwo", false, true, false),
            (home, "one\ntwo", false, true, false),
            (missing, "one\ntwo", true, true, false),
            (home, "Bell\u{7}", false, true, false),
            (missing, "Read this thread", true, false, false),
            (missing, "", true, false, false),
            ("", "", false, false, true),
            ("", "Read this thread", true, false, false),
            (home, "Read this thread", false, false, true),
        ] {
            Settings.slackThreadWorkDirectory = folder
            Settings.slackThreadInstruction = message
            let hotKey = StubSlackThreadHotKey()
            if folder.isEmpty && message == "Read this thread" {
                hotKey.combination = HotKeyCombination(keyCode: 8, modifiers: [.command, .control])
            }
            let controller = makeController(hotKey: hotKey)
            let window = try XCTUnwrap(controller.window)
            try select("slack", in: window)
            _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
            let pane = controller.slackPaneForTesting
            XCTAssertEqual(!pane.workDirectoryValidationIsHiddenForTesting, showsFolderNotice, folder)
            XCTAssertEqual(!pane.instructionValidationIsHiddenForTesting, showsMessageNotice, folder)
            XCTAssertEqual(!pane.previewLink.isHiddenOrHasHiddenAncestor, showsPreview, folder)
            XCTAssertEqual(!pane.previewTitleLabel.isHiddenOrHasHiddenAncestor, showsPreview, folder)
            XCTAssertFalse(pane.previewCaptionLabel.isHiddenOrHasHiddenAncestor, folder)
            XCTAssertEqual(!pane.previewFolder.isHidden, folder == home, folder)
        }
    }

    func testSlackTextPreviewFitsLongUnbrokenContentAcrossLocales() throws {
        let savedFolder = Settings.slackThreadWorkDirectory
        let savedMessage = Settings.slackThreadInstruction
        defer {
            Settings.slackThreadWorkDirectory = savedFolder
            Settings.slackThreadInstruction = savedMessage
        }
        let folder = "/" + String(repeating: "./", count: 99) + "."
        let message = String(repeating: "ReadAndSummarizeThisThread", count: 12)
        Settings.slackThreadWorkDirectory = folder
        Settings.slackThreadInstruction = message
        let controller = makeController()
        let window = try XCTUnwrap(controller.window)
        for tag in Self.populatedLocales {
            AppLocalization.tagOverrideForTesting = tag
            controller.rebuildForLanguageChange()
            try select("slack", in: window)
            _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
            let pane = controller.slackPaneForTesting
            XCTAssertEqual(pane.instructionField.frame.width, 390, accuracy: 0.5, tag)
            XCTAssertTrue(pane.previewFolder.stringValue.contains(folder))
            XCTAssertEqual(pane.previewInstruction.stringValue, message)
            for label in [pane.previewFolder, pane.previewLink, pane.previewInstruction] {
                XCTAssertEqual(label.maximumNumberOfLines, 0, tag)
                let height = try XCTUnwrap(SetupWindowTestSupport.wrappedTextHeight(label))
                XCTAssertGreaterThanOrEqual(label.frame.height + 0.75, height, tag)
                let parent = try XCTUnwrap(label.superview)
                let alignment = label.alignmentRect(forFrame: label.frame)
                XCTAssertGreaterThanOrEqual(alignment.minX, parent.bounds.minX - 0.5, tag)
                XCTAssertLessThanOrEqual(alignment.maxX, parent.bounds.maxX + 0.5, tag)
            }
        }
    }

    func testTerminalPreviewWindowsFillTheSharedCardInterior() throws {
        let controller = makeController()
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        for pane in ["general", "github"] {
            try select(pane, in: window)
            _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
            let preview = pane == "general"
                ? controller.generalPaneForTesting.previewView : controller.githubPaneForTesting.previewView
            let card = try XCTUnwrap(preview.superview)
            let frame = preview.convert(preview.previewWindowFrameForTesting, to: card)
            XCTAssertEqual(frame.minX - card.bounds.minX, 12.5, accuracy: 0.5, pane)
            XCTAssertEqual(card.bounds.maxX - frame.maxX, 12.5, accuracy: 0.5, pane)
            XCTAssertEqual(preview.bounds.height, 162, accuracy: 0.5, pane)
        }
    }

    func testSlackRequestFailureStaysVisibleAtTheTopOfAShortDocument() throws {
        let controller = makeController(.warp)
        let window = try XCTUnwrap(controller.window)
        let scroll = try XCTUnwrap(window.contentView as? NSScrollView)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let needed = controller.rootStack.fittingSize.height
        controller.rootStack.visibleFrameOverride = NSRect(x: 0, y: 0, width: 1600, height: needed / 3)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        controller.presentSlackThreadRequestFailure(SlackThreadRequestError.invalidSlackLink)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        let failure = try XCTUnwrap(controller.sharedPanelForTesting.problemBlockViews.first {
            if case .slackThreadRequestFailed = $0.problem.copy { return true }
            return false
        })
        let frame = failure.convert(failure.bounds, to: try XCTUnwrap(scroll.documentView))
        XCTAssertGreaterThan(NSIntersectionRect(frame, scroll.documentVisibleRect).height, 0)
        XCTAssertEqual(controller.selectedPaneForTesting, "slack")
    }

    func testReopenedWindowScrollsTheNewestOpeningReasonIntoView() throws {
        let controller = makeController(.warp)
        let window = try XCTUnwrap(controller.window)
        let visible = NSRect(x: 0, y: 0, width: 1600, height: 300)
        controller.rootStack.visibleFrameOverride = visible
        for _ in 0..<5 {
            controller.presentSlackThreadRequestFailure(SlackThreadRequestError.invalidSlackLink)
        }
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let scroll = try XCTUnwrap(window.contentView as? NSScrollView)
        let document = try XCTUnwrap(scroll.documentView)

        document.scroll(NSPoint(x: 0, y: document.isFlipped ? document.frame.height - scroll.contentView.bounds.height : 0))
        scroll.reflectScrolledClipView(scroll.contentView)
        let previousNewest = try XCTUnwrap(controller.sharedPanelForTesting.problemBlockViews.first {
            $0.problem.openingReasonOrder != nil
        })
        let previousTitle = previousNewest.titleLabel.convert(previousNewest.titleLabel.bounds, to: document)
        XCTAssertEqual(NSIntersectionRect(previousTitle, scroll.documentVisibleRect).height, 0)
        controller.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: window))
        controller.presentSlackThreadRequestFailure(SlackThreadRequestError.workDirectoryNotConfigured)
        controller.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification, object: window))
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        let newest = try XCTUnwrap(controller.sharedPanelForTesting.problemBlockViews.first {
            $0.problem.openingReasonOrder != nil
        })
        let title = newest.titleLabel.convert(newest.titleLabel.bounds, to: document)
        let causeLabel = try XCTUnwrap(newest.paragraphLabels.first { !$0.isHidden })
        let cause = causeLabel.convert(causeLabel.bounds, to: document)
        XCTAssertGreaterThan(NSIntersectionRect(title, scroll.documentVisibleRect).height, 0)
        XCTAssertGreaterThan(NSIntersectionRect(cause, scroll.documentVisibleRect).height, 0)
        XCTAssertEqual(causeLabel.stringValue, localized("app.slack.error.workDirectoryNotConfigured"))
    }

    func testSlackOpeningReasonsKeepTheirOwnFailureMessages() throws {
        let controller = makeController(.iterm)
        let window = try XCTUnwrap(controller.window)
        controller.presentSlackThreadRequestFailure(SlackThreadRequestError.invalidSlackLink)
        controller.presentSlackThreadRequestFailure(SlackThreadRequestError.workDirectoryNotConfigured)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        let blocks = controller.sharedPanelForTesting.problemBlockViews.filter {
            if case .slackThreadRequestFailed = $0.problem.copy { return true }
            return false
        }
        XCTAssertEqual(blocks.count, 2)
        XCTAssertEqual(
            blocks.map { $0.paragraphLabels[0].stringValue },
            [localized("app.slack.error.workDirectoryNotConfigured"), localized("app.slack.error.invalidSlackLink")]
        )
    }

    func testRepositoryNoticeFitsInEveryLanguage() throws {
        Settings.baseDirectory = "relative/path"
        let controller = makeController()
        let window = try XCTUnwrap(controller.window)
        try select("github", in: window)
        for tag in supportedLocales {
            AppLocalization.tagOverrideForTesting = tag
            controller.refreshForTesting()
            _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
            try SetupWindowTestSupport.assertFullWrappingHeight(
                controller.githubPaneForTesting.baseDirectoryNoticeLabel, context: tag
            )
        }
    }

    func testSlackFailureActionsMatchEachReasonAndFocusTheirOwnField() throws {
        let savedFolder = Settings.slackThreadWorkDirectory
        defer { Settings.slackThreadWorkDirectory = savedFolder }
        Settings.slackThreadWorkDirectory = NSHomeDirectory()
        let fallback = NSError(domain: "Terminal test failure", code: 1)
        let cases: [(Error, String?)] = [
            (SlackThreadRequestError.clipboardEmpty, nil),
            (SlackThreadRequestError.invalidSlackLink, nil),
            (SlackThreadRequestError.slackLinkTooLong, nil),
            (SlackThreadRequestError.workDirectoryNotConfigured, "folder"),
            (SlackThreadRequestError.invalidWorkDirectory(underlying: fallback), "folder"),
            (SlackThreadRequestError.workDirectoryUnavailable, "folder"),
            (SlackThreadRequestError.invalidInstruction, "message"),
            (SlackThreadRequestError.appendedPromptUnavailable, nil),
            (SlackThreadHotKeyError.serverUnavailable, nil),
            (fallback, nil),
            (TerminalError.backgroundNeedsARunningTerminal("WezTerm"), nil),
            (TerminalError.rexRemoteControlOff, nil),
            (TerminalError.cmuxSocketDenied, nil),
        ]
        let controller = makeController(.wezterm)
        let window = try XCTUnwrap(controller.window)
        let pane = controller.slackPaneForTesting
        for (error, target) in cases {
            controller.presentSlackThreadRequestFailure(error)
            controller.presentSlackThreadRequestFailure(SlackThreadRequestError.clipboardEmpty)
            _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
            let blocks = controller.sharedPanelForTesting.problemBlockViews.filter {
                $0.problem.copy == .slackThreadRequestFailed
            }
            let block = try XCTUnwrap(blocks.dropFirst().first)
            let button = block.actionButtons.first { !$0.isHidden }
            XCTAssertEqual(button != nil, target != nil, String(describing: error))
            controller.selectTerminalForTesting(.iterm)
            let switchedButton = block.actionButtons.first { !$0.isHidden }
            XCTAssertEqual(switchedButton != nil, target != nil, String(describing: error))
            if let target, let button = switchedButton {
                XCTAssertTrue((button as? SetupPrimaryButton)?.isPrimary == true)
                XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(button.action), to: button.target, from: button))
                let field = target == "folder" ? pane.workDirectoryField : pane.instructionField
                XCTAssertNotNil(field.currentEditor(), target)
                XCTAssertTrue(window.firstResponder === field.currentEditor(), target)
            }
            controller.clearSlackThreadRequestFailure()
            controller.selectTerminalForTesting(.wezterm)
        }

        PermissionChecker.terminalInstallationStatusProvider = { _ in false }
        controller.presentSlackThreadRequestFailure(fallback)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let visibleProblems = controller.sharedPanelForTesting.problemBlockViews
        let slackFailure = try XCTUnwrap(visibleProblems.first { $0.problem.copy == .slackThreadRequestFailed })
        XCTAssertFalse(slackFailure.actionButtons.contains { !$0.isHidden })
        let missingTerminal = try XCTUnwrap(visibleProblems.first {
            $0.problem.copy == .selectedTerminalNotInstalled(.wezterm)
        })
        XCTAssertTrue(missingTerminal.actionButtons.contains { !$0.isHidden && ($0 as? SetupPrimaryButton)?.isPrimary == true })
    }

    func testShortVisibleFrameClampsTheWindowFrameAndLeavesTheDocumentScrollable() throws {
        let controller = makeController(.warp)
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let visible = NSRect(x: 0, y: 0, width: 1600, height: 260)
        controller.rootStack.visibleFrameOverride = visible
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        let scroll = try XCTUnwrap(window.contentView as? NSScrollView)
        XCTAssertGreaterThan(controller.rootStack.fittingSize.height, scroll.contentView.bounds.height)
        XCTAssertGreaterThanOrEqual(window.frame.minY, visible.minY - 0.5)
        XCTAssertGreaterThanOrEqual(window.frame.minX, visible.minX - 0.5)
        XCTAssertLessThanOrEqual(window.frame.maxY, visible.maxY + 0.5)
        XCTAssertLessThanOrEqual(window.frame.maxX, visible.maxX + 0.5)
    }

    func testLanguageRebuildChangesToolbarAndAllThreePaneSentences() throws {
        let controller = makeController(.iterm)
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let beforeToolbar = window.toolbar?.items.map(\.label)
        let beforeGeneral = controller.generalPaneForTesting.requestStatusTextForTesting
        let beforeGitHub = controller.githubPaneForTesting.previewCaptionForTesting
        let beforeSlack = controller.slackPaneForTesting.previewCaptionLabel.stringValue
        XCTAssertEqual(beforeGeneral, localized("app.setup.general.request.waiting"))
        XCTAssertEqual(beforeGitHub, localized("app.setup.github.effect.nonCmux"))
        XCTAssertEqual(beforeSlack, localized("app.setup.preview.slack.caption"))

        AppLocalization.tagOverrideForTesting = "ja"
        controller.rebuildForLanguageChange()
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        XCTAssertNotEqual(window.toolbar?.items.map(\.label), beforeToolbar)
        XCTAssertNotEqual(controller.generalPaneForTesting.requestStatusTextForTesting, beforeGeneral)
        XCTAssertNotEqual(controller.githubPaneForTesting.previewCaptionForTesting, beforeGitHub)
        XCTAssertNotEqual(controller.slackPaneForTesting.previewCaptionLabel.stringValue, beforeSlack)
        XCTAssertEqual(
            controller.slackPaneForTesting.previewCaptionLabel.stringValue,
            localized("app.setup.preview.slack.caption")
        )
    }
}

private func loadCatalogue(_ tag: String) throws -> [String: String] {
    let path = (SetupWindowLayoutTests.sourceResources as NSString)
        .appendingPathComponent("\(tag).lproj/Localizable.strings")
    let parsed = try PropertyListSerialization.propertyList(
        from: Data(contentsOf: URL(fileURLWithPath: path)), format: nil
    ) as? [String: String]
    return try XCTUnwrap(parsed, "\(tag) catalogue did not parse")
}

final class ClaudeWrapperAdviceTests: XCTestCase {
    func testAdviceAppearsOnlyForAReachableClaudeThatIsNotAnExecutable() {
        func showsWarning(available: Bool?, executable: Bool?) -> Bool {
            let tools: SetupWindowToolResults?
            if let available {
                tools = SetupWindowToolResults(
                    available: ["claude": available],
                    executable: ["claude": executable ?? false]
                )
            } else {
                tools = nil
            }
            return SetupWindowPresentationModel.make(from: SetupWindowSnapshot(tools: tools)).problems.contains {
                $0.copy == .claudeNotExecutable
            }
        }
        XCTAssertTrue(showsWarning(available: true, executable: false))
        XCTAssertFalse(showsWarning(available: true, executable: true))
        XCTAssertFalse(showsWarning(available: false, executable: false))
        XCTAssertFalse(showsWarning(available: nil, executable: nil))
    }
}

final class WarpAccessibilityHelpTextTests: XCTestCase {
    private var savedResources: String?
    private var savedTag: String?

    override func setUp() {
        super.setUp()
        savedResources = AppLocalization.resourcesPath
        savedTag = AppLocalization.tagOverrideForTesting
        AppLocalization.resourcesPath = SetupWindowLayoutTests.sourceResources
    }

    override func tearDown() {
        AppLocalization.resourcesPath = savedResources
        AppLocalization.tagOverrideForTesting = savedTag
        super.tearDown()
    }

    func testTheSharedProblemSaysTheAppRejectsTheRequestRatherThanPartlyRunningIt() throws {
        let refusal = [
            "en": "rejects", "ko": "거절", "ja": "拒否", "zh-Hans": "拒绝", "zh-Hant": "拒絕",
        ]
        for tag in SetupWindowLayoutTests.populatedLocales {
            let title = try XCTUnwrap(try loadCatalogue(tag)["app.setup.problem.warpAccessibilityRequired.title"], tag)
            XCTAssertTrue(title.contains(try XCTUnwrap(refusal[tag])), "\(tag): \(title)")
        }
    }

    func testNoWindowTextStillPromisesTheCommandRunsWithoutThePermission() throws {
        let promises = [
            "en": ["the command still runs", "command still runs", "only the claude input"],
            "ko": ["명령은 실행되지만", "명령은 실행되고", "그대로 실행되지만"],
            "ja": ["コマンドは実行され", "コマンドだけは実行", "コマンドは動きます"],
            "zh-Hans": ["命令仍会运行", "命令仍然运行", "命令还是会运行"],
            "zh-Hant": ["指令仍會執行", "指令仍然執行", "指令還是會執行"],
        ]
        for tag in SetupWindowLayoutTests.populatedLocales {
            let values = try loadCatalogue(tag)
            XCTAssertFalse(values.isEmpty, "\(tag) catalogue is empty")
            for promise in try XCTUnwrap(promises[tag]) {
                for (key, value) in values {
                    XCTAssertFalse(value.contains(promise), "\(tag) \(key): \(promise)")
                }
            }
        }
    }

    func testButtonLabelMatchingSkipsASCIIPrefixesButRetainsCJKMatches() {
        XCTAssertFalse(containsButtonLabel("Open the Extensions page", in: "Reopen the Extensions page"))
        XCTAssertTrue(containsButtonLabel("选择仓库文件夹", in: "请选择仓库文件夹"))
    }

    private func containsButtonLabel(_ label: String, in value: String) -> Bool {
        guard let first = label.first else { return false }
        var start = value.startIndex
        while let match = value.range(of: label, options: .caseInsensitive, range: start..<value.endIndex) {
            if match.lowerBound == value.startIndex { return true }
            let previous = value[value.index(before: match.lowerBound)]
            if !(first.isASCII && first.isLetter && previous.isASCII && previous.isLetter) { return true }
            start = value.index(after: match.lowerBound)
        }
        return false
    }

    func testNoValueSpellsOutAButtonLabelInsteadOfReceivingIt() throws {
        let labelKeys = [
            "app.button.chooseFolder", "app.setup.action.openExtensionsPage", "app.button.requestAccessibility",
            "app.button.requestItermPermission", "app.button.restartNow", "app.button.showSetupGuide",
            "app.setup.action.chromeInstall", "app.setup.action.dismissSetupGuide",
            "app.setup.action.openAccessibilitySettings", "app.setup.action.openAutomationSettings",
            "app.setup.action.openBaseDirectorySettings", "app.setup.action.openCmuxConfig",
            "app.setup.action.openSlackSettings", "app.setup.action.openTerminalSettings",
            "app.setup.action.refreshCmuxStatus", "app.setup.action.registerManifest",
            "app.setup.action.showAppInstallHelp", "app.setup.action.showClaudeInstallHelp",
            "app.setup.action.showGhInstallHelp", "app.setup.action.showZoxideInstallHelp",
        ]
        for tag in SetupWindowLayoutTests.populatedLocales {
            let values = try loadCatalogue(tag)
            for labelKey in labelKeys {
                let label = try XCTUnwrap(values[labelKey], "\(tag) \(labelKey)")
                for (key, value) in values where key != labelKey {
                    XCTAssertFalse(
                        containsButtonLabel(label, in: value),
                        "\(tag) \(key) spells out \(labelKey) instead of taking it as %@"
                    )
                }
            }
        }
    }

    func testNoCatalogueValueCarriesMarkupThatDoesNotRender() throws {
        for tag in SetupWindowLayoutTests.populatedLocales {
            for (key, value) in try loadCatalogue(tag) {
                XCTAssertFalse(value.contains("**"), "\(tag) \(key) carries bold markup")
                XCTAssertFalse(value.contains("`"), "\(tag) \(key) carries code markup")
            }
        }
    }
}
