import AppKit
import Core
import Foundation

enum SetupWindowGeneralStatusTone {
    case success
    case warning
    case error
    case neutral

    var color: NSColor {
        switch self {
        case .success: return Theme.ok
        case .warning: return Theme.warn
        case .error: return Theme.err
        case .neutral: return Theme.faint
        }
    }
}

struct SetupWindowGeneralIndicator {
    let text: String
    let tone: SetupWindowGeneralStatusTone
}

enum SetupWindowCmuxActionResult: Equatable {
    case fileOpened
    case directoryOpened
    case openFailed
    case targetUnavailable
    case clipboardWriteFailed

    var message: String {
        switch self {
        case .fileOpened: return localized("app.status.cmux.configOpened")
        case .directoryOpened: return localized("app.status.cmux.configDirectoryOpened")
        case .openFailed: return localized("app.status.cmux.configOpenFailed")
        case .targetUnavailable: return localized("app.status.cmux.configUnavailable")
        case .clipboardWriteFailed: return localized("app.status.cmux.configClipboardFailed")
        }
    }

    var tone: SetupWindowGeneralStatusTone {
        switch self {
        case .fileOpened, .directoryOpened: return .success
        case .openFailed, .targetUnavailable, .clipboardWriteFailed: return .warning
        }
    }
}

enum SetupWindowGeneralTerminalTestResult {
    case notRun
    case running(Terminal)
    case succeeded(Terminal)
    case failed(Terminal, any Error)

    var testedTerminal: Terminal? {
        switch self {
        case .notRun: return nil
        case .running(let terminal), .succeeded(let terminal), .failed(let terminal, _): return terminal
        }
    }
}

enum SetupWindowGeneralLanguageChange: Equatable {
    case unchanged
    case changed
    case restartBlocked
    case restartFailed

    var message: String? {
        switch self {
        case .unchanged: return nil
        case .changed: return localized("app.language.note")
        case .restartBlocked: return localized("app.language.restartDeferred")
        case .restartFailed: return localized("app.language.restartFailed")
        }
    }
}

/// A complete value passed into one retained pane. Text that depends on a live system check is
/// prepared by the controller; this view only turns the snapshot and presentation model into UI.
struct SetupWindowGeneralPaneState {
    let presentation: SetupWindowPresentation
    let appVersion: String
    let requestRelativeTime: String?
    let terminalInstallations: [SetupWindowTerminalInstallation]
    let nativeHostStatus: SetupWindowGeneralIndicator
    let appSocketStatus: SetupWindowGeneralIndicator
    let terminalStatus: SetupWindowGeneralIndicator
    let tools: SetupWindowToolResults?
    let savedTabActivation: TabActivation
    let terminalTestResult: SetupWindowGeneralTerminalTestResult
    let storedLanguage: String
    let resolvedLanguage: String
    let languageChange: SetupWindowGeneralLanguageChange
    let cmuxFeedback: SetupWindowCmuxActionResult?

    var terminal: Terminal { presentation.previews.general.terminal }

    func isInstalled(_ terminal: Terminal) -> Bool {
        terminalInstallations.first { $0.terminal == terminal }?.isInstalled ?? false
    }
}

enum SetupWindowGeneralAction: CaseIterable, Hashable {
    case terminalChanged
    case tabActivationChanged
    case testTerminal
    case languageChanged
    case restartForLanguage
    case reshowInstall
    case openCmuxConfig
    case refreshCmuxStatus
    case refreshRexStatus
}

final class SetupWindowGeneralPane: NSView, NSPopoverDelegate {
    let helpButton: NSButton
    let terminalPopup: NSPopUpButton
    let activationSegment: NSSegmentedControl
    let terminalTestButton: NSButton
    var languagePopup: NSPopUpButton { languageSection.languagePopup }
    var languageRestartButton: NSButton { languageSection.languageRestartButton }
    let guideButton: NSButton
    let previewView: SetupWindowPreviewView
    let generalHelpPopover: NSPopover
    let requestStatusLabel = makeSetupWindowWrappingLabel()
    var languageNoteLabel: NSTextField { languageSection.languageNoteLabel }
    private(set) var savedTabActivationForTesting: TabActivation = .foreground

    private weak var actionTarget: AnyObject?
    private let selectors: [SetupWindowGeneralAction: Selector]
    private let terminalTestResultStatusRow = SetupStatusRow()
    private var terminalTestResultLabel: SetupWindowWrappingLabel { terminalTestResultStatusRow.label }
    private let helpInputHint = makeSetupWindowWrappingLabel()
    private let extensionStatusExplanation = makeSetupWindowWrappingLabel()
    private let cmuxFeedbackStatusRow = SetupStatusRow()
    private var cmuxFeedbackLabel: SetupWindowWrappingLabel { cmuxFeedbackStatusRow.label }
    private let nativeHostDetailRow: SetupWindowGeneralPopoverRow
    private let appSocketDetailRow: SetupWindowGeneralPopoverRow
    private let terminalDetailRow: SetupWindowGeneralPopoverRow
    private let toolDetailRows: [String: SetupWindowGeneralPopoverRow]
    private let cmuxActionsRow: NSStackView
    private lazy var rexRefreshButton = generalButton(
        localized("app.setup.action.refreshRexStatus"), action: .refreshRexStatus,
        roleQualifier: "connection-details.rex-refresh"
    )
    private let mainContentStack = NSStackView()
    private let leftColumn = NSStackView()
    private let languageSection: SetupWindowLanguageControls
    private let versionLabel = NSTextField(labelWithString: "")

    var requestStatusTextForTesting: String { requestStatusLabel.stringValue }
    var terminalStatusTextForTesting: String { terminalDetailRow.valueTextForTesting }
    var terminalStatusColorForTesting: CGColor? { terminalDetailRow.valueColorForTesting }
    var terminalTestResultTextForTesting: String { terminalTestResultLabel.stringValue }
    var terminalTestResultIsHiddenForTesting: Bool { terminalTestResultStatusRow.isHidden }
    var helpInputHintForTesting: String { helpInputHint.stringValue }
    var helpRequestTextForTesting: String { extensionStatusExplanation.stringValue }
    var helpVersionForTesting: String { versionLabel.stringValue }
    var warpHintIsHiddenForTesting: Bool { hintLabel.isHidden }
    var hintTextForTesting: String { hintLabel.stringValue }
    var previewCaptionForTesting: String { previewCaption.stringValue }
    var terminalDetailTitleForTesting: String { terminalDetailRow.titleLabel.stringValue }
    var terminalDetailValueForTesting: String { terminalDetailRow.valueTextForTesting }
    var rexRefreshButtonForTesting: NSButton { rexRefreshButton }
    var wrappingStatusLabelsForTesting: [NSTextField] {
        [terminalTestResultLabel, extensionStatusExplanation, cmuxFeedbackLabel,
         languageNoteLabel, hintLabel, previewCaption]
    }
    var cmuxFeedbackTextForTesting: String { cmuxFeedbackLabel.stringValue }
    var cmuxFeedbackIsHiddenForTesting: Bool { cmuxFeedbackStatusRow.isHidden }
    var cmuxActionButtonRolesForTesting: [NSUserInterfaceItemIdentifier] {
        cmuxActionsRow.arrangedSubviews.compactMap { ($0 as? NSButton)?.identifier }
    }
    var leftColumnForTesting: NSStackView { leftColumn }
    var statusDotFramesForTesting: [NSRect] {
        [nativeHostDetailRow.statusDotForTesting.frame, appSocketDetailRow.statusDotForTesting.frame,
         terminalDetailRow.statusDotForTesting.frame]
            + toolDetailRows.values.map { $0.statusDotForTesting.frame }
    }
    var statusDotsAreAccessibilityElementsForTesting: [Bool] {
        [nativeHostDetailRow.statusDotIsAccessibilityElementForTesting,
         appSocketDetailRow.statusDotIsAccessibilityElementForTesting,
         terminalDetailRow.statusDotIsAccessibilityElementForTesting]
            + toolDetailRows.values.map(\.statusDotIsAccessibilityElementForTesting)
    }

    init(
        state: SetupWindowGeneralPaneState,
        target: AnyObject,
        selectors: [SetupWindowGeneralAction: Selector]
    ) {
        precondition(
            SetupWindowGeneralAction.allCases.allSatisfy { selectors[$0] != nil },
            "the General pane needs a selector for every controller action it presents"
        )
        self.actionTarget = target
        self.selectors = selectors

        let detailsButton = NSButton(title: "", target: nil, action: nil)
        helpButton = detailsButton
        let terminalControl = SetupPopUpButton(frame: .zero, pullsDown: false)
        terminalPopup = terminalControl
        activationSegment = NSSegmentedControl(labels: ["", ""], trackingMode: .selectOne, target: target, action: selectors[.tabActivationChanged]!)
        terminalTestButton = SetupButton(title: "", target: target, action: selectors[.testTerminal]!)
        languageSection = SetupWindowLanguageControls(target: target, change: selectors[.languageChanged]!, restart: selectors[.restartForLanguage]!)
        guideButton = SetupButton(title: "", target: target, action: selectors[.reshowInstall]!)
        previewView = SetupWindowPreviewView(model: state.presentation.previews.general)
        generalHelpPopover = NSPopover()
        nativeHostDetailRow = SetupWindowGeneralPopoverRow(title: localized("app.setup.general.connection.nativeHost"))
        appSocketDetailRow = SetupWindowGeneralPopoverRow(title: localized("app.setup.general.connection.appSocket"))
        terminalDetailRow = SetupWindowGeneralPopoverRow(title: "")
        toolDetailRows = Dictionary(uniqueKeysWithValues: ["zoxide", "gh", "claude"].map {
            ($0, SetupWindowGeneralPopoverRow(title: $0))
        })
        cmuxActionsRow = NSStackView()

        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: SetupWindowGeometry.windowWidth).isActive = true

        buildRequestStatusRow()
        buildTerminalRow()
        buildActivationRow()
        buildLanguageAndActions()
        buildConnectionPopover()

        mainContentStack.orientation = .horizontal
        mainContentStack.alignment = .top
        mainContentStack.distribution = .fill
        mainContentStack.spacing = SetupWindowGeometry.columnGap
        mainContentStack.translatesAutoresizingMaskIntoConstraints = false
        // Hug below the sections' own 250 so a column shorter than the preview keeps its height;
        // at a tie AppKit stretched the first section instead.
        mainContentStack.setHuggingPriority(NSLayoutConstraint.Priority(240), for: .vertical)
        for view in [
            terminalRow,
            activationRow,
            languageSection,
        ] {
            leftColumn.addArrangedSubview(view)
        }
        leftColumn.orientation = .vertical
        leftColumn.alignment = .leading
        leftColumn.distribution = .fill
        leftColumn.spacing = 19
        leftColumn.translatesAutoresizingMaskIntoConstraints = false
        leftColumn.setHuggingPriority(.required, for: .vertical)
        leftColumn.widthAnchor.constraint(equalToConstant: SetupWindowGeometry.controlsWidth).isActive = true
        hintLabel.widthAnchor.constraint(lessThanOrEqualTo: leftColumn.widthAnchor).isActive = true
        terminalTestResultStatusRow.widthAnchor.constraint(lessThanOrEqualTo: leftColumn.widthAnchor).isActive = true
        buildSetupPreviewCard(in: previewColumn, title: previewTitle, preview: previewView, caption: previewCaption)
        mainContentStack.addArrangedSubview(leftColumn)
        mainContentStack.addArrangedSubview(previewColumn)
        let divider = NSView()
        divider.wantsLayer = true
        divider.layer?.backgroundColor = Theme.border.cgColor
        divider.heightAnchor.constraint(equalToConstant: 1).isActive = true
        let body = NSStackView(views: [mainContentStack, divider, requestStatusRow])
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = 12
        body.translatesAutoresizingMaskIntoConstraints = false
        addSubview(body)
        for view in body.arrangedSubviews {
            view.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            body.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SetupWindowGeometry.inset),
            body.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -SetupWindowGeometry.inset),
            body.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            body.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
        ])

        update(state)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private let requestStatusRow = NSStackView()
    let terminalRow = NSStackView()
    private let activationRow = NSStackView()
    private let hintLabel = makeSetupWindowWrappingLabel()
    private let previewColumn = NSStackView()
    private let previewTitle = NSTextField(labelWithString: localized("app.setup.preview.general.title"))
    private let previewCaption = makeSetupWindowWrappingLabel()

    func update(_ state: SetupWindowGeneralPaneState) {
        updateRequestStatus(state)
        updateTerminalControls(state)
        updateActivation(state)
        updateLanguageControls(state)
        updateConnectionPopover(state)
        updateTestResult(state)
        previewView.update(state.presentation.previews.general)
        previewCaption.stringValue = previewView.effectDescription
        versionLabel.stringValue = "\(appDisplayName) \(state.appVersion)"
        if generalHelpPopover.isShown { sizeGeneralHelp() }
    }

    private func buildRequestStatusRow() {
        requestStatusLabel.font = Theme.ui(11)
        requestStatusLabel.textColor = Theme.dim
        helpButton.title = localized("app.setup.general.help")
        helpButton.isBordered = false
        helpButton.attributedTitle = NSAttributedString(
            string: helpButton.title,
            attributes: [.font: Theme.ui(11), .foregroundColor: Theme.dim,
                         .underlineStyle: NSUnderlineStyle.single.rawValue]
        )
        helpButton.target = self
        helpButton.action = #selector(presentGeneralHelp(_:))
        helpButton.identifier = setupWindowControlRole(#selector(presentGeneralHelp(_:)))

        helpButton.setContentHuggingPriority(.required, for: .horizontal)
        helpButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        requestStatusRow.orientation = .horizontal
        requestStatusRow.distribution = .fill
        requestStatusRow.alignment = .centerY
        requestStatusRow.spacing = 8
        requestStatusRow.addArrangedSubview(requestStatusLabel)
        requestStatusRow.addArrangedSubview(helpButton)
    }

    private func buildTerminalRow() {
        let title = setupControlTitle(localized("app.setup.general.terminal.title"))
        title.setContentCompressionResistancePriority(.required, for: .horizontal)
        terminalPopup.target = actionTarget
        terminalPopup.action = selectors[.terminalChanged]
        terminalPopup.identifier = setupWindowControlRole(selectors[.terminalChanged]!)
        terminalPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 139).isActive = true
        for terminal in Terminal.allCases {
            terminalPopup.addItem(withTitle: terminal.displayName)
            terminalPopup.lastItem?.representedObject = terminal.rawValue
        }
        terminalTestButton.title = localized("app.setup.general.terminalTest.title")
        terminalTestButton.bezelStyle = .rounded
        terminalTestButton.identifier = setupWindowControlRole(selectors[.testTerminal]!)
        terminalTestResultLabel.font = Theme.ui(11)
        terminalTestResultLabel.textColor = Theme.dim
        terminalTestResultStatusRow.isHidden = true

        let controls = NSStackView(views: [terminalPopup, terminalTestButton])
        controls.orientation = .horizontal
        controls.alignment = .centerY
        controls.spacing = 7
        terminalRow.orientation = .vertical
        terminalRow.alignment = .leading
        terminalRow.spacing = 5
        terminalRow.addArrangedSubview(title)
        terminalRow.addArrangedSubview(controls)
        terminalRow.addArrangedSubview(terminalTestResultStatusRow)
    }

    private func buildActivationRow() {
        let title = setupControlTitle(localized("app.setup.general.afterAction.title"))
        activationSegment.setLabel(localized("app.setup.general.afterAction.terminal"), forSegment: 0)
        activationSegment.setLabel(localized("app.setup.general.afterAction.current"), forSegment: 1)
        activationSegment.segmentStyle = .rounded
        activationSegment.identifier = setupWindowControlRole(selectors[.tabActivationChanged]!)
        activationSegment.setAccessibilityLabel(localized("app.setup.general.afterAction.title"))
        activationRow.orientation = .vertical
        activationRow.alignment = .leading
        activationRow.spacing = 5
        activationRow.addArrangedSubview(title)
        activationRow.addArrangedSubview(activationSegment)
        hintLabel.font = Theme.ui(11)
        hintLabel.textColor = Theme.dim
        hintLabel.maximumNumberOfLines = 0
        activationRow.addArrangedSubview(hintLabel)
    }

    private func buildLanguageAndActions() {
        guideButton.title = localized("app.button.showSetupGuide")
        guideButton.bezelStyle = .rounded
        guideButton.identifier = setupWindowControlRole(selectors[.reshowInstall]!)
    }

    private func buildConnectionPopover() {
        generalHelpPopover.behavior = .transient
        generalHelpPopover.delegate = self
        let controller = NSViewController()
        let content = NSStackView()
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 10
        content.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: localized("app.setup.general.help"))
        title.font = Theme.ui(14, .semibold)
        title.textColor = Theme.text
        extensionStatusExplanation.font = Theme.ui(11)
        extensionStatusExplanation.textColor = Theme.dim
        extensionStatusExplanation.maximumNumberOfLines = 0
        cmuxFeedbackLabel.font = Theme.ui(11)
        cmuxFeedbackLabel.maximumNumberOfLines = 0

        let cmuxConfig = generalButton(
            localized("app.setup.action.openCmuxConfig"), action: .openCmuxConfig,
            roleQualifier: "connection-details.cmux-config"
        )
        let cmuxRefresh = generalButton(
            localized("app.setup.action.refreshCmuxStatus"), action: .refreshCmuxStatus,
            roleQualifier: "connection-details.cmux-refresh"
        )
        cmuxActionsRow.orientation = .vertical
        cmuxActionsRow.alignment = .leading
        cmuxActionsRow.spacing = 7
        cmuxActionsRow.addArrangedSubview(cmuxConfig)
        cmuxActionsRow.addArrangedSubview(cmuxRefresh)

        content.addArrangedSubview(title)
        versionLabel.font = Theme.ui(11)
        versionLabel.textColor = Theme.dim
        content.addArrangedSubview(versionLabel)
        content.addArrangedSubview(guideButton)
        content.addArrangedSubview(extensionStatusExplanation)
        content.addArrangedSubview(nativeHostDetailRow)
        content.addArrangedSubview(appSocketDetailRow)
        content.addArrangedSubview(terminalDetailRow)
        let toolsTitle = NSTextField(labelWithString: localized("app.setup.general.connection.tools"))
        toolsTitle.font = Theme.ui(12, .semibold)
        toolsTitle.textColor = Theme.text
        content.addArrangedSubview(toolsTitle)
        for tool in ["zoxide", "gh", "claude"] {
            content.addArrangedSubview(toolDetailRows[tool]!)
        }
        content.addArrangedSubview(cmuxFeedbackStatusRow)
        cmuxFeedbackStatusRow.widthAnchor.constraint(lessThanOrEqualTo: content.widthAnchor).isActive = true
        content.addArrangedSubview(cmuxActionsRow)
        content.addArrangedSubview(rexRefreshButton)

        content.addArrangedSubview(helpInputHint)
        helpInputHint.font = Theme.ui(11)
        helpInputHint.textColor = Theme.dim
        helpInputHint.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
        extensionStatusExplanation.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true

        let root = NSView(frame: NSRect(x: 0, y: 0, width: 356, height: 370))
        root.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 15),
            content.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -15),
            content.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            content.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),
            content.widthAnchor.constraint(equalToConstant: 326),
        ])
        controller.view = root
        generalHelpPopover.contentViewController = controller
        generalHelpPopover.contentSize = NSSize(width: 356, height: 370)
    }

    private func generalButton(
        _ title: String,
        action: SetupWindowGeneralAction,
        roleQualifier: String
    ) -> NSButton {
        let button = SetupButton(title: title, target: actionTarget, action: selectors[action]!)
        button.bezelStyle = .rounded
        button.identifier = setupWindowControlRole(selectors[action]!, roleQualifier)
        return button
    }

    private func updateRequestStatus(_ state: SetupWindowGeneralPaneState) {
        switch state.presentation.connectionSentence {
        case .waitingForFirstRequest:
            requestStatusLabel.stringValue = localized("app.setup.general.request.waiting")
        case .requestRecorded:
            requestStatusLabel.stringValue = localized("app.setup.general.request.recorded", state.requestRelativeTime ?? "")
        }
        extensionStatusExplanation.stringValue = requestStatusLabel.stringValue
    }

    private func updateTerminalControls(_ state: SetupWindowGeneralPaneState) {
        for terminal in Terminal.allCases {
            guard let item = terminalPopup.itemArray.first(where: {
                ($0.representedObject as? String) == terminal.rawValue
            }) else { continue }
            if state.isInstalled(terminal) {
                item.title = terminal.displayName
                item.isEnabled = true
            } else {
                item.title = localized("app.terminal.notInstalled", terminal.displayName)
                item.isEnabled = false
            }
        }
        if let index = Terminal.allCases.firstIndex(of: state.terminal) {
            terminalPopup.selectItem(at: index)
        }
        if state.terminal == .rex {
            terminalTestButton.title = localized("app.setup.general.terminalTest.sessionTitle")
        } else {
            terminalTestButton.title = localized(state.terminal.cmuxChannel == nil
                ? "app.setup.general.terminalTest.title" : "app.setup.general.terminalTest.workspaceTitle")
        }
        hintLabel.isHidden = state.terminal != .warp
        helpInputHint.stringValue = localized(state.terminal.cmuxChannel == nil
            ? "app.setup.general.hint.tabs" : "app.setup.general.hint.workspace")
        hintLabel.stringValue = state.terminal == .warp ? localized("app.setup.general.hint.warp") : ""
    }

    private func updateActivation(_ state: SetupWindowGeneralPaneState) {
        savedTabActivationForTesting = state.savedTabActivation
        if state.terminal == .warp {
            activationSegment.selectedSegment = 0
            activationSegment.isEnabled = false
        } else {
            activationSegment.selectedSegment = state.savedTabActivation == .background ? 1 : 0
            activationSegment.isEnabled = true
        }
        activationSegment.setAccessibilityHelp(state.terminal == .warp ? hintLabel.stringValue : nil)
        styleSetupSegments(activationSegment)
        activationSegment.setAccessibilityValue(
            activationSegment.label(forSegment: activationSegment.selectedSegment)
        )
    }

    private func updateLanguageControls(_ state: SetupWindowGeneralPaneState) {
        languageSection.update(state)
    }

    private func updateConnectionPopover(_ state: SetupWindowGeneralPaneState) {
        nativeHostDetailRow.update(state.nativeHostStatus)
        appSocketDetailRow.update(state.appSocketStatus)
        terminalDetailRow.titleLabel.stringValue = localized(
            "app.setup.general.connection.terminal", state.terminal.displayName
        )
        terminalDetailRow.update(state.terminalStatus)
        if let feedback = state.cmuxFeedback {
            cmuxFeedbackLabel.stringValue = feedback.message
            cmuxFeedbackLabel.textColor = feedback.tone.color
            cmuxFeedbackStatusRow.showStatus(feedback.tone)
            cmuxFeedbackStatusRow.isHidden = false
        } else {
            cmuxFeedbackLabel.stringValue = ""
            cmuxFeedbackStatusRow.isHidden = true
        }
        for name in ["zoxide", "gh", "claude"] {
            let status: SetupWindowGeneralIndicator
            guard let tools = state.tools, let available = tools.available[name] else {
                status = .init(text: localized("app.setup.severity.unknown"), tone: .neutral)
                toolDetailRows[name]?.update(status)
                continue
            }
            if !available {
                status = .init(text: localized("app.setup.general.tools.notFound"), tone: .warning)
            } else if name == "claude", tools.executable[name] == false {
                status = .init(text: localized("app.setup.general.tools.notExecutable"), tone: .warning)
            } else {
                status = .init(text: localized("app.setup.general.tools.found"), tone: .success)
            }
            toolDetailRows[name]?.update(status)
        }
        cmuxActionsRow.isHidden = state.terminal.cmuxChannel == nil
        rexRefreshButton.isHidden = state.terminal != .rex
    }

    private func updateTestResult(_ state: SetupWindowGeneralPaneState) {
        guard state.terminalTestResult.testedTerminal == nil
                || state.terminalTestResult.testedTerminal == state.terminal else {
            terminalTestResultLabel.stringValue = ""
            terminalTestResultStatusRow.isHidden = true
            return
        }
        switch state.terminalTestResult {
        case .notRun:
            terminalTestResultStatusRow.isHidden = true
            terminalTestResultLabel.stringValue = ""
        case .running(_):
            terminalTestResultLabel.stringValue = localized("app.test.running")
            terminalTestResultLabel.textColor = Theme.dim
            terminalTestResultStatusRow.showStatus(.neutral)
            terminalTestResultStatusRow.isHidden = false
        case .succeeded(let terminal):
            if terminal == .rex {
                terminalTestResultLabel.stringValue = localized("app.setup.general.terminalTest.success.session")
            } else if terminal.cmuxChannel == nil {
                terminalTestResultLabel.stringValue = localized("app.setup.general.terminalTest.success.tab")
            } else {
                terminalTestResultLabel.stringValue = localized("app.setup.general.terminalTest.success.workspace")
            }
            terminalTestResultLabel.textColor = Theme.ok
            terminalTestResultStatusRow.showStatus(.success)
            terminalTestResultStatusRow.isHidden = false
        case .failed(_, let error):
            terminalTestResultLabel.stringValue = localized("app.test.failed", localizedErrorMessage(error))
            terminalTestResultLabel.textColor = Theme.err
            terminalTestResultStatusRow.showStatus(.error)
            terminalTestResultStatusRow.isHidden = false
        }
    }

    func sizeGeneralHelp() {
        guard let root = generalHelpPopover.contentViewController?.view else { return }
        root.setFrameSize(NSSize(width: 356, height: root.frame.height))
        root.layoutSubtreeIfNeeded()
        root.layoutSubtreeIfNeeded()
        generalHelpPopover.contentSize = NSSize(width: 356, height: root.fittingSize.height)
        root.setFrameSize(generalHelpPopover.contentSize)
        root.layoutSubtreeIfNeeded()
    }

    @objc private func presentGeneralHelp(_ sender: NSButton) {
        showHelp()
    }

    func showHelp() {
        sizeGeneralHelp()
        generalHelpPopover.show(relativeTo: helpButton.bounds, of: helpButton, preferredEdge: .maxY)
    }

    func popoverDidClose(_ notification: Notification) {
        if !isHidden { window?.makeFirstResponder(helpButton) }
    }

}

private final class SetupWindowGeneralPopoverRow: NSStackView {
    let titleLabel: NSTextField
    private let dot = SetupStatusGlyph(frame: .zero)
    private let valueLabel = makeSetupWindowWrappingLabel()
    var valueColorForTesting: CGColor? { dot.tone.color.cgColor }
    var valueTextForTesting: String { valueLabel.stringValue }
    var statusDotForTesting: NSView { dot }
    var statusDotIsAccessibilityElementForTesting: Bool { dot.isAccessibilityElementForTesting }

    init(title: String) {
        titleLabel = NSTextField(labelWithString: title)
        super.init(frame: .zero)
        orientation = .horizontal
        alignment = .top
        spacing = 7
        titleLabel.font = Theme.ui(11, .medium)
        titleLabel.textColor = Theme.text
        titleLabel.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        valueLabel.font = Theme.ui(11)
        valueLabel.textColor = Theme.dim
        valueLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addArrangedSubview(dot)
        addArrangedSubview(titleLabel)
        addArrangedSubview(valueLabel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func update(_ indicator: SetupWindowGeneralIndicator) {
        dot.update(tone: indicator.tone)
        valueLabel.stringValue = indicator.text
    }
}

final class SetupWindowLanguageControls: NSStackView {
    let languagePopup = SetupPopUpButton(frame: .zero, pullsDown: false)
    let languageRestartButton: NSButton
    private let languageStatusRow = SetupStatusRow()
    var languageNoteLabel: NSTextField { languageStatusRow.label }

    init(target: AnyObject?, change: Selector, restart: Selector, trailing: NSView? = nil) {
        languageRestartButton = SetupButton(title: "", target: target, action: restart)
        super.init(frame: .zero)
        languagePopup.addItem(withTitle: localized("app.language.followSystem"))
        languagePopup.lastItem?.representedObject = automaticLocalePreference
        for tag in supportedLocales {
            languagePopup.addItem(withTitle: Self.languageMenuTitles[tag] ?? tag)
            languagePopup.lastItem?.representedObject = tag
        }
        languagePopup.target = target
        languagePopup.action = change
        languagePopup.identifier = setupWindowControlRole(change)
        languagePopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 185).isActive = true
        languageRestartButton.title = localized("app.button.restartNow")
        languageRestartButton.bezelStyle = .rounded
        languageRestartButton.identifier = setupWindowControlRole(restart)
        languageNoteLabel.font = Theme.ui(11)
        languageNoteLabel.textColor = Theme.dim

        let languageTitle = setupControlTitle(localized("app.card.language.title"))
        let restartRow = NSStackView(views: [languageStatusRow, languageRestartButton])
        restartRow.orientation = .horizontal
        restartRow.alignment = .centerY
        restartRow.spacing = 8
        restartRow.distribution = .fill
        languageRestartButton.setContentHuggingPriority(.required, for: .horizontal)
        languageRestartButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        self.orientation = .vertical
        self.alignment = .leading
        self.spacing = 7
        if let trailing {
            let line = NSStackView(views: [languageTitle, languagePopup, NSView(), trailing])
            line.alignment = .centerY
            addArrangedSubview(line)
            line.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        } else {
            addArrangedSubview(languageTitle)
            addArrangedSubview(languagePopup)
        }
        self.addArrangedSubview(restartRow)
        restartRow.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func update(_ state: SetupWindowGeneralPaneState) {
        let entries = languagePopup.itemArray.map { $0.representedObject as? String }
        languagePopup.selectItem(at: languagePickerIndex(
            stored: state.storedLanguage,
            drawn: state.resolvedLanguage,
            entries: entries
        ))
        languageNoteLabel.stringValue = state.languageChange.message ?? ""
        let showRestart = state.languageChange != .unchanged
        let tone: SetupWindowGeneralStatusTone = switch state.languageChange {
        case .changed, .restartBlocked: .warning
        case .restartFailed: .error
        default: .neutral
        }
        languageStatusRow.showStatus(tone)
        languageNoteLabel.textColor = tone == .neutral ? Theme.dim : tone.color
        languageStatusRow.isHidden = !showRestart
        languageNoteLabel.isHidden = !showRestart
        languageRestartButton.isHidden = !showRestart
    }

    private static let languageMenuTitles = [
        "en": "English",
        "ko": "한국어",
        "ja": "日本語",
        "zh-Hans": "简体中文",
        "zh-Hant": "繁體中文",
    ]
}
