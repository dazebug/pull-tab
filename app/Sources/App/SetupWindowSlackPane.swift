import AppKit
import Core

struct SetupWindowSlackField {
    let raw: String
    let value: String?
    let notice: String

    init(_ raw: String, validate: (String) throws -> String) {
        self.raw = raw
        do {
            value = try validate(raw)
            notice = ""
        } catch {
            value = nil
            notice = slackThreadRequestErrorMessage(error)
        }
    }
}

struct SetupWindowSlackPaneState {
    let workDirectory: SetupWindowSlackField
    let instruction: SetupWindowSlackField
    let hotKeyDisplayString: String?
    var isRecordingHotKey: Bool
    let needsModifierWarning: Bool
    let registrationFailureStatus: Int32?
    let loginItemStatus: LoginItemStatus
    let loginItemFailureMessage: String?
    var claudeIsExecutable = true

    var canRecordHotKey: Bool { workDirectory.value != nil || hotKeyDisplayString != nil }
}

enum SetupWindowSlackAction: CaseIterable, Hashable {
    case slackThreadSettingsEdited
    case chooseSlackWorkDirectory
    case recordSlackHotKey
    case clearSlackHotKey
    case slackLoginItemToggled
}

final class SetupWindowSlackPane: NSView {
    let workDirectoryField = NSTextField(string: "")
    let chooseWorkDirectoryButton = SetupPrimaryButton(title: "", target: nil, action: nil)
    let workDirectoryValidationStatusRow = SetupStatusRow()
    var workDirectoryValidationLabel: SetupWindowWrappingLabel { workDirectoryValidationStatusRow.label }
    let instructionField = NSTextField(string: "")
    let instructionValidationStatusRow = SetupStatusRow()
    var instructionValidationLabel: SetupWindowWrappingLabel { instructionValidationStatusRow.label }
    let hotKeyButton = SetupPrimaryButton(title: "", target: nil, action: nil)
    let clearHotKeyButton = SetupPrimaryButton(title: "", target: nil, action: nil)
    let hotKeyFeedbackRow = SetupStatusRow()
    var hotKeyStatusLabel: SetupWindowWrappingLabel { hotKeyFeedbackRow.label }
    let loginItemCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    let loginItemFeedbackRow = SetupStatusRow()
    var loginItemStatusLabel: SetupWindowWrappingLabel { loginItemFeedbackRow.label }
    let previewTitleLabel = makeSetupWindowWrappingLabel()
    let previewView = NSStackView()
    let previewFolder = makeSetupWindowWrappingLabel()
    private var previewCard: NSStackView!
    private let previewWarning = SetupStatusRow()
    let previewInstruction = makeSetupWindowWrappingLabel()
    let previewLink = makeSetupWindowWrappingLabel("https://example.slack.com/archives/C0123456789/p1766000000000000")
    let shortcutBadge = NSTextField(labelWithString: "")
    private let shortcutCap = NSStackView()
    private let shortcutDisabledHint = makeSetupWindowWrappingLabel()
    var panePrimaryAction: SetupPrimaryButton? {
        workDirectoryField.stringValue.isEmpty ? chooseWorkDirectoryButton : nil
    }
    let previewCaptionLabel = makeSetupWindowWrappingLabel()

    private weak var actionTarget: AnyObject?
    private let selectors: [SetupWindowSlackAction: Selector]
    private let contentStack = NSStackView()
    private let leftColumn = NSStackView()
    let workDirectorySection = NSStackView()
    let instructionSection = NSStackView()
    private let hotKeySection = NSStackView()
    private let loginItemSection = NSStackView()
    private let previewColumn = NSStackView()
    private var drawnWorkDirectory: String?
    private var drawnInstruction: String?

    var workDirectoryValidationIsHiddenForTesting: Bool { workDirectoryValidationStatusRow.isHidden }
    var instructionValidationIsHiddenForTesting: Bool { instructionValidationStatusRow.isHidden }
    var hotKeyStatusIsHiddenForTesting: Bool { hotKeyFeedbackRow.isHidden }
    var loginItemStatusIsHiddenForTesting: Bool { loginItemFeedbackRow.isHidden }
    var hotKeyStatusTextForTesting: String { hotKeyStatusLabel.stringValue }
    var loginItemStatusTextForTesting: String { loginItemStatusLabel.stringValue }
    var previewTitleForTesting: String { previewTitleLabel.stringValue }
    var leftColumnForTesting: NSStackView { leftColumn }
    var wrappingStatusLabelsForTesting: [NSTextField] {
        [workDirectoryValidationLabel, instructionValidationLabel, hotKeyStatusLabel,
         loginItemStatusLabel, previewTitleLabel, previewCaptionLabel, previewWarning.label, previewFolder, previewInstruction, previewLink]
    }

    var actionControlsForTesting: [(NSControl, SetupWindowSlackAction, String?)] {
        [
            (workDirectoryField, .slackThreadSettingsEdited, "workDirectory"),
            (instructionField, .slackThreadSettingsEdited, "instruction"),
            (chooseWorkDirectoryButton, .chooseSlackWorkDirectory, nil),
            (hotKeyButton, .recordSlackHotKey, nil),
            (clearHotKeyButton, .clearSlackHotKey, nil),
            (loginItemCheckbox, .slackLoginItemToggled, nil),
        ]
    }

    private let loginShellPathProvider: () -> String

    init(
        state: SetupWindowSlackPaneState,
        target: AnyObject,
        selectors: [SetupWindowSlackAction: Selector],
        loginShellPathProvider: @escaping () -> String
    ) {
        precondition(
            SetupWindowSlackAction.allCases.allSatisfy { selectors[$0] != nil },
            "the Slack pane needs a selector for every controller action it presents"
        )
        actionTarget = target
        self.selectors = selectors
        self.loginShellPathProvider = loginShellPathProvider

        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: SetupWindowGeometry.windowWidth).isActive = true

        buildWorkDirectorySection()
        buildInstructionSection()
        buildHotKeySection()
        buildLoginItemSection()
        buildPreviewColumn()
        buildLayout()
        update(state)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func update(_ state: SetupWindowSlackPaneState, revealInstruction: Bool = false) {
        updateDraft(
            workDirectoryField,
            storedValue: state.workDirectory.raw,
            drawnValue: &drawnWorkDirectory
        )
        updateDraft(
            instructionField,
            storedValue: state.instruction.raw,
            drawnValue: &drawnInstruction
        )

        workDirectoryValidationLabel.stringValue = state.workDirectory.notice
        instructionValidationLabel.stringValue = state.instruction.notice
        workDirectoryValidationStatusRow.isHidden = state.workDirectory.notice.isEmpty
            || (state.workDirectory.raw.isEmpty && state.hotKeyDisplayString == nil)
        instructionValidationStatusRow.isHidden = state.instruction.notice.isEmpty

        updateHotKey(state)
        updateLoginItem(state)
        instructionSection.isHidden = !revealInstruction && !isEditing(instructionField)
            && state.workDirectory.raw.isEmpty && state.instruction.raw.isEmpty
        loginItemSection.isHidden = state.hotKeyDisplayString == nil && state.loginItemStatus == .disabled
            && state.loginItemFailureMessage?.isEmpty != false
        let folder = state.workDirectory.value
        previewFolder.stringValue = folder.map { localized("app.setup.preview.slack.folder", $0) } ?? ""
        previewFolder.isHidden = folder == nil
        let message = state.instruction.value
        let hasFieldError = !workDirectoryValidationStatusRow.isHidden || !instructionValidationStatusRow.isHidden
        let cannotAppend: Bool
        if let folder, let message {
            let request = slackThreadRequest(link: previewLink.stringValue, workDirectory: folder, instruction: message)
            cannotAppend = appendedClaudeOpeningMessage(request, loginShell: loginShellPathProvider(),
                                                       claudeIsExecutable: state.claudeIsExecutable) == nil
        } else {
            cannotAppend = false
        }
        previewWarning.isHidden = !cannotAppend
        previewCard.isHidden = hasFieldError || cannotAppend
        previewInstruction.stringValue = message ?? ""
        previewInstruction.isHidden = message?.isEmpty != false

        if let hotKeyDisplayString = state.hotKeyDisplayString {
            previewTitleLabel.stringValue = localized(
                "app.setup.preview.slack.title.withHotKey",
                hotKeyDisplayString
            )
        } else {
            previewTitleLabel.stringValue = localized("app.setup.preview.slack.title.withoutHotKey")
        }
        previewCaptionLabel.stringValue = localized("app.setup.preview.slack.caption")
    }

    private func updateDraft(_ field: NSTextField, storedValue: String, drawnValue: inout String?) {
        if field.stringValue == storedValue {
            drawnValue = storedValue
        } else if !isEditing(field),
                  drawnValue == nil || field.stringValue == drawnValue {
            field.stringValue = storedValue
            drawnValue = storedValue
        }
    }

    private func isEditing(_ field: NSTextField) -> Bool {
        guard let window, let editor = field.currentEditor() else { return false }
        return window.firstResponder === editor
    }

    private func updateHotKey(_ state: SetupWindowSlackPaneState) {
        let hasShortcut = state.hotKeyDisplayString != nil

        hotKeyButton.title = state.isRecordingHotKey ? localized("app.slack.hotKey.recording")
            : hasShortcut ? localized("app.button.change") : localized("app.slack.hotKey.set")
        hotKeyButton.isEnabled = state.isRecordingHotKey || state.canRecordHotKey
        shortcutDisabledHint.isHidden = hotKeyButton.isEnabled
        hotKeyButton.setAccessibilityHelp(shortcutDisabledHint.isHidden ? nil : shortcutDisabledHint.stringValue)
        shortcutBadge.stringValue = state.hotKeyDisplayString ?? ""
        shortcutCap.isHidden = !hasShortcut
        clearHotKeyButton.isHidden = state.isRecordingHotKey || !hasShortcut

        if state.isRecordingHotKey, state.needsModifierWarning {
            hotKeyStatusLabel.stringValue = localized("app.slack.hotKey.needsModifier")
            hotKeyStatusLabel.textColor = Theme.warn
            hotKeyFeedbackRow.showStatus(.warning)
            hotKeyFeedbackRow.isHidden = false
        } else if !state.isRecordingHotKey, let status = state.registrationFailureStatus {
            hotKeyStatusLabel.stringValue = localized("app.slack.hotKey.registerFailed", status)
            hotKeyStatusLabel.textColor = Theme.err
            hotKeyFeedbackRow.showStatus(.error)
            hotKeyFeedbackRow.isHidden = false
        } else {
            hotKeyStatusLabel.stringValue = ""
            hotKeyFeedbackRow.isHidden = true
        }
    }

    private func updateLoginItem(_ state: SetupWindowSlackPaneState) {
        loginItemCheckbox.state = state.loginItemStatus == .disabled ? .off : .on
        if let failure = state.loginItemFailureMessage, !failure.isEmpty {
            loginItemStatusLabel.stringValue = failure
            loginItemStatusLabel.textColor = Theme.err
            loginItemFeedbackRow.showStatus(.error)
            loginItemFeedbackRow.isHidden = false
        } else if state.loginItemStatus == .requiresApproval {
            loginItemStatusLabel.stringValue = slackLoginItemStatusMessage(state.loginItemStatus)
            loginItemStatusLabel.textColor = Theme.warn
            loginItemFeedbackRow.showStatus(.warning)
            loginItemFeedbackRow.isHidden = false
        } else {
            loginItemStatusLabel.stringValue = ""
            loginItemFeedbackRow.isHidden = true
        }
    }

    private func buildWorkDirectorySection() {
        let title = setupControlTitle(localized("app.setup.slack.workDirectory.label"))
        workDirectoryField.font = Theme.mono(11.5)
        workDirectoryField.placeholderString = localized("app.slack.workDirectory.placeholder")
        workDirectoryField.target = actionTarget
        workDirectoryField.action = selectors[.slackThreadSettingsEdited]
        workDirectoryField.delegate = actionTarget as? NSTextFieldDelegate
        workDirectoryField.identifier = setupWindowControlRole(
            selectors[.slackThreadSettingsEdited]!, "workDirectory"
        )
        workDirectoryField.cell?.sendsActionOnEndEditing = true
        workDirectoryField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        chooseWorkDirectoryButton.title = localized("app.button.chooseFolder")
        chooseWorkDirectoryButton.bezelStyle = .rounded
        chooseWorkDirectoryButton.setContentHuggingPriority(.required, for: .horizontal)
        chooseWorkDirectoryButton.target = actionTarget
        chooseWorkDirectoryButton.action = selectors[.chooseSlackWorkDirectory]
        chooseWorkDirectoryButton.identifier = setupWindowControlRole(
            selectors[.chooseSlackWorkDirectory]!
        )

        let row = NSStackView(views: [workDirectoryField, chooseWorkDirectoryButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 7

        workDirectoryValidationLabel.font = Theme.ui(11)
        workDirectoryValidationLabel.textColor = Theme.err
        workDirectoryValidationStatusRow.showStatus(.error)
        workDirectoryValidationStatusRow.isHidden = true
        workDirectorySection.orientation = .vertical
        workDirectorySection.alignment = .leading
        workDirectorySection.spacing = 6
        workDirectorySection.addArrangedSubview(title)
        workDirectorySection.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: workDirectorySection.widthAnchor).isActive = true
        workDirectorySection.addArrangedSubview(workDirectoryValidationStatusRow)
        workDirectoryValidationStatusRow.widthAnchor.constraint(lessThanOrEqualTo: workDirectorySection.widthAnchor).isActive = true
    }

    private func buildInstructionSection() {
        let title = setupControlTitle(localized("app.setup.slack.instruction.label"))
        instructionField.font = Theme.mono(11.5)
        instructionField.target = actionTarget
        instructionField.action = selectors[.slackThreadSettingsEdited]
        instructionField.delegate = actionTarget as? NSTextFieldDelegate
        instructionField.identifier = setupWindowControlRole(
            selectors[.slackThreadSettingsEdited]!, "instruction"
        )
        instructionField.cell?.sendsActionOnEndEditing = true
        instructionValidationLabel.font = Theme.ui(11)
        instructionValidationLabel.textColor = Theme.err
        instructionValidationStatusRow.showStatus(.error)
        instructionValidationStatusRow.isHidden = true
        instructionSection.orientation = .vertical
        instructionSection.alignment = .leading
        instructionSection.spacing = 6
        instructionSection.addArrangedSubview(title)
        instructionSection.addArrangedSubview(instructionField)
        instructionField.widthAnchor.constraint(equalTo: instructionSection.widthAnchor).isActive = true
        let hint = makeSetupWindowWrappingLabel(localized("app.slack.instruction.help"))
        hint.font = Theme.ui(11)
        hint.textColor = Theme.dim
        instructionSection.addArrangedSubview(hint)
        hint.widthAnchor.constraint(lessThanOrEqualTo: instructionSection.widthAnchor).isActive = true
        instructionSection.addArrangedSubview(instructionValidationStatusRow)
        instructionValidationStatusRow.widthAnchor.constraint(lessThanOrEqualTo: instructionSection.widthAnchor).isActive = true
    }

    private func buildHotKeySection() {
        let title = setupControlTitle(localized("app.slack.hotKey.label"))

        hotKeyButton.bezelStyle = .rounded
        hotKeyButton.target = actionTarget
        hotKeyButton.action = selectors[.recordSlackHotKey]
        hotKeyButton.identifier = setupWindowControlRole(selectors[.recordSlackHotKey]!)

        clearHotKeyButton.title = localized("app.slack.hotKey.clear")
        clearHotKeyButton.bezelStyle = .rounded
        clearHotKeyButton.target = actionTarget
        clearHotKeyButton.action = selectors[.clearSlackHotKey]
        clearHotKeyButton.identifier = setupWindowControlRole(selectors[.clearSlackHotKey]!)

        shortcutBadge.font = Theme.ui(11, .medium)
        shortcutBadge.textColor = Theme.text
        shortcutCap.addArrangedSubview(shortcutBadge)
        shortcutCap.edgeInsets = NSEdgeInsets(top: 3, left: 8, bottom: 4, right: 8)
        styleSlackBox(shortcutCap, fill: Theme.chip, border: Theme.outline)
        let bottomEdge = NSView()
        bottomEdge.wantsLayer = true
        bottomEdge.layer?.backgroundColor = Theme.outline.cgColor
        bottomEdge.translatesAutoresizingMaskIntoConstraints = false
        shortcutCap.addSubview(bottomEdge)
        NSLayoutConstraint.activate([
            bottomEdge.leadingAnchor.constraint(equalTo: shortcutCap.leadingAnchor, constant: 2),
            bottomEdge.trailingAnchor.constraint(equalTo: shortcutCap.trailingAnchor, constant: -2),
            bottomEdge.bottomAnchor.constraint(equalTo: shortcutCap.bottomAnchor, constant: -1),
            bottomEdge.heightAnchor.constraint(equalToConstant: 1),
        ])
        shortcutDisabledHint.stringValue = localized("app.slack.hotKey.needsFolder")
        shortcutDisabledHint.font = Theme.ui(11)
        shortcutDisabledHint.textColor = Theme.dim
        let row = NSStackView(views: [shortcutCap, hotKeyButton, clearHotKeyButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        hotKeyStatusLabel.font = Theme.ui(11)
        hotKeyFeedbackRow.isHidden = true
        hotKeySection.orientation = .vertical
        hotKeySection.alignment = .leading
        hotKeySection.spacing = 6
        hotKeySection.addArrangedSubview(title)
        hotKeySection.addArrangedSubview(row)
        hotKeySection.addArrangedSubview(shortcutDisabledHint)
        shortcutDisabledHint.widthAnchor.constraint(lessThanOrEqualTo: hotKeySection.widthAnchor).isActive = true
        hotKeySection.addArrangedSubview(hotKeyFeedbackRow)
        hotKeyFeedbackRow.widthAnchor.constraint(lessThanOrEqualTo: hotKeySection.widthAnchor).isActive = true
    }

    private func buildLoginItemSection() {
        loginItemCheckbox.title = localized("app.slack.loginItem.title")
        loginItemCheckbox.target = actionTarget
        loginItemCheckbox.action = selectors[.slackLoginItemToggled]
        loginItemCheckbox.identifier = setupWindowControlRole(selectors[.slackLoginItemToggled]!)

        loginItemCheckbox.toolTip = localized("app.slack.loginItem.help")
        loginItemCheckbox.setAccessibilityHelp(loginItemCheckbox.toolTip)
        loginItemStatusLabel.font = Theme.ui(11)
        loginItemFeedbackRow.isHidden = true
        loginItemSection.orientation = .vertical
        loginItemSection.alignment = .leading
        loginItemSection.spacing = 6
        loginItemSection.addArrangedSubview(loginItemCheckbox)
        loginItemSection.addArrangedSubview(loginItemFeedbackRow)
        loginItemFeedbackRow.widthAnchor.constraint(lessThanOrEqualTo: loginItemSection.widthAnchor).isActive = true
    }

    private func buildPreviewColumn() {
        let heading = makeSetupWindowWrappingLabel(localized("app.setup.preview.slack.firstMessage"))
        for label in [heading, previewFolder, previewLink, previewInstruction] {
            label.font = Theme.ui(11)
            label.textColor = Theme.dim
        }
        previewFolder.lineBreakMode = .byCharWrapping
        previewLink.font = Theme.mono(11)
        previewLink.lineBreakMode = .byCharWrapping
        previewInstruction.textColor = Theme.text
        previewInstruction.lineBreakMode = .byCharWrapping
        let message = NSStackView(views: [heading, previewLink, previewInstruction])
        message.orientation = .vertical
        message.alignment = .leading
        message.edgeInsets = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        styleSlackBox(message, fill: Theme.chip, border: Theme.border)

        previewView.orientation = .vertical
        previewView.alignment = .leading
        previewView.spacing = 8
        previewView.addArrangedSubview(previewFolder)
        previewView.addArrangedSubview(message)
        for label in message.arrangedSubviews {
            label.widthAnchor.constraint(equalTo: message.widthAnchor, constant: -20).isActive = true
        }
        for row in previewView.arrangedSubviews {
            row.widthAnchor.constraint(equalTo: previewView.widthAnchor).isActive = true
        }
        previewCard = buildSetupPreviewCard(in: previewColumn, title: previewTitleLabel, body: previewView, caption: previewCaptionLabel)
        previewWarning.label.font = Theme.ui(11)
        previewWarning.label.textColor = Theme.warn
        previewWarning.label.stringValue = localized("app.slack.error.appendedPromptUnavailable")
        previewWarning.showStatus(.warning)
        previewColumn.insertArrangedSubview(previewWarning, at: 1)
        previewWarning.widthAnchor.constraint(equalTo: previewColumn.widthAnchor).isActive = true
    }

    private func styleSlackBox(_ view: NSView, fill: NSColor, border: NSColor) {
        view.wantsLayer = true
        view.layer?.backgroundColor = fill.cgColor
        view.layer?.borderColor = border.cgColor
        view.layer?.borderWidth = 1
        view.layer?.cornerRadius = 6
    }

    private func buildLayout() {
        let intro = makeSetupWindowWrappingLabel(localized("app.setup.slack.intro"))
        intro.font = Theme.ui(12)
        intro.textColor = Theme.text
        for view in [
            intro,
            workDirectorySection,
            hotKeySection,
            instructionSection,
            loginItemSection,
        ] {
            leftColumn.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: leftColumn.widthAnchor).isActive = true
        }
        leftColumn.orientation = .vertical
        leftColumn.alignment = .leading
        leftColumn.distribution = .fill
        leftColumn.spacing = 15
        leftColumn.translatesAutoresizingMaskIntoConstraints = false
        leftColumn.setHuggingPriority(.required, for: .vertical)
        leftColumn.widthAnchor.constraint(equalToConstant: SetupWindowGeometry.controlsWidth).isActive = true

        contentStack.orientation = .horizontal
        contentStack.alignment = .top
        contentStack.distribution = .fill
        contentStack.spacing = SetupWindowGeometry.columnGap
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        // Hug below the sections' own 250 so a column shorter than the preview keeps its height;
        // at a tie AppKit stretched the first section instead.
        contentStack.setHuggingPriority(NSLayoutConstraint.Priority(240), for: .vertical)
        contentStack.addArrangedSubview(leftColumn)
        contentStack.addArrangedSubview(previewColumn)
        addSubview(contentStack)
        NSLayoutConstraint.activate([
            contentStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SetupWindowGeometry.inset),
            contentStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -SetupWindowGeometry.inset),
            contentStack.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            contentStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
        ])
    }

}
