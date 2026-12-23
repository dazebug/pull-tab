import Foundation

public enum RexPlacementStorageKey {
    public static let arrangement = "rexPlacement.arrangement"
}

public enum RexPlacementArrangement: String {
    case pane
    case tab

    public init(storedValue: String?) {
        self = storedValue.flatMap(RexPlacementArrangement.init(rawValue:)) ?? .pane
    }
}

/// Rex session creation was measured with up to 25 panes in one tab and 25 separate tabs.
public let rexBatchItemLimit = 25

func rexPaneLayout(itemCount: Int) -> [String: Any] {
    precondition(itemCount > 0)

    func layout(count: Int, depth: Int) -> [String: Any] {
        guard count > 1 else {
            return ["block": ["flavor": "com.superlogical.terminal.shell"]]
        }
        let first = (count + 1) / 2
        let split: [String: Any] = [
            "direction": depth.isMultiple(of: 2) ? "horizontal" : "vertical",
            "ratio": Double(first) / Double(count),
            "before": layout(count: first, depth: depth + 1),
            "after": layout(count: count - first, depth: depth + 1),
        ]
        return ["split": split]
    }

    return layout(count: itemCount, depth: 0)
}

/// Returns one result per command, in order. A failure before the first send (the deadline,
/// creation, an unusable block list) becomes every row's result; from then on each row fails alone.
public func runRexBatch(
    _ commands: [String], arrangement: RexPlacementArrangement, activation: TabActivation, deadlineExceeded: () -> Bool
) -> [Result<TerminalSessionHandle, Error>] {
    guard !commands.isEmpty else { return [] }
    do {
        try checkRexBatchDeadline(deadlineExceeded)
    } catch {
        return Array(repeating: .failure(CommandNotSent(error)), count: commands.count)
    }
    guard let cliPath = findRexCLI() else {
        return Array(repeating: .failure(CommandNotSent(TerminalError.rexNotFound)), count: commands.count)
    }
    return runRexBatch(
        commands, arrangement: arrangement, activation: activation, rpc: RexRPC(cliPath: cliPath), open: runRexAppOpen,
        now: { ProcessInfo.processInfo.systemUptime }, sleep: Thread.sleep(forTimeInterval:),
        deadlineExceeded: deadlineExceeded
    )
}

func runRexBatch(
    _ commands: [String], arrangement: RexPlacementArrangement, activation: TabActivation, rpc: RexRPC,
    open: (String, [String]) throws -> Void,
    now: () -> TimeInterval, sleep: (TimeInterval) -> Void,
    deadlineExceeded: () -> Bool
) -> [Result<TerminalSessionHandle, Error>] {
    guard !commands.isEmpty else { return [] }
    do {
        try checkRexBatchDeadline(deadlineExceeded)
        guard commands.count <= rexBatchItemLimit else {
            throw CommandError.badRequest("Rex grouped placement supports at most \(rexBatchItemLimit) items")
        }

        let blockCounts = arrangement == .pane ? [commands.count] : Array(repeating: 1, count: commands.count)
        let target = try prepareRexSession(
            blockCounts: blockCounts, activation: activation, rpc: rpc,
            open: open, now: now, sleep: sleep, deadlineExceeded: deadlineExceeded
        )
        let blockIDs = target.windows.flatMap(\.blockIDs)

        func sendRow(_ index: Int) -> Result<TerminalSessionHandle, Error> {
            Result {
                try sendRexCommand(
                    commands[index], sessionID: target.sessionID, blockID: blockIDs[index], rpc: rpc,
                    now: now, sleep: sleep, deadlineExceeded: deadlineExceeded
                )
            }
        }
        guard arrangement == .tab else { return commands.indices.map(sendRow) }
        // Write to the last tab first. It is the active one, in a background session too, so the person can type there as
        // soon as the session shows, and what they type would run in front of a command written later.
        let lastResult = sendRow(commands.count - 1)
        var results = commands.indices.dropLast().map(sendRow)
        results.append(lastResult)
        return results
    } catch {
        return Array(repeating: .failure(CommandNotSent(error)), count: commands.count)
    }
}

func checkRexBatchDeadline(_ deadlineExceeded: () -> Bool) throws {
    if deadlineExceeded() {
        throw unsentBatchDeadline()
    }
}
