import AppKit
import Core
import Foundation

/// The outcome of an action pressed in a problem block, drawn inside that block. Kept as a value
/// and translated when drawn, so a language change redraws it in the new language.
enum SetupWindowActionFeedback: Equatable {
    case cmux(SetupWindowCmuxActionResult)
    case restartDeferred
    case restartFailed

    var message: String {
        switch self {
        case .cmux(let result): return result.message
        case .restartDeferred: return localized("app.language.restartDeferred")
        case .restartFailed: return localized("app.language.restartFailed")
        }
    }

    var tone: SetupWindowGeneralStatusTone {
        switch self {
        case .cmux(let result): return result.tone
        case .restartDeferred: return .warning
        case .restartFailed: return .error
        }
    }
}

enum SetupWindowSharedPanelAction: String, CaseIterable, Hashable {
    case registerManifest
    case installInChrome
    case openExtensionsPage
    case requestPermission
    case openAutomationSettings
    case requestAccessibility
    case openAccessibilitySettings
    case openCmuxConfig
    case refreshCmuxStatus
    case openRex
    case refreshRexStatus
    case restartApp
    case openTerminalSettings
    case recoverSlackRequest
    case openBaseDirectorySettings
    case showZoxideInstallHelp
    case showGhInstallHelp
    case showClaudeInstallHelp
    case showAppInstallHelp
    case dismissSetupGuide
}

func setupWindowControlRole(
    _ action: Selector, _ qualifier: String? = nil
) -> NSUserInterfaceItemIdentifier {
    NSUserInterfaceItemIdentifier(
        ( ["control", "\(action)"] + [qualifier].compactMap { $0 } ).joined(separator: ".")
    )
}

struct SetupWindowSharedPanelButtonModel {
    let title: String
    let action: SetupWindowSharedPanelAction
}

struct SetupWindowSharedPanelBlockCopy {
    let title: String
    let paragraphs: [String]
    let effects: [String]
    let buttons: [SetupWindowSharedPanelButtonModel]
}

enum SetupWindowSlackRecovery {
    case workDirectory
    case instruction
}

final class SetupWindowSharedPanel: NSView {
    private weak var actionTarget: AnyObject?
    private let selectors: [SetupWindowSharedPanelAction: Selector]
    private let contentStack = NSStackView()
    private var blocksByRole: [String: SetupWindowProblemBlockView] = [:]

    private(set) var problemBlockViews: [SetupWindowProblemBlockView] = []
    var wrappingStatusLabelsForTesting: [NSTextField] {
        blocksByRole.values.flatMap {
            $0.paragraphLabels + $0.effectLabels + [$0.actionFeedbackLabelForTesting]
        }
    }

    init(
        presentation: SetupWindowPresentation,
        manifest: SetupWindowManifestStatus,
        cmuxActionResult: SetupWindowCmuxActionResult? = nil,
        target: AnyObject?,
        selectors: [SetupWindowSharedPanelAction: Selector]
    ) {
        precondition(
            SetupWindowSharedPanelAction.allCases.allSatisfy { selectors[$0] != nil },
            "the shared panel needs a selector for every action it can present"
        )
        self.actionTarget = target
        self.selectors = selectors
        super.init(frame: .zero)

        translatesAutoresizingMaskIntoConstraints = false
        contentStack.orientation = .vertical
        contentStack.alignment = .leading
        contentStack.distribution = .fill
        contentStack.spacing = 10
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(contentStack)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: SetupWindowGeometry.windowWidth),
            contentStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SetupWindowGeometry.inset),
            contentStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -SetupWindowGeometry.inset),
            contentStack.topAnchor.constraint(equalTo: topAnchor),
            contentStack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        var createdRoles: Set<String> = []
        for template in Self.problemTemplates {
            let role = Self.blockRoleQualifier(for: template)
            guard createdRoles.insert(role).inserted else { continue }
            let block = SetupWindowProblemBlockView(
                problem: template,
                roleQualifier: role,
                copy: Self.copy(for: template, manifest: manifest),
                target: target,
                selectors: selectors
            )
            block.isHidden = true
            blocksByRole[role] = block
            contentStack.addArrangedSubview(block)
            block.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
        }
        update(presentation, manifest: manifest,
               cmuxActionResult: cmuxActionResult)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private weak var previousPrimary: SetupPrimaryButton?

    weak var guidePrimaryAction: SetupPrimaryButton? { didSet { updatePrimaryAction() } }

    weak var panePrimaryAction: SetupPrimaryButton? {
        didSet { updatePrimaryAction() }
    }

    private func updatePrimaryAction() {
        let guide = guidePrimaryAction
        func actions(for severity: SetupWindowProblemSeverity) -> [SetupPrimaryButton] {
            problemBlockViews.filter { $0.problem.severity == severity }
                .compactMap { $0.actionButtons.first(where: { !$0.isHidden }) as? SetupPrimaryButton }
        }
        let eligiblePaneAction: SetupPrimaryButton? = panePrimaryAction.flatMap { button in
            button.isHidden || !button.isEnabled ? nil : button
        }
        let primary = setupPrimaryAction(
            errors: actions(for: .error), guide: guide,
            warnings: actions(for: .warning), paneAction: eligiblePaneAction
        )
        previousPrimary?.setPrimary(false)
        primary?.setPrimary(true, acceptsReturn: guide != nil && primary === guide)
        previousPrimary = primary
    }

    func update(
        _ presentation: SetupWindowPresentation,
        manifest: SetupWindowManifestStatus,
        cmuxActionResult: SetupWindowCmuxActionResult? = nil,
        guideProblems: [SetupWindowProblem]? = nil,
        appSocketRestart: SetupWindowActionFeedback? = nil,
        slackRecovery: [Int: SetupWindowSlackRecovery] = [:]
    ) {
        let visibleProblems = guideProblems ?? presentation.problems
        var ordered: [SetupWindowProblemBlockView] = []
        for problem in visibleProblems {
            let role = Self.blockRoleQualifier(for: problem)
            let recovery = problem.openingReasonOrder.flatMap { slackRecovery[$0] }
            let copy = Self.copy(for: problem, manifest: manifest, slackRecovery: recovery)
            let block: SetupWindowProblemBlockView
            if let retained = blocksByRole[role] {
                block = retained
            } else {
                let created = SetupWindowProblemBlockView(
                    problem: problem,
                    roleQualifier: role,
                    copy: copy,
                    target: actionTarget,
                    selectors: selectors
                )
                created.isHidden = true
                blocksByRole[role] = created
                contentStack.addArrangedSubview(created)
                created.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
                block = created
            }
            block.update(
                problem: problem,
                copy: copy,
                actionFeedback: {
                    switch problem.copy {
                    case .cmuxAccessDenied: return cmuxActionResult.map(SetupWindowActionFeedback.cmux)
                    case .appSocketUnavailable: return appSocketRestart
                    default: return nil
                    }
                }()
            )
            block.isHidden = false
            ordered.append(block)
        }
        for block in blocksByRole.values where !ordered.contains(where: { $0 === block }) {
            block.isHidden = true
        }
        problemBlockViews = ordered
        updatePrimaryAction()
        let opening = ordered.filter { $0.problem.isOpeningReason }
        let remaining = ordered.filter { !$0.problem.isOpeningReason }
        let arranged: [NSView] = opening + remaining
        let current = contentStack.arrangedSubviews
        if current.count != arranged.count || zip(current, arranged).contains(where: { $0 !== $1 }) {
            for view in current { contentStack.removeArrangedSubview(view) }
            for view in arranged { contentStack.addArrangedSubview(view) }
        }
        isHidden = arranged.isEmpty
        contentStack.isHidden = isHidden
    }

    private static let problemTemplates: [SetupWindowProblem] = [
        .init(severity: .error, copy: .manifestNotRegistered),
        .init(severity: .error, copy: .extensionFolderMissingAfterRequest),
        .init(severity: .warning, copy: .extensionOutdated),
        .init(severity: .error, copy: .appSocketUnavailable),
        .init(severity: .error, copy: .selectedTerminalNotInstalled(.iterm)),
        .init(severity: .error, copy: .iTermAutomation(.denied)),
        .init(severity: .warning, copy: .cmuxNotRunning(.stable)),
        .init(severity: .warning, copy: .rexNotRunning),
        .init(severity: .warning, copy: .warpAccessibilityRequired),
        .init(severity: .warning, copy: .toolUnavailable(name: "zoxide")),
        .init(severity: .warning, copy: .toolUnavailable(name: "gh")),
        .init(severity: .error, copy: .criticalToolUnavailable(name: "zoxide")),
        .init(severity: .error, copy: .claudeUnavailable),
        .init(severity: .warning, copy: .claudeNotExecutable),
    ]

    private static func roleQualifier(for copy: SetupWindowProblemCopy) -> String {
        switch copy {
        case .claudeInputRejected: return "problem.opened-claude"
        case .slackThreadRequestFailed: return "problem.slack-request"
        case .manifestNotRegistered, .manifestWrongRelayPath, .manifestWrongExtensionID:
            return "problem.manifest"
        case .extensionOutdated: return "problem.extension-outdated"
        case .extensionFolderMissingAfterRequest: return "problem.extension-folder"
        case .appSocketUnavailable: return "problem.app-socket"
        case .selectedTerminalNotInstalled: return "problem.selected-terminal"
        case .iTermAutomation: return "problem.iterm-automation"
        case .cmuxNotInstalled, .cmuxNotRunning, .cmuxAccessDenied, .cmuxCheckFailed:
            return "problem.cmux"
        case .rexNotRunning, .rexRemoteControlOff: return "problem.rex"
        case .warpAccessibilityRequired: return "problem.warp-accessibility"
        case .toolUnavailable(let name), .criticalToolUnavailable(let name): return "problem.tool-\(name)"
        case .claudeUnavailable, .claudeNotExecutable: return "problem.tool-claude"
        }
    }

    private static func blockRoleQualifier(for problem: SetupWindowProblem) -> String {
        guard let order = problem.openingReasonOrder else {
            return roleQualifier(for: problem.copy)
        }
        switch problem.copy {
        case .claudeInputRejected:
            return "problem.opened-claude.\(order)"
        case .slackThreadRequestFailed:
            return "problem.slack-request.\(order)"
        default:
            return roleQualifier(for: problem.copy)
        }
    }

    private static func copy(
        for problem: SetupWindowProblem,
        manifest: SetupWindowManifestStatus,
        slackRecovery: SetupWindowSlackRecovery? = nil
    ) -> SetupWindowSharedPanelBlockCopy {
        func button(
            _ title: String,
            _ action: SetupWindowSharedPanelAction
        ) -> SetupWindowSharedPanelButtonModel {
            SetupWindowSharedPanelButtonModel(title: title, action: action)
        }

        switch problem.copy {
        case .claudeInputRejected(.warpAccessibility):
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.problem.openedClaude.title"),
                paragraphs: [localized("app.setup.problem.warpAccessibility.cause")],
                effects: [localized("app.setup.problem.warpAccessibility.effect")],
                buttons: [
                    button(localized("app.button.requestAccessibility"), .requestAccessibility),
                    button(localized("app.setup.action.openAccessibilitySettings"), .openAccessibilitySettings),
                ]
            )
        case .claudeInputRejected(.warpHelperUnavailable):
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.problem.openedClaude.title"),
                paragraphs: [localized("app.setup.problem.warpHelperUnavailable.cause")],
                effects: [localized("app.setup.problem.warpHelperUnavailable.effect")],
                buttons: [button(localized("app.setup.action.showAppInstallHelp"), .showAppInstallHelp)]
            )
        case .claudeInputRejected(.wezTermSessionUnavailable):
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.problem.wezTermInput.title"),
                paragraphs: [localized("app.setup.problem.wezTermInput.cause")],
                effects: [],
                buttons: [button(localized("app.setup.action.openTerminalSettings"), .openTerminalSettings)]
            )
        case .slackThreadRequestFailed:
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.problem.slack.title"),
                paragraphs: [problem.detail ?? localized("app.setup.problem.slack.detailUnavailable")],
                effects: [],
                buttons: slackRecovery == nil ? [] : [
                    button(localized("app.setup.action.openSlackSettings"), .recoverSlackRequest)
                ]
            )
        case .manifestNotRegistered, .manifestWrongRelayPath, .manifestWrongExtensionID:
            let cause: String
            switch manifest {
            case .registered, .notRegistered:
                cause = localized("app.setup.install.nativeHost.problem.notRegistered")
            case .wrongRelayPath:
                cause = localized("app.setup.install.nativeHost.problem.wrongPath")
            case .wrongExtensionID:
                cause = localized("app.setup.install.nativeHost.problem.wrongExtensionID")
            }
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.problem.manifest.title"),
                paragraphs: [cause],
                effects: [],
                buttons: [button(localized("app.setup.action.registerManifest"), .registerManifest)]
            )
        case .extensionFolderMissingAfterRequest:
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.problem.extensionFolder.title"),
                paragraphs: [localized("app.setup.problem.extensionFolder.cause")],
                effects: [],
                buttons: [button(localized("app.setup.action.chromeInstall"), .installInChrome)]
            )
        case .extensionOutdated:
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.problem.extensionOutdated.title"),
                paragraphs: [localized("app.setup.problem.extensionOutdated.cause")],
                effects: [],
                buttons: [button(localized("app.setup.action.openExtensionsPage"), .openExtensionsPage)]
            )
        case .appSocketUnavailable:
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.problem.socket.title"),
                paragraphs: [localized("app.setup.problem.socket.cause")],
                effects: [],
                buttons: [button(localized("app.button.restartNow"), .restartApp)]
            )
        case .selectedTerminalNotInstalled(let terminal):
            var buttons = [button(localized("app.setup.action.openTerminalSettings"), .openTerminalSettings)]
            if terminal == .rex {
                buttons.append(button(localized("app.setup.action.refreshRexStatus"), .refreshRexStatus))
            }
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.problem.terminalNotInstalled.title", terminal.displayName),
                paragraphs: [localized("app.setup.problem.terminalNotInstalled.cause")],
                effects: [],
                buttons: buttons
            )
        case .iTermAutomation(.denied):
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.problem.iterm.denied.title"),
                paragraphs: [localized("app.setup.problem.iterm.denied.cause")],
                effects: [],
                buttons: [button(localized("app.setup.action.openAutomationSettings"), .openAutomationSettings)]
            )
        case .iTermAutomation(.notDetermined):
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.problem.iterm.notDetermined.title"),
                paragraphs: [localized("app.setup.problem.iterm.notDetermined.cause")],
                effects: [],
                buttons: [button(localized("app.button.requestItermPermission"), .requestPermission)]
            )
        case .iTermAutomation(.targetNotRunning):
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.problem.iterm.targetNotRunning.title"),
                paragraphs: [localized("app.setup.problem.iterm.targetNotRunning.cause")],
                effects: [],
                buttons: [button(localized("app.button.requestItermPermission"), .requestPermission)]
            )
        case .iTermAutomation(.unknown(let code)):
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.problem.iterm.unknown.title"),
                paragraphs: [localized("app.setup.problem.iterm.unknown.cause", String(code))],
                effects: [],
                buttons: [button(localized("app.setup.action.openAutomationSettings"), .openAutomationSettings)]
            )
        case .cmuxNotInstalled(let channel):
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.problem.cmux.notInstalled.title", terminalName(channel)),
                paragraphs: [localized(
                    "app.setup.problem.cmux.notInstalled.cause",
                    localized("app.setup.action.openTerminalSettings")
                )],
                effects: [localized("app.setup.problem.cmux.notInstalled.effect")],
                buttons: [button(localized("app.setup.action.openTerminalSettings"), .openTerminalSettings)]
            )
        case .cmuxNotRunning(let channel):
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.problem.cmux.notRunning.title", terminalName(channel)),
                paragraphs: [localized("app.setup.problem.cmux.notRunning.cause")],
                effects: [],
                buttons: [button(localized("app.setup.action.refreshCmuxStatus"), .refreshCmuxStatus)]
            )
        case .cmuxAccessDenied(let channel):
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.problem.cmux.denied.title", terminalName(channel)),
                paragraphs: [localized("app.setup.problem.cmux.denied.cause")],
                effects: [localized("app.setup.problem.cmux.denied.effect")],
                buttons: [
                    button(localized("app.setup.action.openCmuxConfig"), .openCmuxConfig),
                    button(localized("app.setup.action.refreshCmuxStatus"), .refreshCmuxStatus),
                ]
            )
        case .rexNotRunning:
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.general.status.rex.notRunning"),
                paragraphs: [localized("app.setup.problem.rex.notRunning.cause")],
                effects: [],
                buttons: [
                    button(localized("app.setup.action.openRex"), .openRex),
                    button(localized("app.setup.action.refreshRexStatus"), .refreshRexStatus),
                ]
            )
        case .rexRemoteControlOff:
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.general.status.rex.remoteControlOff"),
                paragraphs: [rexRemoteControlHelp()],
                effects: [],
                buttons: [button(localized("app.setup.action.refreshRexStatus"), .refreshRexStatus)]
            )
        case .cmuxCheckFailed(let channel, let detail):
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.problem.cmux.failed.title", terminalName(channel)),
                paragraphs: [localized("app.setup.problem.cmux.failed.cause", detail)],
                effects: [],
                buttons: [button(localized("app.setup.action.refreshCmuxStatus"), .refreshCmuxStatus)]
            )
        case .warpAccessibilityRequired:
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.problem.warpAccessibilityRequired.title"),
                paragraphs: [localized("app.setup.problem.warpAccessibilityRequired.cause")],
                effects: [localized("app.setup.problem.warpAccessibilityRequired.effect")],
                buttons: [
                    button(localized("app.button.requestAccessibility"), .requestAccessibility),
                    button(localized("app.setup.action.openAccessibilitySettings"), .openAccessibilitySettings),
                ]
            )
        case .toolUnavailable(let name):
            switch name {
            case "gh":
                return SetupWindowSharedPanelBlockCopy(
                    title: localized("app.setup.problem.gh.title"),
                    paragraphs: [localized("app.setup.problem.gh.cause")],
                    effects: [localized("app.setup.problem.gh.effect")],
                    buttons: [button(localized("app.setup.action.showGhInstallHelp"), .showGhInstallHelp)]
                )
            case "claude":
                return claudeUnavailable(button: button)
            case "zoxide":
                return SetupWindowSharedPanelBlockCopy(
                    title: localized("app.setup.problem.zoxide.title"),
                    paragraphs: [localized("app.setup.problem.zoxide.cause")],
                    effects: [localized("app.setup.problem.zoxide.effect")],
                    buttons: [button(localized("app.setup.action.showZoxideInstallHelp"), .showZoxideInstallHelp)]
                )
            default:
                return SetupWindowSharedPanelBlockCopy(
                    title: localized("app.setup.problem.toolUnavailable.title", name),
                    paragraphs: [localized("app.setup.problem.toolUnavailable.cause", name)],
                    effects: [],
                    buttons: [button(localized("app.setup.action.showAppInstallHelp"), .showAppInstallHelp)]
                )
            }
        case .criticalToolUnavailable(let name):
            if name == "zoxide" {
                return SetupWindowSharedPanelBlockCopy(
                    title: localized("app.setup.problem.noEntry.title"),
                    paragraphs: [localized("app.setup.problem.noEntry.cause")],
                    effects: [],
                    buttons: [
                        button(localized("app.setup.action.openBaseDirectorySettings"), .openBaseDirectorySettings),
                        button(localized("app.setup.action.showZoxideInstallHelp"), .showZoxideInstallHelp),
                    ]
                )
            }
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.problem.toolUnavailable.title", name),
                paragraphs: [localized("app.setup.problem.toolUnavailable.cause", name)],
                effects: [],
                buttons: [button(localized("app.setup.action.showAppInstallHelp"), .showAppInstallHelp)]
            )
        case .claudeUnavailable:
            return claudeUnavailable(button: button)
        case .claudeNotExecutable:
            return SetupWindowSharedPanelBlockCopy(
                title: localized("app.setup.problem.claudeNotExecutable.title"),
                paragraphs: [
                    localized("app.setup.problem.claudeNotExecutable.cause"),
                    localized("app.setup.problem.claudeNotExecutable.slack"),
                ],
                effects: [],
                buttons: [button(localized("app.setup.action.showClaudeInstallHelp"), .showClaudeInstallHelp)]
            )
        }
    }

    private static func claudeUnavailable(
        button: (String, SetupWindowSharedPanelAction) -> SetupWindowSharedPanelButtonModel
    ) -> SetupWindowSharedPanelBlockCopy {
        SetupWindowSharedPanelBlockCopy(
            title: localized("app.setup.problem.claudeUnavailable.title"),
            paragraphs: [localized("app.setup.problem.claudeUnavailable.cause")],
            effects: [],
            buttons: [button(localized("app.setup.action.showClaudeInstallHelp"), .showClaudeInstallHelp)]
        )
    }

    private static func terminalName(_ channel: CmuxChannel) -> String {
        switch channel {
        case .stable: return Terminal.cmux.displayName
        case .nightly: return Terminal.cmuxNightly.displayName
        }
    }
}

private extension SetupWindowProblem {
    var isOpeningReason: Bool {
        switch copy {
        case .claudeInputRejected, .slackThreadRequestFailed: return true
        default: return false
        }
    }
}

final class SetupWindowProblemBlockView: NSView {
    private(set) var problem: SetupWindowProblem
    let titleLabel: NSTextField
    let paragraphLabels: [NSTextField]
    let effectLabels: [NSTextField]
    let actionButtons: [SetupButton]
    var voiceOverLabelForTesting: String { accessibilityLabelText }

    private let contentStack = NSStackView()
    private let severityDot = SetupStatusGlyph(frame: .zero)
    private let actionsStack = NSStackView()
    private let horizontalInset: CGFloat = 14
    private let heading = NSStackView()
    private let problemRow = NSStackView()
    private let problemText = NSStackView()
    private var textWidth: NSLayoutConstraint!
    private let actionFeedbackStatusRow = SetupStatusRow()
    private var actionFeedbackLabel: SetupWindowWrappingLabel { actionFeedbackStatusRow.label }
    private let roleQualifier: String
    private weak var actionTarget: AnyObject?
    private let selectors: [SetupWindowSharedPanelAction: Selector]
    private var accessibilityLabelText = ""
    var actionFeedbackLabelForTesting: NSTextField { actionFeedbackLabel }
    var actionFeedbackTextForTesting: String { actionFeedbackLabel.stringValue }
    var actionFeedbackIsHiddenForTesting: Bool { actionFeedbackStatusRow.isHidden }

    init(
        problem: SetupWindowProblem,
        roleQualifier: String,
        copy: SetupWindowSharedPanelBlockCopy,
        target: AnyObject?,
        selectors: [SetupWindowSharedPanelAction: Selector]
    ) {
        self.problem = problem
        self.roleQualifier = roleQualifier
        self.actionTarget = target
        self.selectors = selectors
        titleLabel = makeSetupPanelLabel(copy.title, font: Theme.ui(13, .semibold), color: Theme.text)
        paragraphLabels = (0..<2).map { _ in makeSetupPanelLabel("", font: Theme.ui(12), color: Theme.dim) }
        effectLabels = (0..<1).map { _ in makeSetupPanelLabel("", font: Theme.ui(11), color: Theme.dim) }
        actionButtons = [
            SetupPrimaryButton(title: "", target: nil, action: nil),
            SetupButton(title: "", target: nil, action: nil),
        ]
        for button in actionButtons {
            button.bezelStyle = .rounded
        }
        super.init(frame: .zero)

        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.backgroundColor = Theme.panel.cgColor
        layer?.borderColor = Theme.border.cgColor
        layer?.borderWidth = 1
        layer?.cornerRadius = 9
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("")

        contentStack.orientation = .vertical
        contentStack.alignment = .leading
        contentStack.distribution = .fill
        contentStack.spacing = 7
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(contentStack)
        NSLayoutConstraint.activate([
            contentStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: horizontalInset),
            contentStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -horizontalInset),
            contentStack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            contentStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
        ])

        severityDot.size = 14
        heading.addArrangedSubview(severityDot)
        heading.addArrangedSubview(titleLabel)
        heading.orientation = .horizontal
        heading.alignment = .centerY
        heading.spacing = 8
        problemText.orientation = .vertical
        problemText.alignment = .trailing
        problemText.spacing = contentStack.spacing
        problemText.addArrangedSubview(heading)
        heading.widthAnchor.constraint(equalTo: problemText.widthAnchor).isActive = true
        problemRow.orientation = .horizontal
        problemRow.alignment = .top
        problemRow.spacing = 12
        problemRow.addArrangedSubview(problemText)
        contentStack.addArrangedSubview(problemRow)
        problemRow.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
        textWidth = problemText.widthAnchor.constraint(equalTo: problemRow.widthAnchor)
        textWidth.isActive = true
        let textInset = severityDot.intrinsicContentSize.width + heading.spacing
        for label in paragraphLabels {
            problemText.addArrangedSubview(label)
            label.leadingAnchor.constraint(equalTo: problemText.leadingAnchor, constant: textInset).isActive = true
            label.widthAnchor.constraint(equalTo: problemText.widthAnchor, constant: -textInset).isActive = true
        }
        for label in effectLabels {
            problemText.addArrangedSubview(label)
            label.leadingAnchor.constraint(equalTo: problemText.leadingAnchor, constant: textInset).isActive = true
            label.widthAnchor.constraint(equalTo: problemText.widthAnchor, constant: -textInset).isActive = true
        }
        actionsStack.orientation = .horizontal
        actionsStack.alignment = .centerY
        actionsStack.spacing = 8
        for button in actionButtons { actionsStack.addArrangedSubview(button) }
        contentStack.addArrangedSubview(actionsStack)
        actionFeedbackLabel.font = Theme.ui(11)
        actionFeedbackLabel.maximumNumberOfLines = 0
        actionFeedbackStatusRow.isHidden = true
        contentStack.addArrangedSubview(actionFeedbackStatusRow)
        actionFeedbackStatusRow.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
        update(problem: problem, copy: copy)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func update(
        problem: SetupWindowProblem,
        copy: SetupWindowSharedPanelBlockCopy,
        actionFeedback: SetupWindowActionFeedback? = nil
    ) {
        self.problem = problem
        titleLabel.stringValue = copy.title
        severityDot.update(severity: problem.severity)
        for (index, label) in paragraphLabels.enumerated() {
            label.stringValue = index < copy.paragraphs.count ? copy.paragraphs[index] : ""
            label.isHidden = index >= copy.paragraphs.count
        }
        for (index, label) in effectLabels.enumerated() {
            label.stringValue = index < copy.effects.count ? copy.effects[index] : ""
            label.isHidden = index >= copy.effects.count
        }
        for (index, button) in actionButtons.enumerated() {
            guard index < copy.buttons.count else {
                button.isHidden = true
                continue
            }
            let model = copy.buttons[index]
            button.tag = problem.openingReasonOrder ?? 0
            button.title = model.title
            if let selector = selectors[model.action] {
                button.target = actionTarget
                button.action = selector
                button.identifier = setupWindowControlRole(selector, roleQualifier)
            }
            button.isHidden = false
        }
        let actionWidth = actionButtons[0].fittingSize.width
        let titleWidth = titleLabel.intrinsicContentSize.width + severityDot.intrinsicContentSize.width + heading.spacing
        let spaceForText = SetupWindowGeometry.contentWidth - 2 * horizontalInset - problemRow.spacing - actionWidth
        let placeBesideText = copy.buttons.count == 1 && titleWidth <= spaceForText
        let actionContainer = placeBesideText ? problemRow : contentStack
        if actionsStack.superview !== actionContainer {
            actionsStack.removeFromSuperview()
            if placeBesideText {
                problemRow.addArrangedSubview(actionsStack)
            } else {
                contentStack.insertArrangedSubview(actionsStack, at: 1)
            }
        }
        actionsStack.edgeInsets = NSEdgeInsets(top: 0, left: placeBesideText ? 0 : severityDot.intrinsicContentSize.width + heading.spacing, bottom: 0, right: 0)
        textWidth.constant = placeBesideText ? -(actionWidth + problemRow.spacing) : 0
        actionsStack.isHidden = copy.buttons.isEmpty
        if let actionFeedback {
            actionFeedbackLabel.stringValue = actionFeedback.message
            actionFeedbackLabel.textColor = actionFeedback.tone.color
            actionFeedbackStatusRow.showStatus(actionFeedback.tone)
            actionFeedbackStatusRow.isHidden = false
        } else {
            actionFeedbackLabel.stringValue = ""
            actionFeedbackStatusRow.isHidden = true
        }
        accessibilityLabelText = localized(
            "app.setup.problem.accessibilityLabel",
            localized(problem.severity == .error ? "app.setup.severity.error" : "app.setup.severity.warning"),
            copy.title
        )
        setAccessibilityLabel(accessibilityLabelText)
    }
}

private func makeSetupPanelButton(
    title: String,
    action: SetupWindowSharedPanelAction,
    qualifier: String,
    target: AnyObject?,
    selectors: [SetupWindowSharedPanelAction: Selector]
) -> SetupPrimaryButton {
    guard let selector = selectors[action] else {
        preconditionFailure("missing selector for shared panel action \(action.rawValue)")
    }
    let button = SetupPrimaryButton(title: title, target: target, action: selector)
    button.bezelStyle = .rounded
    button.identifier = setupWindowControlRole(selector, qualifier)
    return button
}

private func makeSetupPanelLabel(
    _ text: String, font: NSFont, color: NSColor
) -> NSTextField {
    let label = makeSetupWindowWrappingLabel(text)
    label.font = font
    label.textColor = color
    label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return label
}
