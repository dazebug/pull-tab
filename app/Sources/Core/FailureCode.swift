public enum FailureCode: String, CaseIterable {
    case itermAutomationDenied = "iterm_automation_denied"
    case terminalMissing = "terminal_missing"
    case terminalUnreachable = "terminal_unreachable"
    case terminalControlDenied = "terminal_control_denied"
    case warpAccessibilityRequired = "warp_accessibility_required"
    case warpHelperUnavailable = "warp_helper_unavailable"
    case variableMissing = "variable_missing"
    case invalidVariableValue = "invalid_variable_value"
    case invalidCommand = "invalid_command"
    case invalidRequest = "invalid_request"
    case repoDirectoryUnusable = "repo_directory_unusable"
    case appShuttingDown = "app_shutting_down"
    case deadlineExceeded = "deadline_exceeded"
    case batchRejected = "batch_rejected"
    case terminalError = "terminal_error"
    case appUnreachable = "app_unreachable"
    case appReplyLost = "app_reply_lost"
}

/// Evidence from a boundary that has yet to hand the command to a terminal.
public struct CommandNotSent: Error, CustomStringConvertible {
    public let underlying: Error
    let code: FailureCode?

    public init(_ underlying: Error, code: FailureCode? = nil) {
        self.underlying = (underlying as? Self)?.underlying ?? underlying
        self.code = code ?? (underlying as? Self)?.code
    }

    public var description: String { errorMessage(underlying) }
}

func withCommandUnsent<T>(_ operation: () throws -> T) throws -> T {
    do { return try operation() }
    catch { throw CommandNotSent(error) }
}

private func failureDetails(_ error: Error) -> (FailureCode, String?) {
    if let error = error as? CommandError {
        switch error {
        case .badRequest: return (.invalidRequest, nil)
        case .invalidCommand, .unknownVariable: return (.invalidCommand, nil)
        case .invalidCharacters(_, let variable): return (.invalidVariableValue, variable)
        case .variableNotProvided(let variable): return (.variableMissing, variable)
        case .invalidBaseDirectory: return (.repoDirectoryUnusable, nil)
        }
    }
    if let error = error as? TerminalError {
        switch error {
        case .wezTermNotFound, .warpNotFound, .cmuxNotFound, .rexNotFound:
            return (.terminalMissing, nil)
        case .cmuxSocketDenied, .rexRemoteControlOff:
            return (.terminalControlDenied, nil)
        case .cmuxNotReachable, .rexNotReachable, .backgroundNeedsARunningTerminal:
            return (.terminalUnreachable, nil)
        case .goingAway:
            return (.appShuttingDown, nil)
        case .claudeInputNotDeliverable(let blocker):
            switch blocker {
            case .warpAccessibility: return (.warpAccessibilityRequired, nil)
            case .warpHelperUnavailable: return (.warpHelperUnavailable, nil)
            case .wezTermSessionUnavailable: return (.terminalUnreachable, nil)
            }
        case .wezTermCommandWriteFailed, .appleScriptFailed, .warpTabConfigFailed, .cmuxRPCFailed, .rexRPCFailed, .timeout:
            return (.terminalError, nil)
        }
    }
    return (.terminalError, nil)
}

public func failureResponse(
    _ error: Error, terminalName: String? = nil, message: (Error) -> String = errorMessage
) -> [String: Any] {
    let proof = error as? CommandNotSent
    let underlying = proof?.underlying ?? error
    let (code, variable) = failureDetails(underlying)
    var response: [String: Any] = [
        "success": false, "error": message(underlying), "failure_code": (proof?.code ?? code).rawValue,
    ]
    if proof != nil { response["command_not_sent"] = true }
    if let terminalName { response["terminal_name"] = terminalName }
    if let variable { response["variable_name"] = variable }
    return response
}

public func unsentBatchDeadline() -> CommandNotSent {
    CommandNotSent(CommandError.badRequest(batchResponseDeadlineExceededMessage), code: .deadlineExceeded)
}
