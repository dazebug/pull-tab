import Foundation

public func runInRex(_ command: String, activation: TabActivation) throws -> TerminalSessionHandle {
    guard let cliPath = findRexCLI() else { throw CommandNotSent(TerminalError.rexNotFound) }
    return try runInRex(
        command, activation: activation, rpc: RexRPC(cliPath: cliPath),
        open: runRexAppOpen,
        now: { ProcessInfo.processInfo.systemUptime }, sleep: Thread.sleep(forTimeInterval:)
    )
}

func runRexAppOpen(_ path: String, _ arguments: [String]) throws {
    let result = try runProcess(path, arguments, timeout: 5)
    guard result.status == 0 else {
        throw RexControlError.commandFailed(result.status, result.stderr)
    }
}

func runInRex(
    _ command: String, activation: TabActivation, rpc: RexRPC,
    open: (String, [String]) throws -> Void,
    now: () -> TimeInterval, sleep: (TimeInterval) -> Void
) throws -> TerminalSessionHandle {
    let target = try withCommandUnsent { try prepareRexSession(
        blockCounts: [1], activation: activation, rpc: rpc, open: open, now: now, sleep: sleep
    ) }
    defer {
        showRexSession(target, activation: activation, rpc: rpc, open: open)
    }
    return try sendRexCommand(
        command, sessionID: target.sessionID, blockID: target.windows[0].blockIDs[0],
        rpc: rpc, now: now, sleep: sleep
    )
}

struct RexPreparedSession {
    let clientID: String
    let sessionID: String
    let windows: [RexCreatedWindow]
}

func prepareRexSession(
    blockCounts: [Int], activation: TabActivation, rpc: RexRPC,
    open: (String, [String]) throws -> Void,
    now: () -> TimeInterval, sleep: (TimeInterval) -> Void,
    deadlineExceeded: () -> Bool = { false }
) throws -> RexPreparedSession {
    func openApp() throws {
        try open("/usr/bin/open", ["-b", rexBundleID])
    }

    let client = try rexLaunchClient(
        rpc: rpc, activation: activation, openApp: openApp, now: now, sleep: sleep,
        deadlineExceeded: deadlineExceeded
    )
    if activation == .foreground {
        // Asked before anything is created: a refusal found afterwards would leave a session behind.
        do {
            _ = try rexClientPerformance(from: rpc.call(.clientPerform, parameters: [
                "client_id": client.id, "action": "client.update.status",
            ]))
        } catch RexControlError.remoteControlOff {
            throw TerminalError.rexRemoteControlOff
        } catch {
            throw TerminalError.rexRPCFailed("client.update.status: \(errorMessage(error))")
        }
    } else if !client.hasSessions {
        // Creating the first session has not been measured for unexpected window activation.
        throw TerminalError.backgroundNeedsARunningTerminal("Rex")
    }

    let target = try createRexLaunchTarget(
        rpc: rpc, blockCounts: blockCounts, deadlineExceeded: deadlineExceeded
    )
    try checkRexBatchDeadline(deadlineExceeded)
    return RexPreparedSession(clientID: client.id, sessionID: target.sessionID, windows: target.windows)
}

func showRexSession(
    _ target: RexPreparedSession, activation: TabActivation, rpc: RexRPC,
    open: (String, [String]) throws -> Void, deadlineExceeded: () -> Bool = { false }
) {
    guard activation == .foreground, !deadlineExceeded() else { return }
    do {
        _ = try rexClientPerformance(from: rpc.call(.clientPerform, parameters: [
            "client_id": target.clientID, "action": "session.select",
            "args": ["session_id": target.sessionID, "window_id": target.windows[target.windows.count - 1].windowID],
        ]))
    } catch {
        checkoutLog("Rex created the session, but session.select failed: \(errorMessage(error))")
    }
    guard !deadlineExceeded() else { return }
    do {
        try open("/usr/bin/open", ["-b", rexBundleID])
    } catch {
        checkoutLog("Rex created the session, but app activation failed: \(errorMessage(error))")
    }
}

func sendRexCommand(
    _ command: String, sessionID: String, blockID: String, rpc: RexRPC,
    now: () -> TimeInterval, sleep: (TimeInterval) -> Void,
    deadlineExceeded: () -> Bool = { false }
) throws -> TerminalSessionHandle {
    try checkRexBatchDeadline(deadlineExceeded)
    let payload = command + claudeSubmitKey
    let gate = awaitShellReading(
        payloadByteCount: payload.utf8.count, now: now, sleep: sleep, stopWaiting: deadlineExceeded
    ) {
        guard let response = try? rpc.call(
            .inputMode, sessionID: sessionID, blockID: blockID, timeout: 1
        ), let canonical = try? rexCanonicalMode(from: response) else { return nil }
        return !canonical
    }
    // The batch deadline outranks the gate's answer: a wait it cut short, and a raw-mode timeout
    // that arrives together with it, both report the deadline.
    try checkRexBatchDeadline(deadlineExceeded)
    switch gate {
    case .send, .sendDespiteCanonical:
        break
    case .refuseTooLong:
        throw CommandNotSent(TerminalError.rexRPCFailed(
            "The Rex session was left open. Its shell did not confirm raw mode within "
                + "\(Int(shellReadingWaitTimeout))s, so the \(payload.utf8.count)-byte command was not sent "
                + "(the canonical line limit is \(darwinCanonicalLineLimit) bytes)."
        ))
    case .waitLonger:
        throw CommandNotSent(TerminalError.rexRPCFailed("The Rex session was left open. The shell-reading wait did not finish."))
    }

    do {
        let response = try rpc.call(
            .write, sessionID: sessionID, blockID: blockID,
            parameters: ["data": payload], proveCommandUnsent: true
        )
        try rexValidateWrite(from: response, text: payload)
    } catch {
        let failure = TerminalError.rexRPCFailed("The Rex session was left open after a command write failure: \(errorMessage(error))")
        if error is CommandNotSent { throw CommandNotSent(failure) }
        throw failure
    }
    return .rex(sessionID: sessionID, blockID: blockID, cliPath: rpc.cliPath)
}

private func rexLaunchClient(
    rpc: RexRPC, activation: TabActivation, openApp: () throws -> Void,
    now: () -> TimeInterval, sleep: (TimeInterval) -> Void, deadlineExceeded: () -> Bool
) throws -> RexLocalMacClient {
    func observe(timeout: TimeInterval = 5) throws -> RexLocalMacClient? {
        do {
            return try rexLocalMacClient(from: rpc.call(.clientList, timeout: timeout))
        } catch RexControlError.serverNotRunning {
            return nil
        } catch {
            throw TerminalError.rexNotReachable("client.list: \(errorMessage(error))")
        }
    }

    if let client = try observe() { return client }
    guard activation == .foreground else { throw TerminalError.backgroundNeedsARunningTerminal("Rex") }
    try checkRexBatchDeadline(deadlineExceeded)
    do {
        try openApp()
    } catch {
        throw TerminalError.rexNotReachable("Could not open Rex: \(errorMessage(error))")
    }

    // The bound is a guess: Rex's cold start has not been timed (docs/context/rex-integration.md).
    let deadline = now() + 20
    while true {
        try checkRexBatchDeadline(deadlineExceeded)
        let remaining = deadline - now()
        guard remaining > 0 else { break }
        if let client = try observe(timeout: min(5, remaining)) { return client }
        let delay = min(0.2, deadline - now())
        if delay > 0 { sleep(delay) }
    }
    throw TerminalError.rexNotReachable("No local Rex app client appeared within 20 seconds.")
}

private func createRexLaunchTarget(
    rpc: RexRPC, blockCounts: [Int], deadlineExceeded: () -> Bool
) throws -> (sessionID: String, windows: [RexCreatedWindow]) {
    let method = RexAPIMethod.createSession
    let parameters: [String: Any] = [
        "idempotency_key": UUID().uuidString,
        "initial_windows": blockCounts.map { ["layout": rexPaneLayout(itemCount: $0)] },
    ]

    try checkRexBatchDeadline(deadlineExceeded)
    let response: String
    do {
        do {
            response = try rpc.call(method, parameters: parameters)
        } catch RexControlError.subprocessFailed, RexControlError.replyLost {
            try checkRexBatchDeadline(deadlineExceeded)
            // The request may already have created the session. Retry immediately with the same key.
            response = try rpc.call(method, parameters: parameters)
        }
    } catch let deadline as CommandNotSent {
        throw deadline
    } catch {
        throw TerminalError.rexRPCFailed("\(method.rawValue): \(errorMessage(error))")
    }

    do {
        return try rexCreatedSession(from: response, blockCounts: blockCounts)
    } catch {
        throw TerminalError.rexRPCFailed(
            "Rex reported success, but its creation response could not be read. Anything it created was left in place. "
                + "\(method.rawValue): \(errorMessage(error))"
        )
    }
}
