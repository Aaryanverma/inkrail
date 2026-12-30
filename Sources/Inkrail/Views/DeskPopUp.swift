import AppKit
import SwiftUI

/// A rounded system popup ignores SwiftUI tint (and, on some SDKs, bezelColor).
@MainActor
private final class DeskPopUpCell: NSPopUpButtonCell {
    private func bezelRect(_ frame: NSRect) -> NSRect { frame.insetBy(dx: 1, dy: 3) }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        let rect = bezelRect(cellFrame)
        let bezel = NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)
        let ink = NSColor(DeskPalette.ink)
        let paper = NSColor(DeskPalette.paper)
        let field = paper.blended(withFraction: isHighlighted ? 0.16 : 0.72, of: .white) ?? paper
        field.setFill()
        bezel.fill()
        ink.withAlphaComponent(isEnabled ? 0.23 : 0.12).setStroke()
        bezel.lineWidth = 0.7
        bezel.stroke()

        let arrowRect = NSRect(x: rect.maxX - 21, y: rect.minY + 2, width: 18, height: rect.height - 4)
        let arrowBezel = NSBezierPath(roundedRect: arrowRect, xRadius: 3, yRadius: 3)
        let accent = isEnabled ? NSColor(DeskPalette.accent) : ink.withAlphaComponent(0.24)
        let top = accent.blended(withFraction: isHighlighted ? 0.18 : 0.04, of: .black) ?? accent
        let bottom = accent.blended(withFraction: isHighlighted ? 0.36 : 0.24, of: .black) ?? accent
        NSGradient(starting: top, ending: bottom)?.draw(in: arrowBezel, angle: controlView.isFlipped ? 90 : -90)

        // Two small chevrons make this recognizably a native-style popup.
        let arrows = NSBezierPath()
        for direction in [-1.0, 1.0] {
            let y = arrowRect.midY + direction * 3.7
            arrows.move(to: NSPoint(x: arrowRect.midX - 2.6, y: y - direction * 1.5))
            arrows.line(to: NSPoint(x: arrowRect.midX, y: y + direction * 1.1))
            arrows.line(to: NSPoint(x: arrowRect.midX + 2.6, y: y - direction * 1.5))
        }
        NSColor.white.withAlphaComponent(isEnabled ? 1 : 0.65).setStroke()
        arrows.lineWidth = 1.4
        arrows.lineCapStyle = .round
        arrows.lineJoinStyle = .round
        arrows.stroke()

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font ?? NSFont.systemFont(ofSize: 12),
            .foregroundColor: ink.withAlphaComponent(isEnabled ? 1 : 0.45),
            .paragraphStyle: paragraph
        ]
        let text = (titleOfSelectedItem ?? "") as NSString
        let height = text.size(withAttributes: attributes).height
        text.draw(in: NSRect(x: rect.minX + 8, y: rect.midY - height / 2,
                            width: max(0, arrowRect.minX - rect.minX - 15), height: height),
                  withAttributes: attributes)
    }

    override func drawFocusRingMask(withFrame cellFrame: NSRect, in controlView: NSView) {
        NSBezierPath(roundedRect: bezelRect(cellFrame), xRadius: 5, yRadius: 5).fill()
    }

    override func focusRingMaskBounds(forFrame cellFrame: NSRect, in controlView: NSView) -> NSRect {
        bezelRect(cellFrame)
    }
}

/// AppKit ignores the button's tint when highlighting an open menu item.
/// Keep the native title for keyboard search and draw the row in desk colors.
@MainActor
private final class DeskMenuRow: NSButton {
    private static let rowFont = NSFont.menuFont(ofSize: 13)
    override var acceptsFirstResponder: Bool { true }

    convenience init(title: String) {
        self.init(title: title, target: nil, action: #selector(choose))
        target = self
        isBordered = false
        focusRingType = .none
        let width = (title as NSString).size(withAttributes: [.font: Self.rowFont]).width
        setFrameSize(NSSize(width: ceil(width) + 40, height: 24))
        autoresizingMask = [.width]
        setAccessibilityRole(.menuItem)
    }

    override func draw(_ dirtyRect: NSRect) {
        let highlighted = isHighlighted || enclosingMenuItem?.isHighlighted == true
        if highlighted {
            let accent = NSColor(DeskPalette.accent)
            (accent.blended(withFraction: 0.14, of: .black) ?? accent).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: Self.rowFont,
            .foregroundColor: highlighted ? NSColor.white : NSColor(DeskPalette.ink)
        ]
        let text = title as NSString
        let y = (bounds.height - text.size(withAttributes: attributes).height) / 2
        if enclosingMenuItem?.state == .on {
            ("✓" as NSString).draw(at: NSPoint(x: 7, y: y), withAttributes: attributes)
        }
        text.draw(at: NSPoint(x: 25, y: y), withAttributes: attributes)
    }

    // A drag from the popup button can release on a row without pressing it first.
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { choose() }
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76, 49: choose() // Return, keypad Enter, Space
        default: super.keyDown(with: event)
        }
    }

    @objc private func choose() {
        guard let item = enclosingMenuItem, let menu = item.menu, item.isEnabled else { return }
        menu.cancelTracking()
        menu.performActionForItem(at: menu.index(of: item))
    }
}

/// Use light paper even in a dark host and keep AppKit's native popup behavior.
@MainActor
struct DeskPopUp<Value: Hashable>: NSViewRepresentable {
    var title: String
    @Binding var selection: Value
    var choices: [Value]
    var label: (Value) -> String
    var usesOliveHighlight = false

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.cell = DeskPopUpCell(textCell: "", pullsDown: false)
        button.appearance = NSAppearance(named: .aqua)
        button.bezelStyle = .rounded
        button.controlSize = .regular
        button.font = .systemFont(ofSize: 12)
        button.setAccessibilityLabel(title)
        button.target = context.coordinator
        button.action = #selector(Coordinator.choose(_:))
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        let highlightChanged = context.coordinator.parent.usesOliveHighlight != usesOliveHighlight
        context.coordinator.parent = self
        button.isEnabled = context.environment.isEnabled
        let titles = choices.map(label)
        if button.itemTitles != titles || highlightChanged {
            button.removeAllItems()
            button.addItems(withTitles: titles)
            if usesOliveHighlight {
                for item in button.itemArray { item.view = DeskMenuRow(title: item.title) }
            }
        }
        if let index = choices.firstIndex(of: selection) { button.selectItem(at: index) }
        button.setAccessibilityLabel(title)
        button.needsDisplay = true
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: DeskPopUp
        init(_ parent: DeskPopUp) { self.parent = parent }

        @objc func choose(_ sender: NSPopUpButton) {
            let index = sender.indexOfSelectedItem
            guard parent.choices.indices.contains(index) else { return }
            parent.selection = parent.choices[index]
        }
    }
}
