import AppKit
import Core
import XCTest
@testable import App

final class SettingsRequestTests: XCTestCase {
    private let request: [String: Any] = ["action": "open_settings", "failure_code": "repo_directory_unusable"]

    func testSettingsDecoderMatchesFixtureAndRejectsMalformedActions() throws {
        let fixture = try settingsFixture()
        let accepted = FailureCode.allCases.filter { code in
            if case .open? = parseSettingsRequest(["action": "open_settings", "failure_code": code.rawValue]) {
                return true
            }
            return false
        }
        XCTAssertEqual(accepted.map(\.rawValue).sorted(), fixture["settings"]?.sorted())
        for invalid: [String: Any] in [
            request.merging(["command_template": "echo"]) { _, new in new },
            ["action": "open_settings"],
            ["action": "open_settings", "failure_code": "app_reply_lost"],
            ["action": "open_settings", "failure_code": 1],
            ["action": "other", "failure_code": "repo_directory_unusable"],
            ["action": NSNull(), "failure_code": "repo_directory_unusable"],
        ] {
            guard case .invalid? = parseSettingsRequest(invalid) else {
                XCTFail("Expected rejection: \(invalid)")
                continue
            }
        }
        XCTAssertNil(parseSettingsRequest(["command_template": "echo"]))
    }

    func testSettingsReplyArrivesWhileCommandQueueIsBlocked() throws {
        let entered = expectation(description: "command entered execution")
        let opened = expectation(description: "settings delivered on main")
        let release = DispatchSemaphore(value: 0)
        let command = RelayAtTheDoor()
        let settings = RelayAtTheDoor()
        let path = "/tmp/tc-settings-\(UUID().uuidString.prefix(8)).sock"
        let server = HostServer(socketPath: path, runInTerminal: { text, _, _, _ in
            XCTAssertEqual(text, "echo blocked")
            entered.fulfill()
            _ = release.wait(timeout: .now() + 10)
            return .none
        }, openSettings: { code in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertEqual(code, .repoDirectoryUnusable)
            opened.fulfill()
        })
        try server.start()
        defer { release.signal(); server.stop() }
        command.connectAndAsk(["command_template": "echo blocked"], at: path, givingUp: 2)
        wait(for: [entered], timeout: 2)
        settings.connectAndAsk(request, at: path, givingUp: 2)
        wait(for: [opened], timeout: 2)
        XCTAssertEqual(awaitReply(settings) as? [String: Bool], ["success": true])
        XCTAssertNil(command.answer)
    }

    func testHeadlessSettingsReplyContainsOnlySuccessAndError() throws {
        let path = "/tmp/tc-settings-\(UUID().uuidString.prefix(8)).sock"
        let server = HostServer(socketPath: path, runInTerminal: { _, _, _, _ in
            XCTFail("Settings invoked the terminal")
            return .none
        })
        try server.start()
        defer { server.stop() }
        for payload in [request, ["action": "unknown"]] {
            let relay = RelayAtTheDoor()
            relay.connectAndAsk(payload, at: path, givingUp: 2)
            let reply = try XCTUnwrap(awaitReply(relay))
            XCTAssertEqual(Set(reply.keys), ["success", "error"])
            XCTAssertEqual(reply["success"] as? Bool, false)
            XCTAssertFalse((reply["error"] as? String ?? "").isEmpty)
        }
    }

    func testSettingsPaneMappingCoversTheContract() throws {
        let fixture = try settingsFixture()
        for rawCode in try XCTUnwrap(fixture["settings"]) {
            let code = try XCTUnwrap(FailureCode(rawValue: rawCode))
            XCTAssertEqual(setupPane(for: code), rawCode == "repo_directory_unusable" ? .github : .general)
        }
    }

    func testPresentingProblemsSelectsGitHubAndKeyWindowRefreshKeepsIt() throws {
        let controller = SetupWindowTestSupport.onRoomyScreen(SetupWindowController(
            slackHotKey: StubSlackThreadHotKey(),
            loginItem: StubLoginItem(),
            slackRequestFailure: SlackThreadHotKeyError.serverUnavailable,
            manifestStatusProvider: { .registered },
            extensionFolderStatusProvider: { .present }
        ))
        XCTAssertEqual(controller.selectedPaneForTesting, "slack")
        controller.presentCurrentProblems(in: setupPane(for: .repoDirectoryUnusable))
        XCTAssertEqual(controller.selectedPaneForTesting, "github")
        let window = try XCTUnwrap(controller.window)
        controller.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification, object: window))
        XCTAssertEqual(controller.selectedPaneForTesting, "github")
    }

    func testSettingsActivationUsesRunningAppBundleOnly() {
        let bundle = URL(fileURLWithPath: "/Applications/Current Pull Tab.app")
        XCTAssertEqual(settingsActivationBundleURL(bundle), bundle)
        XCTAssertNil(settingsActivationBundleURL(URL(fileURLWithPath: "/tmp/debug")))
        XCTAssertNil(settingsActivationBundleURL(URL(string: "https://example.com/PullTab.app")!))
    }

    func testSettingsReplyArrivesWhileMainThreadCannotRunCallback() throws {
        XCTAssertTrue(Thread.isMainThread)
        let opened = XCTestExpectation(description: "settings delivered on main")
        var callbackRan = false
        let path = "/tmp/tc-settings-\(UUID().uuidString.prefix(8)).sock"
        let server = HostServer(socketPath: path, runInTerminal: { _, _, _, _ in
            XCTFail("Settings invoked the terminal")
            return .none
        }, openSettings: { code in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertEqual(code, .repoDirectoryUnusable)
            callbackRan = true
            opened.fulfill()
        })
        try server.start()
        defer { server.stop() }
        let relay = RelayAtTheDoor()
        relay.connectAndAsk(request, at: path, givingUp: 2)
        let deadline = Date().addingTimeInterval(2)
        while relay.answer == nil, Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
        XCTAssertEqual(relay.answer as? [String: Bool], ["success": true])
        XCTAssertFalse(callbackRan)
        wait(for: [opened], timeout: 2)
    }

    private func settingsFixture() throws -> [String: [String]] {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try JSONDecoder().decode(
            [String: [String]].self,
            from: Data(contentsOf: root.appendingPathComponent("tests/fixtures/failure-contract.json"))
        )
    }

    private func awaitReply(_ relay: RelayAtTheDoor) -> [String: Any]? {
        let deadline = Date().addingTimeInterval(2)
        while relay.answer == nil, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        return relay.answer
    }
}
