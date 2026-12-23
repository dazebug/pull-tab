import AppKit
import Core
import XCTest
@testable import App

final class SetupWindowSharedPanelTests: XCTestCase {
    private static var retainedWindows: [NSWindow] = []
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

    private func makePanel(
        presentation: SetupWindowPresentation,
        manifest: SetupWindowManifestStatus = .registered,
        slackRecovery: [Int: SetupWindowSlackRecovery] = [:]
    ) throws -> SetupWindowSharedPanel {
        let target = NSObject()
        let selectors = Dictionary(uniqueKeysWithValues: SetupWindowSharedPanelAction.allCases.map {
            ($0, NSSelectorFromString($0.rawValue))
        })
        let panel = SetupWindowSharedPanel(
            presentation: presentation,
            manifest: manifest,
            target: target,
            selectors: selectors
        )
        if !slackRecovery.isEmpty {
            panel.update(presentation, manifest: manifest,
                         slackRecovery: slackRecovery)
        }
        let document = FittedContentStackView(views: [panel])
        document.orientation = .vertical
        document.alignment = .leading
        document.spacing = 0
        document.widthAnchor.constraint(equalToConstant: SetupWindowGeometry.windowWidth).isActive = true
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.documentView = document
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: SetupWindowGeometry.windowWidth, height: 460),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.contentView = scrollView
        Self.retainedWindows.append(window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        return panel
    }

    private func presentation(
        problems: [SetupWindowProblem] = [],
        connectionSentence: SetupWindowConnectionSentence = .waitingForFirstRequest
    ) -> SetupWindowPresentation {
        SetupWindowPresentation(
            problems: problems,
            connectionSentence: connectionSentence,
            baseDirectoryNotice: nil,
            slackToolbarHasFailureDot: false,
            previews: .init(
                general: .init(
                    terminal: .iterm,
                    destination: .newTab,
                    frontmostScreen: .newTerminalSession,
                    effectSentence: .general(
                        terminal: .iterm,
                        destination: .newTab,
                        frontmostScreen: .newTerminalSession
                    )
                ),
                github: .init(
                    terminal: .iterm,
                    rowNumbers: [1, 2, 3],
                    destination: .newTabPerRow,
                    effectSentence: .githubRowsOpenNewTabs(rowNumbers: [1, 2, 3])
                )
            )
        )
    }

    func testProblemBlocksFollowThePresentationModelOrder() throws {
        let problems = [
            SetupWindowProblem(
                severity: .warning,
                copy: .claudeInputRejected(.warpHelperUnavailable)
            ),
            SetupWindowProblem(severity: .error, copy: .slackThreadRequestFailed),
            SetupWindowProblem(severity: .error, copy: .manifestNotRegistered),
            SetupWindowProblem(severity: .warning, copy: .warpAccessibilityRequired),
        ]
        let panel = try makePanel(presentation: presentation(problems: problems))

        XCTAssertEqual(panel.problemBlockViews.map(\.problem), problems)
        let arrangedBlocks = panel.subviews
            .compactMap { $0 as? NSStackView }
            .flatMap(\.arrangedSubviews)
            .compactMap { $0 as? SetupWindowProblemBlockView }
        XCTAssertEqual(arrangedBlocks.map(\.problem), problems)
    }

    func testRepeatedOpeningReasonsKeepSeparateBlocksAndActionRoles() throws {
        let problems = [
            SetupWindowProblem(
                severity: .error,
                copy: .slackThreadRequestFailed,
                openingReasonOrder: 4
            ),
            SetupWindowProblem(
                severity: .error,
                copy: .slackThreadRequestFailed,
                openingReasonOrder: 1
            ),
        ]
        let panel = try makePanel(presentation: presentation(problems: problems),
                                  slackRecovery: [4: .workDirectory, 1: .instruction])

        XCTAssertEqual(panel.problemBlockViews.map(\.problem), problems)
        let roles = try panel.problemBlockViews.map { block in
            try XCTUnwrap(block.actionButtons.first?.identifier?.rawValue)
        }
        XCTAssertNotEqual(roles[0], roles[1])
        XCTAssertTrue(roles[0].hasSuffix("problem.slack-request.4"))
        XCTAssertTrue(roles[1].hasSuffix("problem.slack-request.1"))
    }

    func testProblemBlockHasTitleCauseActionAndActionDerivedRole() throws {
        let problem = SetupWindowProblem(severity: .error, copy: .manifestNotRegistered)
        let panel = try makePanel(presentation: presentation(problems: [problem]), manifest: .notRegistered)
        let block = try XCTUnwrap(panel.problemBlockViews.first)
        let button = try XCTUnwrap(block.actionButtons.first)

        XCTAssertEqual(block.titleLabel.stringValue, localized("app.setup.problem.manifest.title"))
        XCTAssertFalse(block.paragraphLabels.isEmpty)
        XCTAssertEqual(button.title, localized("app.setup.action.registerManifest"))
        XCTAssertEqual(NSStringFromSelector(try XCTUnwrap(button.action)), "registerManifest")
        XCTAssertEqual(
            button.identifier?.rawValue,
            setupWindowControlRole(try XCTUnwrap(button.action), "problem.manifest").rawValue
        )
        XCTAssertTrue(block.voiceOverLabelForTesting.contains(localized("app.setup.severity.error")))
    }

    func testExtensionWarningLaysOutWithOnePrimaryActionInAllLocales() throws {
        for tag in supportedLocales {
            AppLocalization.tagOverrideForTesting = tag
            let warning = SetupWindowProblem(severity: .warning, copy: .extensionOutdated)
            let panel = try makePanel(presentation: presentation(problems: [warning]))
            let block = try XCTUnwrap(panel.problemBlockViews.first)
            XCTAssertEqual(block.titleLabel.stringValue, localized("app.setup.problem.extensionOutdated.title"), tag)
            let paragraph = try XCTUnwrap(block.paragraphLabels.first)
            XCTAssertEqual(paragraph.stringValue, localized("app.setup.problem.extensionOutdated.cause"), tag)
            XCTAssertGreaterThanOrEqual(paragraph.bounds.height + 1, paragraph.intrinsicContentSize.height, tag)
            let button = try XCTUnwrap(block.actionButtons.first)
            XCTAssertEqual(block.actionButtons.filter { !$0.isHidden }.count, 1, tag)
            XCTAssertTrue(button.isPrimary, tag)
            XCTAssertEqual(button.title, localized("app.setup.action.openExtensionsPage"), tag)
            XCTAssertEqual(NSStringFromSelector(try XCTUnwrap(button.action)), "openExtensionsPage", tag)
            XCTAssertTrue(block.voiceOverLabelForTesting.contains(localized("app.setup.severity.warning")), tag)
        }
    }

    func testProblemSentencesUseLocalizedButtonLabels() throws {
        for tag in supportedLocales {
            AppLocalization.tagOverrideForTesting = tag
            let requestedAt = Date(timeIntervalSince1970: 100)
            let problem = SetupWindowProblem(severity: .error, copy: .cmuxNotInstalled(.stable))
            let panel = try makePanel(
                presentation: presentation(
                    problems: [problem],
                    connectionSentence: .requestRecorded(at: requestedAt)
                ),
                manifest: .registered
            )

            let block = try XCTUnwrap(panel.problemBlockViews.first)
            let terminalSettings = localized("app.setup.action.openTerminalSettings")
            XCTAssertEqual(
                block.paragraphLabels[0].stringValue,
                localized("app.setup.problem.cmux.notInstalled.cause", terminalSettings),
                tag
            )

        }
    }

    func testActionRolesStayStableAsBlockStateChanges() throws {
        let manifestStates: [(SetupWindowProblemCopy, SetupWindowManifestStatus)] = [
            (.manifestNotRegistered, .notRegistered),
            (.manifestWrongRelayPath, .wrongRelayPath),
            (.manifestWrongExtensionID, .wrongExtensionID),
        ]
        let manifestRoles = try manifestStates.map { state in
            try actionRoles(
                for: SetupWindowProblem(severity: .error, copy: state.0),
                manifest: state.1
            )
        }
        XCTAssertEqual(Set(manifestRoles.compactMap { $0["registerManifest"] }).count, 1)

        let deniedAutomation = try actionRoles(
            for: SetupWindowProblem(severity: .error, copy: .iTermAutomation(.denied))
        )
        let unknownAutomation = try actionRoles(
            for: SetupWindowProblem(severity: .warning, copy: .iTermAutomation(.unknown(1)))
        )
        XCTAssertEqual(deniedAutomation["openAutomationSettings"], unknownAutomation["openAutomationSettings"])

        let notDeterminedAutomation = try actionRoles(
            for: SetupWindowProblem(severity: .warning, copy: .iTermAutomation(.notDetermined))
        )
        let stoppedAutomation = try actionRoles(
            for: SetupWindowProblem(severity: .warning, copy: .iTermAutomation(.targetNotRunning))
        )
        XCTAssertEqual(notDeterminedAutomation["requestPermission"], stoppedAutomation["requestPermission"])

        let cmuxNotRunning = try actionRoles(
            for: SetupWindowProblem(severity: .warning, copy: .cmuxNotRunning(.stable))
        )
        let cmuxCheckFailed = try actionRoles(
            for: SetupWindowProblem(severity: .warning, copy: .cmuxCheckFailed(.stable, detail: "offline"))
        )
        XCTAssertEqual(cmuxNotRunning["refreshCmuxStatus"], cmuxCheckFailed["refreshCmuxStatus"])

        let unavailableZoxide = try actionRoles(
            for: SetupWindowProblem(severity: .warning, copy: .toolUnavailable(name: "zoxide"))
        )
        let criticalZoxide = try actionRoles(
            for: SetupWindowProblem(severity: .error, copy: .criticalToolUnavailable(name: "zoxide"))
        )
        XCTAssertEqual(unavailableZoxide["showZoxideInstallHelp"], criticalZoxide["showZoxideInstallHelp"])

        let claudeUnavailable = try actionRoles(
            for: SetupWindowProblem(severity: .warning, copy: .claudeUnavailable)
        )
        let claudeNotExecutable = try actionRoles(
            for: SetupWindowProblem(severity: .warning, copy: .claudeNotExecutable)
        )
        XCTAssertEqual(claudeUnavailable["showClaudeInstallHelp"], claudeNotExecutable["showClaudeInstallHelp"])
    }

    private func actionRoles(
        for problem: SetupWindowProblem,
        manifest: SetupWindowManifestStatus = .registered
    ) throws -> [String: String] {
        let panel = try makePanel(presentation: presentation(problems: [problem]), manifest: manifest)
        let block = try XCTUnwrap(panel.problemBlockViews.first)
        return try Dictionary(uniqueKeysWithValues: block.actionButtons.filter { !$0.isHidden }.map { button in
            let action = try XCTUnwrap(button.action)
            return (NSStringFromSelector(action), try XCTUnwrap(button.identifier?.rawValue))
        })
    }

    private func isDescendant(_ view: NSView, of ancestor: NSView) -> Bool {
        var current = view.superview
        while let candidate = current {
            if candidate === ancestor { return true }
            current = candidate.superview
        }
        return false
    }

    private func isAbove(_ upper: NSView, _ lower: NSView, in coordinateView: NSView) -> Bool {
        let upperFrame = upper.convert(upper.bounds, to: coordinateView)
        let lowerFrame = lower.convert(lower.bounds, to: coordinateView)
        return coordinateView.isFlipped
            ? upperFrame.maxY <= lowerFrame.minY
            : upperFrame.minY >= lowerFrame.maxY
    }

    func testPrimaryActionMovesBetweenGuideAndProblemOnRefresh() throws {
        let guideOnly = presentation()
        let panel = try makePanel(presentation: guideOnly)
        let guide = SetupPrimaryButton(title: "Guide", target: nil, action: nil)
        panel.guidePrimaryAction = guide
        XCTAssertTrue(guide.isPrimary)
        let error = SetupWindowProblem(severity: .error, copy: .iTermAutomation(.denied))
        let withError = presentation(problems: [error])
        panel.update(withError, manifest: .registered)
        XCTAssertFalse(guide.isPrimary)
        XCTAssertEqual(guide.keyEquivalent, "")
        let buttons = panel.problemBlockViews.flatMap(\.actionButtons)
        let primary = try XCTUnwrap(buttons.first(where: \.isPrimary))
        XCTAssertEqual(buttons.filter(\.isPrimary).count, 1)
        XCTAssertEqual(primary.keyEquivalent, "")
        panel.update(guideOnly, manifest: .registered)
        XCTAssertTrue(guide.isPrimary)
        XCTAssertEqual(guide.keyEquivalent, "\r")
        XCTAssertFalse(primary.isPrimary)
    }

    func testProblemPlacesOneActionBesideTextAndTwoBelow() throws {
        let denied = SetupWindowProblem(severity: .error, copy: .iTermAutomation(.denied))
        let cmux = SetupWindowProblem(severity: .error, copy: .cmuxAccessDenied(.stable))
        let panel = try makePanel(presentation: presentation(problems: [denied, cmux]))
        let single = panel.problemBlockViews[0]
        let button = try XCTUnwrap(single.actionButtons.first)
        let cause = single.paragraphLabels[0]
        let buttonFrame = button.convert(button.bounds, to: single)
        let causeFrame = cause.convert(cause.bounds, to: single)
        XCTAssertGreaterThanOrEqual(buttonFrame.minX, causeFrame.maxX)
        let multiple = panel.problemBlockViews[1]
        for action in multiple.actionButtons {
            XCTAssertTrue(isAbove(multiple.paragraphLabels[0], action, in: multiple))
        }
    }

    func testPanePrimaryActionYieldsAndNeverTakesReturn() throws {
        let idle = presentation()
        let panel = try makePanel(presentation: idle)
        let paneAction = SetupPrimaryButton(title: "Edit GitHub buttons", target: nil, action: nil)
        panel.panePrimaryAction = paneAction
        XCTAssertTrue(paneAction.isPrimary)
        XCTAssertEqual(paneAction.keyEquivalent, "")

        let guide = SetupPrimaryButton(title: "Guide", target: nil, action: nil)
        panel.guidePrimaryAction = guide
        XCTAssertFalse(paneAction.isPrimary)
        XCTAssertTrue(guide.isPrimary)

        panel.guidePrimaryAction = nil
        XCTAssertTrue(paneAction.isPrimary)
        panel.panePrimaryAction = nil
        XCTAssertFalse(paneAction.isPrimary)
    }

}
