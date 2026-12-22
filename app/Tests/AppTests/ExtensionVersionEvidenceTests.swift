import XCTest
@testable import App

final class ExtensionVersionEvidenceTests: XCTestCase {
    func testWarningConditionTable() {
        let version = "2.0.0 (1a2b3c4d)"
        let date = Date(timeIntervalSince1970: 100)
        let cases: [(String?, ExtensionVersionEvidence?, Date?, Bool)] = [
            (version, .init(version: version, observedAt: date), nil, false),
            (version, .init(version: "2.0.0 (00000000)", observedAt: date), nil, true),
            (version, .init(version: "unknown", observedAt: date), date, false),
            (version, nil, date, true),
            (version, nil, nil, false),
            (nil, .init(version: "2.0.0 (00000000)", observedAt: date), date, false),
            (version, .init(version: nil, observedAt: date), date, true),
        ]
        for (expected, evidence, requestAt, warns) in cases {
            XCTAssertEqual(shouldWarnAboutExtensionVersion(
                expected: expected, evidence: evidence, lastRequestAt: requestAt
            ), warns, "\(String(describing: evidence))")
        }
    }

    func testMalformedVersionValuesAreUnknown() {
        for value: Any in [42, "2.0.0 (1a2b3c4d)\n", "2.0.0 (1a2b3c4!)", String(repeating: "a", count: 80)] {
            XCTAssertEqual(ExtensionVersionEvidence.normalized(value), "unknown")
        }
    }
}
