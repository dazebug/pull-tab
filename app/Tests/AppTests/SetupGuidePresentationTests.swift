import Core
import Foundation
import XCTest
@testable import App

final class SetupGuidePresentationTests: XCTestCase {
    func testInstallerCandidateRequiresCanonicalPathAndPositiveInteger() {
        typealias Candidate = SetupGuidePresentation.Candidate
        let path = "setupFolderCandidate"
        let count = "setupFolderRepositoryCount"
        let rejected: [[String: Any]] = [
            [:], [path: "/repos"], [count: "2"], [path: "repos", count: "2"],
            [path: "~/Codes", count: "2"], [path: "/some repos", count: "2"],
            [path: "/저장소", count: "2"], [path: "/repos/", count: "2"],
            [path: "/repos", count: "0"], [path: "/repos", count: "-1"],
            [path: "/repos", count: "two"], [path: "/repos", count: true],
            [path: "/repos", count: 2.5], [path: "", count: "2"]
        ]
        for arguments in rejected {
            XCTAssertNil(Candidate.fromLaunchArguments(arguments), "\(arguments)")
        }
        XCTAssertEqual(Candidate.fromLaunchArguments([path: "/repos", count: "2"]),
                       Candidate(path: "/repos", repositoryCount: 2))
        XCTAssertEqual(Candidate.fromLaunchArguments([path: "/repos", count: 1]),
                       Candidate(path: "/repos", repositoryCount: 1))
    }

    func testGuideUsesCurrentFacts() {
        let time = Date(timeIntervalSince1970: 10)
        let terminal = SetupWindowTerminalInstallation(terminal: .iterm, isInstalled: true)
        let ready = SetupWindowSnapshot(
            terminalInstallations: [terminal], iTermAutomation: .notDetermined,
            baseDirectory: .normalized("/repos", directoryExists: true)
        )
        let fresh = SetupGuidePresentation(snapshot: ready)
        XCTAssertEqual(fresh.expanded, .chrome)
        let reopened = SetupGuidePresentation(snapshot: ready, contact: time, success: time, reopenedAt: time)
        XCTAssertEqual(reopened.expanded, .chrome)
        let waiting = SetupGuidePresentation(snapshot: .init(terminalInstallations: [terminal]))
        XCTAssertEqual(waiting.expanded, .folder)
        XCTAssertEqual(waiting.folderCard, .checking)
    }

    func testGuideActorTable() {
        typealias State = SetupGuidePresentation.State
        let time = Date(timeIntervalSince1970: 10)
        let ready = Date(timeIntervalSince1970: 11)
        let installed = SetupWindowTerminalInstallation(terminal: .iterm, isInstalled: true)
        let folder = SetupWindowBaseDirectoryStatus.normalized("/repos", directoryExists: true)
        let t: State = .complete(.terminal(.iterm))
        let f: State = .complete(.path("/repos"))
        let z: State = .complete(.zoxide)
        let c: State = .complete(.extensionContact)
        let g: State = .complete(.commandSucceeded)
        let cases: [(String, SetupGuidePresentation, SetupGuideStep?, [State], [SetupWindowProblemCopy])] = [
            ("no terminal", .init(snapshot: .init()), .terminal, [.current, .pending, .pending, .pending], []),
            ("fresh", .init(snapshot: .init(terminalInstallations: [installed])), .folder,
             [t, .current, .pending, .pending], []),
            ("no zoxide", .init(snapshot: .init(terminalInstallations: [installed]), zoxideHasHistory: false),
             .folder, [t, .current, .pending, .pending], []),
            ("zoxide", .init(snapshot: .init(terminalInstallations: [installed]), zoxideHasHistory: true),
             .chrome, [t, z, .current, .pending], []),
            ("stored folder", .init(snapshot: .init(terminalInstallations: [installed], baseDirectory: folder)),
             .chrome, [t, f, .current, .pending], []),
            ("hello and denied", .init(snapshot: .init(
                terminalInstallations: [installed], iTermAutomation: .denied, baseDirectory: folder
             ), contact: time), .github, [t, f, c, .current], [.iTermAutomation(.denied)]),
            ("legacy", .init(snapshot: .init(terminalInstallations: [installed]), finished: true),
             nil, [t, .pending, .pending, .pending], []),
            ("reopened without folder", .init(snapshot: .init(terminalInstallations: [installed]),
             contact: time, success: time, finished: true, reopenedAt: time),
             .folder, [t, .current, .pending, .pending], []),
            ("reopened for reinstall", .init(snapshot: .init(terminalInstallations: [installed], baseDirectory: folder),
             contact: time, success: time, finished: true, reopenedAt: time),
             .chrome, [t, f, .current, .pending], []),
            ("reopened and succeeded", .init(snapshot: .init(terminalInstallations: [installed], baseDirectory: folder),
             contact: ready, success: ready, finished: true, reopenedAt: time), nil, [t, f, c, g], []),
            ("missing stored folder", .init(snapshot: .init(terminalInstallations: [installed],
             baseDirectory: .normalized("/removed", directoryExists: false)), zoxideHasHistory: false),
             .folder, [t, .current, .pending, .pending], []),
            ("missing stored folder with zoxide", .init(snapshot: .init(terminalInstallations: [installed],
             baseDirectory: .normalized("/removed", directoryExists: false)), zoxideHasHistory: true),
             .chrome, [t, z, .current, .pending], []),
            ("other pane", .init(snapshot: .init(warnsAboutExtensionVersion: true, terminalInstallations: [installed],
             iTermAutomation: .notDetermined), pane: .github),
             nil, [t, .pending, .pending, .pending], [.extensionOutdated, .iTermAutomation(.notDetermined)]),
            ("manifest", .init(snapshot: .init(manifest: .notRegistered, terminalInstallations: [installed])),
             .folder, [t, .current, .pending, .pending], [.manifestNotRegistered])
        ]
        for (actor, model, card, states, problems) in cases {
            XCTAssertEqual(model.expanded, card, actor)
            XCTAssertEqual(model.states, states, actor)
            XCTAssertEqual(model.problems.map(\.copy), problems, actor)
        }
    }

    func testITermPermissionHintDependsOnTerminalAndAuthorization() {
        let cases: [(Terminal, AutomationStatus, Bool)] = [
            (.iterm, .denied, false), (.iterm, .granted, false),
            (.iterm, .notDetermined, true), (.wezterm, .notDetermined, false)
        ]
        for (terminal, authorization, expected) in cases {
            let model = SetupGuidePresentation(snapshot: .init(
                selectedTerminal: terminal,
                terminalInstallations: [.init(terminal: terminal, isInstalled: true)],
                iTermAutomation: authorization,
                baseDirectory: .normalized("/repos", directoryExists: true)
            ), contact: Date())
            XCTAssertEqual(model.expanded, .github)
            XCTAssertEqual(model.showsITermPermissionHint, expected, "\(terminal): \(authorization)")
        }
    }

    func testGuideCardVariantsAndWindowLevel() {
        let candidate = SetupGuidePresentation.Candidate(path: "/repos", repositoryCount: 14)
        let terminals = [SetupWindowTerminalInstallation(terminal: .iterm, isInstalled: true)]
        let missing = SetupWindowSnapshot(terminalInstallations: terminals)
        let ready = SetupWindowSnapshot(
            terminalInstallations: terminals, baseDirectory: .normalized("/repos", directoryExists: true)
        )
        let folders: [(String, SetupGuidePresentation, SetupGuidePresentation.FolderCard)] = [
            ("checking", .init(snapshot: missing, candidate: candidate), .checking),
            ("candidate", .init(snapshot: missing, zoxideHasHistory: false, firstToolCheckFinished: true, candidate: candidate),
             .candidate(candidate)),
            ("configured", .init(snapshot: ready, candidate: candidate), .picker),
            ("no answer", .init(snapshot: missing, firstToolCheckFinished: true, candidate: candidate), .picker)
        ]
        for (label, model, expected) in folders {
            XCTAssertEqual(model.folderCard, expected, label)
        }

        let chrome: [(String, SetupGuidePresentation, SetupGuidePresentation.ChromeCard, Bool)] = [
            ("before opening", .init(snapshot: ready), .beforeOpening, false),
            ("opened", .init(snapshot: ready, chromeOpened: true), .opened, true),
            ("contact", .init(snapshot: ready, contact: Date(), chromeOpened: true), .opened, false)
        ]
        for (label, model, expected, floats) in chrome {
            XCTAssertEqual(model.chromeCard, expected, label)
            XCTAssertEqual(model.floatsWindow, floats, label)
        }
    }

    func testGuideRetainsBlockingWarningsAndOpeningReasons() {
        let rex: [(RexConnectionStatus, TabActivation, [SetupWindowProblemCopy])] = [
            (.notRunning, .foreground, []), (.notRunning, .background, [.rexNotRunning]),
            (.remoteControlOff, .foreground, [.rexRemoteControlOff]), (.remoteControlOff, .background, [])
        ]
        for (connection, activation, expected) in rex {
            let model = SetupGuidePresentation(snapshot: .init(
                selectedTerminal: .rex, terminalInstallations: [.init(terminal: .rex, isInstalled: true)],
                rexConnection: connection, tabActivation: activation
            ))
            XCTAssertEqual(model.problems.map(\.copy), expected, "\(connection): \(activation)")
        }
        let model = SetupGuidePresentation(snapshot: .init(
            manifest: .wrongRelayPath, warpAccessibilityGranted: false,
            openingReasons: [
                .claudeInputRejected(blocker: .warpAccessibility, arrivalOrder: 1),
                .slackThreadRequestFailed(detail: "failure", arrivalOrder: 2)
            ], slackRequestFailureIsActive: true
        ))
        XCTAssertEqual(model.problems, [
            .init(severity: .error, copy: .slackThreadRequestFailed, openingReasonOrder: 2, detail: "failure"),
            .init(severity: .warning, copy: .claudeInputRejected(.warpAccessibility), openingReasonOrder: 1),
            .init(severity: .error, copy: .manifestWrongRelayPath)
        ])
    }

    func testGuideCommandSuccessRequiresReadyTerminalAndRepositoryRoute() {
        let defaults = UserDefaults.standard
        let keys = ["setupGuideFinished", "terminal", "baseDirectory", "zoxideHasHistory"]
        let saved = keys.map { defaults.object(forKey: $0) }
        let originalProvider = PermissionChecker.terminalInstallationStatusProvider
        defer {
            for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) }
            PermissionChecker.terminalInstallationStatusProvider = originalProvider
        }
        Settings.terminal = .iterm
        let existingDirectory = FileManager.default.currentDirectoryPath
        let missingDirectory = existingDirectory + "/" + UUID().uuidString
        let cases: [(String, Bool, String, Bool?, Bool)] = [
            ("missing terminal", false, existingDirectory, true, false),
            ("no route", true, "", nil, false),
            ("missing stored folder", true, missingDirectory, false, false),
            ("existing folder", true, existingDirectory, false, true),
            ("zoxide", true, "", true, true),
            ("missing stored folder with zoxide", true, missingDirectory, true, true)
        ]
        for (label, installed, directory, history, expected) in cases {
            PermissionChecker.terminalInstallationStatusProvider = { $0 == .iterm && installed }
            Settings.baseDirectory = directory
            Settings.zoxideHasHistory = history
            Settings.setupGuideFinished = false
            let timestamp = Date()
            var notifications: [Date] = []
            let observer = NotificationCenter.default.addObserver(
                forName: .terminalCheckoutGuideCommandSucceeded, object: nil, queue: nil
            ) { notification in
                if let date = notification.object as? Date { notifications.append(date) }
            }
            Settings.recordSetupGuideCommandSuccess(at: timestamp)
            let flushed = expectation(description: label)
            DispatchQueue.main.async { flushed.fulfill() }
            wait(for: [flushed], timeout: 5)
            NotificationCenter.default.removeObserver(observer)
            XCTAssertEqual(Settings.setupGuideFinished, expected, label)
            XCTAssertEqual(notifications, expected ? [timestamp] : [], label)
        }
    }

    func testGuideMigrationKeepsFreshInstallIncompleteAfterRequestAndRestart() {
        let defaults = UserDefaults.standard
        let keys = ["setupGuideFinished", "lastRequestAt"]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
        for key in keys { defaults.removeObject(forKey: key) }
        Settings.initializeSetupGuide()
        XCTAssertFalse(Settings.setupGuideFinished)
        Settings.lastRequestAt = Date()
        Settings.initializeSetupGuide()
        XCTAssertFalse(Settings.setupGuideFinished)
        Settings.setupGuideFinished = true
        Settings.initializeSetupGuide()
        XCTAssertTrue(Settings.setupGuideFinished)
        defaults.removeObject(forKey: keys[0])
        Settings.initializeSetupGuide()
        XCTAssertTrue(Settings.setupGuideFinished)
    }
}
