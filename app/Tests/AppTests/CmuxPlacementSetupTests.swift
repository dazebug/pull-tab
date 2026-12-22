import AppKit
import Core
import XCTest
@testable import App

final class CmuxPlacementSettingsTests: XCTestCase {
    private let defaults = UserDefaults.standard
    private var savedTerminal: Terminal!
    private var savedValues: [(key: String, value: Any?, wasPresent: Bool)] = []
    private var savedResources: String?
    private var savedTag: String?

    override func setUp() {
        super.setUp()
        savedTerminal = Settings.terminal
        savedResources = AppLocalization.resourcesPath
        savedTag = AppLocalization.tagOverrideForTesting
        AppLocalization.resourcesPath = SetupWindowLayoutTests.sourceResources
        AppLocalization.tagOverrideForTesting = "en"

        for key in placementKeys {
            let value = defaults.object(forKey: key)
            savedValues.append((key: key, value: value, wasPresent: value != nil))
            defaults.removeObject(forKey: key)
        }
    }

    override func tearDown() {
        Settings.terminal = savedTerminal
        for saved in savedValues {
            if saved.wasPresent {
                defaults.set(saved.value, forKey: saved.key)
            } else {
                defaults.removeObject(forKey: saved.key)
            }
        }
        AppLocalization.resourcesPath = savedResources
        AppLocalization.tagOverrideForTesting = savedTag
        super.tearDown()
    }

    func testPlacementSettingsRoundTripRawStrings() {
        Settings.cmuxPlacementIdentityMode = "fixed-name"
        Settings.cmuxPlacementFixedName = "group"
        Settings.cmuxPlacementArrangement = "tab"

        XCTAssertEqual(
            defaults.object(forKey: CmuxPlacementStorageKey.identityMode) as? String,
            "fixed-name"
        )
        XCTAssertEqual(
            defaults.object(forKey: CmuxPlacementStorageKey.fixedName) as? String,
            "group"
        )
        XCTAssertEqual(
            defaults.object(forKey: CmuxPlacementStorageKey.arrangement) as? String,
            "tab"
        )
        XCTAssertEqual(Settings.cmuxPlacementIdentityMode, "fixed-name")
        XCTAssertEqual(Settings.cmuxPlacementFixedName, "group")
        XCTAssertEqual(Settings.cmuxPlacementArrangement, "tab")
    }

    func testPlacementSettingsPassNonStringValuesAsText() {
        defaults.set(42, forKey: CmuxPlacementStorageKey.identityMode)
        defaults.set(false, forKey: CmuxPlacementStorageKey.fixedName)
        defaults.set(3.5, forKey: CmuxPlacementStorageKey.arrangement)

        XCTAssertEqual(Settings.cmuxPlacementIdentityMode, "42")
        XCTAssertEqual(Settings.cmuxPlacementFixedName, "0")
        XCTAssertEqual(Settings.cmuxPlacementArrangement, "3.5")
    }

    private var placementKeys: [String] {
        [
            CmuxPlacementStorageKey.identityMode,
            CmuxPlacementStorageKey.fixedName,
            CmuxPlacementStorageKey.arrangement,
        ]
    }
}

final class CmuxPlacementSetupWindowTests: XCTestCase {
    private var savedTerminal: Terminal!
    private var savedValues: [(key: String, value: Any?, wasPresent: Bool)] = []
    private var savedResources: String?
    private var savedTag: String?

    override func setUp() {
        super.setUp()
        savedTerminal = Settings.terminal
        savedResources = AppLocalization.resourcesPath
        savedTag = AppLocalization.tagOverrideForTesting
        AppLocalization.resourcesPath = SetupWindowLayoutTests.sourceResources
        AppLocalization.tagOverrideForTesting = "en"

        let defaults = UserDefaults.standard
        for key in placementKeys {
            let value = defaults.object(forKey: key)
            savedValues.append((key: key, value: value, wasPresent: value != nil))
            defaults.removeObject(forKey: key)
        }
    }

    override func tearDown() {
        Settings.terminal = savedTerminal
        let defaults = UserDefaults.standard
        for saved in savedValues {
            if saved.wasPresent {
                defaults.set(saved.value, forKey: saved.key)
            } else {
                defaults.removeObject(forKey: saved.key)
            }
        }
        AppLocalization.resourcesPath = savedResources
        AppLocalization.tagOverrideForTesting = savedTag
        super.tearDown()
    }

    func testWorkspaceFieldReadsEffectiveNameWithoutRewritingSavedValues() throws {
        let cases: [(String?, String?, String)] = [
            (nil, nil, ""), ("always-new", "", ""), ("always-new", "leftover", ""),
            ("fixed-name", "", ""), ("fixed-name", "  ", ""), ("fixed-name", " review ", " review "),
        ]
        for (mode, rawName, expected) in cases {
            UserDefaults.standard.set(mode, forKey: CmuxPlacementStorageKey.identityMode)
            UserDefaults.standard.set(rawName, forKey: CmuxPlacementStorageKey.fixedName)
            let controller = try makeController(terminal: .cmux)
            let field = controller.githubPaneForTesting.workspaceNameField
            XCTAssertEqual(field.stringValue, expected)
            XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(field.action), to: field.target, from: field))
            XCTAssertEqual(UserDefaults.standard.string(forKey: CmuxPlacementStorageKey.identityMode), mode)
            XCTAssertEqual(UserDefaults.standard.string(forKey: CmuxPlacementStorageKey.fixedName), rawName)
        }
    }

    func testWorkspaceNameNotificationsNeverExposeTheDormantName() throws {
        Settings.cmuxPlacementIdentityMode = "always-new"
        Settings.cmuxPlacementFixedName = "dormant"
        let controller = try makeController(terminal: .cmux)
        let field = controller.cmuxPlacementNameFieldForTesting
        let action = try XCTUnwrap(field.action)
        final class Samples: @unchecked Sendable {
            var names: [CmuxPlacementIdentityMode] = []
        }
        let samples = Samples()
        let observer = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: nil
        ) { _ in
            samples.names.append(CmuxPlacementPreset.parse(
                rawIdentityMode: Settings.cmuxPlacementIdentityMode,
                rawFixedName: Settings.cmuxPlacementFixedName,
                rawArrangement: Settings.cmuxPlacementArrangement
            ).identityMode)
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        for edit in ["new", ""] {
            samples.names.removeAll()
            field.stringValue = edit
            XCTAssertTrue(NSApp.sendAction(action, to: field.target, from: field))
            XCTAssertGreaterThanOrEqual(samples.names.count, 2)
            XCTAssertTrue(samples.names.allSatisfy { $0 == .alwaysNew || $0 == .fixedName("new") },
                          "\(samples.names)")
            XCTAssertEqual(samples.names.last, edit.isEmpty ? .alwaysNew : .fixedName("new"))
        }
    }

    func testPlacementControlsAppearOnlyForCmuxChannels() throws {
        let controller = try makeController(terminal: .iterm)
        let window = try XCTUnwrap(controller.window)

        for terminal in [Terminal.iterm, .wezterm, .warp] {
            controller.selectTerminalForTesting(terminal)
            SetupWindowTestSupport.settle(window)
            XCTAssertTrue(
                controller.githubPaneForTesting.cmuxSectionIsHiddenForTesting,
                "placement controls were visible for \(terminal)"
            )
        }
        for terminal in [Terminal.cmux, .cmuxNightly] {
            controller.selectTerminalForTesting(terminal)
            SetupWindowTestSupport.settle(window)
            XCTAssertFalse(
                controller.githubPaneForTesting.cmuxSectionIsHiddenForTesting,
                "placement controls were hidden for \(terminal)"
            )
            XCTAssertEqual(controller.githubPaneForTesting.arrangementSegment.segmentCount, 3)
        }
    }

    func testPlacementControlsUseFreshDefaults() throws {
        let controller = try makeController(terminal: .cmux)
        let window = try XCTUnwrap(controller.window)
        controller.rootStack.visibleFrameOverride = NSRect(x: 0, y: 0, width: 1600, height: 2000)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        XCTAssertEqual(
            controller.githubPaneForTesting.arrangementSegment.selectedSegment,
            0
        )
        XCTAssertTrue(controller.cmuxPlacementNameFieldForTesting.isEnabled)
        XCTAssertEqual(
            controller.githubPaneForTesting.effectSentenceForTesting,
            localized("app.setup.github.effect.pane.new")
        )
    }

    func testPlacementSegmentsSaveImmediately() throws {
        let controller = try makeController(terminal: .cmux)

        XCTAssertEqual(Settings.cmuxPlacementIdentityMode, "")
        XCTAssertTrue(controller.cmuxPlacementNameFieldForTesting.isEnabled)

        let arrangement = controller.githubPaneForTesting.arrangementSegment
        arrangement.selectedSegment = 1
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(arrangement.action), to: arrangement.target, from: arrangement))
        XCTAssertEqual(
            Settings.cmuxPlacementArrangement,
            CmuxPlacementArrangement.tabPerItem.rawValue
        )
    }

    func testPlacementNameUsesBaseDirectoryEditingSaveTiming() throws {
        let controller = try makeController(terminal: .cmux)
        let window = try XCTUnwrap(controller.window)

        let field = controller.cmuxPlacementNameFieldForTesting
        XCTAssertTrue(field.cell?.sendsActionOnEndEditing == true)
        field.stringValue = "group"
        let action = try XCTUnwrap(field.action)
        XCTAssertTrue(NSApp.sendAction(action, to: field.target, from: field))
        SetupWindowTestSupport.settle(window)

        XCTAssertEqual(Settings.cmuxPlacementFixedName, "group")
        XCTAssertEqual(Settings.cmuxPlacementIdentityMode, "fixed-name")
        field.stringValue = "  "
        XCTAssertTrue(NSApp.sendAction(action, to: field.target, from: field))
        XCTAssertEqual(Settings.cmuxPlacementIdentityMode, "always-new")
        XCTAssertEqual(Settings.cmuxPlacementFixedName, "")
        XCTAssertEqual(field.stringValue, "")
    }

    func testPlacementInterpretationLabelUsesCoreParseResult() throws {
        Settings.cmuxPlacementIdentityMode = "fixed-name"
        Settings.cmuxPlacementFixedName = ""
        Settings.cmuxPlacementArrangement = CmuxPlacementArrangement.tabPerItem.rawValue
        let controller = try makeController(terminal: .cmux)

        let parsed = CmuxPlacementPreset.parse(
            rawIdentityMode: Settings.cmuxPlacementIdentityMode,
            rawFixedName: Settings.cmuxPlacementFixedName,
            rawArrangement: Settings.cmuxPlacementArrangement
        )
        guard case .alwaysNew = parsed.identityMode else {
            return XCTFail("empty fixed name was not parsed as always-new")
        }
        XCTAssertEqual(
            controller.githubPaneForTesting.effectSentenceForTesting,
            localized("app.setup.github.effect.tab.new")
        )
    }

    func testPlacementInterpretationLabelReportsWorkspacePerItemAsAlwaysNew() throws {
        Settings.cmuxPlacementIdentityMode = "fixed-name"
        Settings.cmuxPlacementFixedName = "work"
        Settings.cmuxPlacementArrangement = CmuxPlacementArrangement.workspacePerItem.rawValue
        let controller = try makeController(terminal: .cmux)

        // The planner cannot give N workspaces one identity, so it creates them untitled.
        // The label has to say that, or a stored name reads as an address that is never used.
        XCTAssertEqual(
            controller.githubPaneForTesting.effectSentenceForTesting,
            localized("app.setup.github.effect.workspace")
        )
    }

    func testPlacementControlsReachASettledLayout() throws {
        let controller = try makeController(terminal: .cmux)
        let window = try XCTUnwrap(controller.window)
        controller.rootStack.visibleFrameOverride = NSRect(x: 0, y: 0, width: 1600, height: 2000)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))

        let arrangement = controller.githubPaneForTesting.arrangementSegment
        XCTAssertGreaterThan(arrangement.frame.width, 0)
        XCTAssertGreaterThan(arrangement.frame.height, 0)
        XCTAssertGreaterThan(controller.cmuxPlacementNameFieldForTesting.frame.width, 0)
        XCTAssertGreaterThan(controller.githubPaneForTesting.previewCaptionWidthForTesting, 0)
    }

    func testPlacementNameFieldRebuildKeepsAnUnstoredDraft() throws {
        Settings.cmuxPlacementIdentityMode = "fixed-name"
        Settings.cmuxPlacementFixedName = "stored-group"
        let controller = try makeController(terminal: .cmux)
        let window = try XCTUnwrap(controller.window)
        let field = controller.cmuxPlacementNameFieldForTesting

        XCTAssertTrue(window.makeFirstResponder(field))
        try XCTUnwrap(field.currentEditor()).string = "draft-group"
        XCTAssertNotEqual(Settings.cmuxPlacementFixedName, "draft-group")

        NotificationCenter.default.post(name: .terminalCheckoutLanguageChanged, object: nil)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let rebuiltField = controller.cmuxPlacementNameFieldForTesting

        XCTAssertFalse(field === rebuiltField, "language change did not rebuild the pane")
        XCTAssertNotNil(rebuiltField.window, "the rebuilt placement field is not in the window")
        XCTAssertEqual(rebuiltField.stringValue, "draft-group")
        XCTAssertNotEqual(Settings.cmuxPlacementFixedName, "draft-group")
    }

    /// A control from a replaced pane must not write settings. Sending the replaced field's action
    /// after the rebuild stands in for any late end of its editing.
    func testAReplacedFieldCannotStoreTheDraftAfterTheRebuild() throws {
        Settings.cmuxPlacementIdentityMode = "fixed-name"
        Settings.cmuxPlacementFixedName = "stored-group"
        let controller = try makeController(terminal: .cmux)
        let window = try XCTUnwrap(controller.window)
        let field = controller.cmuxPlacementNameFieldForTesting
        XCTAssertTrue(window.makeFirstResponder(field))
        try XCTUnwrap(field.currentEditor()).string = "draft-group"

        NotificationCenter.default.post(name: .terminalCheckoutLanguageChanged, object: nil)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertFalse(field === controller.cmuxPlacementNameFieldForTesting, "language change did not rebuild the pane")

        field.sendAction(field.action, to: field.target)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        XCTAssertEqual(Settings.cmuxPlacementFixedName, "stored-group")
        XCTAssertEqual(controller.cmuxPlacementNameFieldForTesting.stringValue, "draft-group")
    }

    /// The rebuild carries a draft into a pane that is not selected; giving that hidden field focus
    /// back let macOS 15 end its editing during layout and commit the draft.
    func testFocusIsNotRestoredIntoAHiddenPane() throws {
        Settings.cmuxPlacementIdentityMode = "fixed-name"
        let controller = try makeController(terminal: .cmux)
        let window = try XCTUnwrap(controller.window)
        XCTAssertEqual(controller.selectedPaneForTesting, "general")
        XCTAssertTrue(window.makeFirstResponder(controller.cmuxPlacementNameFieldForTesting))

        NotificationCenter.default.post(name: .terminalCheckoutLanguageChanged, object: nil)
        _ = try XCTUnwrap(SetupWindowTestSupport.settle(window))
        let rebuilt = controller.cmuxPlacementNameFieldForTesting
        XCTAssertTrue(rebuilt.isHiddenOrHasHiddenAncestor)
        XCTAssertNil(rebuilt.currentEditor(), "focus was restored into a hidden pane")
    }

    private func makeController(terminal: Terminal) throws -> SetupWindowController {
        Settings.terminal = terminal
        let controller = SetupWindowTestSupport.onRoomyScreen(SetupWindowController(
            slackHotKey: StubSlackThreadHotKey(), loginItem: StubLoginItem()
        ))
        _ = try XCTUnwrap(controller.window)
        return controller
    }

    private var placementKeys: [String] {
        [
            CmuxPlacementStorageKey.identityMode,
            CmuxPlacementStorageKey.fixedName,
            CmuxPlacementStorageKey.arrangement,
        ]
    }
}
