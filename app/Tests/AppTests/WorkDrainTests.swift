import Core
import Darwin
import XCTest
@testable import App

final class WorkDrainTests: XCTestCase {
    func testSIGTERMClosesAdmissionWithoutPumpingTheMainQueue() {
        XCTAssertTrue(Thread.isMainThread)
        let drain = WorkDrain()
        XCTAssertTrue(drain.begin())
        let source = installTerminationSignal(drain: drain) { XCTFail("An occupied drain must not exit") }
        defer {
            source.cancel()
            signal(SIGTERM, SIG_DFL)
        }
        XCTAssertEqual(kill(getpid(), SIGTERM), 0)
        let deadline = ProcessInfo.processInfo.systemUptime + 0.5
        while ProcessInfo.processInfo.systemUptime < deadline {
            if !drain.begin() { return }
            drain.end()
            usleep(1_000)
        }
        XCTFail("SIGTERM did not close admission while the main queue was blocked")
    }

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
}
