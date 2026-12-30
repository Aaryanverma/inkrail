import AppKit
import SwiftUI
import InkrailCore

extension Bundle {
    static let module = Bundle(url: URL(fileURLWithPath: CommandLine.arguments[1])
        .appendingPathComponent("FixtureResources.bundle"))!
}

@MainActor
private final class ActiveSettingsWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}

private struct PopupFailure: Error, CustomStringConvertible {
    let description: String
}

@MainActor
private final class PopupValues: ObservableObject {
    @Published var rail: RailFinish = .steel
    @Published var font: WritingFont = .americanTypewriter
    @Published var sound: AmbientSound = .rain
    @Published var controlsEnabled = true
}

private func fontTitle(_ font: WritingFont) -> String {
    font.isHandwriting ? "\(font.label) · Handwriting" : font.label
}

@MainActor
private struct PopupGallery: View {
    @ObservedObject var values: PopupValues
    var hostName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Native dropdowns · \(hostName) host")
                .font(.system(size: 13, weight: .medium))
            row("Rail") {
                SettingsPopUp(title: "Rail", selection: $values.rail,
                              choices: RailFinish.allCases, label: { $0.label })
            }
            row("Writing font") {
                SettingsPopUp(title: "Writing font", selection: $values.font,
                              choices: WritingFont.allCases, label: fontTitle)
            }
            row("Ambient sound") {
                SettingsPopUp(title: "Ambient sound", selection: $values.sound,
                              choices: AmbientSound.allCases, label: { $0.label })
            }
            Text("Isolated native controls · no saved preferences")
                .font(.system(size: 10)).foregroundColor(DeskPalette.mutedInk)
        }
        .foregroundColor(DeskPalette.ink)
        .padding(24)
        .frame(width: 420, height: 210)
        .background(DeskPalette.paper)
        .disabled(!values.controlsEnabled)
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(title).font(.system(size: 12)).frame(width: 100, alignment: .leading)
            Spacer(minLength: 0)
            content().frame(width: 220, height: 26)
        }
    }
}

@MainActor
private final class SampleValues: ObservableObject {
    @Published var preferences = WritingPreferences()
}

@MainActor
private struct SamplePanel: View {
    @ObservedObject var values: SampleValues
    let section: StudioSection

    var body: some View {
        StudioSettingsView(preferences: $values.preferences, previewSound: {}, stopSoundPreview: {},
                           close: {}, section: section)
    }
}

@main
@MainActor
private enum SettingsPopupCheck {
    static var checks = 0
    static var themeFailures: [String] = []
    static let output = URL(fileURLWithPath: CommandLine.arguments[1])

    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        // Ask SwiftUI to expose controls in the fixture's unshown windows.
        NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
        try inspect(host: .aqua, name: "light")
        try inspect(host: .darkAqua, name: "dark")
        try inspectDone(host: .aqua, name: "light")
        try inspectDone(host: .darkAqua, name: "dark")
        try inspectSamples(section: .paper)
        try inspectSamples(section: .desk)
        if !themeFailures.isEmpty {
            themeFailures.forEach { print("FAIL \($0)") }
            exit(1)
        }
        print("PASS \(checks) native settings checks: popup contrast, olive accents, bindings and Done Return action in light/dark hosts.")
        print("These are isolated native views. Interactive menu opening/highlighting, real keyboard navigation and VoiceOver were not exercised.")
    }

    static func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        guard condition() else { throw PopupFailure(description: message) }
        checks += 1
    }

    static func descendants<T: NSView>(_ type: T.Type, in root: NSView) -> [T] {
        var result = (root as? T).map { [$0] } ?? []
        for child in root.subviews { result += descendants(type, in: child) }
        return result
    }

    static func settle(_ host: NSView) {
        let deadline = Date(timeIntervalSinceNow: 0.2)
        repeat {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        } while Date() < deadline
    }

    static func capture(_ view: NSView, name: String) throws -> NSBitmapImageRep {
        let size = view.bounds.size
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil,
                pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
            throw PopupFailure(description: "Cannot allocate \(name)")
        }
        bitmap.size = size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw PopupFailure(description: "Cannot encode \(name)")
        }
        try png.write(to: output.appendingPathComponent(name + ".png"))
        return bitmap
    }

    static func inspect(host appearance: NSAppearance.Name, name: String) throws {
        let values = PopupValues()
        let window = ActiveSettingsWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 210),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.isRestorable = false
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSHostingView(rootView: PopupGallery(values: values, hostName: name)
            .environment(\.controlActiveState, .active))
        host.sizingOptions = []
        host.frame = NSRect(x: 0, y: 0, width: 420, height: 210)
        host.appearance = NSAppearance(named: appearance)
        window.contentView = host
        settle(host)
        try require(host.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == appearance,
                    "\(name): parent does not have the requested appearance")
        let buttons = descendants(NSPopUpButton.self, in: host)
        try require(buttons.count == 3, "\(name): expected three production popups")
        let expectedTitles = ["Rail": RailFinish.allCases.map(\.label),
                              "Writing font": WritingFont.allCases.map(fontTitle),
                              "Ambient sound": AmbientSound.allCases.map(\.label)]
        let initial = ["Rail": "Steel", "Writing font": "American Typewriter", "Ambient sound": "Rain"]
        let gallery = try capture(host, name: "settings-popups-\(name)")
        for button in buttons {
            guard let title = button.accessibilityLabel(), let expected = expectedTitles[title] else {
                throw PopupFailure(description: "\(name): popup has no known accessible name")
            }
            try require(button.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua,
                        "\(name)/\(title): native popup inherits dark appearance")
            try require(button.itemTitles == expected, "\(name)/\(title): native menu titles differ")
            try require(button.titleOfSelectedItem == initial[title], "\(name)/\(title): selected title differs")
            try require(button.menu?.items.allSatisfy { ($0.attributedTitle?.length ?? 0) == 0 } == true,
                        "\(name)/\(title): forced attributed text overrides native menu highlight colors")
            let slug = title.lowercased().replacingOccurrences(of: " ", with: "-")
            // A standalone native control cache omits its layer-backed title.
            // Crop its pixels from the fully composited NSHostingView instead.
            let rect = button.convert(button.bounds, to: host)
            let pixelRect = CGRect(x: rect.minX * 2,
                y: (host.isFlipped ? rect.minY : host.bounds.height - rect.maxY) * 2,
                width: rect.width * 2, height: rect.height * 2)
            guard let image = gallery.cgImage?.cropping(to: pixelRect) else {
                throw PopupFailure(description: "Cannot crop \(name)/\(title)")
            }
            let bitmap = NSBitmapImageRep(cgImage: image)
            bitmap.size = rect.size
            if let png = bitmap.representation(using: .png, properties: [:]) {
                try png.write(to: output.appendingPathComponent("\(name)-\(slug).png"))
            }
            try checkTitlePixels(bitmap, title: "\(name)/\(title)")
            checkThemePixels(bitmap, in: CGRect(x: bitmap.size.width - 26, y: 3,
                width: 22, height: bitmap.size.height - 6), title: "\(name)/\(title) arrow")
            let textWidth = (button.titleOfSelectedItem! as NSString)
                .size(withAttributes: [.font: button.font ?? NSFont.systemFont(ofSize: 12)]).width
            // Modern NSPopUpButtonCell reports an empty titleRect for its
            // layer-rendered title. Reserve the observed 12pt leading inset
            // and a generous 32pt arrow/trailing area instead.
            try require(textWidth + 2 <= button.bounds.width - 44,
                        "\(name)/\(title): selected label exceeds the available title strip")
            try require(window.makeFirstResponder(button) && window.firstResponder === button,
                        "\(name)/\(title): popup cannot receive native keyboard focus")
            window.makeFirstResponder(nil)
        }
        for (label, title) in [("Writing font", "Georgia"), ("Rail", "Charcoal"), ("Ambient sound", "Rain on roof")] {
            let button = buttons.first { $0.accessibilityLabel() == label }!
            button.selectItem(withTitle: title)
            try require(button.sendAction(button.action, to: button.target), "\(name)/\(label): action was not delivered")
        }
        settle(host)
        try require(values.font == .georgia && values.rail == .charcoal && values.sound == .rainOnRoof,
                    "\(name): native actions did not update the SwiftUI bindings")
        values.font = .caveat
        values.rail = .brass
        values.sound = .quietNight
        settle(host)
        try require(buttons.first { $0.accessibilityLabel() == "Writing font" }?.titleOfSelectedItem == fontTitle(.caveat)
                    && buttons.first { $0.accessibilityLabel() == "Ambient sound" }?.titleOfSelectedItem == "Quiet night"
                    && buttons.first { $0.accessibilityLabel() == "Rail" }?.titleOfSelectedItem == "Brass",
                    "\(name): external binding changes did not update selected native titles")
        _ = try capture(host, name: "settings-popups-\(name)-changed")
        values.controlsEnabled = false
        settle(host)
        try require(buttons.allSatisfy { !$0.isEnabled }, "\(name): disabled environment did not reach native popup controls")
        _ = try capture(host, name: "settings-popups-\(name)-disabled")
    }

    static func inspectSamples(section: StudioSection) throws {
        let values = SampleValues()
        values.preferences.textureStrength = 0
        values.preferences.embossingDepth = 0
        values.preferences.deskFinish = .fireplace
        values.preferences.deskAccent = .sprig
        values.preferences.ambientSound = .train
        values.preferences.ambientVolume = 0
        let player = AmbientPlayer()
        let window = ActiveSettingsWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 740),
                                          styleMask: [.borderless], backing: .buffered, defer: false)
        window.isRestorable = false
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSHostingView(rootView: SamplePanel(values: values, section: section).environmentObject(player))
        window.contentView = host
        settle(host)
        try require(values.preferences.ambientSound == .train && player.playing == nil,
                    "Opening settings changed a saved desk's ambient selection")
        guard let scroll = descendants(NSScrollView.self, in: host).first,
              let document = scroll.documentView else {
            throw PopupFailure(description: "No scroll view")
        }
        func scrollTo(_ fraction: CGFloat, _ name: String) throws {
            document.scroll(NSPoint(x: 0, y: fraction * (document.bounds.height - scroll.contentSize.height)))
            settle(host)
            _ = try capture(host, name: "samples-\(name)")
        }

        // SwiftUI exposes its button actions through the accessibility tree.
        func find(_ label: String, in root: AnyObject) -> AnyObject? {
            if root.accessibilityLabel?() == label { return root }
            for child in root.accessibilityChildren?() ?? [] {
                if let match = find(label, in: child as AnyObject) { return match }
            }
            return nil
        }
        func checkChoices(_ title: String, _ labels: [String], selected: String) throws {
            for label in labels {
                let name = "\(title), \(label)"
                try require(find(name, in: host)?.isAccessibilitySelected?() == (selected == label),
                            "Missing or incorrectly selected sample for \(name)")
            }
        }
        func choose(_ name: String) throws {
            try require(find(name, in: host)?.accessibilityPerformPress?() == true, "Cannot choose \(name)")
            settle(host)
            try require(find(name, in: host)?.isAccessibilitySelected?() == true, "Unselected sample for \(name)")
        }

        if section == .paper {
            try scrollTo(0.6, "surface")
            try checkChoices("Texture", PaperTexture.allCases.map(\.label), selected: values.preferences.paperTexture.label)
            try checkChoices("Margin style", PaperMarginStyle.allCases.map(\.label), selected: values.preferences.marginStyle.label)
            try choose("Texture, Smooth")
            try require(find("Texture detail", in: host) == nil, "Smooth should hide the detail slider")
            try choose("Texture, Cotton")
            try choose("Margin style, Art Deco")
            try scrollTo(1, "embossing")
            try checkChoices("Mark", PaperEmbossing.allCases.map(\.label), selected: values.preferences.paperEmbossing.label)
            try choose("Mark, None")
            try require(find("Relief", in: host) == nil, "None should hide the relief slider")
            try choose("Mark, Sunburst")
            let p = values.preferences
            try require(p.paperTexture == .cotton && p.marginStyle == .artDeco && p.paperEmbossing == .sunburst &&
                        p.textureStrength == 0 && p.embossingDepth == 0, "Sample selection changed unrelated settings")
        } else {
            try scrollTo(0.9, "desk")
            try checkChoices("Desk finish", DeskFinish.allCases.map(\.label), selected: values.preferences.deskFinish.label)
            try checkChoices("Desk objects", DeskAccent.allCases.map(\.label), selected: values.preferences.deskAccent.label)
            try choose("Desk objects, Envelope")
            try require(values.preferences.deskAccent == .envelope && values.preferences.ambientSound == .train,
                        "Choosing a desk object changed the saved sound")
            let choices: [(DeskFinish, AmbientSound)] = [(.fireplace, .fire), (.rainyWindow, .rain), (.oak, .rain)]
            for (finish, sound) in choices {
                try choose("Desk finish, \(finish.label)")
                let p = values.preferences
                try require(p.deskFinish == finish && p.ambientSound == sound, "Wrong ambient sound for \(finish)")
                try require(p.deskAccent == .envelope && p.ambientVolume == 0 && player.playing == nil && player.error == nil,
                            "Desk finish changed an accent or ignored mute")
            }
        }
        print("PASS \(section.rawValue) sample selections and bindings")
    }

    // Require actual coloured paint rather than merely the absence of blue.
    // Sampling excludes paper, grey disabled chrome and dark neutral text.
    static func checkThemePixels(_ bitmap: NSBitmapImageRep, in rect: CGRect, title: String) {
        let scale = Double(bitmap.pixelsWide) / bitmap.size.width
        var blue = 0, olive = 0
        for y in Int(rect.minY * scale)..<Int(rect.maxY * scale) {
            for x in Int(rect.minX * scale)..<Int(rect.maxX * scale) {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                      color.alphaComponent > 0.95 else { continue }
                let r = color.redComponent, g = color.greenComponent, b = color.blueComponent
                if b > r + 0.12 && b > g + 0.07 { blue += 1 }
                if g > r + 0.03 && r > b + 0.03 { olive += 1 }
            }
        }
        checks += 2
        if blue > 6 { themeFailures.append("\(title): contains \(blue) system-blue pixels") }
        if olive < 20 { themeFailures.append("\(title): missing visible olive accent (\(olive) pixels)") }
        print("THEME \(title): blue \(blue), olive \(olive)")
    }

    static func inspectDone(host appearance: NSAppearance.Name, name: String) throws {
        var closeCount = 0
        let window = ActiveSettingsWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 740),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.isRestorable = false
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSHostingView(rootView: StudioSettingsView(preferences: .constant(WritingPreferences()),
            previewSound: {}, stopSoundPreview: {}, close: { closeCount += 1 })
            .environmentObject(AmbientPlayer())
            .environment(\.controlActiveState, .active))
        host.sizingOptions = []
        host.frame = NSRect(x: 0, y: 0, width: 680, height: 740)
        window.contentView = host
        settle(host)
        let panel = try capture(host, name: "settings-panel-\(name)")
        let buttons = descendants(NSButton.self, in: host)
        let doneRect = CGRect(x: 590, y: 23, width: 62, height: 30)
        checkThemePixels(panel, in: doneRect, title: "\(name)/Done")
        if let crop = panel.cgImage?.cropping(to: CGRect(x: doneRect.minX * 2, y: doneRect.minY * 2,
                width: doneRect.width * 2, height: doneRect.height * 2)) {
            try NSBitmapImageRep(cgImage: crop).representation(using: .png, properties: [:])?
                .write(to: output.appendingPathComponent("\(name)-done.png"))
        }
        if let done = buttons.first(where: { $0.title == "Done" }) {
            done.performClick(nil)
            settle(host)
            try require(closeCount == 1, "\(name): Done did not call close once")
            print("PASS \(name)/Done native click")
        }
        guard let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\r",
            charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) else {
            throw PopupFailure(description: "Cannot construct Return key-equivalent check")
        }
        let beforeReturn = closeCount
        let handled = host.performKeyEquivalent(with: enter)
        settle(host)
        try require(handled && closeCount == beforeReturn + 1, "\(name): Return did not activate Done exactly once")
        print("PASS \(name)/Done: programmatic Return invokes close once")
    }

    static func checkTitlePixels(_ bitmap: NSBitmapImageRep, title: String) throws {
        // Interior title strip only: exclude the border, corner antialiasing
        // and right-hand arrow, which could otherwise conceal white title ink.
        let scale = Double(bitmap.pixelsWide) / bitmap.size.width
        var dark = 0
        var light = 0
        var darkest = 1.0
        var lightest = 0.0
        for y in Int(6 * scale)..<Int((bitmap.size.height - 6) * scale) {
            for x in Int(10 * scale)..<Int((bitmap.size.width - 32) * scale) {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), color.alphaComponent > 0.95 else { continue }
                func linear(_ channel: CGFloat) -> Double {
                    let value = Double(channel)
                    return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
                }
                let luminance = 0.2126 * linear(color.redComponent)
                    + 0.7152 * linear(color.greenComponent) + 0.0722 * linear(color.blueComponent)
                if luminance < 0.25 { dark += 1; darkest = min(darkest, luminance) }
                if luminance > 0.65 { light += 1; lightest = max(lightest, luminance) }
            }
        }
        try require(dark > 30 && light > 150, "\(title): title bitmap lacks dark ink on a light interior (\(dark), \(light))")
        let contrast = (lightest + 0.05) / (darkest + 0.05)
        try require(contrast >= 4.5, "\(title): rendered title contrast is only \(contrast)")
        print("PASS \(title): \(dark) dark title pixels, measured darkest-ink/light-interior contrast \(String(format: "%.1f", contrast)):1")
    }
}
