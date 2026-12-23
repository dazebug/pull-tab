@testable import Core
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

    func testGuideUsesTheFirstUnfinishedStepAndOnlyOffersUsableFolderChoices() {
        typealias State = SetupGuidePresentation.State
        let time = Date(timeIntervalSince1970: 10)
        let ready = Date(timeIntervalSince1970: 11)
        let installed = SetupWindowTerminalInstallation(terminal: .iterm, isInstalled: true)
        let folder = SetupWindowBaseDirectoryStatus.normalized("/repos", directoryExists: true)
        let t: State = .complete(.terminal(.iterm))
        let f: State = .complete(.path("/repos"))
        let z: State = .complete(.zoxide)
        let c: State = .complete(.extensionContact)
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
             contact: time, finished: true, reopenedAt: time),
             .folder, [t, .current, .pending, .pending], []),
            ("reopened for reinstall", .init(snapshot: .init(terminalInstallations: [installed], baseDirectory: folder),
             contact: time, finished: true, reopenedAt: time),
             .chrome, [t, f, .current, .pending], []),
            ("reopened and succeeded", .init(snapshot: .init(terminalInstallations: [installed], baseDirectory: folder),
             contact: ready, finished: true), nil, [t, f, c, .pending], []),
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
        let candidate = SetupGuidePresentation.Candidate(path: "/repos", repositoryCount: 14)
        let missing = SetupWindowSnapshot(terminalInstallations: [installed])
        let configured = SetupWindowSnapshot(terminalInstallations: [installed], baseDirectory: folder)
        let folders: [(String, SetupGuidePresentation, SetupGuidePresentation.FolderCard)] = [
            ("without candidate", .init(snapshot: missing), .picker),
            ("with candidate", .init(snapshot: missing, candidate: candidate), .candidate(candidate)),
            ("candidate", .init(snapshot: missing, zoxideHasHistory: false, candidate: candidate),
             .candidate(candidate)),
            ("configured", .init(snapshot: configured, candidate: candidate), .picker),
            ("no answer", .init(snapshot: missing), .picker)
        ]
        for (label, model, expected) in folders {
            XCTAssertEqual(model.folderCard, expected, label)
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

    func testGuideSuccessUsesTheRequestFolderAndArrivalTime() {
        let restore = SetupWindowTestSupport.seedGuide(.folder)
        defer { restore() }
        let directory = FileManager.default.currentDirectoryPath
        let arrival = Date(timeIntervalSince1970: 10)
        let reopen = arrival.addingTimeInterval(1)
        var notifications: [Date] = []
        let observer = NotificationCenter.default.addObserver(
            forName: .terminalCheckoutGuideCommandSucceeded, object: nil, queue: nil
        ) { notification in
            if let date = notification.object as? Date { notifications.append(date) }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        let ready = Settings.prepareSetupGuideCommandSuccess(arrivedAt: arrival, baseDirectory: directory)
        Settings.baseDirectory = ""
        Settings.setupGuideReopenedAt = reopen
        XCTAssertNotNil(ready)
        ready?()
        let flushed = expectation(description: "arrival notification")
        DispatchQueue.main.async { flushed.fulfill() }
        wait(for: [flushed], timeout: 5)
        XCTAssertEqual(notifications, [arrival])
        XCTAssertTrue(Settings.setupGuideFinished)
        let reopened = SetupGuidePresentation(
            snapshot: .init(terminalInstallations: [.init(terminal: .iterm, isInstalled: true)],
                            baseDirectory: .normalized(directory, directoryExists: true)),
            contact: reopen.addingTimeInterval(1),
            finished: true, reopenedAt: reopen
        )
        XCTAssertEqual(reopened.expanded, .github)
        XCTAssertNil(Settings.prepareSetupGuideCommandSuccess(arrivedAt: arrival, baseDirectory: directory))
        Settings.setupGuideReopenedAt = nil
        XCTAssertNil(Settings.prepareSetupGuideCommandSuccess(arrivedAt: arrival, baseDirectory: directory))
    }

    func testGuideUsesAToolCheckStartedAfterAnUnqualifiedSuccess() throws {
        let restore = SetupWindowTestSupport.seedGuide(.folder)
        defer { restore() }
        let savedAvailability = Settings.toolAvailability
        let savedExecutables = Settings.toolExecutables
        let savedCheck = Settings.toolCheck
        defer {
            Settings.toolAvailability = savedAvailability
            Settings.toolExecutables = savedExecutables
            Settings.toolCheck = savedCheck
        }
        let reopenedAt = Date(timeIntervalSince1970: 10)
        let arrivedAt = reopenedAt.addingTimeInterval(1)
        for (stored, checked) in [(true, false as Bool?), (false, true), (true, nil)] {
            Settings.setupGuideFinished = false
            Settings.setupGuideReopenedAt = reopenedAt
            Settings.zoxideHasHistory = stored
            let finished = expectation(description: "both checks published their answers")
            finished.expectedFulfillmentCount = 2
            let release = DispatchSemaphore(value: 0)
            Settings.toolCheck = {
                _ = release.wait(timeout: .now() + 5)
                return ToolCheckResult(available: [:], executable: [:], zoxideHasHistory: stored)
            }
            Settings.refreshToolAvailability()
            Settings.toolCheck = {
                checked.map { ToolCheckResult(available: [:], executable: [:], zoxideHasHistory: $0) }
            }
            let observer = NotificationCenter.default.addObserver(
                forName: .terminalCheckoutToolsChecked, object: nil, queue: .main
            ) { _ in
                finished.fulfill()
            }
            defer { NotificationCenter.default.removeObserver(observer) }
            try XCTUnwrap(Settings.prepareSetupGuideCommandSuccess(arrivedAt: arrivedAt, baseDirectory: ""))()
            XCTAssertFalse(Settings.setupGuideFinished)
            release.signal()
            wait(for: [finished], timeout: 5)
            let shouldFinish = checked ?? stored
            XCTAssertEqual(Settings.setupGuideFinished, shouldFinish)
            XCTAssertEqual(Settings.setupGuideReopenedAt, shouldFinish ? nil : reopenedAt)
        }
        Settings.setupGuideFinished = false
        Settings.setupGuideReopenedAt = reopenedAt
        Settings.toolCheck = { XCTFail("A ready folder must not start a tool check"); return nil }
        try XCTUnwrap(Settings.prepareSetupGuideCommandSuccess(
            arrivedAt: arrivedAt, baseDirectory: FileManager.default.currentDirectoryPath
        ))()
        XCTAssertTrue(Settings.setupGuideFinished)
        XCTAssertNil(Settings.setupGuideReopenedAt)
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
