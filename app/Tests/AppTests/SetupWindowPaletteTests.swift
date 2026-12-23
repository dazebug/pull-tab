import AppKit
import TestSupport
import XCTest
@testable import App

final class SetupWindowPaletteTests: XCTestCase {
    func testPrimaryActionPriority() {
        let warning = SetupPrimaryButton()
        let error = SetupPrimaryButton()
        let guide = SetupPrimaryButton()
        XCTAssertTrue(setupPrimaryAction(errors: [error], guide: guide, warnings: [warning]) === error)
        XCTAssertTrue(setupPrimaryAction(errors: [], guide: guide, warnings: [warning]) === guide)
        XCTAssertTrue(setupPrimaryAction(errors: [], guide: nil, warnings: [warning]) === warning)
        XCTAssertNil(setupPrimaryAction(errors: [], guide: nil, warnings: []))
    }

    func testNeutralControlsKeepNativeDrawingViews() throws {
        let title = "폴더 선택"
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 300),
                              styleMask: [.titled], backing: .buffered, defer: true)
        var nextY: CGFloat = 0
        func viewCount(_ control: NSButton) throws -> Int {
            let host = try XCTUnwrap(window.contentView)
            if control.superview == nil { host.addSubview(control) }
            control.frame = NSRect(x: 0, y: nextY, width: 180, height: 32)
            nextY += 36
            host.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(control.bitmapImageRepForCachingDisplay(in: control.bounds))
            control.cacheDisplay(in: control.bounds, to: bitmap)
            return control.subviews.count
        }

        let native = try viewCount(NSButton(title: title, target: nil, action: nil))
        XCTAssertGreaterThan(native, 0)
        XCTAssertEqual(try viewCount(SetupButton(title: title, target: nil, action: nil)), native)
        let neutral = SetupPrimaryButton(title: title, target: nil, action: nil)
        XCTAssertEqual(try viewCount(neutral), native, "Initially neutral")
        let demoted = SetupPrimaryButton(title: title, target: nil, action: nil)
        demoted.setPrimary(true)
        _ = try viewCount(demoted)
        demoted.setPrimary(false)
        XCTAssertEqual(try viewCount(demoted), native, "Demoted to neutral")

        let nativePopup = NSPopUpButton(frame: .zero, pullsDown: false)
        nativePopup.addItem(withTitle: title)
        let popup = SetupPopUpButton(frame: .zero, pullsDown: false)
        popup.addItem(withTitle: title)
        let nativePopupViews = try viewCount(nativePopup)
        XCTAssertGreaterThan(nativePopupViews, 0)
        XCTAssertEqual(try viewCount(popup), nativePopupViews)
    }

    func testPrimaryButtonKeepsSizeAndReleasesReturn() throws {
        let receiver = ButtonActionReceiver()
        let selector = #selector(ButtonActionReceiver.click(_:))
        let button = SetupPrimaryButton(title: "Install", target: receiver, action: selector)
        let identifier = NSUserInterfaceItemIdentifier("install")
        button.identifier = identifier
        button.tag = 42
        let native = NSButton(title: "Install", target: nil, action: nil)
        let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView?.addSubview(button)
        window.contentView?.addSubview(native)
        XCTAssertEqual(button.accessibilityRole(), native.accessibilityRole())
        XCTAssertEqual(button.focusRingType, native.focusRingType)
        XCTAssertEqual(button.fittingSize, native.fittingSize)
        let size = button.fittingSize
        let font = button.font
        let bezelStyle = button.bezelStyle
        let nativeCell = try XCTUnwrap(native.cell as? NSButtonCell)
        for (index, primary) in [true, false, true].enumerated() {
            let previousCell = try XCTUnwrap(button.cell)
            button.setPrimary(primary, acceptsReturn: true)
            XCTAssertEqual(button.keyEquivalent, primary ? "\r" : "")
            XCTAssertEqual(button.fittingSize, size)
            let cell = try XCTUnwrap(button.cell as? NSButtonCell)
            XCTAssertFalse(cell === previousCell)
            XCTAssertEqual(cell.highlightsBy, nativeCell.highlightsBy)
            XCTAssertEqual(cell.showsStateBy, nativeCell.showsStateBy)
            XCTAssertEqual(button.accessibilityRole(), native.accessibilityRole())
            XCTAssertEqual(button.focusRingType, native.focusRingType)
            XCTAssertEqual(button.title, "Install")
            XCTAssertTrue(button.target === receiver)
            XCTAssertEqual(button.action, selector)
            XCTAssertTrue(button.isEnabled)
            XCTAssertEqual(button.bezelStyle, bezelStyle)
            XCTAssertEqual(button.font, font)
            XCTAssertEqual(button.identifier, identifier)
            XCTAssertEqual(button.tag, 42)
            button.performClick(nil)
            XCTAssertEqual(receiver.clicks, index + 1)
        }
        button.isEnabled = false
        for primary in [false, true] {
            button.setPrimary(primary, acceptsReturn: true)
            XCTAssertFalse(button.isEnabled)
            XCTAssertEqual(button.keyEquivalent, "")
            button.performClick(nil)
            XCTAssertEqual(receiver.clicks, 3)
        }
    }

    func testPrimaryBezelStaysInsideInsetAlignmentRect() throws {
        let view = InsetAlignmentView(frame: NSRect(x: 0, y: 0, width: 40, height: 40))
        let button = SetupPrimaryButton(title: "Install", target: nil, action: nil)
        button.setPrimary(true)
        let cell = try XCTUnwrap(button.cell as? NSButtonCell)
        let pixels = try raster(size: 40) { cell.drawBezel(withFrame: $0, in: view) }
        let expected = try raster(size: 40) { _ in
            Theme.accent.setFill()
            NSBezierPath(roundedRect: NSRect(x: 7, y: 5, width: 26, height: 28),
                         xRadius: 6, yRadius: 6).fill()
        }
        func paintedRows(_ raster: Data) -> [Int] {
            (0..<120).filter { raster[($0 * 120 + 60) * 4 + 3] > 0 }
        }
        XCTAssertEqual(pixels, expected,
                       "Center-column pixel rows: \(paintedRows(pixels).first ?? -1)…\(paintedRows(pixels).last ?? -1), expected \(paintedRows(expected).first ?? -1)…\(paintedRows(expected).last ?? -1)")
    }

    func testSegmentMarkTracksProgrammaticSelection() {
        let control = NSSegmentedControl(labels: ["One", "Two"], trackingMode: .selectOne, target: nil, action: nil)
        for index in [0, 1, 0] {
            control.selectedSegment = index
            styleSetupSegments(control)
            XCTAssertNotNil(control.image(forSegment: index))
            XCTAssertNil(control.image(forSegment: 1 - index))
        }
    }

    func testRenderedStatusSymbolsHaveDistinctMarks() throws {
        let tones: [SetupWindowGeneralStatusTone] = [.success, .warning, .error]
        let names = ["checkmark.circle.fill", "exclamationmark.triangle.fill", "xmark.circle.fill"]
        for size: Int in [10, 12, 14] {
            let rasters = try zip(tones, names).map { tone, name in
                let solid = try XCTUnwrap(NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                    .withSymbolConfiguration(.init(paletteColors: [.white])))
                let marked = try raster(size: size) { tone.drawSymbol(in: $0, fill: .white) }
                let unmarked = try raster(size: size) { solid.draw(in: $0) }
                XCTAssertNotEqual(marked, unmarked, "\(name) at \(size)pt must show its inner mark")
                return marked
            }
            XCTAssertEqual(Set(rasters).count, tones.count, "\(size)pt")
        }
    }

    private func raster(size: Int, draw: (NSRect) -> Void) throws -> Data {
        let scale = 3
        let pixels = size * scale
        let context = try XCTUnwrap(CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
            bytesPerRow: pixels * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        defer { NSGraphicsContext.restoreGraphicsState() }
        context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        draw(NSRect(x: 0, y: 0, width: size, height: size))
        return Data(bytes: try XCTUnwrap(context.data), count: pixels * pixels * 4)
    }

    func testOptionsPaletteMatchesTheme() throws {
        let repo = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let html = try auditSource(repo.appendingPathComponent("extension/options.html").path,
                                   claim: .sourceLiteral).text
        let swift = try auditSource(repo.appendingPathComponent("app/Sources/App/Theme.swift").path,
                                    claim: .sourceLiteral).text
        let colors: [String: NSColor] = [
            "bg": Theme.bg, "panel": Theme.panel, "chip": Theme.chip, "border": Theme.border,
            "outline": Theme.outline, "text": Theme.text, "dim": Theme.dim, "faint": Theme.faint,
            "ok": Theme.ok, "warn": Theme.warn, "err": Theme.err, "accent": Theme.accent,
            "ink": Theme.ink, "selected": Theme.selected,
        ]

        // Audit the declaration names separately so an added Swift role cannot escape the runtime comparison.
        let themeMatches = try captures(#"(?m)^ +static (?:let|var) (\w+)\b"#, in: swift)
        XCTAssertEqual(Set(themeMatches.map { $0[0] }), Set(colors.keys))

        let css = html.replacingOccurrences(of: #"/\*[\s\S]*?\*/"#, with: "", options: .regularExpression)
        let roots = try captures(#":root\s*\{([^}]*)\}"#, in: css)
        XCTAssertFalse(roots.isEmpty)
        let fontTokens: Set<String> = ["mono", "ui"]
        var cssColors: [String: String] = [:]
        for root in roots {
            for declaration in try captures(#"--([\w-]+)\s*:\s*([^;]+)"#, in: root[0]) {
                let name = declaration[0]
                let value = declaration[1].trimmingCharacters(in: .whitespacesAndNewlines)
                let isHexColor = value.range(of: #"^#[0-9a-fA-F]{6}$"#, options: .regularExpression) != nil
                // The root contains a literal hex palette and two font stacks. Fail closed for a
                // new color notation so a palette entry cannot silently drop out of the comparison.
                if fontTokens.contains(name), !value.hasPrefix("#"),
                   value.contains(","), !value.contains("(") { continue }
                XCTAssertTrue(isHexColor, "--\(name) must use a six-digit hex color")
                XCTAssertNil(cssColors.updateValue(value.uppercased(), forKey: name),
                             "Duplicate palette declaration --\(name)")
            }
        }
        XCTAssertEqual(Set(cssColors.keys), Set(colors.keys))
        for (name, color) in colors {
            let rgb = try XCTUnwrap(color.usingColorSpace(.sRGB))
            XCTAssertEqual(rgb.alphaComponent, 1)
            let bytes = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
                .map { Int(($0 * 255).rounded()) }
            let hex = String(format: "#%02X%02X%02X", bytes[0], bytes[1], bytes[2])
            XCTAssertEqual(cssColors[name], hex, "Palette drift for --\(name)")
        }
    }

    private func captures(_ pattern: String, in text: String) throws -> [[String]] {
        let regex = try NSRegularExpression(pattern: pattern)
        let source = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: source.length)).map { match in
            (1..<match.numberOfRanges).map { source.substring(with: match.range(at: $0)) }
        }
    }

    func testPaletteContrast() {
        func luminance(_ color: NSColor) -> CGFloat {
            let rgb = color.usingColorSpace(.sRGB)!
            func linear(_ value: CGFloat) -> CGFloat {
                value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent)
                + 0.0722 * linear(rgb.blueComponent)
        }
        func contrast(_ a: NSColor, _ b: NSColor) -> CGFloat {
            let first = luminance(a), second = luminance(b)
            return (max(first, second) + 0.05) / (min(first, second) + 0.05)
        }
        for background in [Theme.bg, Theme.panel, Theme.chip, Theme.selected] {
            for color in [Theme.text, Theme.dim, Theme.faint, Theme.ok, Theme.warn, Theme.err] {
                XCTAssertGreaterThanOrEqual(contrast(color, background), 4.5)
            }
            XCTAssertGreaterThanOrEqual(contrast(Theme.outline, background), 3)
            XCTAssertGreaterThanOrEqual(contrast(Theme.accent, background), 3)
        }
        XCTAssertGreaterThanOrEqual(contrast(Theme.ink, Theme.accent), 4.5)
    }
}

private final class ButtonActionReceiver: NSObject {
    private(set) var clicks = 0

    @objc func click(_ sender: NSButton) { clicks += 1 }
}

private final class InsetAlignmentView: NSView {
    override var isFlipped: Bool { true }

    override var alignmentRectInsets: NSEdgeInsets {
        NSEdgeInsets(top: 5, left: 7, bottom: 7, right: 7)
    }
}
