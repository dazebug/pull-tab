import Foundation
import XCTest
@testable import Core

final class FailureContractTests: XCTestCase {
    func testAppFailureCodesMatchFixture() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("tests/fixtures/failure-contract.json"))
        let fixture = try JSONDecoder().decode([String: [String]].self, from: data)
        XCTAssertEqual(FailureCode.allCases.map(\.rawValue).sorted(), fixture["app"]?.sorted())
    }

    func testITermClassifiesOnlyDiagnosticPrefixAndTrailingNumber() {
        for (diagnostic, code, unsent) in [
            ("6:9: execution error: 거부 (-1743)", "iterm_automation_denied", true),
            ("5:62: syntax error: 설치되지 않음 (-1728)", "terminal_missing", true),
            ("5:62: syntax error: 오류 (-1)", "terminal_error", true),
            ("6:9: execution error: 창 없음 (-1728)", "terminal_error", false),
            ("6:9: execution error: (-1743) suffix (-1)", "terminal_error", false),
        ] {
            let response = failureResponse(iTermLaunchFailure(stderr: diagnostic), terminalName: "iTerm2")
            XCTAssertEqual(response["error"] as? String, "AppleScript error: \(diagnostic)")
            XCTAssertEqual(response["failure_code"] as? String, code)
            XCTAssertEqual(response["command_not_sent"] as? Bool, unsent ? true : nil)
            XCTAssertEqual(response["terminal_name"] as? String, "iTerm2")
        }
    }

    func testWezTermWriteFailureDoesNotReturnAFallbackSignal() {
        for writeStatus in [nil, Int32(1)] {
            var calls: [String] = []
            XCTAssertThrowsError(try wezTermLaunchInMux(
                cli: "/wz", focus: nil, command: "echo", activation: .background
            ) { _, args, _ in
                calls.append(args[1])
                if args[1] == "spawn" { return (0, "200") }
                return writeStatus.map { ($0, "") }
            }) { error in
                let response = failureResponse(error)
                XCTAssertEqual(response["failure_code"] as? String, "terminal_error")
                XCTAssertNil(response["command_not_sent"])
            }
            XCTAssertEqual(calls, ["spawn", "send-text"])
        }
    }

    func testValidationIsUnsentButSameErrorFromRunnerIsUnknown() {
        let invalid = handleRequest(json: [:], run: { _ in XCTFail("Unexpected launch") })
        let attempted = handleRequest(json: ["command_template": "echo"], run: { _ in
            throw CommandError.badRequest("command_template is required")
        })
        XCTAssertEqual(invalid["error"] as? String, attempted["error"] as? String)
        XCTAssertEqual(invalid["failure_code"] as? String, "invalid_request")
        XCTAssertEqual(invalid["command_not_sent"] as? Bool, true)
        XCTAssertNil(attempted["command_not_sent"])
    }

    func testBatchValidationKeepsItemCodesAndOrder() throws {
        let response = handleRequest(json: [
            "command": "echo {repo}", "items": [["variables": [:]], ["variables": ["repo": "r"]]],
        ], run: { _ in XCTFail("Unexpected launch") })
        let items = try XCTUnwrap(response["items"] as? [[String: Any]])
        XCTAssertEqual(response["failure_code"] as? String, "variable_missing")
        XCTAssertEqual(items.compactMap { $0["failure_code"] as? String }, ["variable_missing", "batch_rejected"])
        XCTAssertEqual(items.compactMap { $0["command_not_sent"] as? Bool }, [true, true])
        XCTAssertEqual(items.first?["variable_name"] as? String, "repo")
    }

    func testITermAuthorizationProbePrecedesWrite() throws {
        for activation in [TabActivation.foreground, .background] {
            let script = iTermScript(for: "echo", activation: activation)
            let probe = try XCTUnwrap(script.range(of: "count of windows"))
            let write = try XCTUnwrap(script.range(of: "write text"))
            XCTAssertLessThan(probe.lowerBound, write.lowerBound)
        }
    }
}
