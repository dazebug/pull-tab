import AppKit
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

    func testPrimaryButtonKeepsSizeAndReleasesReturn() {
        let button = SetupPrimaryButton(title: "Install", target: nil, action: nil)
        let native = NSButton(title: "Install", target: nil, action: nil)
        let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView?.addSubview(button)
        window.contentView?.addSubview(native)
        XCTAssertEqual(button.accessibilityRole(), native.accessibilityRole())
        XCTAssertEqual(button.focusRingType, native.focusRingType)
        XCTAssertEqual(button.fittingSize, native.fittingSize)
        let size = button.fittingSize
        for primary in [true, false, true] {
            button.setPrimary(primary, acceptsReturn: true)
            XCTAssertEqual(button.keyEquivalent, primary ? "\r" : "")
            XCTAssertEqual(button.fittingSize, size)
        }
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
        for background in [Theme.bg, Theme.panel, Theme.chip] {
            for color in [Theme.text, Theme.dim, Theme.faint, Theme.ok, Theme.warn, Theme.err] {
                XCTAssertGreaterThanOrEqual(contrast(color, background), 4.5)
            }
            XCTAssertGreaterThanOrEqual(contrast(Theme.outline, background), 3)
        }
        XCTAssertGreaterThanOrEqual(contrast(Theme.ink, Theme.accent), 4.5)
    }
}
