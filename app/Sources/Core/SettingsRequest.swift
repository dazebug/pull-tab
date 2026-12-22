public enum SettingsRequest {
    case open(FailureCode)
    case invalid

    public static let allowedCodes: Set<FailureCode> = [
        .itermAutomationDenied, .terminalMissing, .terminalControlDenied,
        .warpAccessibilityRequired, .warpHelperUnavailable, .repoDirectoryUnusable,
    ]
}

/// An action key reserves the envelope for control requests, even when its value is invalid.
public func parseSettingsRequest(_ json: [String: Any]) -> SettingsRequest? {
    guard let action = json["action"] else { return nil }
    guard json.count == 2, action as? String == "open_settings",
          let rawCode = json["failure_code"] as? String,
          let code = FailureCode(rawValue: rawCode),
          SettingsRequest.allowedCodes.contains(code) else {
        return .invalid
    }
    return .open(code)
}
