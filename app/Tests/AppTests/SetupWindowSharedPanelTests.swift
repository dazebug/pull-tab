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
        extensionFolder: SetupWindowExtensionFolderStatus = .present,
        installStepsExpanded: Bool = false,
        installFeedback: String? = nil,
        slackRecovery: [Int: SetupWindowSlackRecovery] = [:]
    ) throws -> SetupWindowSharedPanel {
        let target = NSObject()
        let selectors = Dictionary(uniqueKeysWithValues: SetupWindowSharedPanelAction.allCases.map {
            ($0, NSSelectorFromString($0.rawValue))
        })
        let panel = SetupWindowSharedPanel(
            presentation: presentation,
            manifest: manifest,
            extensionFolder: extensionFolder,
            installStepsExpanded: installStepsExpanded,
            installFeedback: installFeedback,
            target: target,
            selectors: selectors
        )
        if !slackRecovery.isEmpty {
            panel.update(presentation, manifest: manifest, extensionFolder: extensionFolder,
                         installStepsExpanded: installStepsExpanded, installFeedback: installFeedback,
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
        showsFirstInstallChecklist: Bool = false,
        connectionSentence: SetupWindowConnectionSentence = .waitingForFirstRequest
    ) -> SetupWindowPresentation {
        SetupWindowPresentation(
            problems: problems,
            showsFirstInstallChecklist: showsFirstInstallChecklist,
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

    func testProblemAndChecklistSentencesUseLocalizedButtonLabels() throws {
        for tag in supportedLocales {
            AppLocalization.tagOverrideForTesting = tag
            let requestedAt = Date(timeIntervalSince1970: 100)
            let problem = SetupWindowProblem(severity: .error, copy: .cmuxNotInstalled(.stable))
            let panel = try makePanel(
                presentation: presentation(
                    problems: [problem],
                    showsFirstInstallChecklist: true,
                    connectionSentence: .requestRecorded(at: requestedAt)
                ),
                manifest: .registered,
                extensionFolder: .present
            )

            let block = try XCTUnwrap(panel.problemBlockViews.first)
            let terminalSettings = localized("app.setup.action.openTerminalSettings")
            XCTAssertEqual(
                block.paragraphLabels[0].stringValue,
                localized("app.setup.problem.cmux.notInstalled.cause", terminalSettings),
                tag
            )

            let checklist = try XCTUnwrap(panel.installChecklistView)
            let content = try XCTUnwrap(checklist.subviews.first as? NSStackView)
            let closeRow = try XCTUnwrap(content.arrangedSubviews.last as? NSStackView)
            let closeButton = try XCTUnwrap(checklist.closeGuideButton)
            XCTAssertEqual(
                closeRow.accessibilityLabel(),
                localized("app.setup.install.closeGuide.accessibilityLabel", closeButton.title),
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

    func testFirstInstallChecklistShowsMissingFolderAndUnregisteredHost() throws {
        let issue = SetupWindowProblem(severity: .error, copy: .manifestNotRegistered)
        let panel = try makePanel(
            presentation: presentation(problems: [issue], showsFirstInstallChecklist: true),
            manifest: .notRegistered,
            extensionFolder: .missing
        )
        let checklist = try XCTUnwrap(panel.installChecklistView)

        XCTAssertTrue(panel.problemBlockViews.isEmpty, "the checklist already presents this Native Host problem")
        XCTAssertEqual(checklist.steps.count, 3)
        XCTAssertEqual(checklist.steps[0].titleLabel.stringValue, localized("app.setup.install.nativeHost.title"))
        XCTAssertEqual(checklist.steps[0].actionButton?.title, localized("app.setup.action.registerManifest"))
        XCTAssertEqual(checklist.steps[1].titleLabel.stringValue, localized("app.setup.install.chrome.title"))
        XCTAssertEqual(checklist.steps[1].statusLabel.stringValue, localized("app.setup.install.chrome.folderMissing"))
        XCTAssertEqual(checklist.steps[1].actionButton?.title, localized("app.button.installInChrome"))
        XCTAssertEqual(checklist.steps[0].actionButton?.keyEquivalent, "\r")
        XCTAssertEqual(checklist.steps[1].actionButton?.keyEquivalent, "")
        XCTAssertEqual(checklist.steps[2].titleLabel.stringValue, localized("app.setup.install.github.pendingTitle"))
        XCTAssertFalse(checklist.steps[2].isComplete)
        XCTAssertTrue(checklist.closeGuideButton.isHidden)
    }

    func testFirstInstallChecklistMarksRegisteredNativeHostComplete() throws {
        let panel = try makePanel(
            presentation: presentation(showsFirstInstallChecklist: true),
            manifest: .registered
        )
        let checklist = try XCTUnwrap(panel.installChecklistView)

        XCTAssertTrue(checklist.steps[0].isComplete)
        XCTAssertEqual(
            checklist.steps[0].statusLabel.stringValue,
            localized("app.setup.install.nativeHost.complete")
        )
        XCTAssertTrue(try XCTUnwrap(checklist.steps[0].actionButton).isHidden)
    }

    func testChromeInstallActionCanRevealFourStepsAndFeedback() throws {
        let panel = try makePanel(
            presentation: presentation(showsFirstInstallChecklist: true),
            extensionFolder: .present
        )
        let checklist = try XCTUnwrap(panel.installChecklistView)

        XCTAssertTrue(checklist.guideStepsContainer.isHidden)
        XCTAssertTrue(checklist.feedbackLabel.isHidden)

        panel.showChromeInstallationSteps()

        XCTAssertFalse(checklist.guideStepsContainer.isHidden)
        XCTAssertEqual(checklist.guideStepLabels.count, 4)
        XCTAssertEqual(checklist.guideStepLabels.map(\.stringValue), [
            localized("app.setup.install.chrome.step.developerMode"),
            localized("app.setup.install.chrome.step.loadUnpacked"),
            localized("app.setup.install.chrome.step.filePicker"),
            localized("app.setup.install.chrome.step.keepMode"),
        ])
        XCTAssertFalse(checklist.feedbackLabel.isHidden)
        XCTAssertEqual(checklist.feedbackLabel.stringValue, localized("app.setup.install.chrome.feedback"))
    }

    func testExpandedChromeStepsAreNumberedInsideChromeStepBeforeGitHubStep() throws {
        let panel = try makePanel(
            presentation: presentation(showsFirstInstallChecklist: true),
            extensionFolder: .present
        )
        let checklist = try XCTUnwrap(panel.installChecklistView)
        checklist.showChromeInstallationSteps()
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(try XCTUnwrap(panel.window)))

        let chromeStep = checklist.steps[1]
        let githubStep = checklist.steps[2]
        XCTAssertEqual(checklist.guideStepLabels.count, 4)
        let numberLabels = checklist.guideStepsContainer.arrangedSubviews.compactMap {
            ($0 as? NSStackView)?.arrangedSubviews.first as? NSTextField
        }
        XCTAssertEqual(numberLabels.map(\.stringValue), ["1.", "2.", "3.", "4."])
        XCTAssertTrue(isDescendant(checklist.guideStepsContainer, of: chromeStep))
        for label in checklist.guideStepLabels {
            XCTAssertTrue(isDescendant(label, of: chromeStep))
            XCTAssertFalse(isDescendant(label, of: githubStep))
            XCTAssertTrue(isAbove(label, githubStep, in: checklist))
        }
        XCTAssertTrue(isAbove(checklist.feedbackLabel, checklist.guideStepLabels[0], in: checklist))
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
        let guideOnly = presentation(showsFirstInstallChecklist: true)
        let panel = try makePanel(presentation: guideOnly)
        let guide = try XCTUnwrap(panel.installChecklistView?.steps[1].actionButton)
        XCTAssertTrue(guide.isPrimary)
        let error = SetupWindowProblem(severity: .error, copy: .iTermAutomation(.denied))
        let withError = presentation(problems: [error], showsFirstInstallChecklist: true)
        panel.update(withError, manifest: .registered, extensionFolder: .present,
                     installStepsExpanded: false, installFeedback: nil)
        XCTAssertFalse(guide.isPrimary)
        XCTAssertEqual(guide.keyEquivalent, "")
        let buttons = panel.problemBlockViews.flatMap(\.actionButtons)
        let primary = try XCTUnwrap(buttons.first(where: \.isPrimary))
        XCTAssertEqual(buttons.filter(\.isPrimary).count, 1)
        XCTAssertEqual(primary.keyEquivalent, "")
        panel.update(guideOnly, manifest: .registered, extensionFolder: .present,
                     installStepsExpanded: false, installFeedback: nil)
        XCTAssertTrue(guide.isPrimary)
        XCTAssertEqual(guide.keyEquivalent, "\r")
        XCTAssertFalse(primary.isPrimary)
    }

    func testFinishedInstallStepHasLocalizedAccessibilityName() throws {
        let step = SetupWindowInstallStepView(
            number: 1, title: "Native Host", status: "Checks registration at launch.",
            isComplete: true, target: nil, selectors: [:]
        )
        let row = try XCTUnwrap(step.subviews.first as? NSStackView)
        let marker = try XCTUnwrap(row.arrangedSubviews.first as? NSTextField)
        XCTAssertEqual(marker.accessibilityLabel(), "Done")
        for (locale, done) in [("en", "Done"), ("ko", "완료"), ("ja", "完了"),
                               ("zh-Hans", "已完成"), ("zh-Hant", "已完成")] {
            AppLocalization.tagOverrideForTesting = locale
            step.update(title: "Native Host", status: "Registration is missing.", isComplete: false, isProblem: true)
            XCTAssertNotEqual(marker.accessibilityLabel(), done, locale)
            step.update(title: "Native Host", status: "Waiting.", isComplete: false, isProblem: false)
            XCTAssertEqual(marker.stringValue, "1", locale)
            XCTAssertNotEqual(marker.accessibilityLabel(), done, locale)
            step.update(title: "Native Host", status: "Checks registration at launch.", isComplete: true, isProblem: false)
            XCTAssertTrue(marker.isAccessibilityElement(), locale)
            XCTAssertEqual(marker.accessibilityLabel(), done, locale)
        }
    }

    func testInstallGuideHighlightsOnlyTheFirstVisibleStepAction() throws {
        let waiting = presentation(showsFirstInstallChecklist: true)
        let recorded = presentation(showsFirstInstallChecklist: true,
                                    connectionSentence: .requestRecorded(at: Date(timeIntervalSince1970: 100)))
        let panel = try makePanel(presentation: waiting, manifest: .notRegistered)
        let checklist = try XCTUnwrap(panel.installChecklistView)
        let registration = try XCTUnwrap(checklist.steps[0].actionButton)
        let chrome = try XCTUnwrap(checklist.steps[1].actionButton)
        let cases: [(String, SetupWindowPresentation, SetupWindowManifestStatus, SetupPrimaryButton?)] = [
            ("missing registration", waiting, .notRegistered, registration),
            ("waiting for a request", waiting, .registered, chrome),
            ("broken registration after a request", recorded, .wrongRelayPath, registration),
            ("complete", recorded, .registered, nil),
        ]

        for (name, state, manifest, expected) in cases {
            panel.update(state, manifest: manifest, extensionFolder: .present,
                         installStepsExpanded: false, installFeedback: nil)
            let buttons = checklist.steps.compactMap(\.actionButton)
            XCTAssertEqual(buttons.filter(\.isPrimary).count, expected == nil ? 0 : 1, name)
            for button in buttons {
                let isExpected = button === expected
                XCTAssertEqual(button.isPrimary, isExpected, name)
                XCTAssertEqual(button.keyEquivalent, isExpected ? "\r" : "", name)
                if isExpected { XCTAssertFalse(button.isHidden, name) }
            }
        }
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
        let idle = presentation(showsFirstInstallChecklist: false)
        let panel = try makePanel(presentation: idle)
        let paneAction = SetupPrimaryButton(title: "Edit GitHub buttons", target: nil, action: nil)
        panel.panePrimaryAction = paneAction
        XCTAssertTrue(paneAction.isPrimary)
        XCTAssertEqual(paneAction.keyEquivalent, "")

        let guide = presentation(showsFirstInstallChecklist: true)
        panel.update(guide, manifest: .registered, extensionFolder: .present,
                     installStepsExpanded: false, installFeedback: nil)
        XCTAssertFalse(paneAction.isPrimary)
        XCTAssertTrue(try XCTUnwrap(panel.installChecklistView?.steps[1].actionButton).isPrimary)

        panel.update(idle, manifest: .registered, extensionFolder: .present,
                     installStepsExpanded: false, installFeedback: nil)
        XCTAssertTrue(paneAction.isPrimary)
        panel.panePrimaryAction = nil
        XCTAssertFalse(paneAction.isPrimary)
    }

    func testChromeChecklistButtonIsThePrimaryReturnActionAndStepCopyWraps() throws {
        let panel = try makePanel(
            presentation: presentation(showsFirstInstallChecklist: true),
            manifest: .registered,
            extensionFolder: .present
        )
        let checklist = try XCTUnwrap(panel.installChecklistView)
        let chromeStep = checklist.steps[1]
        let button = try XCTUnwrap(chromeStep.actionButton)

        XCTAssertEqual(chromeStep.titleLabel.stringValue, localized("app.setup.install.chrome.title"))
        XCTAssertEqual(button.title, localized("app.button.installInChrome"))
        XCTAssertTrue(button.isPrimary)
        XCTAssertEqual(button.keyEquivalent, "\r")

        let status = checklist.steps[0].statusLabel
        status.stringValue = String(repeating: "Native Host points to another application. ", count: 8)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(try XCTUnwrap(panel.window)))
        XCTAssertGreaterThan(status.frame.height, status.font!.boundingRectForFont.height)
        XCTAssertTrue(status.cell?.wraps == true)
        XCTAssertTrue(status.maximumNumberOfLines == 0 || status.maximumNumberOfLines > 1)
    }

    func testReopenedGuideCanBeClosedWithoutChangingRequestEvidence() throws {
        let requestedAt = Date(timeIntervalSince1970: 100)
        let panel = try makePanel(
            presentation: presentation(
                showsFirstInstallChecklist: true,
                connectionSentence: .requestRecorded(at: requestedAt)
            )
        )
        let checklist = try XCTUnwrap(panel.installChecklistView)
        let closeButton = try XCTUnwrap(checklist.closeGuideButton)

        XCTAssertTrue(checklist.steps[2].isComplete)
        XCTAssertEqual(checklist.steps[2].titleLabel.stringValue, localized("app.setup.install.github.completeTitle"))
        XCTAssertEqual(checklist.steps[2].statusLabel.stringValue, localized("app.setup.install.github.complete"))
        XCTAssertEqual(closeButton.title, localized("app.setup.action.dismissSetupGuide"))
        XCTAssertEqual(panel.presentation.connectionSentence, .requestRecorded(at: requestedAt))
        XCTAssertEqual(NSStringFromSelector(try XCTUnwrap(closeButton.action)), "dismissSetupGuide")
    }
}
