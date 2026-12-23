import AppKit
import Core
import XCTest
@testable import App

final class SetupWindowControllerActionTests: XCTestCase {
    private var savedDefaults: [String: Any?] = [:]
    private var savedResources: String?
    private var savedTagOverride: String?
    private var savedInstallationProvider: (Terminal) -> Bool = { _ in false }
    private var savedCmuxStatusProvider: (CmuxChannel) -> CmuxSocketStatus = { _ in .notRunning }

    override func setUp() {
        super.setUp()
        let keys = ["setupGuideFinished", "setupGuideWithoutFolder", Settings.extensionVersionEvidenceKey, "terminal", "tabActivation", languagePreferenceKey, "baseDirectory", "lastRequestAt", "toolAvailability", "toolExecutables"]
        savedDefaults = Dictionary(uniqueKeysWithValues: keys.map { ($0, UserDefaults.standard.object(forKey: $0)) })
        savedResources = AppLocalization.resourcesPath
        savedTagOverride = AppLocalization.tagOverrideForTesting
        savedInstallationProvider = PermissionChecker.terminalInstallationStatusProvider
        savedCmuxStatusProvider = PermissionChecker.cmuxSocketStatusProvider
        AppLocalization.resourcesPath = SetupWindowLayoutTests.sourceResources
        AppLocalization.tagOverrideForTesting = "en"
        PermissionChecker.terminalInstallationStatusProvider = { _ in true }
        Settings.setupGuideFinished = true
        PermissionChecker.cmuxSocketStatusProvider = { _ in .denied }
    }

    override func tearDown() {
        for (key, value) in savedDefaults {
            UserDefaults.standard.set(value, forKey: key)
        }
        AppLocalization.resourcesPath = savedResources
        AppLocalization.tagOverrideForTesting = savedTagOverride
        PermissionChecker.terminalInstallationStatusProvider = savedInstallationProvider
        PermissionChecker.cmuxSocketStatusProvider = savedCmuxStatusProvider
        NotificationCenter.default.post(name: .terminalCheckoutLanguageChanged, object: nil)
        super.tearDown()
    }

    func testCmuxProblemButtonShowsEachOutcomeInItsBlock() throws {
        let effects = SetupWindowControllerEffectsStub()
        let controller = makeController(.cmux, effects: effects.dependencies)
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let block = try cmuxAccessDeniedBlock(in: controller)
        let button = try cmuxConfigButton(in: block)

        sendAction(button)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertFalse(block.actionFeedbackIsHiddenForTesting)
        XCTAssertEqual(block.actionFeedbackTextForTesting, localized("app.status.cmux.configUnavailable"))
        XCTAssertTrue(effects.openedURLs.isEmpty)
        XCTAssertEqual(effects.checkedPaths.count, 2)

        effects.clipboardWriteSucceeds = false
        sendAction(button)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertEqual(block.actionFeedbackTextForTesting, localized("app.status.cmux.configClipboardFailed"))
        XCTAssertEqual(effects.checkedPaths.count, 2)
        XCTAssertTrue(effects.openedURLs.isEmpty)

        effects.clipboardWriteSucceeds = true
        effects.configFileExists = true
        effects.workspaceOpenSucceeds = false
        sendAction(button)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertEqual(block.actionFeedbackTextForTesting, localized("app.status.cmux.configOpenFailed"))
        XCTAssertEqual(effects.openedURLs.count, 1)

        effects.configFileExists = false
        effects.configDirectoryExists = true
        effects.workspaceOpenSucceeds = true
        sendAction(button)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertEqual(block.actionFeedbackTextForTesting, localized("app.status.cmux.configDirectoryOpened"))
        XCTAssertEqual(effects.openedURLs.count, 2)
    }

    func testCmuxSocketDeniedTerminalTestResultFitsInEveryLocale() throws {
        for locale in ["en", "ko", "ja", "zh-Hans", "zh-Hant"] {
            AppLocalization.tagOverrideForTesting = locale
            let effects = SetupWindowControllerEffectsStub()
            let runnerReturned = expectation(description: "cmux test returned in \(locale)")
            effects.terminalRunner = { _, _, _ in
                defer { runnerReturned.fulfill() }
                throw TerminalError.cmuxSocketDenied
            }
            let controller = makeController(.cmux, effects: effects.dependencies)
            let window = try XCTUnwrap(controller.window)
            _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

            sendAction(controller.generalPaneForTesting.terminalTestButton)
            wait(for: [runnerReturned], timeout: 2)
            _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

            let text = localized("app.test.failed", localizedErrorMessage(TerminalError.cmuxSocketDenied))
            let label = try XCTUnwrap(controller.generalPaneForTesting.wrappingStatusLabelsForTesting
                .first { $0.stringValue == text }, locale)
            let reference = NSTextField(frame: label.bounds)
            reference.cell = try XCTUnwrap(label.cell?.copy() as? NSTextFieldCell)
            reference.maximumNumberOfLines = 0
            let required = try XCTUnwrap(SetupWindowTestSupport.wrappedTextHeight(reference), locale)
            XCTAssertGreaterThanOrEqual(label.frame.height + 0.75, required, locale)
        }
    }

    func testTerminalTestShowsGoingAwayWhenAdmissionIsClosed() throws {
        let drain = WorkDrain()
        drain.close {}
        let effects = SetupWindowControllerEffectsStub()
        effects.terminalRunner = { _, _, _ in XCTFail("A rejected test must not launch a terminal") }
        let controller = makeController(.wezterm, effects: effects.dependencies, workDrain: drain)
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let pane = controller.generalPaneForTesting
        sendAction(pane.terminalTestButton)
        XCTAssertTrue(pane.terminalTestResultTextForTesting.contains(localizedErrorMessage(TerminalError.goingAway)))
    }

    func testRejectedTerminalTestDoesNotSuppressAcceptedTestSuccess() throws {
        let drain = WorkDrain()
        let effects = SetupWindowControllerEffectsStub()
        let finish = DispatchSemaphore(value: 0)
        effects.terminalRunner = { _, _, _ in _ = finish.wait(timeout: .now() + 5) }
        let controller = makeController(.wezterm, effects: effects.dependencies, workDrain: drain)
        let window = try XCTUnwrap(controller.window)
        let pane = controller.generalPaneForTesting
        sendAction(pane.terminalTestButton)
        drain.close {}
        sendAction(pane.terminalTestButton)
        finish.signal()
        let success = localized("app.setup.general.terminalTest.success.tab")
        try pump(until: { pane.terminalTestResultTextForTesting == success }, in: window)
        XCTAssertEqual(pane.terminalTestResultTextForTesting, success)
    }

    func testTerminalTestResultStaysWithTestedTerminalWhenSelectionChangesAndOldRunFinishesLate() throws {
        let effects = SetupWindowControllerEffectsStub()
        let wezTermStarted = DispatchSemaphore(value: 0)
        let finishWezTerm = DispatchSemaphore(value: 0)
        let wezTermReturned = DispatchSemaphore(value: 0)
        let cmuxReturned = DispatchSemaphore(value: 0)
        effects.terminalRunner = { _, terminal, _ in
            if terminal == .wezterm {
                wezTermStarted.signal()
                _ = finishWezTerm.wait(timeout: .now() + 5)
                wezTermReturned.signal()
            } else if terminal == .cmux {
                cmuxReturned.signal()
            }
        }
        let controller = makeController(.wezterm, effects: effects.dependencies)
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let pane = controller.generalPaneForTesting

        sendAction(pane.terminalTestButton)
        XCTAssertEqual(wezTermStarted.wait(timeout: .now() + 2), .success)
        try selectTerminal(.cmux, in: pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertTrue(pane.terminalTestResultIsHiddenForTesting)

        sendAction(pane.terminalTestButton)
        XCTAssertEqual(cmuxReturned.wait(timeout: .now() + 2), .success)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertFalse(pane.terminalTestResultIsHiddenForTesting)
        XCTAssertEqual(
            pane.terminalTestResultTextForTesting,
            localized("app.setup.general.terminalTest.success.workspace")
        )

        finishWezTerm.signal()
        XCTAssertEqual(wezTermReturned.wait(timeout: .now() + 2), .success)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertEqual(
            pane.terminalTestResultTextForTesting,
            localized("app.setup.general.terminalTest.success.workspace")
        )

        try selectTerminal(.wezterm, in: pane)
        try selectTerminal(.cmux, in: pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertTrue(pane.terminalTestResultIsHiddenForTesting)
    }

    func testCmuxActionFeedbackUsesTheSelectedLanguageAfterRebuilding() throws {
        let effects = SetupWindowControllerEffectsStub()
        effects.configFileExists = true
        effects.workspaceOpenSucceeds = true
        let controller = makeController(.cmux, effects: effects.dependencies)
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let block = try cmuxAccessDeniedBlock(in: controller)

        sendAction(try cmuxConfigButton(in: block))
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertEqual(block.actionFeedbackTextForTesting, localized("app.status.cmux.configOpened"))
        XCTAssertEqual(effects.openedURLs.count, 1)

        AppLocalization.tagOverrideForTesting = "ko"
        controller.rebuildForLanguageChange()
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        let rebuiltBlock = try cmuxAccessDeniedBlock(in: controller)
        XCTAssertEqual(rebuiltBlock.actionFeedbackTextForTesting, localized("app.status.cmux.configOpened"))
        XCTAssertEqual(
            controller.generalPaneForTesting.cmuxFeedbackTextForTesting,
            localized("app.status.cmux.configOpened")
        )
    }

    func testSwitchingTerminalClearsCmuxFeedback() throws {
        let effects = SetupWindowControllerEffectsStub()
        effects.configFileExists = true
        effects.workspaceOpenSucceeds = true
        let controller = makeController(.cmux, effects: effects.dependencies)
        sendAction(try cmuxConfigButton(in: cmuxAccessDeniedBlock(in: controller)))
        let pane = controller.generalPaneForTesting
        XCTAssertFalse(pane.cmuxFeedbackIsHiddenForTesting)
        try selectTerminal(.cmuxNightly, in: pane)
        XCTAssertTrue(pane.cmuxFeedbackIsHiddenForTesting)
        try selectTerminal(.cmux, in: pane)
        XCTAssertTrue(pane.cmuxFeedbackIsHiddenForTesting)
    }

    private func makeController(
        _ terminal: Terminal,
        effects: SetupWindowControllerEffects,
        workDrain: WorkDrain = .app
    ) -> SetupWindowController {
        Settings.terminal = terminal
        Settings.lastRequestAt = nil
        Settings.baseDirectory = ""
        Settings.toolAvailability = nil
        Settings.toolExecutables = nil
        return SetupWindowTestSupport.onRoomyScreen(SetupWindowController(
            slackHotKey: StubSlackThreadHotKey(),
            loginItem: StubLoginItem(),
            manifestStatusProvider: { .registered },
            extensionFolderStatusProvider: { .present },
            effects: effects,
            workDrain: workDrain
        ))
    }

    func testSocketRecoveryRestartIsRefusedDuringDeliveryAndSaysSoInItsBlock() throws {
        let previousGate = LocaleRestartGate.admitRestart
        let previousSocket = PermissionChecker.appSocketStatusProvider
        var asked = 0
        LocaleRestartGate.admitRestart = { asked += 1; return false }
        PermissionChecker.appSocketStatusProvider = { .unavailable }
        defer {
            LocaleRestartGate.admitRestart = previousGate
            PermissionChecker.appSocketStatusProvider = previousSocket
        }
        let effects = SetupWindowControllerEffectsStub()
        let controller = makeController(.wezterm, effects: effects.dependencies)
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        sendAction(try firstVisibleButton(in: appSocketBlock(in: controller)))
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        XCTAssertEqual(asked, 1)
        XCTAssertEqual(effects.relaunchCount, 0)
        XCTAssertEqual(effects.terminateCount, 0)
        let block = try appSocketBlock(in: controller)
        XCTAssertFalse(block.actionFeedbackIsHiddenForTesting)
        XCTAssertEqual(block.actionFeedbackTextForTesting, localized("app.language.restartDeferred"))
    }

    func testBothRestartsRelaunchOnlyThroughTheGateAndAFailedRelaunchGivesTheAdmissionBack() throws {
        let previousGate = LocaleRestartGate.admitRestart
        let previousWithdraw = LocaleRestartGate.withdrawAdmission
        let previousSocket = PermissionChecker.appSocketStatusProvider
        var withdrawn = 0
        LocaleRestartGate.admitRestart = { true }
        LocaleRestartGate.withdrawAdmission = { withdrawn += 1 }
        PermissionChecker.appSocketStatusProvider = { .unavailable }
        defer {
            LocaleRestartGate.admitRestart = previousGate
            LocaleRestartGate.withdrawAdmission = previousWithdraw
            PermissionChecker.appSocketStatusProvider = previousSocket
        }
        let effects = SetupWindowControllerEffectsStub()
        let controller = makeController(.wezterm, effects: effects.dependencies)
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        sendAction(try firstVisibleButton(in: appSocketBlock(in: controller)))
        controller.perform(NSSelectorFromString("restartForLanguage"))
        XCTAssertEqual(effects.relaunchCount, 2)
        XCTAssertEqual(effects.terminateCount, 2)

        effects.relaunchError = CocoaError(.fileNoSuchFile)
        sendAction(try firstVisibleButton(in: appSocketBlock(in: controller)))
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertEqual(effects.terminateCount, 2)
        XCTAssertEqual(withdrawn, 1)
        XCTAssertEqual(try appSocketBlock(in: controller).actionFeedbackTextForTesting, localized("app.language.restartFailed"))
    }

    func testOnlyGuideFolderActionsAllowDirectoryCreation() throws {
        let restore = SetupWindowTestSupport.seedGuide(.folder)
        defer { restore() }
        let effects = SetupWindowControllerEffectsStub()
        let controller = guideController(effects)

        sendAction(try guideControl(.chooseFolder, in: controller))
        Settings.baseDirectory = FileManager.default.currentDirectoryPath
        controller.presentCurrentProblems(in: .general)
        sendAction(try guideControl(.changeFolder, in: controller))
        controller.presentCurrentProblems(in: .github)
        sendAction(controller.githubPane.chooseBaseDirectoryButton)
        controller.presentCurrentProblems(in: .slack)
        sendAction(controller.slackPane.chooseWorkDirectoryButton)

        XCTAssertEqual(effects.folderRequests.map(\.allowsCreation), [true, true, false, false])
        XCTAssertEqual(effects.folderRequests.map { $0.message != nil }, [true, true, false, false])
    }

    func testInstallRecoveryReopensBeforeChromeReportsItsResult() throws {
        enum Outcome: CaseIterable { case preparationFailed, hello, opened, failedThenRetried, closedSuccess, closedFailure }
        for outcome in Outcome.allCases {
            let restore = SetupWindowTestSupport.seedGuide(.folder)
            defer { restore() }
            Settings.setupGuideFinished = true
            if outcome == .hello {
                Settings.lastRequestAt = nil
                Settings.recordExtensionVersion("old", at: Date(timeIntervalSince1970: 1))
            } else {
                Settings.lastRequestAt = Date()
            }
            var folder = SetupWindowExtensionFolderStatus.missing
            let effects = SetupWindowControllerEffectsStub()
            effects.deferChromeCompletion = true
            effects.onInstall = { folder = .present }
            if outcome == .preparationFailed { effects.installError = CommandError.badRequest("test") }
            let controller = SetupWindowTestSupport.onRoomyScreen(SetupWindowController(
                slackHotKey: StubSlackThreadHotKey(), loginItem: StubLoginItem(),
                manifestStatusProvider: { .registered }, extensionFolderStatusProvider: { folder },
                effects: effects.dependencies
            ))
            let window = try XCTUnwrap(controller.window)
            let block = try XCTUnwrap(controller.sharedPanel.problemBlockViews.first {
                $0.problem.copy == .extensionFolderMissingAfterRequest
            })
            sendAction(try firstVisibleButton(in: block))
            XCTAssertEqual(effects.installCount, 1)
            if outcome == .preparationFailed {
                XCTAssertEqual(effects.warnings, [localized("app.alert.extensionFolderFailed")])
                XCTAssertEqual(folder, .missing)
                XCTAssertFalse(block.isHidden)
                XCTAssertTrue(controller.guidePane.isHidden)
                XCTAssertFalse(Settings.setupGuideWithoutFolder)
                XCTAssertNil(Settings.setupGuideReopenedAt)
                XCTAssertTrue(effects.openedInChrome.isEmpty)
                continue
            }

            XCTAssertEqual(folder, .present)
            XCTAssertFalse(controller.guidePane.isHidden)
            XCTAssertEqual(controller.guidePane.model?.expanded, .chrome)
            XCTAssertEqual(controller.guidePane.model?.chromeCard, .beforeOpening)
            XCTAssertTrue(Settings.setupGuideWithoutFolder)
            let reopenedAt = Settings.setupGuideReopenedAt
            XCTAssertNotNil(reopenedAt)
            XCTAssertEqual(effects.openedInChrome, ["chrome://extensions"])

            let complete = try XCTUnwrap(effects.pendingChromeCompletion)
            switch outcome {
            case .preparationFailed: break
            case .hello:
                Settings.recordExtensionVersion("test", at: Date().addingTimeInterval(1))
                controller.presentCurrentProblems(in: .general)
                XCTAssertEqual(controller.guidePane.model?.expanded, .github)
                complete(true)
                XCTAssertEqual(controller.guidePane.model?.expanded, .github)
            case .opened:
                XCTAssertTrue(effects.copiedPaths.isEmpty)
                complete(true)
                XCTAssertEqual(controller.guidePane.model?.chromeCard, .opened)
                XCTAssertTrue(effects.copiedPaths.isEmpty)
                sendAction(try guideControl(.copyGuideExtensionPath, in: controller))
                XCTAssertEqual(effects.copiedPaths, [Installer.extensionDirectory])
            case .failedThenRetried:
                complete(false)
                XCTAssertEqual(controller.guidePane.feedback, localized("app.setup.guide.chrome.openFailed"))
                XCTAssertEqual(controller.guidePane.model?.chromeCard, .beforeOpening)
                XCTAssertEqual(effects.beeps, 0)
                sendAction(try guideControl(.openChrome, in: controller))
                try XCTUnwrap(effects.pendingChromeCompletion)(true)
                XCTAssertEqual(controller.guidePane.model?.chromeCard, .opened)
            case .closedSuccess, .closedFailure:
                controller.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: window))
                let closedAt = Settings.setupGuideReopenedAt
                complete(outcome == .closedSuccess)
                XCTAssertEqual(effects.beeps, outcome == .closedSuccess ? 0 : 1)
                XCTAssertEqual(controller.guidePane.model?.chromeCard, .beforeOpening)
                XCTAssertEqual(Settings.setupGuideReopenedAt, closedAt)
                XCTAssertTrue(Settings.setupGuideWithoutFolder)
                continue
            }
            XCTAssertEqual(Settings.setupGuideReopenedAt, reopenedAt)
        }
    }

    func testGuideChromeFailureKeepsCardNormalUntilSuccessfulRetry() throws {
        let restore = SetupWindowTestSupport.seedGuide(.chrome)
        defer { restore() }
        let effects = SetupWindowControllerEffectsStub()
        effects.chromeOpens = false
        let controller = SetupWindowTestSupport.onRoomyScreen(SetupWindowController(
            slackHotKey: StubSlackThreadHotKey(), loginItem: StubLoginItem(),
            manifestStatusProvider: { .registered }, extensionFolderStatusProvider: { .present },
            effects: effects.dependencies
        ))
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        effects.deferChromeCompletion = true
        let open = try XCTUnwrap(controller.guidePane.primaryAction)
        XCTAssertTrue(NSApp.sendAction(NSSelectorFromString("openExtensionsPage"), to: controller, from: nil))
        sendAction(open)
        sendAction(open)
        XCTAssertEqual(effects.openedInChrome, ["chrome://extensions"])
        XCTAssertEqual(effects.installCount, 2)
        XCTAssertTrue(effects.copiedPaths.isEmpty)
        effects.deferChromeCompletion = false
        effects.pendingChromeCompletion?(false)
        XCTAssertEqual(controller.guidePane.model?.chromeCard, .beforeOpening)
        XCTAssertEqual(controller.guidePane.feedback, localized("app.setup.guide.chrome.openFailed"))
        XCTAssertEqual(window.level, .normal)
        effects.chromeOpens = true
        sendAction(try XCTUnwrap(controller.guidePane.primaryAction))
        XCTAssertEqual(controller.guidePane.model?.chromeCard, .opened)
        XCTAssertEqual(window.level, .floating)
        XCTAssertNil(controller.guidePane.feedback)
        let reopen = try XCTUnwrap(controller.guidePane.firstCardControl as? SetupButton)
        XCTAssertFalse(reopen is SetupPrimaryButton)
        XCTAssertEqual(reopen.keyEquivalent, "")
        effects.chromeOpens = false
        sendAction(reopen)
        XCTAssertEqual(controller.guidePane.model?.chromeCard, .opened)
        XCTAssertEqual(controller.guidePane.feedback, localized("app.setup.guide.chrome.openFailed"))
        XCTAssertEqual(window.level, .floating)
        Settings.recordExtensionVersion("test", at: Date())
        NotificationCenter.default.post(name: .terminalCheckoutRequestHandled, object: nil)
        XCTAssertEqual(controller.guidePane.model?.expanded, .github)
        XCTAssertEqual(window.level, .normal)
        XCTAssertEqual(effects.announcements.count, 1)
        XCTAssertTrue(effects.announcementApplications.first === NSApp)
        XCTAssertEqual(effects.beeps, 1)
        XCTAssertNil(controller.guidePane.feedback)
    }

    func testInstallerArgumentsRenderCandidateOnTheFirstDraw() throws {
        let restore = SetupWindowTestSupport.seedGuide(.folder)
        defer { restore() }
        let defaults = UserDefaults.standard
        let domain = UserDefaults.argumentDomain
        let saved = defaults.volatileDomain(forName: domain)
        defaults.removeVolatileDomain(forName: domain)
        defaults.setVolatileDomain([
            "setupFolderCandidate": "/launch-candidate", "setupFolderRepositoryCount": "3"
        ], forName: domain)
        defer {
            defaults.removeVolatileDomain(forName: domain)
            defaults.setVolatileDomain(saved, forName: domain)
        }
        let effects = SetupWindowControllerEffectsStub()
        let controller = SetupWindowController(
            slackHotKey: StubSlackThreadHotKey(), loginItem: StubLoginItem(),
            manifestStatusProvider: { .registered }, extensionFolderStatusProvider: { .present },
            effects: effects.dependencies, setupGuideCandidate: SetupGuidePresentation.Candidate.fromLaunchArguments(
                defaults.volatileDomain(forName: domain)
            )
        )
        XCTAssertEqual(controller.guidePane.model?.folderCard,
                       .candidate(.init(path: "/launch-candidate", repositoryCount: 3)))
        XCTAssertEqual(controller.guidePane.primaryAction?.title, localized("app.setup.guide.folder.use"))
        XCTAssertEqual(Settings.baseDirectory, "")
    }

    func testGuideSavesValidFoldersAndOpensChromeOnlyWhenItIsNext() throws {
        let restore = SetupWindowTestSupport.seedGuide(.folder)
        defer { restore() }
        AppLocalization.tagOverrideForTesting = "ko"
        let effects = SetupWindowControllerEffectsStub()
        Settings.recordExtensionVersion("test", at: Date())
        effects.folderChoice = FileManager.default.currentDirectoryPath
        let controller = guideController(effects)
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        sendAction(try guideControl(.chooseFolder, in: controller))
        XCTAssertEqual(Settings.baseDirectory, effects.folderChoice)
        XCTAssertEqual(controller.guidePane.model?.expanded, .github)
        XCTAssertTrue(effects.openedInChrome.isEmpty)

        Settings.baseDirectory = ""
        UserDefaults.standard.removeObject(forKey: Settings.extensionVersionEvidenceKey)
        controller.setupGuideCandidate = .init(path: "/한글 폴더", repositoryCount: 1)
        NotificationCenter.default.post(name: .terminalCheckoutToolsChecked, object: nil)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        sendAction(try XCTUnwrap(controller.guidePane.primaryAction))
        XCTAssertEqual(Settings.baseDirectory, "")
        XCTAssertEqual(controller.guidePane.model?.expanded, .folder)
        XCTAssertEqual(controller.guidePane.feedback,
                       localized("app.baseDir.notSaved", setupWindowBaseDirectoryReason(.invalidCharacters)))
        XCTAssertTrue(effects.warnings.isEmpty)
        XCTAssertTrue(effects.openedInChrome.isEmpty)
        controller.setupGuideCandidate = .init(path: "/missing-\(UUID())", repositoryCount: 2)
        NotificationCenter.default.post(name: .terminalCheckoutToolsChecked, object: nil)
        sendAction(try XCTUnwrap(controller.guidePane.primaryAction))
        XCTAssertEqual(Settings.baseDirectory, "")
        XCTAssertEqual(controller.guidePane.model?.folderCard, .picker)
        XCTAssertEqual(controller.guidePane.feedback, localized("app.baseDir.notSaved", localized("app.baseDir.reason.missing")))
        let directory = FileManager.default.currentDirectoryPath
        controller.setupGuideCandidate = .init(path: directory, repositoryCount: 1)
        NotificationCenter.default.post(name: .terminalCheckoutToolsChecked, object: nil)
        effects.chromeOpens = false
        sendAction(try XCTUnwrap(controller.guidePane.primaryAction))
        XCTAssertEqual(controller.guidePane.feedback, localized("app.setup.guide.chrome.openFailed"))
        XCTAssertEqual(effects.beeps, 0)
        XCTAssertEqual(Settings.baseDirectory, directory)
        XCTAssertTrue(effects.copiedPaths.isEmpty)
        XCTAssertEqual(effects.openedInChrome, ["chrome://extensions"])
        XCTAssertEqual(controller.guidePane.model?.expanded, .chrome)
    }

    func testGuideChangeActionsKeepTheCurrentCardAndPickerCancellationIsInert() throws {
        let restore = SetupWindowTestSupport.seedGuide(.chrome)
        defer { restore() }
        PermissionChecker.terminalInstallationStatusProvider = { $0 == .iterm || $0 == .wezterm }
        let effects = SetupWindowControllerEffectsStub()
        let controller = guideController(effects)
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let changeTerminal = try guideControl(.changeTerminal, in: controller)
        let changeFolder = try guideControl(.changeFolder, in: controller)
        let change = localized("app.button.change")
        XCTAssertEqual(changeTerminal.accessibilityLabel(), "\(change), \(localized("app.setup.general.terminal.title"))")
        XCTAssertEqual(changeFolder.accessibilityLabel(), "\(change), \(localized("app.setup.github.baseDirectory.title"))")
        sendAction(changeTerminal)
        let menu = try XCTUnwrap(effects.terminalMenu)
        XCTAssertEqual(menu.items.map(\.title), controller.generalPane.terminalPopup.itemArray.map(\.title))
        XCTAssertEqual(menu.items.filter(\.isEnabled).count, 2)
        XCTAssertEqual(menu.items.first(where: { $0.state == .on })?.representedObject as? String, Terminal.iterm.rawValue)
        let wezterm = try XCTUnwrap(menu.items.first { $0.representedObject as? String == Terminal.wezterm.rawValue })
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(wezterm.action), to: wezterm.target, from: wezterm))
        XCTAssertEqual(Settings.terminal, .wezterm)
        XCTAssertEqual(controller.guidePane.model?.expanded, .chrome)

        let folder = Settings.baseDirectory
        sendAction(try guideControl(.changeFolder, in: controller))
        XCTAssertEqual(Settings.baseDirectory, folder)
        XCTAssertEqual(effects.folderRequests.count, 1)
        XCTAssertTrue(effects.openedInChrome.isEmpty)
        XCTAssertEqual(controller.guidePane.model?.expanded, .chrome)
    }

    func testRejectedFolderChangeWarnsWithoutLeavingCardFeedback() throws {
        let restore = SetupWindowTestSupport.seedGuide(.chrome)
        defer { restore() }
        let effects = SetupWindowControllerEffectsStub()
        effects.folderChoice = "/한글 폴더"
        let controller = guideController(effects)
        let stored = Settings.baseDirectory
        sendAction(try guideControl(.changeFolder, in: controller))
        XCTAssertEqual(effects.warnings, [localized("app.setup.github.baseDirectory.title")])
        XCTAssertEqual(effects.warningMessages, [
            localized("app.baseDir.notSaved", setupWindowBaseDirectoryReason(.invalidCharacters))
        ])
        XCTAssertEqual(Settings.baseDirectory, stored)
        XCTAssertNil(controller.guidePane.feedback)
        Settings.baseDirectory = ""
        NotificationCenter.default.post(name: .terminalCheckoutToolsChecked, object: nil)
        XCTAssertEqual(controller.guidePane.model?.expanded, .folder)
        XCTAssertNil(controller.guidePane.feedback)
    }

    func testChromePreparationAndOpenFailuresUseTheVisibleErrorSurface() throws {
        let restore = SetupWindowTestSupport.seedGuide(.chrome)
        defer { restore() }
        Settings.setupGuideFinished = true
        Settings.lastRequestAt = Date()
        let effects = SetupWindowControllerEffectsStub()
        effects.chromeOpens = false
        let controller = SetupWindowController(
            slackHotKey: StubSlackThreadHotKey(), loginItem: StubLoginItem(),
            manifestStatusProvider: { .registered }, extensionFolderStatusProvider: { .missing },
            effects: effects.dependencies
        )
        effects.clipboardWriteSucceeds = false

        Settings.setupGuideFinished = false
        controller.presentCurrentProblems(in: .general)
        sendAction(try guideControl(.openChrome, in: controller))
        XCTAssertEqual(effects.beeps, 0)
        XCTAssertEqual(controller.guidePane.feedback, localized("app.setup.guide.chrome.openFailed"))
        XCTAssertEqual(controller.guidePane.model?.chromeCard, .beforeOpening)
        XCTAssertEqual(effects.openedInChrome, ["chrome://extensions"])
        XCTAssertTrue(effects.copiedPaths.isEmpty)

        effects.clipboardWriteSucceeds = true
        let outdatedAction = NSSelectorFromString(SetupWindowSharedPanelAction.openExtensionsPage.rawValue)
        XCTAssertTrue(NSApp.sendAction(outdatedAction, to: controller, from: nil))
        XCTAssertEqual(effects.beeps, 1)
        controller.presentCurrentProblems(in: .github)
        sendAction(controller.githubPane.optionsButton)
        XCTAssertEqual(effects.beeps, 2)
        XCTAssertEqual(effects.openedInChrome,
                       ["chrome://extensions", "chrome://extensions", Installer.optionsPageURL])

        Settings.setupGuideFinished = false
        Settings.recordExtensionVersion("test", at: Date())
        controller.presentCurrentProblems(in: .general)
        sendAction(try guideControl(.openGitHub, in: controller))
        XCTAssertEqual(controller.guidePane.feedback, localized("app.setup.guide.chrome.openFailed"))
        XCTAssertEqual(effects.beeps, 2)

        effects.deferChromeCompletion = true
        for (action, otherPane) in [(SetupGuideAction.openChrome, SetupWindowPane.github), (.openGitHub, .slack)] {
            if action == .openChrome {
                UserDefaults.standard.removeObject(forKey: Settings.extensionVersionEvidenceKey)
            } else {
                Settings.recordExtensionVersion("test", at: Date())
            }
            controller.presentCurrentProblems(in: .general)
            let previousBeeps = effects.beeps
            sendAction(try guideControl(action, in: controller))
            controller.presentCurrentProblems(in: otherPane)
            try XCTUnwrap(effects.pendingChromeCompletion)(false)
            XCTAssertEqual(effects.beeps - previousBeeps, 1, "\(action) failure with hidden guide")
            controller.presentCurrentProblems(in: .general)
            XCTAssertEqual(controller.guidePane.feedback, localized("app.setup.guide.chrome.openFailed"))
        }
        let previousBeeps = effects.beeps
        sendAction(try guideControl(.openGitHub, in: controller))
        controller.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: controller.window))
        try XCTUnwrap(effects.pendingChromeCompletion)(false)
        XCTAssertEqual(effects.beeps - previousBeeps, 1, "GitHub failure after window closes")
    }

    func testSkippingFolderPreservesSettingsAndOpensChromeOnlyWhenNeeded() throws {
        for connected in [false, true] {
            let restore = SetupWindowTestSupport.seedGuide(.folder)
            defer { restore() }
            let path = "/missing-\(UUID())"
            Settings.baseDirectory = path
            if connected { Settings.recordExtensionVersion("test", at: Date()) }
            let effects = SetupWindowControllerEffectsStub()
            let controller = guideController(effects)
            sendAction(try guideControl(.skipFolder, in: controller))
            XCTAssertTrue(Settings.setupGuideWithoutFolder)
            XCTAssertEqual(Settings.baseDirectory, path)
            XCTAssertEqual(effects.openedInChrome, connected ? [] : ["chrome://extensions"])
            XCTAssertEqual(controller.guidePane.model?.states[1], .complete(.noFolder))
            sendAction(try guideControl(.dismiss, in: controller))
            XCTAssertTrue(Settings.setupGuideWithoutFolder)
            sendAction(controller.generalPane.guideButton)
            XCTAssertFalse(Settings.setupGuideWithoutFolder)
            XCTAssertEqual(controller.guidePane.model?.expanded, .folder)
            Settings.setupGuideWithoutFolder = true
            controller.presentCurrentProblems(in: .github)
            controller.githubPane.baseDirectoryField.stringValue = FileManager.default.currentDirectoryPath
            XCTAssertTrue(NSApp.sendAction(NSSelectorFromString("baseDirectoryEdited"), to: controller, from: nil))
            XCTAssertTrue(Settings.setupGuideWithoutFolder)
            controller.presentCurrentProblems(in: .general)
            effects.folderChoice = FileManager.default.currentDirectoryPath
            sendAction(try guideControl(.changeFolder, in: controller))
            XCTAssertFalse(Settings.setupGuideWithoutFolder)
        }
    }

    func testGuideRestoresWindowLevelAndStaysSilentAfterClose() throws {
        let restore = SetupWindowTestSupport.seedGuide(.chrome)
        defer { restore() }
        Settings.lastRequestAt = nil
        let effects = SetupWindowControllerEffectsStub()
        let controller = guideController(effects)
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        sendAction(try guideControl(.openChrome, in: controller))
        XCTAssertEqual(window.level, .floating)
        controller.presentCurrentProblems(in: .github)
        XCTAssertEqual(window.level, .normal)
        XCTAssertTrue(controller.guidePane.isHidden)
        controller.presentCurrentProblems(in: .general)
        XCTAssertEqual(window.level, .floating)

        controller.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: window))
        XCTAssertEqual(window.level, .normal)
        XCTAssertFalse(Settings.setupGuideFinished)
        controller.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification, object: window))
        XCTAssertEqual(controller.guidePane.model?.chromeCard, .opened)
        sendAction(try guideControl(.dismiss, in: controller))
        XCTAssertTrue(Settings.setupGuideFinished)
        XCTAssertTrue(controller.guidePane.isHidden)
        XCTAssertEqual(window.level, .normal)
        XCTAssertFalse(controller.generalPane.guideButton.isHidden)
        sendAction(controller.generalPane.guideButton)
        XCTAssertEqual(controller.guidePane.model?.expanded, .chrome)
        XCTAssertEqual(controller.guidePane.model?.chromeCard, .beforeOpening)

        controller.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: window))
        Settings.setupGuideFinished = false
        Settings.recordExtensionVersion("test", at: Date())
        NotificationCenter.default.post(name: .terminalCheckoutRequestHandled, object: nil)
        XCTAssertEqual(controller.guidePane.model?.expanded, .github)
        XCTAssertTrue(effects.announcements.isEmpty)
    }

    func testGuideLanguageRebuildPreservesOpenedChromeAndKeyboardFocus() throws {
        let restore = SetupWindowTestSupport.seedGuide(.chrome)
        defer { restore() }
        let effects = SetupWindowControllerEffectsStub()
        let controller = guideController(effects)
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertTrue(effects.announcements.isEmpty)
        sendAction(try guideControl(.openChrome, in: controller))
        sendAction(try guideControl(.copyGuideExtensionPath, in: controller))
        Settings.language = "en"
        let popup = controller.guidePane.languagePopup
        XCTAssertTrue(window.makeFirstResponder(popup))
        popup.selectItem(at: try XCTUnwrap(popup.itemArray.firstIndex { $0.representedObject as? String == "ja" }))
        sendAction(popup)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertEqual(Settings.language, "ja")
        XCTAssertEqual(controller.guidePane.model?.expanded, .chrome)
        XCTAssertEqual(controller.guidePane.model?.chromeCard, .opened)
        XCTAssertTrue(window.firstResponder === controller.guidePane.languagePopup)
        XCTAssertEqual(effects.copiedPaths, [Installer.extensionDirectory])
        XCTAssertTrue(effects.announcements.isEmpty)
    }

    func testGuideSuccessAndExtensionPreparationFailureHaveDistinctEffects() throws {
        let restore = SetupWindowTestSupport.seedGuide(.chrome)
        defer { restore() }
        let effects = SetupWindowControllerEffectsStub()
        effects.installError = CommandError.badRequest("test preparation failure")
        let controller = guideController(effects)
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        sendAction(try guideControl(.openChrome, in: controller))
        XCTAssertEqual(effects.warnings, [localized("app.alert.extensionFolderFailed")])
        XCTAssertTrue(effects.openedInChrome.isEmpty)
        XCTAssertEqual(controller.guidePane.model?.chromeCard, .beforeOpening)
        XCTAssertEqual(window.level, .normal)

        Settings.recordExtensionVersion("test", at: Date())
        NotificationCenter.default.post(name: .terminalCheckoutRequestHandled, object: nil)
        sendAction(try guideControl(.openGitHub, in: controller))
        XCTAssertEqual(effects.openedInChrome, ["https://github.com/"])
        try XCTUnwrap(Settings.prepareSetupGuideCommandSuccess(
            arrivedAt: Date(), baseDirectory: Settings.baseDirectory
        ))()
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertTrue(controller.guidePane.isHidden)
        XCTAssertFalse(controller.generalPane.isHidden)
    }

    func testGuideCopiesOnlyOnRequestAndResetsAfterContact() throws {
        let restore = SetupWindowTestSupport.seedGuide(.chrome)
        defer { restore() }
        let effects = SetupWindowControllerEffectsStub()
        let controller = guideController(effects)
        sendAction(try guideControl(.openChrome, in: controller))
        sendAction(try guideControl(.openChrome, in: controller))
        XCTAssertTrue(effects.copiedPaths.isEmpty)
        XCTAssertNil(controller.guidePane.primaryAction)

        func fallback() throws -> NSButton {
            try XCTUnwrap(guideControl(.copyGuideExtensionPath, in: controller) as? NSButton)
        }
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let reopen = try guideControl(.openChrome, in: controller)
        let link = try fallback()
        let close = try guideControl(.dismiss, in: controller)
        XCTAssertEqual(link.keyEquivalent, "")
        var visited: Set<NSView> = [reopen]
        var current = reopen.nextKeyView
        var guideActions: [NSView] = []
        while let view = current, visited.insert(view).inserted {
            if view === link || view === close { guideActions.append(view) }
            current = view.nextKeyView
        }
        XCTAssertEqual(guideActions, [link, close])
        func showsPicker() -> Bool {
            func containsPicker(_ view: NSView) -> Bool {
                (view as? NSTextField)?.stringValue == localized("app.setup.install.chrome.step.filePicker")
                    || view.subviews.contains(where: containsPicker)
            }
            return containsPicker(controller.guidePane)
        }
        effects.installError = CommandError.badRequest("test preparation failure")
        sendAction(try fallback())
        XCTAssertTrue(effects.copiedPaths.isEmpty)
        XCTAssertFalse(showsPicker())
        effects.installError = nil
        effects.clipboardWriteSucceeds = false
        sendAction(try fallback())
        XCTAssertEqual(effects.beeps, 1)
        XCTAssertFalse(showsPicker())
        effects.clipboardWriteSucceeds = true
        sendAction(try fallback())
        XCTAssertTrue(showsPicker())
        controller.presentCurrentProblems(in: .general)
        XCTAssertTrue(showsPicker())
        sendAction(try fallback())
        XCTAssertTrue(showsPicker())
        XCTAssertEqual(effects.copiedPaths, Array(repeating: Installer.extensionDirectory, count: 3))
        Settings.recordExtensionVersion("test", at: Date())
        NotificationCenter.default.post(name: .terminalCheckoutRequestHandled, object: nil)
        XCTAssertEqual(controller.guidePane.model?.expanded, .github)
        UserDefaults.standard.removeObject(forKey: Settings.extensionVersionEvidenceKey)
        NotificationCenter.default.post(name: .terminalCheckoutRequestHandled, object: nil)
        XCTAssertFalse(showsPicker())
        sendAction(try fallback())
        sendAction(try guideControl(.dismiss, in: controller))
        XCTAssertTrue(controller.guidePane.isHidden)
        XCTAssertTrue(NSApp.sendAction(NSSelectorFromString("reshowInstall"), to: controller, from: nil))
        sendAction(try guideControl(.openChrome, in: controller))
        XCTAssertFalse(showsPicker())
    }

    func testGuideDragCardProducesOneCopyOnlyFolderURLAndAccessibleName() throws {
        let card = SetupGuideDragCard(prepare: { true })
        let item = try XCTUnwrap(card.dragPayload())
        XCTAssertEqual(item.types, [.fileURL])
        XCTAssertEqual(item.string(forType: .fileURL),
                       URL(fileURLWithPath: Installer.extensionDirectory, isDirectory: true).absoluteString)
        XCTAssertEqual(SetupGuideDragCard.operations(in: .outsideApplication), .copy)
        XCTAssertEqual(SetupGuideDragCard.operations(in: .withinApplication), [])
        XCTAssertTrue(card.isAccessibilityElement())
        XCTAssertEqual(card.accessibilityChildren()?.count, 0)
        XCTAssertEqual(card.accessibilityValue() as? String, localized("app.setup.guide.chrome.dragName"))
        XCTAssertNil(card.accessibilityLabel())
        XCTAssertTrue(card.acceptsFirstMouse(for: nil))
        func assertStationary(_ view: NSView) {
            XCTAssertFalse(view.mouseDownCanMoveWindow, String(describing: type(of: view)))
            view.subviews.forEach(assertStationary)
        }
        assertStationary(card)
        XCTAssertEqual(card.accessibilityHelp(), localized("app.setup.guide.chrome.dragHelp"))
        XCTAssertFalse(card.acceptsFirstResponder)
        XCTAssertNil(SetupGuideDragCard(prepare: { false }).dragPayload())
    }

    func testGuideDragItemUsesAnImageMatchingCardSize() throws {
        let restore = SetupWindowTestSupport.seedGuide(.chrome)
        defer { restore() }
        let effects = SetupWindowControllerEffectsStub()
        let controller = guideController(effects)
        sendAction(try guideControl(.openChrome, in: controller))
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(try XCTUnwrap(controller.window)))
        let card = try XCTUnwrap(controller.guidePane.firstDescendant(
            withRole: NSUserInterfaceItemIdentifier("guide.chrome.dragCard")
        ) as? SetupGuideDragCard)
        let item = try XCTUnwrap(card.makeDraggingItem())
        let image = try XCTUnwrap(item.imageComponents?.first?.contents as? NSImage)
        XCTAssertGreaterThan(card.bounds.width, 0)
        XCTAssertEqual(image.size, card.bounds.size)
    }

    func testGuideDragAttemptsPreparationOncePerMouseDown() throws {
        var attempts = 0
        let card = SetupGuideDragCard {
            attempts += 1
            return false
        }
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: [],
                                           timestamp: 0, windowNumber: 0, context: nil,
                                           eventNumber: 0, clickCount: 1, pressure: 1))
        }
        for expected in 1...2 {
            card.mouseDown(with: try event(.leftMouseDown))
            card.mouseDragged(with: try event(.leftMouseDragged))
            card.mouseDragged(with: try event(.leftMouseDragged))
            XCTAssertEqual(attempts, expected)
        }
    }

    func testGuideDragRepreparesMissingFolderAndAbortsOnPreparationFailure() throws {
        let restore = SetupWindowTestSupport.seedGuide(.chrome)
        defer { restore() }
        let effects = SetupWindowControllerEffectsStub()
        var folder = SetupWindowExtensionFolderStatus.present
        let controller = SetupWindowTestSupport.onRoomyScreen(SetupWindowController(
            slackHotKey: StubSlackThreadHotKey(), loginItem: StubLoginItem(),
            manifestStatusProvider: { .registered }, extensionFolderStatusProvider: { folder },
            effects: effects.dependencies
        ))
        sendAction(try guideControl(.openChrome, in: controller))
        let card = try XCTUnwrap(controller.guidePane.firstDescendant(
            withRole: NSUserInterfaceItemIdentifier("guide.chrome.dragCard")
        ) as? SetupGuideDragCard)
        XCTAssertNotNil(card.dragPayload())
        XCTAssertEqual(effects.installCount, 1)
        folder = .missing
        effects.onInstall = { folder = .present }
        XCTAssertNotNil(card.dragPayload())
        XCTAssertEqual(effects.installCount, 2)
        folder = .missing
        effects.installError = CommandError.badRequest("test preparation failure")
        XCTAssertNil(card.dragPayload())
        XCTAssertEqual(effects.warnings, [localized("app.alert.extensionFolderFailed")])
        XCTAssertTrue(effects.copiedPaths.isEmpty)
    }

    func testGuideRepositoryAnswerUpdatesOnlyTheButton() throws {
        let restore = SetupWindowTestSupport.seedGuide(.github)
        defer { restore() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let clone = root.appendingPathComponent("pull-tab/.git")
        let other = root.appendingPathComponent("other")
        try FileManager.default.createDirectory(at: clone, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        Settings.baseDirectory = root.path
        let effects = SetupWindowControllerEffectsStub()
        var statusReads = 0
        let controller = guideController(effects, extensionStatus: { statusReads += 1; return .present })
        func press(_ title: String, url: String) throws {
            let button = try XCTUnwrap(controller.guidePane.primaryAction)
            XCTAssertEqual(button.title, title)
            sendAction(button)
            XCTAssertEqual(effects.openedInChrome.last, url)
        }
        let genericTitle = localized("app.setup.guide.github.open")
        try press(genericTitle, url: "https://github.com/")
        controller.presentCurrentProblems(in: .github)
        controller.presentCurrentProblems(in: .general)
        controller.refreshForTesting()
        XCTAssertEqual(effects.backgroundFolderChecks.map(\.path), [clone.path])

        let first = try XCTUnwrap(effects.backgroundFolderChecks.first)
        let button = try XCTUnwrap(controller.guidePane.primaryAction)
        let readsBeforeAnswer = statusReads
        first.complete(true)
        XCTAssertTrue(controller.guidePane.primaryAction === button)
        XCTAssertEqual(statusReads, readsBeforeAnswer)
        XCTAssertEqual(effects.backgroundFolderChecks.count, 1)
        try press(localized("app.setup.guide.github.openRepository", "dazebug/pull-tab"),
                  url: "https://github.com/dazebug/pull-tab")

        controller.refreshForTesting()
        XCTAssertEqual(effects.backgroundFolderChecks.count, 2)
        XCTAssertEqual(controller.guidePane.primaryAction?.title, genericTitle)
        effects.backgroundFolderChecks[1].complete(false)
        XCTAssertEqual(controller.guidePane.primaryAction?.title, genericTitle)

        controller.refreshForTesting()
        let pending = try XCTUnwrap(effects.backgroundFolderChecks.last)
        effects.folderChoice = other.path
        sendAction(try guideControl(.changeFolder, in: controller))
        XCTAssertEqual(controller.guidePane.primaryAction?.title, genericTitle)
        pending.complete(true)
        try press(genericTitle, url: "https://github.com/")
        XCTAssertEqual(effects.backgroundFolderChecks.map(\.path), [
            clone.path, clone.path, clone.path, other.appendingPathComponent("pull-tab/.git").path,
        ])
        Settings.baseDirectory = ""
        controller.presentCurrentProblems(in: .general)
        sendAction(try guideControl(.skipFolder, in: controller))
        XCTAssertEqual(effects.backgroundFolderChecks.count, 4)
        XCTAssertEqual(controller.guidePane.primaryAction?.title, genericTitle)
    }

    func testGuideChecksOnlyAtStepFourAndDiscardsPendingAnswerOnClose() throws {
        for step in [SetupGuideStep.terminal, .chrome] {
            let restore = SetupWindowTestSupport.seedGuide(step)
            defer { restore() }
            Settings.baseDirectory = FileManager.default.currentDirectoryPath
            let effects = SetupWindowControllerEffectsStub()
            let controller = guideController(effects)
            XCTAssertEqual(controller.guidePane.model?.expanded, step)
            XCTAssertTrue(effects.backgroundFolderChecks.isEmpty)
        }
        let restore = SetupWindowTestSupport.seedGuide(.folder)
        defer { restore() }
        Settings.recordExtensionVersion("test", at: Date())
        let effects = SetupWindowControllerEffectsStub()
        effects.folderChoice = FileManager.default.currentDirectoryPath
        let controller = guideController(effects)
        XCTAssertEqual(controller.guidePane.model?.expanded, .folder)
        XCTAssertTrue(effects.backgroundFolderChecks.isEmpty)
        sendAction(try guideControl(.chooseFolder, in: controller))
        XCTAssertEqual(controller.guidePane.model?.expanded, .github)
        XCTAssertEqual(effects.backgroundFolderChecks.count, 1)

        let window = try XCTUnwrap(controller.window)
        controller.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: window))
        Settings.recordExtensionVersion("test", at: Date())
        controller.refreshForTesting()
        try XCTUnwrap(effects.backgroundFolderChecks.first).complete(true)
        XCTAssertEqual(effects.backgroundFolderChecks.count, 1)
        XCTAssertEqual(controller.guidePane.opensOwnRepository, false)
        controller.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification, object: window))
        XCTAssertFalse(controller.guidePane.opensOwnRepository)
        XCTAssertEqual(effects.backgroundFolderChecks.count, 2)
    }

    func testBackgroundFolderCheckAnswersAsynchronouslyOnMain() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent(".git")
        try Data().write(to: file)
        for (path, expected) in [
            (directory.path, true), (file.path, false), (directory.appendingPathComponent("missing").path, false),
        ] {
            let reply = expectation(description: path)
            var returned = false
            SetupWindowControllerEffects.live.directoryExistsInBackground(path) { exists in
                XCTAssertTrue(Thread.isMainThread)
                XCTAssertTrue(returned)
                XCTAssertEqual(exists, expected)
                reply.fulfill()
            }
            returned = true
            wait(for: [reply], timeout: 5)
        }
    }

    private func guideController(
        _ effects: SetupWindowControllerEffectsStub,
        extensionStatus: @escaping () -> SetupWindowExtensionFolderStatus = { .present }
    ) -> SetupWindowController {
        SetupWindowTestSupport.onRoomyScreen(SetupWindowController(
            slackHotKey: StubSlackThreadHotKey(), loginItem: StubLoginItem(),
            manifestStatusProvider: { .registered }, extensionFolderStatusProvider: extensionStatus,
            effects: effects.dependencies
        ))
    }

    private func guideControl(_ action: SetupGuideAction, in controller: SetupWindowController) throws -> NSControl {
        let role = setupWindowControlRole(try XCTUnwrap(controller.guideSelectors[action]))
        return try XCTUnwrap(controller.guidePane.firstDescendant(withRole: role) as? NSControl)
    }

    func testRexSharedActionsOpenOnlyOnClickAndRefreshBothStatusSurfaces() throws {
        let effects = SetupWindowControllerEffectsStub()
        let savedProvider = PermissionChecker.rexConnectionStatusProvider
        defer { PermissionChecker.rexConnectionStatusProvider = savedProvider }
        var status = RexConnectionStatus.notRunning
        PermissionChecker.rexConnectionStatusProvider = { status }
        let controller = makeController(.rex, effects: effects.dependencies)
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let block = try XCTUnwrap(controller.sharedPanelForTesting.problemBlockViews.first {
            $0.problem.copy == .rexNotRunning
        })
        XCTAssertTrue(effects.openedApplicationIDs.isEmpty)
        let open = try XCTUnwrap(block.actionButtons.first {
            $0.action == NSSelectorFromString("openRex")
        })
        let refresh = try XCTUnwrap(block.actionButtons.first {
            $0.action == NSSelectorFromString("refreshRexStatus")
        })
        sendAction(open)
        XCTAssertEqual(effects.openedApplicationIDs, [rexBundleID])

        status = .reachable
        sendAction(refresh)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertTrue(block.isHidden)
        XCTAssertEqual(controller.generalPaneForTesting.terminalDetailValueForTesting, localized("app.setup.general.status.reachable"))

        status = .notRunning
        sendAction(controller.generalPaneForTesting.rexRefreshButtonForTesting)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertFalse(block.isHidden)
        XCTAssertEqual(controller.generalPaneForTesting.terminalDetailValueForTesting, localized("app.setup.general.status.rex.notRunning"))
        XCTAssertEqual(effects.openedApplicationIDs, [rexBundleID])
    }

    func testTerminalTestUsesStoredBackgroundActivation() throws {
        let effects = SetupWindowControllerEffectsStub()
        effects.terminalRunner = { _, terminal, activation in
            XCTAssertEqual(terminal, .rex)
            XCTAssertEqual(activation, .background)
        }
        let savedProvider = PermissionChecker.rexConnectionStatusProvider
        defer { PermissionChecker.rexConnectionStatusProvider = savedProvider }
        PermissionChecker.rexConnectionStatusProvider = { .reachable }
        Settings.tabActivation = .background
        let controller = makeController(.rex, effects: effects.dependencies)
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        sendAction(controller.generalPaneForTesting.terminalTestButton)
        let success = localized("app.setup.general.terminalTest.success.session")
        try pump(until: { controller.generalPaneForTesting.terminalTestResultTextForTesting == success }, in: window)
    }

    /// The success sentence replaces a short "Running…" line. It must get the column's width and be
    /// shown whole; it used to wrap inside the width the shorter line had left, one word per line.
    func testTerminalTestSuccessSentenceIsShownWholeAfterTheRunningLine() throws {
        let effects = SetupWindowControllerEffectsStub()
        let finish = DispatchSemaphore(value: 0)
        effects.terminalRunner = { _, _, _ in _ = finish.wait(timeout: .now() + 5) }
        let savedProvider = PermissionChecker.rexConnectionStatusProvider
        defer { PermissionChecker.rexConnectionStatusProvider = savedProvider }
        PermissionChecker.rexConnectionStatusProvider = { .reachable }
        AppLocalization.tagOverrideForTesting = "ko"
        let controller = makeController(.rex, effects: effects.dependencies)
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let pane = controller.generalPaneForTesting

        sendAction(pane.terminalTestButton)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertEqual(pane.terminalTestResultTextForTesting, localized("app.test.running"))
        finish.signal()
        let success = localized("app.setup.general.terminalTest.success.session")
        try pump(until: { pane.terminalTestResultTextForTesting == success }, in: window)

        let label = try XCTUnwrap(pane.wrappingStatusLabelsForTesting.first { $0.stringValue == success })
        XCTAssertGreaterThan(
            label.frame.width, pane.leftColumnForTesting.frame.width * 0.9,
            "the sentence was left in a narrow column"
        )
        let needed = try XCTUnwrap(SetupWindowTestSupport.wrappedTextHeight(label))
        XCTAssertLessThanOrEqual(needed, label.bounds.height + 0.5, "part of the sentence is cut off")
    }

    func testRexTerminalTestFailureUsesSelectedLanguage() throws {
        let effects = SetupWindowControllerEffectsStub()
        effects.terminalRunner = { _, terminal, _ in
            XCTAssertEqual(terminal, .rex)
            throw TerminalError.rexRPCFailed("write")
        }
        let savedProvider = PermissionChecker.rexConnectionStatusProvider
        defer { PermissionChecker.rexConnectionStatusProvider = savedProvider }
        PermissionChecker.rexConnectionStatusProvider = { .reachable }
        AppLocalization.tagOverrideForTesting = "ko"
        let controller = makeController(.rex, effects: effects.dependencies)
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        sendAction(controller.generalPaneForTesting.terminalTestButton)
        let expected = localized("app.test.failed", localized("app.error.rex.rpcFailed", "write"))
        try pump(until: { controller.generalPaneForTesting.terminalTestResultTextForTesting == expected }, in: window)
    }

    func testATerminalTestFailureIsTranslatedWhenItIsDrawn() throws {
        let effects = SetupWindowControllerEffectsStub()
        effects.terminalRunner = { _, _, _ in throw TerminalError.cmuxSocketDenied }
        let controller = makeController(.cmux, effects: effects.dependencies)
        let window = try XCTUnwrap(controller.window)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        sendAction(controller.generalPaneForTesting.terminalTestButton)
        let english = localized("app.test.failed", localized("app.error.cmux.socketDenied"))
        try pump(until: { controller.generalPaneForTesting.terminalTestResultTextForTesting == english }, in: window)

        AppLocalization.tagOverrideForTesting = "ko"
        NotificationCenter.default.post(name: .terminalCheckoutLanguageChanged, object: nil)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        let korean = localized("app.test.failed", localized("app.error.cmux.socketDenied"))
        XCTAssertNotEqual(korean, english)
        XCTAssertEqual(controller.generalPaneForTesting.terminalTestResultTextForTesting, korean)
    }

    private func appSocketBlock(in controller: SetupWindowController) throws -> SetupWindowProblemBlockView {
        try XCTUnwrap(controller.sharedPanelForTesting.problemBlockViews.first {
            $0.problem.copy == .appSocketUnavailable
        })
    }

    private func firstVisibleButton(in block: SetupWindowProblemBlockView) throws -> NSButton {
        try XCTUnwrap(block.actionButtons.first { !$0.isHidden })
    }

    /// The terminal test finishes on a background queue; wait for its main-queue completion with a
    /// named bound, then let layout settle.
    private func pump(
        until condition: () -> Bool, in window: NSWindow, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let deadline = Date().addingTimeInterval(5)
        while !condition() && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertTrue(condition(), "the terminal test result never arrived", file: file, line: line)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
    }

    private func cmuxAccessDeniedBlock(in controller: SetupWindowController) throws -> SetupWindowProblemBlockView {
        try XCTUnwrap(controller.sharedPanelForTesting.problemBlockViews.first {
            if case .cmuxAccessDenied = $0.problem.copy { return true }
            return false
        })
    }

    private func cmuxConfigButton(in block: SetupWindowProblemBlockView) throws -> NSButton {
        try XCTUnwrap(block.actionButtons.first {
            $0.title == localized("app.setup.action.openCmuxConfig") && !$0.isHidden
        })
    }

    private func sendAction(_ control: NSControl, file: StaticString = #filePath, line: UInt = #line) {
        guard let action = control.action else {
            XCTFail("control has no action", file: file, line: line)
            return
        }
        XCTAssertTrue(NSApp.sendAction(action, to: control.target, from: control), file: file, line: line)
    }

    private func selectTerminal(_ terminal: Terminal, in pane: SetupWindowGeneralPane) throws {
        let index = try XCTUnwrap(pane.terminalPopup.itemArray.firstIndex {
            ($0.representedObject as? String) == terminal.rawValue
        })
        pane.terminalPopup.selectItem(at: index)
        sendAction(pane.terminalPopup)
    }
}

final class SetupWindowControllerEffectsStub {
    var clipboardWriteSucceeds = true
    var configFileExists = false
    var configDirectoryExists = false
    var workspaceOpenSucceeds = false
    var checkedPaths: [String] = []
    var openedURLs: [URL] = []
    var openedApplicationIDs: [String] = []
    var terminalRunner: (String, Terminal, TabActivation) throws -> Void = { _, _, _ in }
    var relaunchCount = 0
    var relaunchError: Error?
    var terminateCount = 0
    var installCount = 0
    var onInstall: () -> Void = {}
    var copiedPaths: [String] = []
    var folderChoice: String?
    var folderRequests: [(message: String?, allowsCreation: Bool)] = []
    var terminalMenu: NSMenu?
    var installError: Error?
    var warnings: [String] = []
    var warningMessages: [String] = []
    var beeps = 0
    var announcementApplications: [NSApplication] = []
    var announcements: [String] = []
    var chromeOpens = true
    var deferChromeCompletion = false
    var pendingChromeCompletion: ((Bool) -> Void)?
    var openedInChrome: [String] = []
    var backgroundFolderChecks: [(path: String, complete: (Bool) -> Void)] = []

    var dependencies: SetupWindowControllerEffects {
        SetupWindowControllerEffects(
            writeClipboard: { [weak self] path in
                self?.copiedPaths.append(path)
                return self?.clipboardWriteSucceeds ?? false
            },
            fileExists: { [weak self] url in
                guard let self else { return false }
                self.checkedPaths.append(url.path)
                return url.lastPathComponent == "cmux.json" ? self.configFileExists : self.configDirectoryExists
            },
            openURL: { [weak self] url in
                guard let self else { return false }
                self.openedURLs.append(url)
                return self.workspaceOpenSucceeds
            },
            openApplication: { [weak self] bundleID in
                self?.openedApplicationIDs.append(bundleID)
                return self != nil
            },
            runTerminal: { [weak self] command, terminal, activation in
                try self?.terminalRunner(command, terminal, activation)
            },
            relaunch: { [weak self] in
                guard let self else { return }
                self.relaunchCount += 1
                if let error = self.relaunchError { throw error }
            },
            terminate: { [weak self] in self?.terminateCount += 1 },
            installExtensionCopyIfNeeded: { [weak self] in
                self?.installCount += 1
                if let error = self?.installError { throw error }
                self?.onInstall()
            },
            openInChrome: { [weak self] url, completion in
                self?.openedInChrome.append(url)
                if self?.deferChromeCompletion == true { self?.pendingChromeCompletion = completion }
                else { completion(self?.chromeOpens ?? false) }
            },
            directoryExistsInBackground: { [weak self] path, complete in
                self?.backgroundFolderChecks.append((path, complete))
            },
            chooseFolder: { [weak self] _, message, allowsCreation, completion in
                self?.folderRequests.append((message, allowsCreation))
                if let path = self?.folderChoice { completion(path) }
            },
            announceGuideStep: { [weak self] application, message in
                self?.announcementApplications.append(application)
                self?.announcements.append(message)
            },
            beep: { [weak self] in self?.beeps += 1 },
            showWarning: { [weak self] _, title, message in
                self?.warnings.append(title)
                self?.warningMessages.append(message)
            },
            showTerminalMenu: { [weak self] menu, _ in self?.terminalMenu = menu }
        )
    }
}
