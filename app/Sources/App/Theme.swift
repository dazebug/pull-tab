import AppKit

/// Fixed colors and type choices shared by the app's settings panes.
enum Theme {
    static let bg = hex(0x17121C)
    static let panel = hex(0x241B2A)
    static let chip = hex(0x100C14)
    static let border = hex(0x3B2F43)
    static let outline = hex(0x857591)
    static let text = hex(0xF3EEF6)
    static let dim = hex(0xB7ABC0)
    static let faint = hex(0x9688A0)
    static let ok = hex(0x7FC581)
    static let warn = hex(0xF7C243)
    static let err = hex(0xF6558A)
    static let accent = hex(0xFF703C)
    static let ink = hex(0x2E1E33)
    static let selected = hex(0x2E1E33)

    static func mono(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        .monospacedSystemFont(ofSize: size, weight: weight)
    }

    static func ui(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        .systemFont(ofSize: size, weight: weight)
    }

    private static func hex(_ rgb: Int) -> NSColor {
        NSColor(
            srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension SetupWindowGeneralStatusTone {
    var symbolName: String? {
        switch self {
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.circle.fill"
        case .neutral: return nil
        }
    }

    func drawSymbol(in rect: NSRect, fill: NSColor? = nil) {
        guard let symbolName,
              let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(paletteColors: [Theme.ink, fill ?? color])) else { return }
        image.draw(in: rect)
    }
}

final class SetupStatusGlyph: NSView {
    var size: CGFloat = 12 { didSet { invalidateIntrinsicContentSize() } }

    var tone: SetupWindowGeneralStatusTone = .neutral {
        didSet { needsDisplay = true }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(false)
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var intrinsicContentSize: NSSize { NSSize(width: size, height: size) }

    override var firstBaselineOffsetFromTop: CGFloat { size - 2 }

    override func draw(_ dirtyRect: NSRect) {
        tone.drawSymbol(in: bounds)
    }

    func update(tone: SetupWindowGeneralStatusTone) {
        self.tone = tone
    }

    func update(severity: SetupWindowProblemSeverity) {
        tone = severity == .error ? .error : .warning
    }

    var isAccessibilityElementForTesting: Bool { isAccessibilityElement() }
}

func styleSetupSegments(_ control: NSSegmentedControl) {
    control.selectedSegmentBezelColor = Theme.border
    let checkmark = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
    for index in 0..<control.segmentCount {
        control.setImage(index == control.selectedSegment ? checkmark : nil, forSegment: index)
    }
}

private func setupBezelRect(for bounds: NSRect, in view: NSView) -> NSRect {
    // alignmentRect(forFrame:) uses the superview's orientation, which can swap the vertical insets.
    let insets = view.alignmentRectInsets
    return NSRect(
        x: bounds.minX + insets.left,
        y: bounds.minY + (view.isFlipped ? insets.top : insets.bottom),
        width: bounds.width - insets.left - insets.right,
        height: bounds.height - insets.top - insets.bottom
    )
}

private func centeredSetupTitle(_ title: NSRect, in bounds: NSRect, of view: NSView?) -> NSRect {
    guard let view else { return title }
    var centered = title
    centered.origin.y = setupBezelRect(for: bounds, in: view).midY - title.height / 2
    return centered
}

private class SetupButtonCell: NSButtonCell {
    override func titleRect(forBounds bounds: NSRect) -> NSRect {
        centeredSetupTitle(super.titleRect(forBounds: bounds), in: bounds, of: controlView)
    }
}

private final class SetupPrimaryButtonCell: SetupButtonCell {
    override func drawBezel(withFrame frame: NSRect, in controlView: NSView) {
        guard isEnabled else {
            super.drawBezel(withFrame: frame, in: controlView)
            return
        }
        let fill = isHighlighted
            ? Theme.accent.blended(withFraction: 0.1, of: .black) ?? Theme.accent
            : Theme.accent
        fill.setFill()
        let bezel = setupBezelRect(for: controlView.bounds, in: controlView)
        NSBezierPath(roundedRect: bezel, xRadius: 6, yRadius: 6).fill()
    }

    override func drawTitle(_ title: NSAttributedString, withFrame frame: NSRect, in controlView: NSView) -> NSRect {
        guard isEnabled else {
            return super.drawTitle(title, withFrame: frame, in: controlView)
        }
        let inked = NSMutableAttributedString(attributedString: title)
        inked.addAttribute(.foregroundColor, value: Theme.ink, range: NSRange(location: 0, length: inked.length))
        return super.drawTitle(inked, withFrame: frame, in: controlView)
    }
}

class SetupButton: NSButton {
    override class var cellClass: AnyClass? {
        get { SetupButtonCell.self }
        set {}
    }
}

final class SetupPrimaryButton: SetupButton {
    override init(frame: NSRect) {
        super.init(frame: frame)
        // The drawing cell falls back to smaller metrics with the implicit bezel style.
        bezelStyle = .rounded
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    var isPrimary: Bool { cell is SetupPrimaryButtonCell }

    func setPrimary(_ primary: Bool, acceptsReturn: Bool = false) {
        if primary != isPrimary, let previous = cell as? NSButtonCell {
            let replacement = primary ? SetupPrimaryButtonCell() : SetupButtonCell()
            replacement.title = previous.title
            replacement.target = previous.target
            replacement.action = previous.action
            replacement.setButtonType(.momentaryPushIn)
            replacement.tag = previous.tag
            replacement.isEnabled = previous.isEnabled
            replacement.bezelStyle = previous.bezelStyle
            replacement.isBordered = previous.isBordered
            replacement.controlSize = previous.controlSize
            replacement.font = previous.font
            replacement.imagePosition = previous.imagePosition
            replacement.highlightsBy = previous.highlightsBy
            replacement.showsStateBy = previous.showsStateBy
            replacement.state = previous.state
            replacement.focusRingType = previous.focusRingType
            replacement.refusesFirstResponder = previous.refusesFirstResponder
            replacement.keyEquivalentModifierMask = previous.keyEquivalentModifierMask
            cell = replacement
        }
        keyEquivalent = primary && acceptsReturn && isEnabled ? "\r" : ""
        needsDisplay = true
    }
}

private final class SetupPopUpButtonCell: NSPopUpButtonCell {
    override func titleRect(forBounds bounds: NSRect) -> NSRect {
        centeredSetupTitle(super.titleRect(forBounds: bounds), in: bounds, of: controlView)
    }
}

final class SetupPopUpButton: NSPopUpButton {
    override class var cellClass: AnyClass? {
        get { SetupPopUpButtonCell.self }
        set {}
    }
}

func setupPrimaryAction(
    errors: [SetupPrimaryButton], guide: SetupPrimaryButton?, warnings: [SetupPrimaryButton],
    paneAction: SetupPrimaryButton? = nil
) -> SetupPrimaryButton? {
    errors.first ?? guide ?? warnings.first ?? paneAction
}

final class SetupStatusRow: NSStackView {
    let label = makeSetupWindowWrappingLabel()
    private let glyph = SetupStatusGlyph(frame: .zero)

    init() {
        super.init(frame: .zero)
        orientation = .horizontal
        alignment = .firstBaseline
        spacing = 6
        translatesAutoresizingMaskIntoConstraints = false
        addArrangedSubview(glyph)
        addArrangedSubview(label)
        showStatus(.neutral)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func showStatus(_ tone: SetupWindowGeneralStatusTone, accessibilityLabel: String? = nil) {
        glyph.tone = tone
        glyph.setAccessibilityElement(accessibilityLabel != nil)
        if let accessibilityLabel {
            glyph.setAccessibilityRole(.image)
            glyph.setAccessibilityLabel(accessibilityLabel)
        }
        glyph.isHidden = tone.symbolName == nil
    }
}

func setupControlTitle(_ text: String) -> NSTextField {
    let title = NSTextField(labelWithString: text)
    title.font = Theme.ui(12, .medium)
    title.textColor = Theme.text
    return title
}
