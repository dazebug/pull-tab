import Core
import XCTest
@testable import App

final class WorkDrainTests: XCTestCase {
    func testDrainWaitsForChildrenAndRejectionReplies() {
        let drain = WorkDrain()
        XCTAssertTrue(drain.begin())
        var exits = 0
        drain.close { exits += 1 }
        drain.close { XCTFail("Repeated shutdown replaced the callback") }
        drain.beginChild()
        XCTAssertEqual(drain.beginFrame(), false)
        drain.end()
        drain.end()
        XCTAssertEqual(exits, 0)
        drain.end()
        XCTAssertTrue(drain.claimExit())
        XCTAssertFalse(drain.claimExit())
        XCTAssertNil(drain.beginFrame())
    }

    func testRestartRequiresIdleAndCanWithdraw() {
        let drain = WorkDrain()
        XCTAssertTrue(drain.begin())
        XCTAssertFalse(drain.admitRestart())
        drain.end()
        XCTAssertTrue(drain.admitRestart())
        XCTAssertFalse(drain.begin())
        drain.withdrawRestart()
        XCTAssertTrue(drain.begin())
        drain.end()
    }

    func testClosedSlackRequestCompletesWithGoingAway() {
        let drain = WorkDrain()
        drain.close {}
        let server = HostServer(socketPath: "/unused", drain: drain)
        let rejected = expectation(description: "Slack rejection reaches the caller")
        server.enqueueSlackThread(clipboardText: nil) { result in
            defer { rejected.fulfill() }
            guard case .failure(let error) = result, case TerminalError.goingAway = error else {
                XCTFail("Unexpected Slack result: \(result)")
                return
            }
        }
        wait(for: [rejected], timeout: 2)
    }

    func testCaughtTerminationSignalDoesNotPassIgnoreToChild() throws {
        let previous = signal(SIGTERM, SIG_DFL)
        let source = installTerminationSignal(drain: WorkDrain()) {}
        defer {
            source.cancel()
            signal(SIGTERM, previous)
        }

        let marker = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: marker) }
        XCTAssertThrowsError(try runProcess(
            "/bin/sh", ["-c", "trap 'echo received > \"$1\"; exit 0' TERM; while :; do :; done", "sh", marker.path],
            timeout: 1
        ))
        XCTAssertEqual(try String(contentsOf: marker, encoding: .utf8), "received\n")
    }
}
