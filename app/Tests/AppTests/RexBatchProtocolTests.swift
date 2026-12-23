import Core
import Foundation
import XCTest
@testable import App

final class RexBatchProtocolTests: XCTestCase {
    private let rowNumbers = ["31", "7", "19"]

    private func batchRequest(typed: Bool = false) -> [String: Any] {
        var request: [String: Any] = [
            "command": "echo row-{number}",
            "items": rowNumbers.map { ["variables": ["number": $0]] },
        ]
        if typed { request["claude_inputs"] = ["!echo input-{number}"] }
        return request
    }

    private func send(
        _ request: [String: Any],
        arrangement: RexPlacementArrangement? = nil,
        runRexBatch: @escaping (GroupedBatchExecutionRequest, RexPlacementArrangement) -> [Result<TerminalSessionHandle, Error>],
        deliver: @escaping ([String], TerminalSessionHandle, DeliveryTimeline, ClaudeDelivery.Admission) -> Void = { _, _, _, admission in
            admission.end()
            XCTFail("Unexpected Claude input delivery")
        },
        emitTimeline: @escaping (String) -> Void = { _ in },
        log: @escaping (String) -> Void = { _ in }
    ) throws -> [String: Any] {
        let defaults = UserDefaults.standard
        let keys = ["terminal", "tabActivation", RexPlacementStorageKey.arrangement, "lastRequestAt"]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer {
            for (key, value) in zip(keys, saved) {
                if let value {
                    defaults.set(value, forKey: key)
                } else {
                    defaults.removeObject(forKey: key)
                }
            }
        }
        defaults.set(Terminal.rex.rawValue, forKey: "terminal")
        Settings.tabActivation = .background
        defaults.set(arrangement?.rawValue, forKey: RexPlacementStorageKey.arrangement)

        let directory = "/tmp/tc-rex-batch-\(UUID().uuidString.prefix(8))"
        let path = directory + "/s.sock"
        let canonical = CanonicalSocketOverride(path)
        let server = HostServer(
            socketPath: path,
            runInTerminal: { _, _, _, _ in
                XCTFail("Unexpected per-item launch")
                return .none
            },
            runRexBatch: runRexBatch,
            deliverGroupedClaudeInputs: deliver,
            timelineFactory: { arrival, label in
                DeliveryTimeline(emit: emitTimeline, startedAt: arrival, label: label)
            },
            log: log
        )
        defer {
            server.stop()
            _ = canonical
            try? FileManager.default.removeItem(atPath: directory)
        }
        try server.start()

        let relay = RelayAtTheDoor()
        relay.connectAndAsk(request, at: path, givingUp: 10)
        let deadline = Date().addingTimeInterval(10)
        while relay.answer == nil, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.01)
        }
        return try XCTUnwrap(relay.answer, "The server did not answer")
    }

    private func rexHandle(_ blockID: String) -> TerminalSessionHandle {
        .rex(sessionID: "session:123", blockID: blockID, cliPath: "/test/rex")
    }

    func testRexArrangementsRunOneOrderedBatchWithRexTimeline() throws {
        for stored: RexPlacementArrangement? in [nil, .tab] {
            try assertOrderedBatch(stored: stored)
        }
    }

    private func assertOrderedBatch(stored: RexPlacementArrangement?) throws {
        let expected = stored ?? .pane
        let lock = NSLock()
        var groupedCommands: [[String]] = []
        var lines: [String] = []
        var logs: [String] = []
        let response = try send(
            batchRequest(), arrangement: stored,
            runRexBatch: { request, arrangement in
                XCTAssertEqual(arrangement, expected)
                lock.withLock { groupedCommands.append(request.prepared.map(\.command)) }
                XCTAssertEqual(request.activation, .background)
                XCTAssertFalse(request.deadlineExceeded())
                return Array(repeating: .success(.none), count: request.prepared.count)
            },
            emitTimeline: { line in lock.withLock { lines.append(line) } },
            log: { line in lock.withLock { logs.append(line) } }
        )
        XCTAssertEqual(response["success"] as? Bool, true)
        let items = try XCTUnwrap(response["items"] as? [[String: Any]])
        XCTAssertEqual(items.map { $0["success"] as? Bool }, [true, true, true])
        let observed = lock.withLock { (groupedCommands, lines, logs) }
        XCTAssertEqual(observed.0, [rowNumbers.map { "echo row-\($0)" }])
        XCTAssertEqual(observed.2, ["Rex grouped placement: \(expected.rawValue)"])
        for index in 1...3 {
            let label = "[item \(index)/3]"
            let stages = observed.1.filter { $0.hasPrefix(label) }
            XCTAssertEqual(stages.count, 3)
            XCTAssertTrue(stages.first?.contains("request received") == true)
            XCTAssertTrue(stages.dropFirst().first?.contains("Rex grouped placement: \(expected.rawValue)") == true)
            XCTAssertTrue(stages.last?.contains("Rex \(expected.rawValue) created") == true)
        }
        XCTAssertFalse((observed.1 + observed.2).contains { $0.lowercased().contains("cmux") })
    }

    func testMixedRexPaneResultsDeliverOnlySuccessfulItemsAndReleaseAllAdmissions() throws {
        let delivered = expectation(description: "Successful panes start delivery")
        delivered.expectedFulfillmentCount = 2
        let lock = NSLock()
        var observedInputs: [String: [String]] = [:]
        let itemError = CommandError.badRequest("middle pane failed")
        let response = try send(
            batchRequest(typed: true),
            runRexBatch: { _, _ in
                XCTAssertTrue(ClaudeDelivery.isInFlight)
                return [.success(self.rexHandle("block:31")), .failure(itemError), .success(self.rexHandle("block:19"))]
            },
            deliver: { inputs, handle, _, admission in
                defer {
                    admission.end()
                    delivered.fulfill()
                }
                guard case let .rex(_, blockID, _) = handle else {
                    return XCTFail("Expected Rex handle")
                }
                do {
                    try admission.record(handle)
                } catch {
                    XCTFail("Expected an active admission for \(blockID), got \(error)")
                }
                lock.withLock { observedInputs[blockID] = inputs }
            }
        )
        XCTAssertEqual(response["success"] as? Bool, false)
        XCTAssertEqual(response["error"] as? String, "1 of 3 items failed")
        let items = try XCTUnwrap(response["items"] as? [[String: Any]])
        XCTAssertEqual(items.map { $0["success"] as? Bool }, [true, false, true])
        XCTAssertEqual(items.filter { $0["success"] as? Bool == false }.map { $0["error"] as? String }, [
            localizedErrorMessage(itemError),
        ])
        wait(for: [delivered], timeout: 5)
        XCTAssertEqual(lock.withLock { observedInputs }, [
            "block:31": ["!echo input-31"],
            "block:19": ["!echo input-19"],
        ])
        XCTAssertFalse(ClaudeDelivery.isInFlight)
    }

    func testRexPaneResultCountMismatchReleasesEveryAdmission() throws {
        let response = try send(batchRequest(typed: true), runRexBatch: { _, _ in
            XCTAssertTrue(ClaudeDelivery.isInFlight)
            return [.success(self.rexHandle("block:31"))]
        })
        XCTAssertEqual(response["success"] as? Bool, false)
        XCTAssertEqual(response["error"] as? String, "3 of 3 items failed")
        let items = try XCTUnwrap(response["items"] as? [[String: Any]])
        XCTAssertEqual(items.map { $0["success"] as? Bool }, [false, false, false])
        let reason = localizedErrorMessage(CommandError.badRequest(
            "grouped batch execution returned 1 result(s) for 3 item(s)"
        ))
        XCTAssertEqual(items.map { $0["error"] as? String }, [reason, reason, reason])
        XCTAssertFalse(ClaudeDelivery.isInFlight)
    }
}
