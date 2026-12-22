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

/// Twenty-five panes is the largest split measured on Rex (docs/context/rex-integration.md). The
/// batch limit is 25 as well, so a longer request is refused on either path and this bound decides
/// nothing today; if that limit grows, it keeps a pane count nobody measured on the per-row path.
public let rexPaneItemLimit = 25

public func shouldRunRexPaneBatch(arrangement: RexPlacementArrangement, itemCount: Int) -> Bool {
    arrangement == .pane && (1...rexPaneItemLimit).contains(itemCount)
}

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
public func runRexPaneBatch(
    _ commands: [String], activation: TabActivation, deadlineExceeded: () -> Bool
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
    return runRexPaneBatch(
        commands, activation: activation, rpc: RexRPC(cliPath: cliPath), open: runRexAppOpen,
        now: { ProcessInfo.processInfo.systemUptime }, sleep: Thread.sleep(forTimeInterval:),
        deadlineExceeded: deadlineExceeded
    )
}

func runRexPaneBatch(
    _ commands: [String], activation: TabActivation, rpc: RexRPC,
    open: (String, [String]) throws -> Void,
    now: () -> TimeInterval, sleep: (TimeInterval) -> Void,
    deadlineExceeded: () -> Bool
) -> [Result<TerminalSessionHandle, Error>] {
    guard !commands.isEmpty else { return [] }
    do {
        try checkRexBatchDeadline(deadlineExceeded)
        guard shouldRunRexPaneBatch(arrangement: .pane, itemCount: commands.count) else {
            throw CommandError.badRequest("Rex pane placement supports at most \(rexPaneItemLimit) items")
        }

        let target = try prepareRexWindow(
            layout: rexPaneLayout(itemCount: commands.count), activation: activation, rpc: rpc,
            open: open, now: now, sleep: sleep,
            deadlineExceeded: deadlineExceeded, reportInvalidCreatedWindow: true
        )
        let blockIDs = try rexPaneBlockIDs(
            target.window.blockIDs, count: commands.count, sessionID: target.sessionID
        )

        return zip(commands, blockIDs).map { command, blockID in
            Result {
                try sendRexCommand(
                    command, sessionID: target.sessionID, blockID: blockID, rpc: rpc,
                    now: now, sleep: sleep, deadlineExceeded: deadlineExceeded
                )
            }
        }
    } catch {
        return Array(repeating: .failure(CommandNotSent(error)), count: commands.count)
    }
}

func checkRexBatchDeadline(_ deadlineExceeded: () -> Bool) throws {
    if deadlineExceeded() {
        throw unsentBatchDeadline()
    }
}

/// Do not drop or reorder entries: position is the only link between a row and its pane, and a
/// shifted list would type commands into the wrong panes. Anything but `count` distinct, valid IDs
/// fails the batch.
private func rexPaneBlockIDs(_ ids: [String?], count: Int, sessionID: String) throws -> [String] {
    let error = TerminalError.rexRPCFailed(
        "The Rex tab was left open because the creation response did not identify \(count) distinct, valid blocks."
    )
    guard ids.count == count else { throw error }

    var blocks: [String] = []
    var seen: Set<String> = []
    for id in ids {
        guard let id, (try? rexBlockArguments(.write, sessionID: sessionID, blockID: id)) != nil,
              seen.insert(id).inserted else {
            throw error
        }
        blocks.append(id)
    }
    return blocks
}
