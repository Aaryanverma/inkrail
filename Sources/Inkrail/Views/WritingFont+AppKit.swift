#if os(iOS)
import UIKit
#else
import AppKit
#endif
import CoreText
import SwiftUI
import InkrailCore

extension WritingPreferences {
    // Per-key shifts break joined strokes. Keep the saved ribbon setting for other faces.
    var usesWornRibbon: Bool { wornInk && !writingFont.isHandwriting }
}

@MainActor
extension WritingFont {
    // Register once, only in Inkrail, so TextKit can also resolve resized and bold faces.
    private static let registerHandwriting: Void = {
        for name in allCases.compactMap(\.handwritingResource) {
            if let url = InkrailResources.bundle.url(forResource: name, withExtension: "woff2") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }()

    func nsFont(size: Double) -> NSFont {
        let pointSize = size.isFinite ? max(1, size) : 20
        if isHandwriting { _ = Self.registerHandwriting }
        let names: [String]
        switch self {
        case .courier: names = ["Courier"]
        case .americanTypewriter: names = ["AmericanTypewriter"]
        case .menlo: names = ["Menlo-Regular"]
        case .georgia: names = ["Georgia"]
        case .courierNew: names = ["CourierNewPSMT", "Courier New", "Courier"]
        case .typewriterLight: names = ["AmericanTypewriter-Light", "AmericanTypewriter"]
        case .typewriterCondensed: names = ["AmericanTypewriter-Condensed", "AmericanTypewriter"]
        case .monaco: names = ["Monaco", "Menlo-Regular"]
        case .caveat: names = ["Caveat-Regular", "Noteworthy-Light"]
        case .kalam: names = ["Kalam-Regular", "BradleyHandITCTT-Bold"]
        case .laBelleAurore: names = ["LaBelleAurore", "SnellRoundhand"]
        case .ooohBaby: names = ["OoohBaby-Regular", "SnellRoundhand"]
        }
        for name in names {
            if let installed = NSFont(name: name, size: pointSize) { return installed }
        }
        if self == .georgia {
            let system = NSFont.systemFont(ofSize: pointSize, weight: .regular)
            #if os(iOS)
            if let descriptor = system.fontDescriptor.withDesign(.serif) {
                return UIFont(descriptor: descriptor, size: pointSize)
            }
            #else
            if let descriptor = system.fontDescriptor.withDesign(.serif),
               let serif = NSFont(descriptor: descriptor, size: pointSize) {
                return serif
            }
            #endif
            return system
        }
        return NSFont(name: "Courier", size: pointSize)
            ?? NSFont.monospacedSystemFont(ofSize: pointSize, weight: .regular)
    }

    func writingAttributes(size: Double, ink: NSColor) -> [NSAttributedString.Key: Any] {
        let face = nsFont(size: size)
        let paragraph = NSMutableParagraphStyle()
        // Some handwriting faces already reserve ample room for ascenders and loops.
        paragraph.lineSpacing = isHandwriting
            ? max(0, size * 1.58 - (face.ascender - face.descender + face.leading))
            : size * 0.34
        paragraph.lineBreakMode = .byWordWrapping
        return [.font: face, .foregroundColor: ink, .paragraphStyle: paragraph,
                .ligature: isHandwriting ? 1 : 0]
    }

    /// Use the exact resolved AppKit face for SwiftUI previews and placeholders.
    func font(size: Double) -> Font {
        Font(nsFont(size: size))
    }
}
