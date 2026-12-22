import AppKit
import Core
import XCTest
@testable import App

final class SetupWindowSlackPaneTests: XCTestCase {
    private static var retainedWindows: [NSWindow] = []
    private var savedResources: String?
    private var savedTagOverride: String?

    override func setUp() {
        super.setUp()
        savedResources = AppLocalization.resourcesPath
        savedTagOverride = AppLocalization.tagOverrideForTesting
        AppLocalization.resourcesPath = SetupWindowLayoutTests.sourceResources
        AppLocalization.tagOverrideForTesting = "en"
    }

    override func tearDown() {
        AppLocalization.resourcesPath = savedResources
        AppLocalization.tagOverrideForTesting = savedTagOverride
        super.tearDown()
    }

    func testSlackVisibilityMatrix() {
        for (path, error) in [("", "unset"), ("/", nil), ("bad", "invalid"), ("/missing", "missing")] {
            for hasShortcut in [false, true] {
                for (login, failure) in [(LoginItemStatus.disabled, nil), (.enabled, nil),
                                         (.requiresApproval, nil), (.disabled, "refused")] {
                    for message in ["", "Read this thread"] {
                        let pane = makePane(state: makeState(
                            workDirectory: path, instruction: message,
                            validationNotice: error.map(SetupWindowSlackValidationNotice.workDirectory),
                            hotKeyDisplayString: hasShortcut ? "⌃⌘S" : nil,
                            loginItemStatus: login, loginItemFailureMessage: failure
                        )).pane
                        let context = "\(path)/\(hasShortcut)/\(login)/\(message)"
                        XCTAssertEqual(!pane.workDirectoryValidationIsHiddenForTesting,
                                       error != nil && (!path.isEmpty || hasShortcut), context)
                        XCTAssertEqual(pane.hotKeyButton.isEnabled, hasShortcut || error == nil, context)
                        XCTAssertEqual(!pane.previewFolder.isHidden, path == "/", context)
                        XCTAssertEqual(!pane.instructionField.isHiddenOrHasHiddenAncestor,
                                       !path.isEmpty || !message.isEmpty, context)
                        XCTAssertEqual(!pane.loginItemCheckbox.isHiddenOrHasHiddenAncestor,
                                       hasShortcut || login != .disabled || failure != nil, context)
                    }
                }
            }
        }
    }

    func testRefreshKeepsBothFieldDraftsAndTheSameControls() throws {
        let fixture = makePane(state: makeState(workDirectory: NSHomeDirectory(), instruction: "saved instruction"))
        XCTAssertEqual(fixture.pane.workDirectoryField.stringValue, NSHomeDirectory())
        XCTAssertEqual(fixture.pane.instructionField.stringValue, "saved instruction")
        let window = makeWindow(for: fixture.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let identities = fixture.pane.actionControlsForTesting.map { ObjectIdentifier($0.0) }
        let previewIdentity = ObjectIdentifier(fixture.pane.previewView)

        fixture.pane.workDirectoryField.stringValue = "~/draft work folder"
        fixture.pane.instructionField.stringValue = "draft instruction"
        fixture.pane.update(makeState(workDirectory: NSHomeDirectory(), instruction: "saved instruction"))

        XCTAssertEqual(fixture.pane.workDirectoryField.stringValue, "~/draft work folder")
        XCTAssertEqual(fixture.pane.instructionField.stringValue, "draft instruction")
        XCTAssertEqual(fixture.pane.actionControlsForTesting.map { ObjectIdentifier($0.0) }, identities)
        XCTAssertEqual(ObjectIdentifier(fixture.pane.previewView), previewIdentity)
    }

    func testValidationMessageAppearsOnlyForUnusableSettings() throws {
        let fixture = makePane(state: makeState())
        let window = makeWindow(for: fixture.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        XCTAssertTrue(fixture.pane.workDirectoryValidationIsHiddenForTesting)
        XCTAssertTrue(fixture.pane.instructionValidationIsHiddenForTesting)

        fixture.pane.update(makeState(workDirectory: "/invalid", validationNotice: .workDirectory(
            localized("app.slack.error.workDirectoryUnavailable")
        )))
        XCTAssertFalse(fixture.pane.workDirectoryValidationIsHiddenForTesting)
        XCTAssertTrue(fixture.pane.instructionValidationIsHiddenForTesting)

        fixture.pane.update(makeState(validationNotice: .instruction(
            localized("app.slack.error.invalidInstruction")
        )))
        XCTAssertTrue(fixture.pane.workDirectoryValidationIsHiddenForTesting)
        XCTAssertFalse(fixture.pane.instructionValidationIsHiddenForTesting)
        XCTAssertEqual(
            fixture.pane.instructionValidationLabel.stringValue,
            localized("app.slack.error.invalidInstruction")
        )

        fixture.pane.update(makeState())
        XCTAssertTrue(fixture.pane.workDirectoryValidationIsHiddenForTesting)
        XCTAssertTrue(fixture.pane.instructionValidationIsHiddenForTesting)
    }

    func testHotKeyTitleAndClearButtonFollowTheRecordingAndSavedChoice() throws {
        let fixture = makePane(state: makeState())
        let window = makeWindow(for: fixture.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        XCTAssertEqual(fixture.pane.hotKeyButton.title, localized("app.slack.hotKey.set"))
        XCTAssertTrue(fixture.pane.clearHotKeyButton.isHidden)

        fixture.pane.update(makeState(isRecording: true))
        XCTAssertEqual(fixture.pane.hotKeyButton.title, localized("app.slack.hotKey.recording"))
        XCTAssertTrue(fixture.pane.clearHotKeyButton.isHidden)

        fixture.pane.update(makeState(hotKeyDisplayString: "⌃⌘C"))
        XCTAssertEqual(fixture.pane.hotKeyButton.title, localized("app.slack.hotKey.change"))
        XCTAssertEqual(fixture.pane.shortcutBadge.stringValue, "⌃⌘C")
        XCTAssertFalse(fixture.pane.clearHotKeyButton.isHidden)
    }

    func testModifierWarningAndRegistrationFailureUseTheExistingSlackMessages() throws {
        let fixture = makePane(state: makeState())
        let window = makeWindow(for: fixture.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        fixture.pane.update(makeState(isRecording: true, needsModifierWarning: true))
        XCTAssertFalse(fixture.pane.hotKeyStatusIsHiddenForTesting)
        XCTAssertEqual(
            fixture.pane.hotKeyStatusTextForTesting,
            localized("app.slack.hotKey.needsModifier")
        )

        fixture.pane.update(makeState(registrationFailureStatus: -9878))
        XCTAssertFalse(fixture.pane.hotKeyStatusIsHiddenForTesting)
        XCTAssertEqual(
            fixture.pane.hotKeyStatusTextForTesting,
            localized("app.slack.hotKey.registerFailed", -9878)
        )
    }

    func testLoginItemCheckboxAndStatusReflectTheServiceState() throws {
        let fixture = makePane(state: makeState())
        let window = makeWindow(for: fixture.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        XCTAssertEqual(fixture.pane.loginItemCheckbox.state, .off)
        XCTAssertTrue(fixture.pane.loginItemStatusIsHiddenForTesting)

        fixture.pane.update(makeState(loginItemStatus: .requiresApproval))
        XCTAssertEqual(fixture.pane.loginItemCheckbox.state, .on)
        XCTAssertFalse(fixture.pane.loginItemStatusIsHiddenForTesting)
        XCTAssertEqual(
            fixture.pane.loginItemStatusTextForTesting,
            localized("app.slack.loginItem.requiresApproval")
        )

        fixture.pane.update(makeState(loginItemStatus: .enabled, loginItemFailureMessage: "system refusal"))
        XCTAssertEqual(fixture.pane.loginItemCheckbox.state, .on)
        XCTAssertEqual(fixture.pane.loginItemStatusTextForTesting, "system refusal")
    }

    func testPreviewShowsTheActualShortcutFolderAndFirstMessage() {
        let pane = makePane(state: makeState()).pane
        XCTAssertTrue(pane.previewFolder.isHidden)
        XCTAssertTrue(pane.previewInstruction.isHidden)
        XCTAssertEqual(pane.previewTitleForTesting, localized("app.setup.preview.slack.title.withoutHotKey"))
        pane.update(makeState(workDirectory: NSHomeDirectory(), instruction: "Read this thread",
                              hotKeyDisplayString: "⌃⌘C"))
        XCTAssertEqual(pane.previewTitleForTesting, localized("app.setup.preview.slack.title.withHotKey", "⌃⌘C"))
        XCTAssertFalse(pane.previewFolder.isHidden)
        XCTAssertTrue(pane.previewFolder.stringValue.contains(NSHomeDirectory()))
        XCTAssertEqual(pane.previewLink.stringValue, "https://example.slack.com/archives/C0123456789/p1766000000000000")
        XCTAssertEqual(pane.previewInstruction.stringValue, "Read this thread")
        XCTAssertFalse(pane.previewInstruction.isHidden)
    }

    func testPreviewUsesAValidLinkAndTheRequestsTrimmedMessage() throws {
        let pane = makePane(state: makeState()).pane
        XCTAssertNoThrow(try slackThreadLink(fromClipboard: pane.previewLink.stringValue))
        let link = "https://example.slack.com/archives/C0123456789/p1766000000000000"
        for input in ["   ", "  Read this thread  "] {
            pane.update(makeState(workDirectory: "/work", instruction: input))
            let request = try resolveSlackThreadRequest(
                clipboardText: link, workDirectory: "/work", instruction: input,
                directoryIsValid: { _ in true }
            )
            let expected = input == "   " ? "" : "Read this thread"
            XCTAssertEqual(pane.previewInstruction.stringValue, expected)
            XCTAssertEqual(pane.previewInstruction.isHidden, expected.isEmpty)
            XCTAssertEqual(request.claudeInputs, [expected.isEmpty ? link : link + " " + expected])
        }
    }

    func testPreviewOmitsInvalidValuesIndependently() {
        let pane = makePane(state: makeState()).pane
        let folder = NSHomeDirectory()
        let missing = folder + "/" + UUID().uuidString
        for (path, message, showsFolder, showsMessage) in [
            (folder, "line one\nline two", true, false),
            (folder, "Bell\u{7}", true, false),
            (missing, "Read this thread", false, true),
            (missing, "line one\nline two", false, false),
            (folder, "  Read this thread  ", true, true),
        ] {
            pane.update(makeState(workDirectory: path, instruction: message))
            XCTAssertEqual(!pane.previewFolder.isHidden, showsFolder, path)
            XCTAssertEqual(!pane.previewInstruction.isHidden, showsMessage, message)
            XCTAssertEqual(pane.previewInstruction.stringValue, showsMessage ? "Read this thread" : "")
        }
    }

    func testActionControlsUseTheirExistingSelectorsAndActionDerivedRoles() throws {
        let fixture = makePane(state: makeState())
        let window = makeWindow(for: fixture.pane)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        for (control, action, qualifier) in fixture.pane.actionControlsForTesting {
            let selector = try XCTUnwrap(fixture.selectors[action])
            XCTAssertEqual(control.action, selector)
            XCTAssertEqual(control.identifier, setupWindowControlRole(selector, qualifier))
        }
        XCTAssertEqual(
            fixture.pane.workDirectoryField.identifier,
            setupWindowControlRole(try XCTUnwrap(fixture.selectors[.slackThreadSettingsEdited]), "workDirectory")
        )
        XCTAssertEqual(
            fixture.pane.instructionField.identifier,
            setupWindowControlRole(try XCTUnwrap(fixture.selectors[.slackThreadSettingsEdited]), "instruction")
        )
    }

    private func makePane(state: SetupWindowSlackPaneState) -> (
        pane: SetupWindowSlackPane,
        target: SlackPaneActionTarget,
        selectors: [SetupWindowSlackAction: Selector]
    ) {
        let target = SlackPaneActionTarget()
        let selectors: [SetupWindowSlackAction: Selector] = [
            .slackThreadSettingsEdited: #selector(SlackPaneActionTarget.slackThreadSettingsEdited),
            .chooseSlackWorkDirectory: #selector(SlackPaneActionTarget.chooseSlackWorkDirectory),
            .recordSlackHotKey: #selector(SlackPaneActionTarget.recordSlackHotKey),
            .clearSlackHotKey: #selector(SlackPaneActionTarget.clearSlackHotKey),
            .slackLoginItemToggled: #selector(SlackPaneActionTarget.slackLoginItemToggled),
        ]
        return (SetupWindowSlackPane(state: state, target: target, selectors: selectors), target, selectors)
    }

    private func makeState(
        workDirectory: String = "",
        instruction: String = "",
        validationNotice: SetupWindowSlackValidationNotice? = nil,
        hotKeyDisplayString: String? = nil,
        isRecording: Bool = false,
        needsModifierWarning: Bool = false,
        registrationFailureStatus: Int32? = nil,
        loginItemStatus: LoginItemStatus = .disabled,
        loginItemFailureMessage: String? = nil
    ) -> SetupWindowSlackPaneState {
        return SetupWindowSlackPaneState(
            storedWorkDirectory: workDirectory,
            storedInstruction: instruction,
            validationNotice: validationNotice,
            hotKeyDisplayString: hotKeyDisplayString,
            isRecordingHotKey: isRecording,
            needsModifierWarning: needsModifierWarning,
            registrationFailureStatus: registrationFailureStatus,
            loginItemStatus: loginItemStatus,
            loginItemFailureMessage: loginItemFailureMessage
        )
    }

    private func makeWindow(for pane: SetupWindowSlackPane) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: SetupWindowGeometry.windowWidth, height: 430),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: SetupWindowGeometry.windowWidth, height: 430))
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .noBorder
        let stack = FittedContentStackView(frame: NSRect(x: 0, y: 0, width: SetupWindowGeometry.windowWidth, height: 0))
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.distribution = .fill
        stack.addArrangedSubview(pane)
        scrollView.documentView = stack
        window.contentView = scrollView
        Self.retainedWindows.append(window)
        return window
    }
}

private final class SlackPaneActionTarget: NSObject {
    @objc func slackThreadSettingsEdited() {}
    @objc func chooseSlackWorkDirectory() {}
    @objc func recordSlackHotKey() {}
    @objc func clearSlackHotKey() {}
    @objc func slackLoginItemToggled() {}
}
