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
        var windowBlocks: [[String?]]?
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
                XCTAssertTrue((windowBlocks?.flatMap { $0 } ?? blockIDs).contains(args[6]))
                entry.blockID = args[6]
            }
            entries.append(entry)
            if entry.blockID != nil, let response = blockOverride?(entry) { return response }
            if let response = try overrides?(method) { return response }
            switch method {
            case "client.list":
                return (0, #"{"clients":[{"client_id":"client:123","info":{"kind":"app","platform":"macos"},"principal":{"kind":"peer"},"connection_state":"connected","session_ids":["session:111","session:222"]}]}"#, "")
            case "client.perform":
                return (0, #"{"performed_by":"client:123"}"#, "")
            case "session.create":
                let groups = windowBlocks ?? [blockIDs]
                let windows = groups.enumerated().map { index, blocks in
                    ["window_id": index == 0 ? "window:abc" : "window:\(index)",
                     "block_ids": blocks.map { $0 as Any? ?? NSNull() }] as [String: Any]
                }
                let data = try JSONSerialization.data(withJSONObject: [
                    "session_id": "session:123", "initial_windows": windows,
                ])
                return (0, String(decoding: data, as: UTF8.self), "")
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

    func testForegroundShowsSessionEvenWhenWriteFails() {
        let calls = Calls()
        calls.blockOverride = { $0.method == "write" ? (0, #"{"bytes_written":0}"#, "") : nil }
        XCTAssertThrowsError(try launch(calls, activation: .foreground)) {
            guard case TerminalError.rexRPCFailed(let message) = $0 else {
                return XCTFail("Expected the write error, got \($0)")
            }
            XCTAssertTrue(message.contains("write"))
        }
        XCTAssertEqual(calls.methods, ["client.list", "client.perform", "session.create", "input_mode", "write",
                                      "client.perform", "open"])
    }

    func testSelectionFailureStillActivatesAndKeepsWrittenHandles() throws {
        for isBatch in [false, true] {
            let calls = Calls()
            calls.overrides = { [weak calls] method in
                method == "client.perform" && calls?.entries.last?.params["action"] as? String == "session.select"
                    ? (1, "", "Selection failed") : nil
            }
            if isBatch {
                calls.blockIDs = paneBlocks.map(Optional.some)
                XCTAssertEqual(try launchPanes(calls, activation: .foreground).map(launchedBlock), paneBlocks)
            } else {
                XCTAssertEqual(try launchedBlock(.success(launch(calls, activation: .foreground))), block)
            }
            let first = ["client.list", "client.perform", "session.create", "input_mode", "write", "client.perform", "open"]
            XCTAssertEqual(calls.methods, isBatch ? first + ["input_mode", "write", "input_mode", "write"] : first)
        }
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
        XCTAssertEqual(calls.methods, ["client.list", "session.create", RexBlockMethod.inputMode.rawValue, RexBlockMethod.write.rawValue])
        let create = try XCTUnwrap(calls.entries.first { $0.method == "session.create" })
        XCTAssertNil(create.params["focus"])
        XCTAssertNil(create.params["session_id"])
    }

    func testForegroundWritesCommandBeforeShowingSession() throws {
        let calls = Calls()
        _ = try launch(calls, activation: .foreground)
        XCTAssertEqual(calls.methods, [
            "client.list", "client.perform", "session.create", RexBlockMethod.inputMode.rawValue, RexBlockMethod.write.rawValue,
            "client.perform", "open",
        ])
        XCTAssertEqual(calls.entries.first { $0.method == "client.perform" }?.params["action"] as? String, "client.update.status")
        let create = try XCTUnwrap(calls.entries.first { $0.method == "session.create" }?.params)
        XCTAssertNil(create["focus"])
        XCTAssertNil(create["session_id"])
        XCTAssertNotNil(UUID(uuidString: create["idempotency_key"] as? String ?? ""))
        let layout = try XCTUnwrap((create["initial_windows"] as? [[String: Any]])?.first?["layout"] as? [String: [String: String]])
        XCTAssertEqual(layout, ["block": ["flavor": "com.superlogical.terminal.shell"]])
        let selection = try XCTUnwrap(calls.entries.last { $0.method == "client.perform" }?.params)
        XCTAssertEqual(selection["client_id"] as? String, client)
        XCTAssertEqual(selection["action"] as? String, "session.select")
        XCTAssertEqual(selection["args"] as? [String: String], ["session_id": session, "window_id": window])
        XCTAssertEqual(calls.entries.first { $0.method == "write" }?.params["data"] as? String, command + "\r")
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
                guard method == "session.create", failures < 2 else { return nil }
                failures += 1
                if shouldRetry { throw CocoaError(.fileReadUnknown) }
                // Measured for a session Rex does not have.
                return (3, "", #"Error: stream response "control-1" failed: session session:123 not found (status=404 code=session_not_found)"#)
            }
            XCTAssertThrowsError(try launch(calls, activation: .background)) {
                guard case TerminalError.rexRPCFailed = ($0 as? CommandNotSent)?.underlying ?? $0 else { return XCTFail("Wrong error: \($0)") }
            }
            let requests = calls.entries.filter { $0.method == "session.create" }
            XCTAssertEqual(requests.count, shouldRetry ? 2 : 1)
            let key = requests.first?.params["idempotency_key"] as? String
            XCTAssertNotNil(UUID(uuidString: key ?? ""))
            XCTAssertTrue(requests.allSatisfy { $0.params["idempotency_key"] as? String == key })
        }
    }

    func testCreationRetriesALostReplyOnceWithTheSameKey() throws {
        // Measured from the bundled CLI when the connection closed after Rex had created the session.
        let lost = "Error: reading API control: reading control message: failed to get reader: failed to read frame header: EOF"
        for retryIsAnswered in [true, false] {
            let calls = Calls()
            var attempts = 0
            calls.overrides = { method in
                guard method == "session.create" else { return nil }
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
            let requests = calls.entries.filter { $0.method == "session.create" }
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
            XCTAssertEqual(calls.methods, ["client.list", "client.perform", "session.create", "input_mode", "write", "client.perform", "open"])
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
        _ calls: Calls, activation: TabActivation = .background, arrangement: RexPlacementArrangement = .pane,
        deadlineExceeded: () -> Bool = { false }
    ) -> [Result<TerminalSessionHandle, Error>] {
        runRexBatch(
            paneCommands, arrangement: arrangement, activation: activation,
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

    func testRexArrangementDefaultsAndBatchLimit() {
        XCTAssertEqual(RexPlacementStorageKey.arrangement, "rexPlacement.arrangement")
        for raw: String? in [nil, "", "workspace-per-item", "pane", "PANE"] {
            XCTAssertEqual(RexPlacementArrangement(storedValue: raw), .pane)
        }
        XCTAssertEqual(RexPlacementArrangement(storedValue: "tab"), .tab)
        XCTAssertEqual(rexBatchItemLimit, 25)
    }

    func testBackgroundPaneBatchCreatesOneLayoutAndWritesInResponseOrder() throws {
        let calls = Calls()
        calls.blockIDs = paneBlocks.map(Optional.some)
        let results = launchPanes(calls)
        XCTAssertEqual(calls.methods, [
            "client.list", "session.create", "input_mode", "write", "input_mode", "write", "input_mode", "write",
        ])
        let create = try XCTUnwrap(calls.entries.first { $0.method == "session.create" }?.params)
        XCTAssertNil(create["focus"])
        XCTAssertNil(create["session_id"])
        XCTAssertNotNil(UUID(uuidString: create["idempotency_key"] as? String ?? ""))
        let layout = try XCTUnwrap((create["initial_windows"] as? [[String: Any]])?.first?["layout"] as? [String: Any])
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
            "client.list", "client.perform", "session.create", "input_mode", "write", "client.perform", "open",
            "input_mode", "write", "input_mode", "write",
        ])
        let actions = calls.entries.filter { $0.method == "client.perform" }
        XCTAssertEqual(actions.map { $0.params["action"] as? String }, ["client.update.status", "session.select"])
        XCTAssertNil(calls.entries.first { $0.method == "session.create" }?.params["focus"])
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

    func testTabBatchCreatesOneSessionAndSelectsItsLastWindow() throws {
        for activation: TabActivation in [.background, .foreground] {
            let calls = Calls()
            calls.windowBlocks = paneBlocks.map { [$0] }
            let results = launchPanes(calls, activation: activation, arrangement: .tab)
            let creates = calls.entries.filter { $0.method == "session.create" }
            XCTAssertEqual(creates.count, 1)
            let layouts = try XCTUnwrap(creates.first?.params["initial_windows"] as? [[String: Any]])
            XCTAssertEqual(layouts as NSArray, Array(repeating: ["layout": rexPaneLayout(itemCount: 1)], count: 3) as NSArray)
            let writes = calls.entries.filter { $0.method == "write" }
            let writeOrder = [2, 0, 1]
            XCTAssertEqual(writes.map(\.blockID), writeOrder.map { paneBlocks[$0] })
            XCTAssertEqual(writes.map { $0.params["data"] as? String }, writeOrder.map { paneCommands[$0] + "\r" })
            XCTAssertEqual(try results.map(launchedBlock), paneBlocks)
            let foreground = ["client.list", "client.perform", "session.create", "input_mode", "write", "client.perform", "open"]
            let background = ["client.list", "session.create", "input_mode", "write"]
            XCTAssertEqual(calls.methods, (activation == .foreground ? foreground : background)
                + ["input_mode", "write", "input_mode", "write"])
            let selection = calls.entries.first { $0.params["action"] as? String == "session.select" }
            XCTAssertEqual(selection?.params["args"] as? [String: String],
                           activation == .foreground ? ["session_id": session, "window_id": "window:2"] : nil)
        }
    }

    func testTabBatchKeepsFailedWriteInItsOriginalRow() throws {
        let calls = Calls()
        calls.windowBlocks = paneBlocks.map { [$0] }
        calls.blockOverride = { entry in
            entry.method == "write" && entry.blockID == self.paneBlocks[0]
                ? (0, #"{"bytes_written":0}"#, "") : nil
        }
        let results = launchPanes(calls, arrangement: .tab)
        XCTAssertEqual(results.count, 3)
        guard case .failure(TerminalError.rexRPCFailed) = results[0] else {
            return XCTFail("Expected row 1 to report the write failure")
        }
        XCTAssertEqual(try results.dropFirst().map(launchedBlock), Array(paneBlocks.dropFirst(1)))
    }

    func testSingleRowTabBatchWritesOnce() throws {
        let calls = Calls()
        let results = runRexBatch(
            [command], arrangement: .tab, activation: .background,
            rpc: RexRPC(cliPath: "/test/rex", run: calls.run),
            open: calls.open, now: { calls.time }, sleep: { calls.time += $0 },
            deadlineExceeded: { false }
        )
        XCTAssertEqual(try results.map(launchedBlock), [block])
        XCTAssertEqual(calls.methods, ["client.list", "session.create", "input_mode", "write"])
    }

    func testBatchDoesNotRetryCreationAfterDeadline() {
        let calls = Calls()
        calls.overrides = { method in
            guard method == "session.create" else { return nil }
            calls.time = 1
            throw CocoaError(.fileReadUnknown)
        }
        let results = launchPanes(calls) { calls.time >= 1 }
        XCTAssertEqual(calls.methods, ["client.list", "session.create"])
        XCTAssertEqual(results.count, 3)
        results.forEach { assertDeadlineFailure($0) }
    }

    func testTabBatchRejectsMismatchedWindowOrBlockCountsBeforeWriting() {
        for windows in [[[paneBlocks[0]], [paneBlocks[1]]],
                        [[paneBlocks[0], paneBlocks[1]], [], [paneBlocks[2]]]] {
            let calls = Calls()
            calls.windowBlocks = windows.map { $0.map(Optional.some) }
            let results = launchPanes(calls, arrangement: .tab)
            XCTAssertEqual(calls.methods, ["client.list", "session.create"])
            XCTAssertEqual(results.count, 3)
            for result in results {
                guard case .failure(let error) = result else { return XCTFail("Expected creation response failure") }
                XCTAssertTrue(error is CommandNotSent)
                XCTAssertTrue(errorMessage(error).contains("creation response could not be read"))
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
            XCTAssertEqual(calls.methods, ["client.list", "session.create"])
            XCTAssertEqual(results.count, 3)
            for result in results {
                guard case .failure(let error) = result,
                      let proof = error as? CommandNotSent,
                      case TerminalError.rexRPCFailed(let message) = proof.underlying else {
                    return XCTFail("Expected Rex response failure")
                }
                XCTAssertTrue(message.contains("Rex reported success, but its creation response could not be read."), message)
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
            afterCreate.methods.contains("session.create")
        }
        XCTAssertEqual(afterCreateResults.count, 3)
        afterCreateResults.forEach { assertDeadlineFailure($0) }
        XCTAssertEqual(afterCreate.methods, ["client.list", "client.perform", "session.create"])

        for expiry in ["write", "session.select"] {
            let calls = Calls()
            calls.blockIDs = paneBlocks.map(Optional.some)
            let results = launchPanes(calls, activation: .foreground) {
                calls.entries.contains { $0.method == expiry || $0.params["action"] as? String == expiry }
            }
            XCTAssertEqual(results.count, 3)
            XCTAssertEqual(try launchedBlock(XCTUnwrap(results.first)), paneBlocks[0])
            results.dropFirst().forEach { assertDeadlineFailure($0) }
            let throughWrite = ["client.list", "client.perform", "session.create", "input_mode", "write"]
            XCTAssertEqual(calls.methods, expiry == "write" ? throughWrite : throughWrite + ["client.perform"])
        }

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
        XCTAssertEqual(afterGate.methods, ["client.list", "session.create", "input_mode", "write", "input_mode"])
    }

    /// An oversized command waits for raw mode, and the batch deadline ends that wait: no probe
    /// starts after it, and the row reports the deadline, not the raw-mode timeout.
    func testPaneBatchDeadlineEndsTheRawModeWait() {
        let calls = Calls()
        calls.blockIDs = paneBlocks.map(Optional.some)
        calls.overrides = { $0 == RexBlockMethod.inputMode.rawValue ? (0, #"{"canonical":true}"#, "") : nil }
        let oversized = String(repeating: "x", count: 1024)
        // Probes run at 0, 0.1 and 0.2 on the fake clock; the deadline passes during the third sleep.
        let results = runRexBatch(
            [oversized, oversized, oversized], arrangement: .pane, activation: .background,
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
