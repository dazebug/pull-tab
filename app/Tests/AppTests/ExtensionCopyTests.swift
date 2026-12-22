import Core
import TestSupport
import XCTest
@testable import App

/// **Replacing a folder somebody else is reading.**
///
/// Chrome reads the installed extension off disk whenever it likes. The old code deleted that folder
/// and copied into the hole, so for the length of a recursive copy there was no manifest there at
/// all, and then a partially populated directory — and five locales made that copy longer by adding
/// `_locales/` to it.
///
/// What replaced it builds the new copy beside the old one and swaps. These tests hold the two
/// properties that buys — the destination is complete at every instant, and a failure leaves the
/// previous copy whole — plus the one thing neither of them can be: proof about a concurrent reader.
final class ExtensionCopyTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("tc-extension-copy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
        try super.tearDownWithError()
    }

    private func populate(_ url: URL, marker: String) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.appendingPathComponent("_locales/en"), withIntermediateDirectories: true)
        try marker.write(to: url.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try marker.write(to: url.appendingPathComponent("defaults.js"), atomically: true, encoding: .utf8)
        try marker.write(
            to: url.appendingPathComponent("_locales/en/messages.json"), atomically: true, encoding: .utf8
        )
    }

    private func marker(_ url: URL, _ relative: String) -> String? {
        try? String(contentsOf: url.appendingPathComponent(relative), encoding: .utf8)
    }

    /// **The primitive the swap rests on, and the reason a plain rename cannot do it.** This is the
    /// same measurement recorded in `installExtensionCopy`'s comment, kept as a test so the claim
    /// stops being true loudly rather than quietly if a future macOS changes it.
    func testReplaceItemAtSwapsAPopulatedDirectoryWhereRenameRefuses() throws {
        let dest = root.appendingPathComponent("extension")
        let staged = root.appendingPathComponent(".extension.staging")
        try populate(dest, marker: "OLD")
        try populate(staged, marker: "NEW")

        // `rename(2)` onto a populated directory is ENOTEMPTY — which is why this is not just a move
        let refused = rename(staged.path, dest.path)
        XCTAssertEqual(refused, -1, "rename onto a populated directory stopped failing")
        XCTAssertEqual(errno, ENOTEMPTY, "rename failed for a different reason than a full destination")

        _ = try FileManager.default.replaceItemAt(dest, withItemAt: staged)
        XCTAssertEqual(marker(dest, "manifest.json"), "NEW")
        XCTAssertEqual(marker(dest, "_locales/en/messages.json"), "NEW", "a nested file kept the old copy")
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: staged.path),
            "the staged directory survived the swap, so it would be left behind"
        )
    }

    /// **A reader never finds the destination missing.** The property the old code broke: it is the
    /// absence, not the staleness, that makes Chrome refuse the extension outright.
    ///
    /// A thread does nothing but open the manifest while the swap happens. What this cannot show is
    /// that a reader opening *several* files sees one generation — that depends on the reader, not on
    /// the filesystem, and `installExtensionCopy` says so rather than claiming otherwise.
    func testTheDestinationIsNeverAbsentWhileItIsReplaced() throws {
        let dest = root.appendingPathComponent("extension")
        let staged = root.appendingPathComponent(".extension.staging")
        try populate(dest, marker: "OLD")
        try populate(staged, marker: "NEW")

        var reads = 0
        var missing = 0
        let stop = DispatchSemaphore(value: 0)
        let reader = Thread {
            while stop.wait(timeout: .now()) == .timedOut {
                reads += 1
                if (try? Data(contentsOf: dest.appendingPathComponent("manifest.json"))) == nil {
                    missing += 1
                }
            }
        }
        reader.start()
        Thread.sleep(forTimeInterval: 0.02)
        _ = try FileManager.default.replaceItemAt(dest, withItemAt: staged)
        Thread.sleep(forTimeInterval: 0.02)
        stop.signal()
        Thread.sleep(forTimeInterval: 0.02)

        XCTAssertGreaterThan(reads, 100, "the reader barely ran — the window was not observed")
        XCTAssertEqual(missing, 0, "the destination was missing for \(missing) of \(reads) reads")
        XCTAssertEqual(marker(dest, "manifest.json"), "NEW")
    }

    /// **A failure leaves a whole copy, not a hole.** The old shape could not offer this: once the
    /// destination was deleted, a copy that then failed left nothing at all.
    func testAFailedStagingLeavesThePreviousCopyIntact() throws {
        let dest = root.appendingPathComponent("extension")
        try populate(dest, marker: "OLD")

        // Staging from a source that does not exist is the failure this models — the copy throws
        // before anything has been swapped.
        let staged = root.appendingPathComponent(".extension.staging")
        XCTAssertThrowsError(
            try FileManager.default.copyItem(
                at: root.appendingPathComponent("no-such-bundle"), to: staged
            )
        )
        XCTAssertEqual(marker(dest, "manifest.json"), "OLD", "the installed copy was disturbed by a failure")
        XCTAssertEqual(marker(dest, "_locales/en/messages.json"), "OLD")
    }

    /// **Neither path deletes a live destination before it has a complete replacement.**
    ///
    /// This is a lint, and it is the answer to a question the two paths cannot answer any other way.
    /// They are **not two implementations of one rule** — the Swift one replaces the extension folder
    /// Chrome reads, the shell one replaces the app bundle in `~/Applications`. They are two
    /// instances of one *class*, in two languages, and the options for keeping them together were:
    ///
    ///   * have the shell call the app to do it — **impossible here**, since `install.sh` is
    ///     replacing the very binary that would perform the replacement;
    ///   * share the rule as data — only the staging suffix is shareable, and the operations differ
    ///     because the shell has no `replaceItemAt`, so that shares the least important part;
    ///   * implement both and have a gate catch the drift — this.
    ///
    /// So the gate is not optional decoration: it is the only thing standing between these two and
    /// the next person who fixes one of them.
    func testNeitherInstallPathDeletesItsDestinationFirst() throws {
        let installer = try auditSource(
            Self.repositoryFile("app/Sources/App/Installer.swift"), claim: .sourceStructure
        ).text
        let copyFunction = try XCTUnwrap(installer.range(of: "static func installExtensionCopy() throws {"))
        // **The window is the function, measured by matching its braces.** It was a fixed 1400
        // characters over a 1147-character body — five lines of headroom — and the two directions
        // did not fail alike: the positive assertions failed *closed* when the function outgrew it,
        // while the `XCTAssertFalse` below failed *open*, because a destination delete written past
        // the cut simply was not in the text being searched (measured — the lint stayed green).
        // Widening the number would have left the same class in place with a larger constant.
        let body = try balancedBody(of: installer, after: copyFunction.upperBound)
        XCTAssertTrue(body.contains("extensionStagingPath()"), "the Swift path no longer stages")
        // **The copy has to land in the staging path**, not merely mention it. The first version of
        // this lint asked whether the name appeared and a toggle walked straight through it by
        // copying somewhere else while leaving the mention in place — a check that reads for a word
        // rather than for the thing the word names.
        XCTAssertTrue(
            body.contains("copyItem(atPath: source, toPath: staging)"),
            "the Swift path stages a name but copies somewhere else"
        )
        XCTAssertTrue(body.contains("replaceItemAt"), "the Swift path no longer swaps")
        XCTAssertFalse(
            body.contains("removeItem(atPath: dest)"),
            "the Swift path deletes the destination before it has a replacement"
        )
        // And the staged copy is cleaned up on the way out. It matters only on the failure path —
        // a successful swap consumes it — which is exactly the path nobody exercises by hand.
        XCTAssertTrue(
            body.contains("defer { try? FileManager.default.removeItem(atPath: staging) }"),
            "a failed staging now leaves a full copy of the extension beside the installed one"
        )

        let script = try auditSource(
            Self.repositoryFile("install.sh"), claim: .sourceStructure
        ).text
        XCTAssertTrue(script.contains(#"source "$SCRIPT_DIR/tools/install-app.sh""#))
        XCTAssertTrue(script.contains("\ninstall_app\n"))
        let helper = try auditSource(
            Self.repositoryFile("tools/install-app.sh"), claim: .sourceStructure
        ).text
        XCTAssertFalse(
            helper.contains(#"rm -rf "$INSTALL_DIR/$APP_NAME""#),
            "install.sh deletes the installed app before it has a replacement"
        )
        XCTAssertTrue(helper.contains(#"ditto "$SCRIPT_DIR/app/build/$APP_NAME" "$STAGING""#),
                      "install.sh no longer builds beside the old bundle")
        XCTAssertTrue(helper.contains(#"mv "$STAGING" "$INSTALL_DIR/$APP_NAME""#),
                      "install.sh no longer swaps the staged bundle in")
    }

    /// The text from an opening brace to the one that closes it. A lint over a Swift function has to
    /// read the whole function or its negative assertions stop meaning anything, and the only
    /// boundary that grows with the code is the brace.
    ///
    /// Braces inside string literals and comments would fool this; there are none in the function it
    /// is used on. An unbalanced count **fails** — not skips, which is a pass wearing another name,
    /// and not "return the rest of the file", which is the truncated-window failure being removed.
    private func balancedBody(of text: String, after start: String.Index) throws -> String {
        var depth = 1
        var index = start
        while index < text.endIndex {
            if text[index] == "{" { depth += 1 }
            if text[index] == "}" {
                depth -= 1
                if depth == 0 { return String(text[start..<index]) }
            }
            index = text.index(after: index)
        }
        XCTFail("the function's braces do not balance — the lint would be reading the rest of the file")
        return ""
    }

    fileprivate static func repositoryFile(_ relative: String) -> String {
        URL(fileURLWithPath: #filePath) // <root>/app/Tests/AppTests/ExtensionCopyTests.swift
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(relative)
            .path
    }
}

final class AppBundleMigrationTests: XCTestCase {
    func testInstallMigratesFormerBundleAfterResettingAccessibility() throws {
        let result = try exercise()
        XCTAssertEqual(result.status, 0)
        XCTAssertEqual(result.former, nil)
        XCTAssertEqual(result.current, "new")
        XCTAssertEqual(result.events, [
            "codesign Terminal Checkout.app", "lsregister -f Pull Tab.app",
            "codesign Pull Tab.app", "tccutil reset Accessibility com.dazebug.terminal-checkout",
            "lsregister -u Terminal Checkout.app present", "open Pull Tab.app",
        ])
        XCTAssertTrue(result.output.contains("Your settings were kept"))
        XCTAssertTrue(result.output.contains("check [Open Pull Tab at login] in the Slack pane"))
        let removed = try XCTUnwrap(result.output.range(of: "Removed the former app"))
        let complete = try XCTUnwrap(result.output.range(of: "Installation complete"))
        XCTAssertLessThan(removed.lowerBound, complete.lowerBound)
        XCTAssertTrue(result.output.contains("macOS may not carry"))
    }

    func testFailedMigrationKeepsFormerBundleAndReportsItsPath() throws {
        let result = try exercise(mode: "fail-swap")
        XCTAssertNotEqual(result.status, 0)
        XCTAssertEqual(result.former, "old")
        XCTAssertNil(result.current)
        XCTAssertFalse(result.events.contains { $0.hasPrefix("tccutil") })
        XCTAssertFalse(result.stderr.contains(".previous"))
        XCTAssertTrue(result.stderr.contains("The former app is still at " + result.formerPath))
    }

    func testInterruptedAccessibilityResetKeepsFormerBundle() throws {
        let result = try exercise(mode: "interrupt-reset")
        XCTAssertEqual(result.status, 73)
        XCTAssertEqual(result.former, "old")
        XCTAssertEqual(result.current, "new")
        XCTAssertTrue(result.events.contains("tccutil reset Accessibility com.dazebug.terminal-checkout"))
        XCTAssertFalse(result.events.contains { $0.hasPrefix("lsregister -u") || $0.hasPrefix("open ") })
    }

    func testUninstallRemovesCurrentAndFormerBundles() throws {
        let result = try exercise(mode: "uninstall")
        XCTAssertEqual(result.status, 0)
        XCTAssertNil(result.current)
        XCTAssertNil(result.former)
        XCTAssertEqual(result.events, [
            "login Pull Tab.app --unregister-login-item", "lsregister -u Pull Tab.app present",
            "login Terminal Checkout.app --unregister-login-item", "lsregister -u Terminal Checkout.app present",
        ])
        XCTAssertFalse(result.output.contains("not installed"))
    }

    func testUnreadableFormerSignatureFallsBackToInstalledApp() throws {
        let result = try exercise(mode: "unreadable-former")
        XCTAssertEqual(result.status, 0)
        XCTAssertEqual(Array(result.events.prefix(2)), ["codesign Terminal Checkout.app", "codesign Pull Tab.app"])
        XCTAssertTrue(result.events.contains("tccutil reset Accessibility com.dazebug.terminal-checkout"))
    }

    func testFormerBundleRemovalFailureStillLaunchesNewApp() throws {
        let result = try exercise(mode: "fail-removal")
        XCTAssertEqual(result.status, 0)
        XCTAssertEqual(result.former, "old")
        XCTAssertEqual(result.current, "new")
        XCTAssertTrue(result.stderr.contains("Could not remove the former app at " + result.formerPath))
        XCTAssertTrue(result.output.contains("Installation complete"))
        XCTAssertEqual(result.events.last, "open Pull Tab.app")
    }

    func testFailedLaunchLeavesManifestPointingAtNewRelay() throws {
        let result = try exercise(mode: "fail-launch", manifestBundle: "Applications/Terminal Checkout.app")
        XCTAssertEqual(result.status, 0)
        XCTAssertTrue(result.stderr.contains("Open Pull Tab manually"))
        XCTAssertEqual(result.events.filter { $0.hasPrefix("open ") }.count, 3)
        XCTAssertNil(result.former)
        XCTAssertEqual(result.events.last, "open Pull Tab.app")
        XCTAssertEqual(result.manifestRelayPath, result.currentRelayPath)
    }

    func testInstallPreservesManifestForAnotherCheckout() throws {
        let result = try exercise(manifestBundle: "other/app/build/Terminal Checkout.app")
        XCTAssertEqual(result.status, 0)
        XCTAssertNil(result.former)
        XCTAssertEqual(result.manifestRelayPath, try XCTUnwrap(result.originalManifestRelayPath))
    }

    private struct Outcome {
        let status: Int32
        let output: String
        let stderr: String
        let events: [String]
        let former: String?
        let current: String?
        let formerPath: String
        let manifestRelayPath: String?
        let originalManifestRelayPath: String?
        let currentRelayPath: String
    }

    private func exercise(mode: String = "install", manifestBundle: String? = nil) throws -> Outcome {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("tc-migration-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let bin = root.appendingPathComponent("bin")
        let applications = root.appendingPathComponent("Applications")
        let former = applications.appendingPathComponent("Terminal Checkout.app")
        let current = applications.appendingPathComponent("Pull Tab.app")
        let events = root.appendingPathComponent("events")
        let stub = bin.appendingPathComponent("stub")
        try fm.createDirectory(at: bin, withIntermediateDirectories: true)
        try "".write(to: events, atomically: true, encoding: .utf8)
        try Self.stub.write(to: stub, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stub.path)
        for command in ["awk", "mkdir", "plutil"] {
            let systemPath = command == "mkdir" ? "/bin/mkdir" : "/usr/bin/\(command)"
            try fm.createSymbolicLink(atPath: bin.appendingPathComponent(command).path, withDestinationPath: systemPath)
        }
        for command in ["mv", "rm", "tccutil", "pgrep", "pkill", "codesign", "open", "ditto", "sleep", "lsregister"] {
            try fm.createSymbolicLink(at: bin.appendingPathComponent(command), withDestinationURL: stub)
        }
        let bundles = mode == "uninstall" || mode == "unreadable-former" ? [former, current] : [former]
        for bundle in bundles {
            let executable = bundle.appendingPathComponent("Contents/MacOS/TerminalCheckout")
            try fm.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.createSymbolicLink(at: executable, withDestinationURL: stub)
            try "old".write(to: bundle.appendingPathComponent("marker"), atomically: true, encoding: .utf8)
        }
        let relay = "Contents/MacOS/terminal-checkout-relay"
        let manifestPath = nativeHostManifestPath()
        let homePrefix = NSHomeDirectory() + "/"
        XCTAssertTrue(manifestPath.hasPrefix(homePrefix))
        let manifest = root.appendingPathComponent(String(manifestPath.dropFirst(homePrefix.count)))
        let originalManifestRelayPath = manifestBundle.map { root.appendingPathComponent($0).appendingPathComponent(relay).path }
        if let originalManifestRelayPath {
            try fm.createDirectory(at: manifest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try nativeHostManifestJSON(relayPath: originalManifestRelayPath,
                                       extensionIDs: ["abcdefgh"]).write(to: manifest)
        }
        let uninstall = mode == "uninstall"
        let source = try auditSource(
            ExtensionCopyTests.repositoryFile(uninstall ? "uninstall.sh" : "install.sh"),
            claim: .sourceLifecycle
        ).text
        let assignments = source.split(separator: "\n").filter {
            $0.hasPrefix("APP_NAME=") || $0.hasPrefix("FORMER_APP_NAME=")
                || $0.hasPrefix("APP_PATH=") || $0.hasPrefix("BUNDLE_ID=")
        }.joined(separator: "\n")
        let blockMarker = uninstall ? "\n# Remove installed app bundles\n" : "\n# [3/3] Install & launch\n"
        let start = try XCTUnwrap(source.range(of: blockMarker))
        let end = uninstall ? try XCTUnwrap(source.range(of: "\n# 2. Delete the Native Host manifest",
                                                          range: start.upperBound..<source.endIndex)).lowerBound
            : source.endIndex
        let block = uninstall
            ? String(source[start.lowerBound..<end])
            : String(source[start.lowerBound..<end]).replacingOccurrences(
                of: #"source "$SCRIPT_DIR/tools/install-app.sh""#, with: #"source "$INSTALL_HELPER""#
            )
        XCTAssertFalse(block.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        let runner = root.appendingPathComponent("run.sh")
        try """
        set -euo pipefail
        trap 'exit 73' USR1
        \(assignments)
        \(block)
        """.write(to: runner, atomically: true, encoding: .utf8)
        let result = try runProcess("/bin/bash", [runner.path], env: [
            "HOME": root.path, "PATH": bin.path, "INSTALL_DIR": applications.path,
            "SCRIPT_DIR": root.path, "LSREGISTER": bin.appendingPathComponent("lsregister").path,
            "EVENTS": events.path, "MODE": mode,
            "INSTALL_HELPER": ExtensionCopyTests.repositoryFile("tools/install-app.sh"),
        ], timeout: 30)
        func marker(_ bundle: URL) -> String? {
            try? String(contentsOf: bundle.appendingPathComponent("marker"), encoding: .utf8)
        }
        let manifestRelayPath: String?
        if originalManifestRelayPath != nil {
            let json = try JSONSerialization.jsonObject(with: Data(contentsOf: manifest))
            manifestRelayPath = (json as? [String: Any])?["path"] as? String
        } else {
            manifestRelayPath = nil
        }
        return Outcome(status: result.status, output: result.stdout, stderr: result.stderr,
                       events: try String(contentsOf: events, encoding: .utf8).split(separator: "\n").map(String.init),
                       former: marker(former), current: marker(current), formerPath: former.path,
                       manifestRelayPath: manifestRelayPath, originalManifestRelayPath: originalManifestRelayPath,
                       currentRelayPath: current.appendingPathComponent(relay).path)
    }

    private static let stub = #"""
    #!/bin/bash
    set -eu
    case "${0##*/}" in
        codesign)
            printf 'codesign %s\n' "${3##*/}" >> "$EVENTS"
            if [[ "$MODE" == unreadable-former && "$3" == "$INSTALL_DIR/Terminal Checkout.app" ]]; then exit 1; fi
            if [[ -f "$3/marker" ]]; then read -r marker < "$3/marker" || true; echo "CDHash=$marker"; fi ;;
        ditto) mkdir -p "$2"; printf new > "$2/marker" ;;
        mv)
            if [[ "$MODE" == fail-swap && "$1" == *.staging ]]; then exit 1; fi
            exec /bin/mv "$@" ;;
        rm)
            if [[ "$MODE" == fail-removal && "$2" == "$INSTALL_DIR/Terminal Checkout.app" ]]; then exit 1; fi
            exec /bin/rm "$@" ;;
        tccutil)
            echo "tccutil $*" >> "$EVENTS"
            if [[ "$MODE" == interrupt-reset ]]; then kill -USR1 "$PPID"; fi ;;
        lsregister)
            if [[ "$1" == -u ]]; then
                [[ -d "$2" ]] || exit 1
                printf 'lsregister -u %s present\n' "${2##*/}" >> "$EVENTS"
            else printf 'lsregister %s %s\n' "$1" "${2##*/}" >> "$EVENTS"; fi ;;
        open)
            printf 'open %s\n' "${1##*/}" >> "$EVENTS"
            if [[ "$MODE" == fail-launch ]]; then exit 74; fi ;;
        TerminalCheckout)
            bundle="${0%/Contents/MacOS/TerminalCheckout}"
            printf 'login %s %s\n' "${bundle##*/}" "$*" >> "$EVENTS" ;;
        pgrep) exit 1 ;;
        pkill|sleep) ;;
    esac
    """#
}
