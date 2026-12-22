import Foundation
import XCTest
@testable import Core

final class RexLaunchTests: XCTestCase {
    private let session = "session:123"
    private let block = "block:456"
    private let window = "window:abc"
    private let client = "client:123"
    private let command = "printf '한글'"

    private final class Calls {
        struct Entry {
            let method: String
            let params: [String: Any]
            var blockID: String? = nil
        }

        var entries: [Entry] = []
        var blockIDs: [String?] = ["block:456"]
        var blockOverride: ((Entry) -> (Int32, String, String)?)?
        var time: TimeInterval = 0
        var methods: [String] { entries.map(\.method) }
        var overrides: ((String) throws -> (Int32, String, String)?)?

        func run(_ path: String, _ args: [String], _ input: String, _ timeout: TimeInterval) throws -> (Int32, String, String) {
            XCTAssertEqual(path, "/test/rex")
            XCTAssertGreaterThan(timeout, 0)
            let method = args[1] == "api" ? args[3] : args[7]
            let params = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(input.utf8)) as? [String: Any])
            var entry = Entry(method: method, params: params)
            if args[1] == "block" {
                XCTAssertEqual(Array(args[3...5]), ["-s", "session:123", "-b"])
                XCTAssertTrue(blockIDs.contains(args[6]))
                entry.blockID = args[6]
            }
            entries.append(entry)
            if entry.blockID != nil, let response = blockOverride?(entry) { return response }
            if let response = try overrides?(method) { return response }
            switch method {
            case "client.list":
                return (0, #"{"clients":[{"client_id":"client:123","info":{"kind":"app","platform":"macos"},"principal":{"kind":"peer"},"connection_state":"connected","session_ids":["session:111","session:123"]}]}"#, "")
            case "client.perform":
                return (0, #"{"performed_by":"client:123"}"#, "")
            case "session.new_window":
                let ids = try JSONEncoder().encode(blockIDs)
                return (0, #"{"window_id":"window:abc","block_ids":\#(String(decoding: ids, as: UTF8.self)),"revision":2}"#, "")
            case "session.create":
                return (0, #"{"session_id":"session:123","initial_windows":[{"window_id":"window:abc","block_ids":["block:456"]}]}"#, "")
            case "input_mode":
                return (0, #"{"echo":false,"canonical":false,"signals":false}"#, "")
            case "write":
                let data = try XCTUnwrap(params["data"] as? String)
                return (0, #"{"bytes_written":\#(data.utf8.count)}"#, "")
            default:
                XCTFail("Unexpected method \(method)")
                return (1, "", "unexpected method")
            }
        }

        func open(_ path: String, _ args: [String]) throws {
            XCTAssertEqual(path, "/usr/bin/open")
            XCTAssertEqual(args, ["-b", "com.superlogical.rex"])
            entries.append(Entry(method: "open", params: [:]))
        }
    }

    private func launch(
        _ calls: Calls, activation: TabActivation, command: String? = nil
    ) throws -> TerminalSessionHandle {
        try runInRex(
            command ?? self.command, activation: activation,
            rpc: RexRPC(cliPath: "/test/rex", run: calls.run),
            open: calls.open, now: { calls.time }, sleep: { calls.time += $0 }
        )
    }

    func testForegroundRefusalCreatesNothing() {
        let calls = Calls()
        calls.overrides = { method in
            guard method == "client.perform" else { return nil }
            return (1, "", #"Error: stream response "control-1" failed: Rex.app is not accepting actions. Turn on Remote Control in its Settings under General. (status=403 code=refused)"#)
        }
        XCTAssertThrowsError(try launch(calls, activation: .foreground)) {
            guard case TerminalError.rexRemoteControlOff = ($0 as? CommandNotSent)?.underlying ?? $0 else { return XCTFail("Wrong error: \($0)") }
        }
        XCTAssertEqual(calls.methods, ["client.list", "client.perform"])
        XCTAssertEqual(calls.entries.last?.params["action"] as? String, "client.update.status")
    }

    func testBackgroundNeverUsesClientActionsOrAppActivation() throws {
        let calls = Calls()
        let handle = try launch(calls, activation: .background)
        guard case .rex(let actualSession, let actualBlock, let cli) = handle else {
            return XCTFail("Expected a Rex session handle")
        }
        XCTAssertEqual(actualSession, session)
        XCTAssertEqual(actualBlock, block)
        XCTAssertEqual(cli, "/test/rex")
        XCTAssertEqual(calls.methods, ["client.list", "session.new_window", RexBlockMethod.inputMode.rawValue, RexBlockMethod.write.rawValue])
        let create = try XCTUnwrap(calls.entries.first { $0.method == "session.new_window" })
        XCTAssertEqual(create.params["focus"] as? Bool, false)
        XCTAssertEqual(create.params["session_id"] as? String, session)
    }

    func testForegroundChecksCreatesSelectsActivatesAndWritesInOrder() throws {
        let calls = Calls()
        _ = try launch(calls, activation: .foreground)
        XCTAssertEqual(calls.methods, [
            "client.list", "client.perform", "session.new_window", "client.perform", "open",
            RexBlockMethod.inputMode.rawValue, RexBlockMethod.write.rawValue,
        ])
        XCTAssertEqual(calls.entries.first { $0.method == "client.perform" }?.params["action"] as? String, "client.update.status")
        let create = try XCTUnwrap(calls.entries.first { $0.method == "session.new_window" }?.params)
        XCTAssertEqual(create["focus"] as? Bool, true)
        XCTAssertEqual(create["session_id"] as? String, session)
        XCTAssertNotNil(UUID(uuidString: create["idempotency_key"] as? String ?? ""))
        let layout = try XCTUnwrap(create["layout"] as? [String: [String: String]])
        XCTAssertEqual(layout, ["block": ["flavor": "com.superlogical.terminal.shell"]])
        let selection = try XCTUnwrap(calls.entries.last { $0.method == "client.perform" }?.params)
        XCTAssertEqual(selection["client_id"] as? String, client)
        XCTAssertEqual(selection["action"] as? String, "session.select")
        XCTAssertEqual(selection["args"] as? [String: String], ["session_id": session, "window_id": window])
        XCTAssertEqual(calls.entries.last?.params["data"] as? String, command + "\r")
    }

    func testBackgroundWithoutClientOrServerRefusesBeforeAnySideEffect() {
        for result: (Int32, String, String) in [
            (0, #"{"clients":[]}"#, ""),
            (4, "", "Error: no Rex server is running at /tmp/rex.sock, and autostart is disabled"),
        ] {
            let calls = Calls()
            calls.overrides = { $0 == "client.list" ? result : nil }
            XCTAssertThrowsError(try launch(calls, activation: .background)) {
                guard case TerminalError.backgroundNeedsARunningTerminal("Rex") = ($0 as? CommandNotSent)?.underlying ?? $0 else {
                    return XCTFail("Wrong error: \($0)")
                }
            }
            XCTAssertEqual(calls.methods, ["client.list"])
        }
    }

    func testForegroundStartsOnceAndPollsUntilClientAppears() throws {
        let calls = Calls()
        var reads = 0
        calls.overrides = { method in
            guard method == "client.list" else { return nil }
            reads += 1
            if reads == 1 { return (0, #"{"clients":[]}"#, "") }
            if reads == 2 { return (4, "", "Error: no Rex server is running at /tmp/rex.sock, and autostart is disabled") }
            return nil
        }
        _ = try launch(calls, activation: .foreground)
        XCTAssertEqual(Array(calls.methods.prefix(5)), ["client.list", "open", "client.list", "client.list", "client.perform"])
        XCTAssertEqual(calls.methods.filter { $0 == "open" }.count, 2)
        XCTAssertGreaterThan(calls.time, 0)
    }

    func testCreationRetriesASubprocessFailureOnceWithTheSameKeyButNotARejection() throws {
        for shouldRetry in [true, false] {
            let calls = Calls()
            var failures = 0
            calls.overrides = { method in
                guard method == "session.new_window", failures < 2 else { return nil }
                failures += 1
                if shouldRetry { throw CocoaError(.fileReadUnknown) }
                // Measured for a session Rex does not have.
                return (3, "", #"Error: stream response "control-1" failed: session session:123 not found (status=404 code=session_not_found)"#)
            }
            XCTAssertThrowsError(try launch(calls, activation: .background)) {
                guard case TerminalError.rexRPCFailed = ($0 as? CommandNotSent)?.underlying ?? $0 else { return XCTFail("Wrong error: \($0)") }
            }
            let requests = calls.entries.filter { $0.method == "session.new_window" }
            XCTAssertEqual(requests.count, shouldRetry ? 2 : 1)
            let key = requests.first?.params["idempotency_key"] as? String
            XCTAssertNotNil(UUID(uuidString: key ?? ""))
            XCTAssertTrue(requests.allSatisfy { $0.params["idempotency_key"] as? String == key })
        }
    }

    func testCreationRetriesALostReplyOnceWithTheSameKey() throws {
        // Measured from the bundled CLI when the connection closed after Rex had created the tab.
        let lost = "Error: reading API control: reading control message: failed to get reader: failed to read frame header: EOF"
        for retryIsAnswered in [true, false] {
            let calls = Calls()
            var attempts = 0
            calls.overrides = { method in
                guard method == "session.new_window" else { return nil }
                attempts += 1
                return attempts == 1 || !retryIsAnswered ? (1, "", lost) : nil
            }
            if retryIsAnswered {
                guard case .rex(_, let actualBlock, _) = try launch(calls, activation: .background) else {
                    return XCTFail("Expected a Rex session handle")
                }
                XCTAssertEqual(actualBlock, block)
            } else {
                XCTAssertThrowsError(try launch(calls, activation: .background)) {
                    guard case TerminalError.rexRPCFailed(let message) = ($0 as? CommandNotSent)?.underlying ?? $0 else { return XCTFail("Wrong error: \($0)") }
                    XCTAssertTrue(message.contains(lost), message)
                }
            }
            let requests = calls.entries.filter { $0.method == "session.new_window" }
            XCTAssertEqual(requests.count, 2)
            let key = requests.first?.params["idempotency_key"] as? String
            XCTAssertNotNil(UUID(uuidString: key ?? ""))
            XCTAssertTrue(requests.allSatisfy { $0.params["idempotency_key"] as? String == key })
            XCTAssertEqual(
                calls.methods.filter { $0 == RexBlockMethod.write.rawValue }.count, retryIsAnswered ? 1 : 0
            )
        }
    }

    func testOversizedPayloadNeverWritesWhenCanonicalPersists() {
        let calls = Calls()
        calls.overrides = { $0 == RexBlockMethod.inputMode.rawValue ? (0, #"{"canonical":true}"#, "") : nil }
        XCTAssertThrowsError(try launch(calls, activation: .background, command: String(repeating: "x", count: 1024))) {
            guard case TerminalError.rexRPCFailed(let message) = ($0 as? CommandNotSent)?.underlying ?? $0 else { return XCTFail("Wrong error: \($0)") }
            XCTAssertTrue(message.contains("1025"))
            XCTAssertEqual(failureResponse($0)["command_not_sent"] as? Bool, true)
        }
        XCTAssertGreaterThanOrEqual(calls.time, 10)
        XCTAssertGreaterThan(calls.methods.filter { $0 == RexBlockMethod.inputMode.rawValue }.count, 1)
        XCTAssertFalse(calls.methods.contains(RexBlockMethod.write.rawValue))
    }

    func testSessionlessClientCreatesInitialWindowOnlyInForeground() throws {
        for activation: TabActivation in [.foreground, .background] {
            let calls = Calls()
            calls.overrides = { method in
                guard method == "client.list" else { return nil }
                return (0, #"{"clients":[{"client_id":"client:123","info":{"kind":"app","platform":"macos"},"principal":{"kind":"peer"},"session_ids":[]}]}"#, "")
            }
            if activation == .background {
                XCTAssertThrowsError(try launch(calls, activation: activation)) {
                    guard case TerminalError.backgroundNeedsARunningTerminal("Rex") = ($0 as? CommandNotSent)?.underlying ?? $0 else {
                        return XCTFail("Wrong error: \($0)")
                    }
                }
                XCTAssertEqual(calls.methods, ["client.list"])
                continue
            }
            _ = try launch(calls, activation: activation)
            XCTAssertEqual(Array(calls.methods.prefix(5)), ["client.list", "client.perform", "session.create", "client.perform", "open"])
            let create = try XCTUnwrap(calls.entries.first { $0.method == "session.create" }?.params)
            XCTAssertNotNil(UUID(uuidString: create["idempotency_key"] as? String ?? ""))
            XCTAssertEqual(create["initial_windows"] as? [[String: [String: [String: String]]]], [
                ["layout": ["block": ["flavor": "com.superlogical.terminal.shell"]]],
            ])
            let selection = calls.entries.last { $0.method == "client.perform" }
            XCTAssertEqual(selection?.params["args"] as? [String: String], ["session_id": session, "window_id": window])
        }
    }
    private let paneBlocks = ["block:abc", "block:456", "block:123"]
    private let paneCommands = ["printf 'first'", "printf '둘째'", "printf 'third'"]

    private func launchPanes(
        _ calls: Calls, activation: TabActivation = .background,
        deadlineExceeded: () -> Bool = { false }
    ) -> [Result<TerminalSessionHandle, Error>] {
        runRexPaneBatch(
            paneCommands, activation: activation,
            rpc: RexRPC(cliPath: "/test/rex", run: calls.run),
            open: calls.open, now: { calls.time }, sleep: { calls.time += $0 },
            deadlineExceeded: deadlineExceeded
        )
    }

    private func launchedBlock(_ result: Result<TerminalSessionHandle, Error>) throws -> String {
        guard case let .rex(actualSession, blockID, cli) = try result.get() else {
            XCTFail("Expected a Rex handle")
            return ""
        }
        XCTAssertEqual(actualSession, session)
        XCTAssertEqual(cli, "/test/rex")
        return blockID
    }

    private func assertDeadlineFailure(
        _ result: Result<TerminalSessionHandle, Error>, file: StaticString = #filePath, line: UInt = #line
    ) {
        guard case .failure(let error) = result,
              let proof = error as? CommandNotSent,
              case .badRequest(let message) = proof.underlying as? CommandError else {
            return XCTFail("Expected deadline failure, got \(result)", file: file, line: line)
        }
        XCTAssertEqual(message, batchResponseDeadlineExceededMessage, file: file, line: line)
    }

    func testPaneLayoutBalancesEverySplitInDepthFirstOrder() throws {
        func check(_ layout: [String: Any], count: Int, depth: Int = 0) throws -> Int {
            if count == 1 {
                XCTAssertEqual(layout as? [String: [String: String]], [
                    "block": ["flavor": "com.superlogical.terminal.shell"],
                ])
                return 1
            }
            XCTAssertEqual(Set(layout.keys), ["split"])
            let split = try XCTUnwrap(layout["split"] as? [String: Any])
            XCTAssertEqual(Set(split.keys), ["direction", "ratio", "before", "after"])
            XCTAssertEqual(split["direction"] as? String, depth.isMultiple(of: 2) ? "horizontal" : "vertical")
            let first = (count + 1) / 2
            XCTAssertEqual(try XCTUnwrap(split["ratio"] as? Double), Double(first) / Double(count), accuracy: 1e-12)
            let before = try XCTUnwrap(split["before"] as? [String: Any])
            let after = try XCTUnwrap(split["after"] as? [String: Any])
            return try check(before, count: first, depth: depth + 1)
                + check(after, count: count - first, depth: depth + 1)
        }
        XCTAssertEqual(try check(rexPaneLayout(itemCount: 3), count: 3), 3)
        XCTAssertEqual(try check(rexPaneLayout(itemCount: 25), count: 25), 25)
    }

    func testRexArrangementDefaultsAndPaneRoutingBounds() {
        XCTAssertEqual(RexPlacementStorageKey.arrangement, "rexPlacement.arrangement")
        for raw: String? in [nil, "", "workspace-per-item", "pane", "PANE"] {
            XCTAssertEqual(RexPlacementArrangement(storedValue: raw), .pane)
        }
        XCTAssertEqual(RexPlacementArrangement(storedValue: "tab"), .tab)
        XCTAssertEqual(rexPaneItemLimit, 25)
        for (count, expected) in [(0, false), (1, true), (25, true), (26, false)] {
            XCTAssertEqual(shouldRunRexPaneBatch(arrangement: .pane, itemCount: count), expected)
        }
        XCTAssertFalse(shouldRunRexPaneBatch(arrangement: .tab, itemCount: 3))
    }

    func testBackgroundPaneBatchCreatesOneLayoutAndWritesInResponseOrder() throws {
        let calls = Calls()
        calls.blockIDs = paneBlocks.map(Optional.some)
        let results = launchPanes(calls)
        XCTAssertEqual(calls.methods, [
            "client.list", "session.new_window", "input_mode", "write", "input_mode", "write", "input_mode", "write",
        ])
        let create = try XCTUnwrap(calls.entries.first { $0.method == "session.new_window" }?.params)
        XCTAssertEqual(create["focus"] as? Bool, false)
        XCTAssertEqual(create["session_id"] as? String, session)
        XCTAssertNotNil(UUID(uuidString: create["idempotency_key"] as? String ?? ""))
        let layout = try XCTUnwrap(create["layout"] as? [String: Any])
        XCTAssertEqual(layout as NSDictionary, rexPaneLayout(itemCount: 3) as NSDictionary)
        let writes = calls.entries.filter { $0.method == "write" }
        XCTAssertEqual(writes.map(\.blockID), paneBlocks.map(Optional.some))
        XCTAssertEqual(writes.map { $0.params["data"] as? String }, paneCommands.map { $0 + "\r" })
        XCTAssertEqual(try results.map(launchedBlock), paneBlocks)
    }

    func testForegroundPaneBatchChecksPermissionSelectsAndActivatesOnce() throws {
        let calls = Calls()
        calls.blockIDs = paneBlocks.map(Optional.some)
        XCTAssertEqual(try launchPanes(calls, activation: .foreground).map(launchedBlock), paneBlocks)
        XCTAssertEqual(calls.methods, [
            "client.list", "client.perform", "session.new_window", "client.perform", "open",
            "input_mode", "write", "input_mode", "write", "input_mode", "write",
        ])
        let actions = calls.entries.filter { $0.method == "client.perform" }
        XCTAssertEqual(actions.map { $0.params["action"] as? String }, ["client.update.status", "session.select"])
        XCTAssertEqual(calls.entries.first { $0.method == "session.new_window" }?.params["focus"] as? Bool, true)
        XCTAssertEqual(actions.last?.params["args"] as? [String: String], ["session_id": session, "window_id": window])

        let denied = Calls()
        denied.overrides = { method in
            guard method == "client.perform" else { return nil }
            return (1, "", #"Error: stream response "control-1" failed: Rex.app is not accepting actions. Turn on Remote Control in its Settings under General. (status=403 code=refused)"#)
        }
        let results = launchPanes(denied, activation: .foreground)
        XCTAssertEqual(denied.methods, ["client.list", "client.perform"])
        XCTAssertEqual(results.count, 3)
        for result in results {
            guard case .failure(let error) = result,
                  let proof = error as? CommandNotSent,
                  case TerminalError.rexRemoteControlOff = proof.underlying else {
                return XCTFail("Expected Remote Control refusal")
            }
        }
    }

    func testUnusablePaneBlockIDsFailTheWholeBatchBeforeAnyWrite() {
        for blockIDs: [String?] in [
            [paneBlocks[0], paneBlocks[1]],
            [paneBlocks[0], nil, paneBlocks[2]],
            [paneBlocks[0], paneBlocks[1], paneBlocks[0]],
            [nil, paneBlocks[1], paneBlocks[2]],
            [paneBlocks[0], "invalid", paneBlocks[2]],
        ] {
            let calls = Calls()
            calls.blockIDs = blockIDs
            let results = launchPanes(calls)
            XCTAssertEqual(calls.methods, ["client.list", "session.new_window"])
            XCTAssertEqual(results.count, 3)
            for result in results {
                guard case .failure(let error) = result,
                      let proof = error as? CommandNotSent,
                      case TerminalError.rexRPCFailed(let message) = proof.underlying else {
                    return XCTFail("Expected Rex response failure")
                }
                let expected = blockIDs[0] == nil
                    ? "Rex reported success, but its creation response could not be read. Anything it created was left in place."
                    : "The Rex tab was left open"
                XCTAssertTrue(message.contains(expected), message)
            }
        }
    }

    func testPaneWriteFailureLeavesTheOtherItemsSuccessful() throws {
        let calls = Calls()
        calls.blockIDs = paneBlocks.map(Optional.some)
        calls.blockOverride = { [paneBlocks] entry in
            guard entry.method == "write", entry.blockID == paneBlocks[1] else { return nil }
            return (0, #"{"bytes_written":0}"#, "")
        }
        let results = launchPanes(calls)
        guard results.count == 3 else { return XCTFail("Expected three item results") }
        XCTAssertEqual(try launchedBlock(results[0]), paneBlocks[0])
        guard case .failure(TerminalError.rexRPCFailed(let message)) = results[1] else {
            return XCTFail("Expected write failure for the middle pane")
        }
        XCTAssertTrue(message.contains("write failure"), message)
        if case .failure(let error) = results[1] {
            XCTAssertNil(failureResponse(error)["command_not_sent"])
        }
        XCTAssertEqual(try launchedBlock(results[2]), paneBlocks[2])
        XCTAssertEqual(calls.entries.filter { $0.method == "write" }.map(\.blockID), paneBlocks.map(Optional.some))
    }

    func testPaneBatchDeadlinePreservesCompletedWritesAndStopsUnstartedEffects() throws {
        let expired = Calls()
        let expiredResults = launchPanes(expired, activation: .foreground, deadlineExceeded: { true })
        XCTAssertEqual(expiredResults.count, 3)
        expiredResults.forEach { assertDeadlineFailure($0) }
        XCTAssertTrue(expired.entries.isEmpty)

        let beforeCreate = Calls()
        let beforeCreateResults = launchPanes(beforeCreate, activation: .foreground) {
            beforeCreate.methods.contains("client.perform")
        }
        XCTAssertEqual(beforeCreateResults.count, 3)
        beforeCreateResults.forEach { assertDeadlineFailure($0) }
        XCTAssertEqual(beforeCreate.methods, ["client.list", "client.perform"])

        let afterCreate = Calls()
        afterCreate.blockIDs = paneBlocks.map(Optional.some)
        let afterCreateResults = launchPanes(afterCreate, activation: .foreground) {
            afterCreate.methods.contains("session.new_window")
        }
        XCTAssertEqual(afterCreateResults.count, 3)
        afterCreateResults.forEach { assertDeadlineFailure($0) }
        XCTAssertEqual(afterCreate.methods, ["client.list", "client.perform", "session.new_window"])

        let afterSelect = Calls()
        afterSelect.blockIDs = paneBlocks.map(Optional.some)
        let afterSelectResults = launchPanes(afterSelect, activation: .foreground) {
            afterSelect.entries.contains { $0.params["action"] as? String == "session.select" }
        }
        XCTAssertEqual(afterSelectResults.count, 3)
        afterSelectResults.forEach { assertDeadlineFailure($0) }
        XCTAssertEqual(afterSelect.methods, ["client.list", "client.perform", "session.new_window", "client.perform"])

        let noClients = (Int32(0), #"{"clients":[]}"#, "")
        let beforeOpen = Calls()
        beforeOpen.overrides = { $0 == "client.list" ? noClients : nil }
        let beforeOpenResults = launchPanes(beforeOpen, activation: .foreground) {
            beforeOpen.methods.contains("client.list")
        }
        XCTAssertEqual(beforeOpenResults.count, 3)
        beforeOpenResults.forEach { assertDeadlineFailure($0) }
        XCTAssertEqual(beforeOpen.methods, ["client.list"])

        let afterOpen = Calls()
        afterOpen.overrides = { [weak afterOpen] method in
            method == "client.list" && afterOpen?.entries.count == 1 ? noClients : nil
        }
        let afterOpenResults = launchPanes(afterOpen, activation: .foreground) {
            afterOpen.methods.contains("open")
        }
        XCTAssertEqual(afterOpenResults.count, 3)
        afterOpenResults.forEach { assertDeadlineFailure($0) }
        XCTAssertEqual(afterOpen.methods, ["client.list", "open"])

        let afterGate = Calls()
        afterGate.blockIDs = paneBlocks.map(Optional.some)
        let afterGateResults = launchPanes(afterGate) {
            afterGate.entries.contains { $0.method == "input_mode" && $0.blockID == self.paneBlocks[1] }
        }
        XCTAssertEqual(afterGateResults.count, 3)
        XCTAssertEqual(try launchedBlock(XCTUnwrap(afterGateResults.first)), paneBlocks[0])
        afterGateResults.dropFirst().forEach { assertDeadlineFailure($0) }
        XCTAssertEqual(afterGate.methods, ["client.list", "session.new_window", "input_mode", "write", "input_mode"])
    }

    /// An oversized command waits for raw mode, and the batch deadline ends that wait: no probe
    /// starts after it, and the row reports the deadline, not the raw-mode timeout.
    func testPaneBatchDeadlineEndsTheRawModeWait() {
        let calls = Calls()
        calls.blockIDs = paneBlocks.map(Optional.some)
        calls.overrides = { $0 == RexBlockMethod.inputMode.rawValue ? (0, #"{"canonical":true}"#, "") : nil }
        let oversized = String(repeating: "x", count: 1024)
        // Probes run at 0, 0.1 and 0.2 on the fake clock; the deadline passes during the third sleep.
        let results = runRexPaneBatch(
            [oversized, oversized, oversized], activation: .background,
            rpc: RexRPC(cliPath: "/test/rex", run: calls.run),
            open: calls.open, now: { calls.time }, sleep: { calls.time += $0 },
            deadlineExceeded: { calls.time >= 0.25 }
        )
        XCTAssertEqual(results.count, 3)
        results.forEach { assertDeadlineFailure($0) }
        XCTAssertEqual(calls.methods.filter { $0 == RexBlockMethod.inputMode.rawValue }.count, 3)
        XCTAssertFalse(calls.methods.contains(RexBlockMethod.write.rawValue))
    }
}
