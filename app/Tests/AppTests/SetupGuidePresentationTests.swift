import Core
import Foundation
import XCTest
@testable import App

final class SetupGuidePresentationTests: XCTestCase {
    func testOnlyOpenGitHubStepChecksTheChosenFolderForPullTab() {
        let folder = SetupWindowBaseDirectoryStatus.normalized("/repos", directoryExists: true)
        let installed = SetupWindowTerminalInstallation(terminal: .iterm, isInstalled: true)
        let contact = Date()
        let cases: [(SetupGuideStep?, Bool, SetupWindowPane, Bool, Date?, SetupWindowBaseDirectoryStatus)] = [
            (.terminal, false, .general, false, contact, folder),
            (.chrome, true, .general, false, nil, folder),
            (nil, true, .general, true, contact, folder),
            (nil, true, .github, false, contact, folder),
            (.github, true, .general, false, contact, folder),
            (.github, true, .general, false, contact, .unconfigured),
        ]
        for (step, terminal, pane, finished, contact, directory) in cases {
            var queried: [String] = []
            let model = SetupGuidePresentation(
                snapshot: .init(terminalInstallations: terminal ? [installed] : [], baseDirectory: directory),
                pane: pane, withoutFolder: directory.isConfigured == false, contact: contact, finished: finished,
                containsOwnRepository: { queried.append($0); return true }
            )
            let expected = step == .github && directory.isConfigured
            XCTAssertEqual(model.expanded, step)
            XCTAssertEqual(queried, expected ? ["/repos"] : [], "\(String(describing: step)), \(pane)")
            XCTAssertEqual(model.opensOwnRepository, expected)
        }
    }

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
        let c: State = .complete(.extensionContact)
        let cases: [(String, SetupGuidePresentation, SetupGuideStep?, [State], [SetupWindowProblemCopy])] = [
            ("no terminal", .init(snapshot: .init()), .terminal, [.current, .pending, .pending, .pending], []),
            ("fresh", .init(snapshot: .init(terminalInstallations: [installed])), .folder,
             [t, .current, .pending, .pending], []),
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
        let routes: [(SetupWindowBaseDirectoryStatus, SetupGuidePresentation.Value?, SetupGuidePresentation.Value)] = [
            (folder, .path("/repos"), .path("/repos")),
            (.normalized("/removed", directoryExists: false), nil, .noFolder),
            (.unconfigured, nil, .noFolder),
            (.invalidStoredValue, nil, .noFolder),
        ]
        for (directory, required, skipped) in routes {
            for (withoutFolder, value) in [(false, required), (true, skipped)] {
                let model = SetupGuidePresentation(
                    snapshot: .init(terminalInstallations: [installed], baseDirectory: directory),
                    withoutFolder: withoutFolder
                )
                XCTAssertEqual(model.expanded, value == nil ? .folder : .chrome)
                XCTAssertEqual(model.states[1], value.map(State.complete) ?? .current)
            }
        }
        for (directory, required, _) in routes {
            for zoxide in [false, true] {
                let snapshot = SetupWindowSnapshot(
                    terminalInstallations: [installed], tools: .init(available: ["zoxide": zoxide], executable: [:]),
                    baseDirectory: directory
                )
                for (withoutFolder, contact) in [(false, nil as Date?), (true, nil), (true, time)] {
                    let model = SetupGuidePresentation(snapshot: snapshot, withoutFolder: withoutFolder, contact: contact)
                    XCTAssertEqual(model.expanded, required == nil && !withoutFolder ? .folder : contact == nil ? .chrome : .github)
                    XCTAssertEqual(model.problems.contains { $0.copy == .criticalToolUnavailable(name: "zoxide") },
                                   required == nil && withoutFolder && !zoxide)
                }
                let ordinary = SetupWindowPresentationModel.make(from: snapshot).problems
                XCTAssertEqual(SetupGuidePresentation(snapshot: snapshot, pane: .github, withoutFolder: true).problems, ordinary)
                XCTAssertEqual(SetupGuidePresentation(snapshot: snapshot, withoutFolder: true, finished: true).problems, ordinary)
            }
        }
        let candidate = SetupGuidePresentation.Candidate(path: "/repos", repositoryCount: 14)
        let missing = SetupWindowSnapshot(terminalInstallations: [installed])
        let configured = SetupWindowSnapshot(terminalInstallations: [installed], baseDirectory: folder)
        let folders: [(String, SetupGuidePresentation, SetupGuidePresentation.FolderCard)] = [
            ("without candidate", .init(snapshot: missing), .picker),
            ("with candidate", .init(snapshot: missing, candidate: candidate), .candidate(candidate)),
            ("configured", .init(snapshot: configured, candidate: candidate), .picker),
            ("missing saved folder", .init(snapshot: .init(terminalInstallations: [installed],
             baseDirectory: .normalized("/removed", directoryExists: false)), candidate: candidate), .candidate(candidate))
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
        Settings.baseDirectory = directory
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

    func testGuideSuccessUsesTheFolderAnswerAtPreparation() throws {
        let restore = SetupWindowTestSupport.seedGuide(.folder)
        defer { restore() }
        let reopened = Date(timeIntervalSince1970: 10)
        let arrived = reopened.addingTimeInterval(1)
        Settings.setupGuideReopenedAt = reopened
        XCTAssertNil(Settings.prepareSetupGuideCommandSuccess(arrivedAt: arrived, baseDirectory: ""))
        let folder = FileManager.default.currentDirectoryPath
        Settings.baseDirectory = folder
        let prepared = try XCTUnwrap(Settings.prepareSetupGuideCommandSuccess(arrivedAt: arrived, baseDirectory: folder))
        Settings.baseDirectory = ""
        prepared()
        XCTAssertFalse(Settings.setupGuideFinished, "Clearing the folder before success keeps the guide open")
        XCTAssertEqual(Settings.setupGuideReopenedAt, reopened)
        Settings.setupGuideFinished = false
        Settings.setupGuideReopenedAt = reopened
        Settings.setupGuideWithoutFolder = true
        let success = try XCTUnwrap(Settings.prepareSetupGuideCommandSuccess(arrivedAt: arrived, baseDirectory: ""))
        success()
        XCTAssertTrue(Settings.setupGuideFinished)
        XCTAssertNil(Settings.setupGuideReopenedAt)
        let published = expectation(description: "guide success notification delivered")
        DispatchQueue.main.async { published.fulfill() }
        wait(for: [published], timeout: 5)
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
