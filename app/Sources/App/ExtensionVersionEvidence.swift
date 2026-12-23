import Foundation

struct ExtensionVersionEvidence: Equatable {
    // A nil version identifies a request from a legacy extension. No evidence is a separate state.
    let version: String?
    let observedAt: Date

    static func normalized(_ value: Any) -> String {
        guard let name = value as? String, name.utf8.count <= 35,
              name.range(of: #"\A[0-9]{1,5}(\.[0-9]{1,5}){0,3} \([a-f0-9]{8}\)\z"#,
                         options: .regularExpression) != nil else { return "unknown" }
        return name
    }
}

func shouldWarnAboutExtensionVersion(
    expected: String?, evidence: ExtensionVersionEvidence?, lastRequestAt: Date?
) -> Bool {
    guard let expected else { return false }
    guard let evidence else { return lastRequestAt != nil }
    return evidence.version != "unknown" && evidence.version != expected
}
