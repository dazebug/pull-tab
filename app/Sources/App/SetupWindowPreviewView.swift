import AppKit
import Core

/// The schematic beside each pane's settings. One view renders the General, GitHub and Slack models,
/// so a drawing and the sentence under it come from the same value.
final class SetupWindowPreviewView: NSView {
    private var generalModel: SetupWindowGeneralPreview?
    private var githubModel: SetupWindowGitHubPreview?
    private var slackModel: SetupWindowSlackPreview?
    private(set) var effectDescription: String
    var githubTerminalForTesting: Terminal? { githubModel?.terminal }
    var previewWindowFrameForTesting: NSRect { Self.outerWindowFrame(in: bounds) }

    private static func outerWindowFrame(in bounds: NSRect) -> NSRect {
        bounds.insetBy(dx: 0.5, dy: 0.5)
    }

    init(model: SetupWindowGeneralPreview) {
        generalModel = model
        githubModel = nil
        slackModel = nil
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
        self.slackModel = nil
        effectDescription = Self.description(for: githubModel)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(effectDescription)
        setAccessibilityHelp(effectDescription)
    }

    init(slackModel: SetupWindowSlackPreview) {
        generalModel = nil
        githubModel = nil
        self.slackModel = slackModel
        effectDescription = Self.description(for: slackModel)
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
        slackModel = nil
        effectDescription = Self.description(for: model)
        setAccessibilityLabel(effectDescription)
        setAccessibilityHelp(effectDescription)
        needsDisplay = true
    }

    func update(githubModel: SetupWindowGitHubPreview) {
        generalModel = nil
        self.githubModel = githubModel
        slackModel = nil
        effectDescription = Self.description(for: githubModel)
        setAccessibilityLabel(effectDescription)
        setAccessibilityHelp(effectDescription)
        needsDisplay = true
    }

    func update(slackModel: SetupWindowSlackPreview) {
        generalModel = nil
        githubModel = nil
        self.slackModel = slackModel
        effectDescription = Self.description(for: slackModel)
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
        } else if let slackModel {
            drawSlackPreview(slackModel)
        }
    }

    private func drawTerminalWindow(in rect: NSRect, model: SetupWindowGeneralPreview) {
        let window = NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7)
        Theme.chip.setFill()
        window.fill()
        NSGraphicsContext.saveGraphicsState()
        window.addClip()

        let barHeight: CGFloat = 30
        drawWindowLights(at: NSPoint(x: rect.minX + 10, y: rect.minY + 12))
        drawTerminalLabel(
            model.terminal.displayName,
            in: NSRect(x: rect.minX + 45, y: rect.minY + 8, width: rect.width - 56, height: 14)
        )

        var content = NSRect(x: rect.minX, y: rect.minY + barHeight,
                             width: rect.width, height: rect.height - barHeight)
        if model.destination == .newWorkspace {
            drawWorkspaceSidebar(in: &content, selectedRow: model.selectedRow)
        } else {
            drawGeneralTabs(in: &content, selectedRow: model.selectedRow)
        }
        drawTerminalPrompt(in: content, commands: model.visibleCommands)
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

    private func drawSelectedTab(in rect: NSRect) {
        let tab = NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3)
        Theme.selected.setFill()
        tab.fill()
        Theme.outline.setStroke()
        tab.stroke()
    }

    private func drawTabStrip(in content: inout NSRect, newTabIsFront: Bool) {
        let height: CGFloat = 17
        let tabBar = NSBezierPath(roundedRect: NSRect(x: content.minX, y: content.minY, width: content.width, height: height), xRadius: 4, yRadius: 4)
        Theme.panel.setFill()
        tabBar.fill()
        drawSelectedTab(in: NSRect(
            x: content.minX + (newTabIsFront ? content.width * 0.4 : 0), y: content.minY,
            width: content.width * (newTabIsFront ? 0.6 : 0.4), height: height
        ))
        drawText(
            localized("app.setup.preview.general.originalTab"),
            in: NSRect(x: content.minX + 7, y: content.minY + 2, width: content.width * 0.38, height: 12),
            color: newTabIsFront ? Theme.faint : Theme.text
        )
        drawText(
            localized("app.setup.preview.general.newTab"),
            in: NSRect(x: content.minX + content.width * 0.43, y: content.minY + 2, width: content.width * 0.42, height: 12),
            color: newTabIsFront ? Theme.text : Theme.faint
        )
        content.origin.y += height + 4
        content.size.height -= height + 4
    }

    private func drawGeneralTabs(in content: inout NSRect, selectedRow: Int) {
        let height: CGFloat = 26
        let split = content.width * 0.4
        let widths = [split, content.width - split]
        let labels = [localized("app.setup.preview.general.originalTab"), localized("app.setup.preview.general.newTab")]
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

    private func drawWorkspaceSidebar(in content: inout NSRect, selectedRow: Int) {
        let width: CGFloat = 92
        let height: CGFloat = 24
        for index in 0..<3 {
            let row = NSRect(x: content.minX, y: content.minY + CGFloat(index) * height,
                             width: width, height: height)
            if index == selectedRow {
                Theme.selected.setFill()
                row.fill()
            }
            if index < 2 {
                Theme.faint.withAlphaComponent(0.6).setFill()
                NSBezierPath(roundedRect: NSRect(x: row.minX + 8, y: row.midY - 2,
                                                width: width - 22, height: 4),
                             xRadius: 2, yRadius: 2).fill()
            } else {
                drawTerminalLabel(localized("app.cmux.placement.identity.alwaysNew"),
                                  in: row.insetBy(dx: 4, dy: 5), selected: index == selectedRow)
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
        case (.newWorkspace, .newTerminalSession):
            return localized("app.setup.preview.general.workspace.terminalFront")
        case (.newWorkspace, .existingScreen):
            return localized("app.setup.preview.general.workspace.currentFront")
        }
    }

    private static func description(for model: SetupWindowGitHubPreview) -> String {
        setupWindowGitHubEffectSentence(model.effectSentence)
    }

    private static func description(for model: SetupWindowSlackPreview) -> String {
        switch model.destination {
        case .newTab:
            return localized("app.setup.preview.slack.accessibility.tab")
        case .newWorkspace:
            return localized("app.setup.preview.slack.accessibility.workspace")
        }
    }

    private func drawSlackWorkspaceSidebar(in content: inout NSRect) {
        let width = min(62, max(48, content.width * 0.28))
        let sidebar = NSBezierPath(roundedRect: NSRect(x: content.minX, y: content.minY, width: width, height: content.height), xRadius: 4, yRadius: 4)
        Theme.panel.setFill()
        sidebar.fill()
        for row in 0..<2 {
            let y = content.minY + 10 + CGFloat(row) * 15
            let bar = NSBezierPath(roundedRect: NSRect(x: content.minX + 8, y: y, width: width - 16, height: 4), xRadius: 2, yRadius: 2)
            Theme.faint.withAlphaComponent(0.6).setFill()
            bar.fill()
        }
        let selected = NSBezierPath(roundedRect: NSRect(x: content.minX + 4, y: content.minY + 39, width: width - 8, height: 17), xRadius: 3, yRadius: 3)
        Theme.selected.setFill()
        selected.fill()
        Theme.outline.setStroke()
        selected.stroke()
        drawText(
            localized("app.cmux.placement.identity.alwaysNew"),
            in: NSRect(x: content.minX + 6, y: content.minY + 42, width: width - 12, height: 12),
            color: Theme.text
        )
        content.origin.x += width + 5
        content.size.width -= width + 5
    }

    private func drawSlackPreview(_ model: SetupWindowSlackPreview) {
        let rect = Self.outerWindowFrame(in: bounds)
        let window = NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7)
        Theme.bg.setFill()
        Theme.border.setStroke()
        window.lineWidth = 1
        window.fill()
        window.stroke()

        let barHeight: CGFloat = 22
        let bar = NSBezierPath(roundedRect: NSRect(
            x: rect.minX, y: rect.minY, width: rect.width, height: barHeight
        ), xRadius: 7, yRadius: 7)
        Theme.chip.setFill()
        bar.fill()
        drawWindowLights(at: NSPoint(x: rect.minX + 10, y: rect.minY + 8))
        drawText(
            model.terminal.displayName,
            in: NSRect(x: rect.minX + 42, y: rect.minY + 4, width: rect.width - 50, height: 14),
            color: Theme.faint,
            font: Theme.ui(8, .medium)
        )

        var content = NSRect(
            x: rect.minX + 7, y: rect.minY + barHeight + 5,
            width: rect.width - 14, height: rect.height - barHeight - 12
        )
        if model.destination == .newWorkspace {
            drawSlackWorkspaceSidebar(in: &content)
        } else {
            drawTabStrip(in: &content, newTabIsFront: true)
        }

        let prompt = NSBezierPath(roundedRect: content, xRadius: 4, yRadius: 4)
        Theme.chip.setFill()
        prompt.fill()
        drawText(
            localized("app.setup.slack.workDirectory.label"),
            in: NSRect(x: content.minX + 8, y: content.minY + 5, width: content.width - 16, height: 13),
            color: Theme.faint,
            font: Theme.ui(8)
        )
        drawText(
            ">_",
            in: NSRect(x: content.minX + 8, y: content.minY + 22, width: 22, height: 16),
            color: Theme.dim,
            font: Theme.mono(10, .semibold)
        )
        let commandStyle = NSMutableParagraphStyle()
        commandStyle.lineBreakMode = .byWordWrapping
        (localized("app.setup.preview.slack.command") as NSString).draw(
            in: NSRect(x: content.minX + 8, y: content.minY + 42, width: content.width - 16, height: 27),
            withAttributes: [
                .font: Theme.mono(7),
                .foregroundColor: Theme.text,
                .paragraphStyle: commandStyle,
            ]
        )
        for index in 0..<2 {
            let line = NSBezierPath(roundedRect: NSRect(
                x: content.minX + 9,
                y: content.minY + 73 + CGFloat(index) * 9,
                width: content.width * (index == 0 ? 0.68 : 0.44),
                height: 2
            ), xRadius: 1, yRadius: 1)
            Theme.faint.withAlphaComponent(0.42).setFill()
            line.fill()
        }
    }

    private func drawGitHubPreview(_ model: SetupWindowGitHubPreview) {
        let rect = Self.outerWindowFrame(in: bounds)
        let window = NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7)
        Theme.bg.setFill()
        Theme.border.setStroke()
        window.lineWidth = 1
        window.fill()
        window.stroke()

        let barHeight: CGFloat = 22
        let bar = NSBezierPath(roundedRect: NSRect(
            x: rect.minX, y: rect.minY, width: rect.width, height: barHeight
        ), xRadius: 7, yRadius: 7)
        Theme.chip.setFill()
        bar.fill()
        drawWindowLights(at: NSPoint(x: rect.minX + 10, y: rect.minY + 8))
        drawText(
            model.terminal.displayName,
            in: NSRect(x: rect.minX + 42, y: rect.minY + 4, width: rect.width - 50, height: 14),
            color: Theme.faint,
            font: Theme.ui(8, .medium)
        )

        var content = NSRect(
            x: rect.minX + 7, y: rect.minY + barHeight + 5,
            width: rect.width - 14, height: rect.height - barHeight - 12
        )
        switch model.destination {
        case .newTabPerRow:
            drawGitHubTabs(in: &content, includesOriginalTab: true, titles: model.rowNumbers.map { String($0) })
            drawGitHubRowPane(in: content, row: model.rowNumbers.first ?? 1)
        case .panesInNewTab:
            drawGitHubTabs(
                in: &content, includesOriginalTab: true,
                titles: [localized("app.setup.preview.general.newTab")]
            )
            drawRexGitHubPanes(in: content, rowNumbers: model.rowNumbers)
        case .cmux(let arrangement, _, let preservesExistingPaneAndTab):
            let name = githubNamedWorkspace(in: model)
            drawGitHubWorkspaceSidebar(
                in: &content,
                arrangement: arrangement,
                namedWorkspace: name
            )
            switch arrangement {
            case .panePerItem:
                drawGitHubPanes(
                    in: content,
                    rowNumbers: model.rowNumbers,
                    preservesExistingPane: preservesExistingPaneAndTab
                )
            case .tabPerItem:
                drawGitHubTabs(
                    in: &content,
                    includesOriginalTab: preservesExistingPaneAndTab,
                    titles: model.rowNumbers.map { String($0) }
                )
                drawGitHubRowPane(in: content, row: model.rowNumbers.first ?? 1)
            case .workspacePerItem:
                drawGitHubRowPane(in: content, row: model.rowNumbers.first ?? 1)
            }
        }
    }

    private func githubNamedWorkspace(in model: SetupWindowGitHubPreview) -> String? {
        guard case .githubCmuxBatch(_, _, .fixedName(let name)) = model.effectSentence else {
            return nil
        }
        return name
    }

    private func drawGitHubWorkspaceSidebar(
        in content: inout NSRect,
        arrangement: CmuxPlacementArrangement,
        namedWorkspace: String?
    ) {
        let width = min(65, max(52, content.width * 0.31))
        let sidebar = NSBezierPath(roundedRect: NSRect(
            x: content.minX, y: content.minY, width: width, height: content.height
        ), xRadius: 4, yRadius: 4)
        Theme.panel.setFill()
        sidebar.fill()

        let oldWorkspace = NSBezierPath(roundedRect: NSRect(
            x: content.minX + 6, y: content.minY + 8, width: width - 12, height: 14
        ), xRadius: 3, yRadius: 3)
        Theme.faint.withAlphaComponent(0.22).setFill()
        oldWorkspace.fill()
        drawText(
            "…",
            in: NSRect(x: content.minX + 10, y: content.minY + 8, width: width - 20, height: 12),
            color: Theme.faint
        )

        if arrangement == .workspacePerItem {
            for (index, number) in [1, 2, 3].enumerated() {
                drawWorkspaceRow(
                    number: number,
                    name: nil,
                    selected: index == 0,
                    in: NSRect(
                        x: content.minX + 4, y: content.minY + 29 + CGFloat(index) * 21,
                        width: width - 8, height: 17
                    )
                )
            }
        } else {
            drawWorkspaceRow(
                number: nil,
                name: namedWorkspace,
                selected: true,
                in: NSRect(x: content.minX + 4, y: content.minY + 29, width: width - 8, height: 18)
            )
        }
        content.origin.x += width + 5
        content.size.width -= width + 5
    }

    private func drawWorkspaceRow(number: Int?, name: String?, selected: Bool, in rect: NSRect) {
        if selected {
            let row = NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3)
            Theme.selected.setFill()
            row.fill()
            Theme.outline.setStroke()
            row.stroke()
        } else {
            let row = NSBezierPath(roundedRect: rect.insetBy(dx: 3, dy: 6), xRadius: 2, yRadius: 2)
            Theme.faint.withAlphaComponent(0.4).setFill()
            row.fill()
        }
        let title = name ?? number.map { "\($0)" }
            ?? localized("app.cmux.placement.identity.alwaysNew")
        drawText(title, in: rect.insetBy(dx: 4, dy: 2), color: selected ? Theme.text : Theme.faint)
    }

    private func drawGitHubTabs(in content: inout NSRect, includesOriginalTab: Bool, titles: [String]) {
        let height: CGFloat = 18
        let tabBar = NSBezierPath(roundedRect: NSRect(
            x: content.minX, y: content.minY, width: content.width, height: height
        ), xRadius: 4, yRadius: 4)
        Theme.panel.setFill()
        tabBar.fill()
        var x = content.minX + 5
        if includesOriginalTab {
            drawText(
                localized("app.setup.preview.general.originalTab"),
                in: NSRect(x: x, y: content.minY + 3, width: 42, height: 11),
                color: Theme.faint
            )
            x += 44
        }
        let availableWidth = max(24, (content.maxX - x - 5) / CGFloat(max(1, titles.count)))
        for (index, title) in titles.enumerated() {
            let isSelected = index == 0
            if isSelected {
                drawSelectedTab(in: NSRect(
                    x: x, y: content.minY + 1, width: availableWidth, height: height - 2
                ))
            }
            drawText(
                title,
                in: NSRect(x: x + 4, y: content.minY + 3, width: max(12, availableWidth - 7), height: 11),
                color: isSelected ? Theme.text : Theme.faint
            )
            x += availableWidth
        }
        content.origin.y += height + 4
        content.size.height -= height + 4
    }

    private func drawGitHubPanes(in rect: NSRect, rowNumbers: [Int], preservesExistingPane: Bool) {
        let rows = preservesExistingPane ? [0] + rowNumbers : rowNumbers
        let columns = 2
        let cellWidth = max(32, (rect.width - 4) / CGFloat(columns))
        let cellHeight = max(28, (rect.height - 4) / 2)
        for (index, row) in rows.enumerated() {
            let column = index % columns
            let line = index / columns
            let cellRect = NSRect(
                x: rect.minX + CGFloat(column) * cellWidth,
                y: rect.minY + CGFloat(line) * cellHeight,
                width: cellWidth - 3,
                height: cellHeight - 3
            )
            drawGitHubPaneCell(in: cellRect, row: row)
        }
    }

    private func drawRexGitHubPanes(in rect: NSRect, rowNumbers: [Int]) {
        let gap: CGFloat = 3
        let leftWidth = (rect.width - gap) * 2 / 3
        let halfHeight = (rect.height - gap) / 2
        let cells = [
            NSRect(x: rect.minX, y: rect.minY, width: leftWidth, height: halfHeight),
            NSRect(x: rect.minX, y: rect.minY + halfHeight + gap, width: leftWidth, height: halfHeight),
            NSRect(
                x: rect.minX + leftWidth + gap, y: rect.minY,
                width: rect.width - leftWidth - gap, height: rect.height
            ),
        ]
        for (row, cell) in zip(rowNumbers, cells) {
            drawGitHubPaneCell(in: cell, row: row)
        }
    }

    private func drawGitHubPaneCell(in cellRect: NSRect, row: Int) {
        let cell = NSBezierPath(roundedRect: cellRect, xRadius: 4, yRadius: 4)
        (row == 0 ? Theme.panel : Theme.chip).setFill()
        Theme.border.setStroke()
        cell.lineWidth = 1
        cell.fill()
        cell.stroke()
        let label = row == 0
            ? localized("app.setup.preview.github.originalPane")
            : "\(row)"
        drawText(
            label,
            in: NSRect(x: cellRect.minX + 6, y: cellRect.minY + 5, width: cellRect.width - 12, height: 12),
            color: row == 0 ? Theme.faint : Theme.text
        )
        if row == 0 {
            drawText(
                localized("app.setup.preview.github.kept"),
                in: NSRect(x: cellRect.minX + 6, y: cellRect.minY + 18, width: cellRect.width - 12, height: 12),
                color: Theme.faint
            )
        } else {
            drawPrompt(in: NSRect(
                x: cellRect.minX + 5, y: cellRect.minY + 19, width: 24, height: 16
            ))
        }
    }

    private func drawGitHubRowPane(in rect: NSRect, row: Int) {
        let pane = NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4)
        Theme.chip.setFill()
        pane.fill()
        drawText(
            "\(row)",
            in: NSRect(x: rect.minX + 8, y: rect.minY + 7, width: 24, height: 13),
            color: Theme.text,
            font: Theme.ui(9, .medium)
        )
        drawPrompt(in: NSRect(x: rect.minX + 8, y: rect.minY + 24, width: 28, height: 18))
        for index in 0..<2 {
            let line = NSBezierPath(roundedRect: NSRect(
                x: rect.minX + 9, y: rect.minY + 48 + CGFloat(index) * 9,
                width: rect.width * (index == 0 ? 0.7 : 0.47), height: 2
            ), xRadius: 1, yRadius: 1)
            Theme.faint.withAlphaComponent(0.4).setFill()
            line.fill()
        }
    }

    private func drawPrompt(in rect: NSRect) {
        drawText(">_", in: rect, color: Theme.dim, font: Theme.mono(11, .semibold))
    }
}

func buildSetupPreviewCard(
    in column: NSStackView, title: NSTextField, preview: SetupWindowPreviewView, caption: NSTextField
) {
    title.font = Theme.ui(11)
    title.textColor = Theme.dim
    caption.font = Theme.ui(11)
    caption.textColor = Theme.dim
    let card = NSStackView(views: [title, preview])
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
        preview.widthAnchor.constraint(equalTo: title.widthAnchor),
        preview.heightAnchor.constraint(equalToConstant: 162),
    ])
}
