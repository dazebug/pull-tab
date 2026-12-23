import AppKit
import Core

enum SetupGuideAction: CaseIterable {
    case skipFolder, changeTerminal, changeFolder, chooseFolder, useFolder, openChrome, openGitHub, dismiss
}

final class SetupGuidePane: NSStackView {
    private let rows = NSStackView()
    private let language: SetupWindowLanguageControls
    var languagePopup: NSPopUpButton { language.languagePopup }
    private let selectors: [SetupGuideAction: Selector]
    private weak var target: AnyObject?
    private(set) var model: SetupGuidePresentation?
    private(set) var primaryAction: SetupPrimaryButton?
    private(set) var terminalControl: NSControl?
    private(set) var firstCardControl: NSControl?
    private(set) var expandedLabel: String?
    private weak var currentRow: NSView?
    private var drawnError: String?
    private var folderHelp: String?
    private var terminalItems: [String] = []
    private var pendingFeedback: (step: SetupGuideStep, message: String)?
    var feedback: String? { drawnError }

    func setFeedback(_ message: String?, for step: SetupGuideStep) {
        pendingFeedback = message.map { (step, $0) }
    }

    func clearFeedback() { pendingFeedback = nil }

    init(target: AnyObject, languageChange: Selector, restart: Selector, selectors: [SetupGuideAction: Selector]) {
        precondition(SetupGuideAction.allCases.allSatisfy { selectors[$0] != nil })
        self.selectors = selectors
        self.target = target
        let close = Self.link(localized("app.setup.action.dismissSetupGuide"), target, selectors[.dismiss]!)
        language = SetupWindowLanguageControls(target: target, change: languageChange, restart: restart, trailing: close)
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 12
        edgeInsets = NSEdgeInsets(top: 0, left: SetupWindowGeometry.inset, bottom: 0, right: SetupWindowGeometry.inset)
        widthAnchor.constraint(equalToConstant: SetupWindowGeometry.windowWidth).isActive = true
        rows.orientation = .vertical
        rows.alignment = .leading
        rows.spacing = 5
        let title = NSTextField(labelWithString: localized("app.setup.guide.title"))
        title.font = .systemFont(ofSize: 19, weight: .bold)
        title.textColor = Theme.text
        addArrangedSubview(title)
        addFullWidth(rows)
        let divider = NSView()
        divider.wantsLayer = true
        divider.layer?.backgroundColor = Theme.border.cgColor
        divider.heightAnchor.constraint(equalToConstant: 1).isActive = true
        addFullWidth(divider)
        setCustomSpacing(16, after: rows)
        setCustomSpacing(14, after: divider)
        addFullWidth(language)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func update(
        _ model: SetupGuidePresentation, general: SetupWindowGeneralPaneState,
        terminalMenu: NSPopUpButton, help: String
    ) {
        language.update(general)
        let items = terminalMenu.itemArray.map { $0.title }
        let nextError = pendingFeedback.flatMap { $0.step == model.expanded ? $0.message : nil }
        guard self.model != model || drawnError != nextError || folderHelp != help || terminalItems != items
        else { return }
        terminalItems = items
        let responder = window?.firstResponder as? NSView
        let hadFocus = responder?.isDescendant(of: rows) == true
        let hadCardFocus = currentRow.map { responder?.isDescendant(of: $0) == true } ?? false
        let previousRole = responder?.identifier
        currentRow = nil
        self.model = model
        drawnError = nextError
        folderHelp = help
        primaryAction = nil
        terminalControl = nil
        firstCardControl = nil
        expandedLabel = nil
        for row in rows.arrangedSubviews { rows.removeArrangedSubview(row); row.removeFromSuperview() }
        for (index, step) in SetupGuideStep.allCases.enumerated() {
            let row = makeRow(step, number: index + 1, state: model.states[index], model: model,
                              terminalMenu: terminalMenu, help: help)
            rows.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive = true
        }
        if hadFocus {
            let replacement = previousRole.flatMap { rows.firstDescendant(withRole: $0) }
            if let replacement {
                window?.makeFirstResponder(replacement)
            } else if hadCardFocus, let firstCardControl {
                window?.makeFirstResponder(firstCardControl)
            }
        }
    }

    func updateProblemSpacing(_ showsProblems: Bool) {
        let top: CGFloat = showsProblems ? SetupWindowGeometry.paneTopInset : 0
        guard edgeInsets.top != top else { return }
        edgeInsets.top = top
    }

    private func addFullWidth(_ view: NSView) {
        addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: widthAnchor, constant: -2 * SetupWindowGeometry.inset).isActive = true
    }

    private func makeRow(
        _ step: SetupGuideStep, number: Int, state: SetupGuidePresentation.State,
        model: SetupGuidePresentation, terminalMenu: NSPopUpButton, help: String
    ) -> NSView {
        let title = switch step {
        case .terminal: localized("app.setup.general.terminal.title")
        case .folder: localized("app.setup.github.baseDirectory.title")
        case .chrome: localized("app.setup.guide.chrome.title")
        case .github: localized("app.setup.guide.github.title")
        }
        let name = localized("app.setup.guide.step.label", number, title)
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: 14, weight: state == .pending ? .medium : .bold)
        heading.textColor = state == .pending ? Theme.dim : Theme.text
        let marker = NSTextField(labelWithString: String(number))
        marker.alignment = .center
        marker.font = Theme.ui(13)
        marker.textColor = state == .current ? Theme.text : Theme.dim
        let circle = NSView()
        circle.translatesAutoresizingMaskIntoConstraints = false
        circle.wantsLayer = true
        circle.layer?.cornerRadius = 12
        circle.layer?.borderWidth = 1.5
        circle.layer?.borderColor = (state == .current ? Theme.text : Theme.outline).cgColor
        marker.translatesAutoresizingMaskIntoConstraints = false
        // AppKit exposes text fields through their cells in the accessibility tree.
        marker.cell?.setAccessibilityElement(false)
        circle.addSubview(marker)
        NSLayoutConstraint.activate([
            circle.widthAnchor.constraint(equalToConstant: 24),
            circle.heightAnchor.constraint(equalToConstant: 24),
            marker.centerXAnchor.constraint(equalTo: circle.centerXAnchor),
            marker.centerYAnchor.constraint(equalTo: circle.centerYAnchor),
        ])

        let header = NSStackView(views: [heading])
        header.alignment = .centerY
        header.spacing = 9
        let body = NSStackView(views: [header])
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = 6
        header.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
        header.heightAnchor.constraint(equalToConstant: 24).isActive = true
        let numberColumn = NSView()
        numberColumn.translatesAutoresizingMaskIntoConstraints = false
        body.translatesAutoresizingMaskIntoConstraints = false
        numberColumn.addSubview(circle)
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(numberColumn)
        row.addSubview(body)
        row.wantsLayer = true
        row.layer?.cornerRadius = 10
        let top: CGFloat = state == .current ? 15 : state == .pending ? 8 : 5
        let bottom: CGFloat = state == .current ? 16 : top
        NSLayoutConstraint.activate([
            numberColumn.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
            numberColumn.topAnchor.constraint(equalTo: row.topAnchor, constant: top),
            numberColumn.widthAnchor.constraint(equalToConstant: 26),
            circle.leadingAnchor.constraint(equalTo: numberColumn.leadingAnchor),
            circle.topAnchor.constraint(equalTo: numberColumn.topAnchor),
            circle.bottomAnchor.constraint(equalTo: numberColumn.bottomAnchor),
            body.leadingAnchor.constraint(equalTo: numberColumn.trailingAnchor, constant: 10),
            body.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
            body.topAnchor.constraint(equalTo: numberColumn.topAnchor),
            body.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -bottom),
        ])
        var value: String
        switch state {
        case .pending:
            value = localized("app.setup.guide.state.pending")
        case .complete(let completed):
            marker.stringValue = "✓"
            marker.textColor = Theme.ok
            circle.layer?.borderWidth = 0
            circle.layer?.backgroundColor = Theme.ok.withAlphaComponent(0.16).cgColor
            let text: String
            switch completed {
            case .terminal(let terminal): text = terminal.displayName
            case .path(let path): text = path
            case .noFolder: text = localized("app.setup.guide.folder.none")
            case .extensionContact: text = localized("app.setup.guide.chrome.received")
            }
            value = [localized("app.setup.install.step.done"), text].filter { !$0.isEmpty }.joined(separator: ", ")
            let summary = NSTextField(labelWithString: text)
            summary.font = Theme.ui(13)
            summary.textColor = Theme.dim
            if case .path = completed { stylePath(summary) }
            header.addArrangedSubview(summary)
            header.addArrangedSubview(NSView())
            if step == .terminal || step == .folder {
                let action = selectors[step == .terminal ? .changeTerminal : .changeFolder]!
                let change = Self.link(localized("app.button.change"), target, action)
                change.setAccessibilityLabel("\(change.title), \(title)")
                if step == .terminal { terminalControl = change }
                header.addArrangedSubview(change)
            }
        case .current:
            value = localized("app.setup.guide.state.current")
            expandedLabel = name
            currentRow = row
            row.layer?.backgroundColor = Theme.panel.cgColor
            row.layer?.borderColor = Theme.border.cgColor
            row.layer?.borderWidth = 1
            populate(body, step: step, model: model, terminalMenu: terminalMenu, help: help)
        }
        row.setAccessibilityElement(true)
        row.setAccessibilityRole(.group)
        row.setAccessibilityLabel(name)
        row.setAccessibilityValue(value)
        return row
    }

    private func populate(
        _ body: NSStackView, step: SetupGuideStep,
        model: SetupGuidePresentation, terminalMenu: NSPopUpButton, help: String
    ) {
        func label(_ text: String, color: NSColor = Theme.dim, size: CGFloat = 13) {
            let field = makeSetupWindowWrappingLabel(text)
            field.font = Theme.ui(size)
            field.textColor = color
            body.addArrangedSubview(field)
            field.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
        }
        func actions(_ title: String, _ choice: SetupGuideAction, primary: Bool = true, other: SetupPrimaryButton? = nil) {
            let button = action(title, choice)
            if primary { primaryAction = button }
            firstCardControl = button
            let line = NSStackView(views: [button] + (other.map { [$0] } ?? []))
            line.spacing = 8
            if step == .folder {
                line.setCustomSpacing(16, after: other ?? button)
                line.addArrangedSubview(Self.link(localized("app.setup.guide.folder.skip"), target, selectors[.skipFolder]!))
            }
            if let previous = body.arrangedSubviews.last { body.setCustomSpacing(12, after: previous) }
            body.addArrangedSubview(line)
        }

        switch step {
        case .terminal:
            if let raw = terminalMenu.selectedItem?.representedObject as? String {
                let terminal = Terminal(storedValue: raw).displayName
                label(localized("app.setup.problem.terminalNotInstalled.title", terminal))
                label(localized("app.setup.problem.terminalNotInstalled.cause"))
            }
            body.addArrangedSubview(terminalMenu)
            terminalControl = terminalMenu
            firstCardControl = terminalMenu
        case .folder:
            label(help)
            if let feedback { label(feedback, color: Theme.err) }
            switch model.folderCard {
            case .picker: actions(localized("app.button.chooseFolder"), .chooseFolder)
            case .candidate(let candidate):
                let path = NSTextField(labelWithString: candidate.path)
                stylePath(path)
                let count = NSTextField(labelWithString: localized("app.setup.guide.folder.count", candidate.repositoryCount))
                count.textColor = Theme.dim
                count.setContentCompressionResistancePriority(.required, for: .horizontal)
                let line = NSStackView(views: [path, count])
                body.addArrangedSubview(line)
                line.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
                actions(localized("app.setup.guide.folder.use"), .useFolder,
                        other: action(localized("app.setup.guide.folder.other"), .chooseFolder))
            }
            label(localized("app.setup.guide.folder.skipHint"), color: Theme.faint, size: 12)
        case .chrome:
            if model.chromeCard == .opened {
                label(localized("app.setup.guide.chrome.opened"))
                let steps = [
                    joinGuideSentences(
                        localized("app.setup.install.chrome.step.developerMode"),
                        localized("app.setup.install.chrome.step.keepMode")
                    ),
                    localized("app.setup.install.chrome.step.loadUnpacked"),
                    localized("app.setup.install.chrome.step.filePicker")
                ]
                for (index, text) in steps.enumerated() {
                    let number = NSTextField(labelWithString: "\(index + 1).")
                    number.font = Theme.ui(13)
                    number.textColor = Theme.dim
                    number.widthAnchor.constraint(equalToConstant: 20).isActive = true
                    number.cell?.setAccessibilityElement(false)
                    let instruction = makeSetupWindowWrappingLabel(text)
                    instruction.font = Theme.ui(13)
                    instruction.textColor = Theme.text
                    instruction.cell?.setAccessibilityElement(false)
                    let line = NSStackView(views: [number, instruction])
                    line.alignment = .top
                    line.spacing = 6
                    line.setAccessibilityElement(true)
                    line.setAccessibilityRole(.staticText)
                    line.setAccessibilityValue("\(index + 1). \(text)")
                    body.addArrangedSubview(line)
                    line.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
                }
                if let feedback { label(feedback, color: Theme.err) }
                actions(localized("app.setup.guide.chrome.reopen"), .openChrome, primary: false)
            } else {
                label(localized("app.setup.guide.chrome.intro"))
                if let feedback { label(feedback, color: Theme.err) }
                actions(localized("app.setup.action.openExtensionsPage"), .openChrome)
            }
        case .github:
            let press = localized("app.setup.guide.github.press")
            label(model.showsITermPermissionHint ? joinGuideSentences(press, localized("app.setup.guide.github.iterm")) : press)
            if let feedback { label(feedback, color: Theme.err) }
            actions(localized("app.setup.guide.github.open"), .openGitHub)
            label(localized("app.setup.guide.github.signIn"), color: Theme.faint, size: 12)
        }
    }

    private func stylePath(_ field: NSTextField) {
        field.font = Theme.mono(13)
        field.lineBreakMode = .byTruncatingMiddle
        field.toolTip = field.stringValue
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    private func action(_ title: String, _ choice: SetupGuideAction) -> SetupPrimaryButton {
        let action = selectors[choice]!
        let button = SetupPrimaryButton(title: title, target: target, action: action)
        button.bezelStyle = .rounded
        button.identifier = setupWindowControlRole(action)
        return button
    }

    private static func link(_ title: String, _ target: AnyObject?, _ selector: Selector) -> NSButton {
        let button = NSButton(title: title, target: target, action: selector)
        button.isBordered = false
        button.attributedTitle = NSAttributedString(string: title, attributes: [
            .underlineStyle: NSUnderlineStyle.single.rawValue, .foregroundColor: Theme.dim
        ])
        button.identifier = setupWindowControlRole(selector)
        return button
    }
}

private func joinGuideSentences(_ first: String, _ second: String) -> String {
    first + (first.hasSuffix("。") ? "" : " ") + second
}
