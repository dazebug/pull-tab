import AppKit
import Core

/// The schematic beside each pane's settings. One view renders the General, GitHub and Slack models,
/// so a drawing and the sentence under it come from the same value.
final class SetupWindowPreviewView: NSView {
    private var generalModel: SetupWindowGeneralPreview?
    private var githubModel: SetupWindowGitHubPreview?
    private(set) var effectDescription: String
    var githubTerminalForTesting: Terminal? { githubModel?.terminal }
    var previewWindowFrameForTesting: NSRect { Self.outerWindowFrame(in: bounds) }

    private static func outerWindowFrame(in bounds: NSRect) -> NSRect {
        bounds.insetBy(dx: 0.5, dy: 0.5)
    }

    init(model: SetupWindowGeneralPreview) {
        generalModel = model
        githubModel = nil
        effectDescription = Self.description(for: model)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(effectDescription)
        setAccessibilityHelp(effectDescription)
    }

    init(githubModel: SetupWindowGitHubPreview) {
        self.generalModel = nil
        self.githubModel = githubModel
        effectDescription = Self.description(for: githubModel)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(effectDescription)
        setAccessibilityHelp(effectDescription)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }

    func update(_ model: SetupWindowGeneralPreview) {
        generalModel = model
        githubModel = nil
        effectDescription = Self.description(for: model)
        setAccessibilityLabel(effectDescription)
        setAccessibilityHelp(effectDescription)
        needsDisplay = true
    }

    func update(githubModel: SetupWindowGitHubPreview) {
        generalModel = nil
        self.githubModel = githubModel
        effectDescription = Self.description(for: githubModel)
        setAccessibilityLabel(effectDescription)
        setAccessibilityHelp(effectDescription)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }

        if let generalModel {
            drawTerminalWindow(in: Self.outerWindowFrame(in: bounds), model: generalModel)
        } else if let githubModel {
            drawGitHubPreview(githubModel)
        }
    }

    private func drawTerminalWindow(in rect: NSRect, model: SetupWindowGeneralPreview) {
        drawPreviewWindow(in: rect, title: model.terminal.displayName) { content in
            if model.destination != .newTab {
                let label = model.destination == .newSession ? localized("app.setup.preview.general.newSession")
                    : localized("app.cmux.placement.identity.alwaysNew")
                drawWorkspaceSidebar(in: &content, labels: [nil, nil, label],
                                     selectedRow: model.selectedRow)
            } else {
                drawPreviewTabs(in: &content, labels: [
                    localized("app.setup.preview.general.originalTab"), localized("app.setup.preview.general.newTab"),
                ], selectedRow: model.selectedRow)
            }
            drawTerminalPrompt(in: content, commands: model.visibleCommands)
        }
    }

    private func drawPreviewWindow(in rect: NSRect, title: String, body: (inout NSRect) -> Void) {
        let window = NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7)
        Theme.chip.setFill()
        window.fill()
        NSGraphicsContext.saveGraphicsState()
        window.addClip()

        let barHeight: CGFloat = 30
        drawWindowLights(at: NSPoint(x: rect.minX + 10, y: rect.minY + 12))
        drawTerminalLabel(title, in: NSRect(x: rect.minX + 45, y: rect.minY + 8, width: rect.width - 56, height: 14))

        var content = NSRect(x: rect.minX, y: rect.minY + barHeight,
                             width: rect.width, height: rect.height - barHeight)
        body(&content)
        NSGraphicsContext.restoreGraphicsState()
        Theme.border.setStroke()
        window.lineWidth = 1
        window.stroke()
    }

    // These depict native window chrome and do not represent Pull Tab status.
    private static let windowLightColors = [
        NSColor(srgbRed: 255 / 255, green: 95 / 255, blue: 87 / 255, alpha: 1),
        NSColor(srgbRed: 254 / 255, green: 188 / 255, blue: 46 / 255, alpha: 1),
        NSColor(srgbRed: 40 / 255, green: 200 / 255, blue: 64 / 255, alpha: 1),
    ]

    private func drawWindowLights(at point: NSPoint) {
        for (index, color) in Self.windowLightColors.enumerated() {
            let circle = NSBezierPath(ovalIn: NSRect(x: point.x + CGFloat(index) * 8, y: point.y, width: 5, height: 5))
            color.setFill()
            circle.fill()
        }
    }

    private func drawPreviewTabs(in content: inout NSRect, labels: [String], selectedRow: Int?) {
        let height: CGFloat = 26
        let split = content.width * 0.4
        let widths = labels.count == 2 ? [split, content.width - split]
            : Array(repeating: content.width / CGFloat(labels.count), count: labels.count)
        var x = content.minX
        for (index, width) in widths.enumerated() {
            let row = NSRect(x: x, y: content.minY, width: width, height: height)
            if index == selectedRow {
                Theme.selected.setFill()
                row.fill()
            }
            drawTerminalLabel(labels[index], in: row.insetBy(dx: 9, dy: 6),
                              selected: index == selectedRow)
            x += width
        }
        Theme.border.setFill()
        NSRect(x: content.minX, y: content.minY, width: content.width, height: 1).fill()
        NSRect(x: content.minX, y: content.minY + height - 1, width: content.width, height: 1).fill()
        content.origin.y += height
        content.size.height -= height
    }

    private func drawWorkspaceSidebar(in content: inout NSRect, labels: [String?], selectedRow: Int) {
        let width: CGFloat = 92
        let height: CGFloat = 24
        for (index, label) in labels.enumerated() {
            let row = NSRect(x: content.minX, y: content.minY + CGFloat(index) * height,
                             width: width, height: height)
            if index == selectedRow {
                Theme.selected.setFill()
                row.fill()
            }
            if let label {
                drawTerminalLabel(label, in: NSRect(x: row.minX + 8, y: row.minY + 5,
                                                   width: row.width - 8, height: 14),
                                  selected: index == selectedRow)
            } else {
                Theme.faint.withAlphaComponent(0.6).setFill()
                NSBezierPath(roundedRect: NSRect(x: row.minX + 8, y: row.midY - 2,
                                                width: width - 22, height: 4),
                             xRadius: 2, yRadius: 2).fill()
            }
        }
        Theme.border.setFill()
        NSRect(x: content.minX + width - 1, y: content.minY, width: 1, height: content.height).fill()
        content.origin.x += width
        content.size.width -= width
    }

    private func drawTerminalPrompt(in rect: NSRect, commands: [String]) {
        let lines = commands.isEmpty ? [""] : commands
        for (index, command) in lines.enumerated() {
            let y = rect.minY + 10 + CGFloat(index) * 19
            drawText("❯", in: NSRect(x: rect.minX + 9, y: y, width: 12, height: 16),
                     color: commands.isEmpty ? Theme.faint : Theme.dim, font: Theme.mono(10))
            drawText(command, in: NSRect(x: rect.minX + 22, y: y, width: rect.width - 26, height: 16),
                     color: Theme.text, font: Theme.mono(10))
        }
    }

    private func drawTerminalLabel(_ text: String, in rect: NSRect, selected: Bool = false) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        (text as NSString).draw(in: rect, withAttributes: [
            .font: selected ? Theme.ui(9, .medium) : Theme.ui(9),
            .foregroundColor: selected ? Theme.text : Theme.faint,
            .paragraphStyle: paragraph,
        ])
    }

    private func drawText(_ text: String, in rect: NSRect, color: NSColor, font: NSFont = Theme.ui(8)) {
        (text as NSString).draw(
            in: rect,
            withAttributes: [.font: font, .foregroundColor: color]
        )
    }

    private static func description(for model: SetupWindowGeneralPreview) -> String {
        switch (model.destination, model.frontmostScreen) {
        case (.newTab, .newTerminalSession):
            return localized("app.setup.preview.general.tab.terminalFront")
        case (.newTab, .existingScreen):
            return localized("app.setup.preview.general.tab.currentFront")
        case (.newSession, .newTerminalSession):
            return localized("app.setup.preview.general.session.terminalFront")
        case (.newSession, .existingScreen):
            return localized("app.setup.preview.general.session.currentFront")
        case (.newWorkspace, .newTerminalSession):
            return localized("app.setup.preview.general.workspace.terminalFront")
        case (.newWorkspace, .existingScreen):
            return localized("app.setup.preview.general.workspace.currentFront")
        }
    }

    private static func description(for model: SetupWindowGitHubPreview) -> String {
        setupWindowGitHubEffectSentence(model.effectSentence)
    }

    private func drawGitHubPreview(_ model: SetupWindowGitHubPreview) {
        let labels = model.rowNumbers.map { "#\($0)" }
        let originalTab = localized("app.setup.preview.general.originalTab")
        let commands = ["cd ~/Codes/sample-repo", "claude"]
        let showCommands = model.frontmostScreen == .newTerminalSession
        let title: String
        if case .githubCmuxBatch(_, _, .fixedName(let name)) = model.effectSentence {
            title = "\(model.terminal.displayName), \(name)"
        } else {
            title = model.terminal.displayName
        }
        drawPreviewWindow(in: Self.outerWindowFrame(in: bounds), title: title) { content in
            switch model.destination {
            case .newTabPerRow:
                drawPreviewTabs(in: &content, labels: [originalTab] + labels, selectedRow: model.selectedTab)
                drawTerminalPrompt(in: content, commands: showCommands ? commands : [])
            case .rex(let arrangement):
                drawWorkspaceSidebar(in: &content, labels: [nil, nil, localized("app.setup.preview.general.newSession")],
                                     selectedRow: model.selectedSession)
                if showCommands && arrangement == .pane {
                    drawBatchPanes(in: content, labels: labels, leftFraction: 2.0 / 3, keepsOriginal: false)
                } else {
                    if showCommands {
                        drawPreviewTabs(in: &content, labels: labels, selectedRow: model.selectedTab)
                    }
                    drawTerminalPrompt(in: content, commands: showCommands ? commands : [])
                }
            case .cmux(let arrangement, _, let keepsOriginal):
                switch arrangement {
                case .panePerItem:
                    drawBatchPanes(in: content, labels: labels, leftFraction: 0.5, keepsOriginal: keepsOriginal)
                case .tabPerItem:
                    drawPreviewTabs(in: &content, labels: keepsOriginal ? [originalTab] + labels : labels, selectedRow: nil)
                case .workspacePerItem:
                    drawWorkspaceSidebar(in: &content, labels: model.workspaceRows.map { $0.map { "#\($0)" } },
                                         selectedRow: model.selectedWorkspace)
                    drawTerminalPrompt(in: content, commands: showCommands ? commands : [])
                }
            }
        }
    }

    private func drawBatchPanes(in rect: NSRect, labels: [String], leftFraction: CGFloat, keepsOriginal: Bool) {
        let left = rect.width * leftFraction
        let half = rect.height / 2
        let topLeft = NSRect(x: rect.minX, y: rect.minY, width: left, height: half)
        let bottomLeft = topLeft.offsetBy(dx: 0, dy: half)
        let right = NSRect(x: rect.minX + left, y: rect.minY, width: rect.width - left, height: rect.height)
        Theme.border.setFill()
        NSRect(x: right.minX, y: rect.minY, width: 1, height: rect.height).fill()
        NSRect(x: rect.minX, y: rect.midY, width: keepsOriginal ? rect.width : left, height: 1).fill()
        if keepsOriginal {
            let topRight = NSRect(x: right.minX, y: right.minY, width: right.width, height: half)
            drawPaneLabel(localized("app.setup.preview.github.originalPane"),
                          body: localized("app.setup.preview.github.kept"), in: topLeft)
            for (label, cell) in zip(labels, [topRight, bottomLeft, topRight.offsetBy(dx: 0, dy: half)]) {
                drawPaneLabel(label, body: "claude", in: cell)
            }
        } else {
            for (label, cell) in zip(labels, [topLeft, bottomLeft, right]) {
                drawPaneLabel(label, body: "claude", in: cell)
            }
        }
    }

    private func drawPaneLabel(_ label: String, body: String, in rect: NSRect) {
        drawTerminalLabel(label, in: NSRect(x: rect.minX + 8, y: rect.minY + 7, width: rect.width - 16, height: 14))
        drawText(body, in: NSRect(x: rect.minX + 8, y: rect.minY + 23, width: rect.width - 16, height: 14),
                 color: Theme.text, font: Theme.mono(10))
    }
}

func buildSetupPreviewCard(
    in column: NSStackView, title: NSTextField, preview: SetupWindowPreviewView, caption: NSTextField
) {
    buildSetupPreviewCard(in: column, title: title, body: preview, caption: caption)
    preview.heightAnchor.constraint(equalToConstant: 162).isActive = true
}

@discardableResult
func buildSetupPreviewCard(
    in column: NSStackView, title: NSTextField, body: NSView, caption: NSTextField
) -> NSStackView {
    title.font = Theme.ui(11)
    title.textColor = Theme.dim
    caption.font = Theme.ui(11)
    caption.textColor = Theme.dim
    let card = NSStackView(views: [title, body])
    card.orientation = .vertical
    card.alignment = .leading
    card.spacing = 4
    card.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
    card.wantsLayer = true
    card.layer?.backgroundColor = Theme.panel.cgColor
    card.layer?.borderColor = Theme.border.cgColor
    card.layer?.borderWidth = 1
    card.layer?.cornerRadius = 10

    column.orientation = .vertical
    column.alignment = .leading
    column.spacing = 8
    column.addArrangedSubview(card)
    column.addArrangedSubview(caption)
    NSLayoutConstraint.activate([
        column.widthAnchor.constraint(equalToConstant: SetupWindowGeometry.previewWidth),
        card.widthAnchor.constraint(equalTo: column.widthAnchor),
        title.widthAnchor.constraint(equalTo: card.widthAnchor, constant: -24),
        caption.widthAnchor.constraint(equalTo: column.widthAnchor),
        body.widthAnchor.constraint(equalTo: title.widthAnchor),
    ])
    return card
}
