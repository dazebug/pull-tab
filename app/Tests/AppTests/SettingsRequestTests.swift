import AppKit
import Core
import Darwin
import XCTest
@testable import App

final class SettingsRequestTests: XCTestCase {
    private let request: [String: Any] = ["action": "open_settings", "failure_code": "repo_directory_unusable"]

    private var savedEvidence: Any?
    private var savedRequestAt: Date?

    override func setUp() {
        super.setUp()
        savedEvidence = UserDefaults.standard.object(forKey: Settings.extensionVersionEvidenceKey)
        savedRequestAt = Settings.lastRequestAt
    }

    override func tearDown() {
        UserDefaults.standard.set(savedEvidence, forKey: Settings.extensionVersionEvidenceKey)
        Settings.lastRequestAt = savedRequestAt
        super.tearDown()
    }

    func testHelloBypassesExecutionAndPreservesRequestEvidence() throws {
        let entered = XCTestExpectation(description: "execution blocked")
        let release = DispatchSemaphore(value: 0)
        let drain = WorkDrain()
        let path = "/tmp/tc-hello-\(UUID().uuidString.prefix(8)).sock"
        let server = HostServer(socketPath: path, drain: drain, runInTerminal: { _, _, _, _ in
            entered.fulfill()
            _ = release.wait(timeout: .now() + 10)
            return .none
        })
        try server.start()
        defer { release.signal(); server.stop() }
        let command = RelayAtTheDoor()
        command.connectAndAsk(["command_template": "echo blocked"], at: path, givingUp: 2)
        wait(for: [entered], timeout: 2)
        let lastRequest = Settings.lastRequestAt
        let legacy = try XCTUnwrap(Settings.extensionVersionEvidence)
        XCTAssertNil(legacy.version)

        let hello = RelayAtTheDoor()
        let version = "2.0.0 (1a2b3c4d)"
        hello.connectAndAsk(["action": "hello", "extension_version": version], at: path, givingUp: 2)
        XCTAssertEqual(awaitReply(hello) as? [String: Bool], ["success": true])
        XCTAssertNil(command.answer)
        XCTAssertEqual(Settings.lastRequestAt, lastRequest)
        let evidence = try XCTUnwrap(Settings.extensionVersionEvidence)
        XCTAssertEqual(evidence.version, version)

        let malformedHello = RelayAtTheDoor()
        malformedHello.connectAndAsk(["action": "hello"], at: path, givingUp: 2)
        let invalid = try XCTUnwrap(awaitReply(malformedHello))
        XCTAssertEqual(Set(invalid.keys), ["success", "error"])
        XCTAssertEqual(invalid["success"] as? Bool, false)
        XCTAssertEqual(Settings.lastRequestAt, lastRequest)
        XCTAssertEqual(Settings.extensionVersionEvidence, evidence)

        let settings = RelayAtTheDoor()
        settings.connectAndAsk(request, at: path, givingUp: 2)
        XCTAssertNotNil(awaitReply(settings))
        XCTAssertNotEqual(Settings.lastRequestAt, lastRequest)
        XCTAssertEqual(Settings.extensionVersionEvidence, evidence)

        Settings.lastRequestAt = nil
        let fd = try XCTUnwrap(connectToUnixSocket(path: path))
        defer { close(fd) }
        var timeout = timeval(tv_sec: 2, tv_usec: 0)
        XCTAssertEqual(setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout,
                                  socklen_t(MemoryLayout<timeval>.size)), 0)
        XCTAssertTrue(writeFramedMessage(Data("{".utf8), toFD: fd))
        // Release the queue so the rejected malformed frame can receive its normal response.
        release.signal()
        XCTAssertNotNil(readFramedMessage(fromFD: fd))
        XCTAssertNotNil(Settings.lastRequestAt)
        XCTAssertEqual(Settings.extensionVersionEvidence, evidence)

        drain.close {}
        let refused = RelayAtTheDoor()
        refused.connectAndAsk(["action": "hello", "extension_version": "unknown"], at: path, givingUp: 2)
        let rejection = try XCTUnwrap(awaitReply(refused))
        XCTAssertEqual(Set(rejection.keys), ["success", "error"])
        XCTAssertEqual(rejection["success"] as? Bool, false)
        XCTAssertEqual(Settings.extensionVersionEvidence, evidence)
    }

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
