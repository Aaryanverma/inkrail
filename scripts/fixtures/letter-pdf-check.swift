import AppKit
import PDFKit
import SwiftUI
import InkrailCore

private struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

private func require(_ condition: Bool, _ message: String) throws {
    guard condition else { throw Failure(message) }
}

// Raster checks inspect what the PDF paints, including decorations that never
// appear in its text layer. Sample at one pixel per PDF point.
private func pixels(in document: PDFDocument, at index: Int = 0) throws -> [UInt8] {
    guard let page = document.page(at: index) else { throw Failure("Missing PDF page \(index)") }
    let bounds = page.bounds(for: .mediaBox)
    let width = Int(bounds.width.rounded()), height = Int(bounds.height.rounded())
    guard let pdf = page.pageRef,
          let context = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
          let data = context.data else { throw Failure("Could not rasterize the PDF") }
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.concatenate(pdf.getDrawingTransform(.mediaBox, rect: bounds, rotate: 0, preserveAspectRatio: true))
    context.drawPDFPage(pdf)
    return Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * height * 4))
}

private struct ArtworkDifference {
    let pixelCount: Int
    var maximum = 0
    var peakPixel = 0
    var outliers = 0

    init(_ lhs: [UInt8], _ rhs: [UInt8]) throws {
        try require(lhs.count == rhs.count, "PDF raster sizes differ")
        pixelCount = lhs.count / 4
        if lhs == rhs { return }
        for offset in stride(from: 0, to: lhs.count, by: 4) {
            var delta = 0
            for i in offset..<(offset + 4) {
                delta = max(delta, abs(Int(lhs[i]) - Int(rhs[i])))
            }
            if delta > 1 { outliers += 1 }
            if delta > maximum {
                maximum = delta
                peakPixel = offset / 4
            }
        }
    }

    // Quartz can round by one level across the paper and a little more at
    // composited edges. Allow 2–3 levels on at most 0.1% of the page, less
    // than a single full row or column of this fixture's 610 × 800 sheet.
    var matches: Bool { maximum <= 3 && outliers <= pixelCount / 1_000 }
}

private func redWaxPixels(_ image: [UInt8]) -> Int {
    stride(from: 0, to: image.count, by: 4).reduce(0) { count, index in
        let r = Int(image[index]), g = Int(image[index + 1]), b = Int(image[index + 2])
        return count + (r > 55 && r > g + 35 && r > b + 35 && g < 125 ? 1 : 0)
    }
}

private func printedFont(for word: String, in text: NSAttributedString) throws -> NSFont {
    let range = (text.string as NSString).range(of: word)
    guard range.location != NSNotFound,
          let font = text.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont else {
        throw Failure("No printed font for \(word)")
    }
    return font
}

@MainActor @main private enum LetterPDFCheck {
    static let output = URL(fileURLWithPath: CommandLine.arguments[1])
    static let sheet = CGSize(width: 610, height: 800)

    static func requireMatchingArtwork(_ lhs: [UInt8], _ rhs: [UInt8], _ message: String) throws {
        let diff = try ArtworkDifference(lhs, rhs)
        let width = Int(sheet.width)
        try require(diff.matches, "\(message) (peak \(diff.maximum)/255 at \(diff.peakPixel % width),\(diff.peakPixel / width), " +
                    "\(diff.outliers) of \(diff.pixelCount) pixels differed by more than 1/255)")
    }

    static func export(_ page: Page, _ preferences: WritingPreferences, name: String, textOnly: Bool = false) throws -> PDFDocument {
        let data = try LetterPDFExport.data(for: page, preferences: preferences, paperSize: sheet, textOnly: textOnly)
        try data.write(to: output.appendingPathComponent(name + ".pdf"))
        guard let document = PDFDocument(data: data), document.pageCount > 0 else {
            throw Failure("\(name): output was not a readable PDF")
        }
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { throw Failure("\(name): missing page \(index)") }
            let bounds = page.bounds(for: .mediaBox)
            try require(bounds.width == sheet.width && bounds.height == sheet.height,
                        "\(name): sheet size differs from the writing desk, \(bounds.size)")
            if textOnly, let dictionary = page.pageRef?.dictionary {
                var resources: CGPDFDictionaryRef?
                var objects: CGPDFDictionaryRef?
                if CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources), let resources,
                   CGPDFDictionaryGetDictionary(resources, "XObject", &objects), let objects {
                    try require(CGPDFDictionaryGetCount(objects) == 0, "\(name): unexpected artwork on page \(index + 1)")
                }
            }
        }
        // PDFPage holds a weak reference to its document. Keep the owner for text and artwork checks.
        return document
    }

    static func checkWrapping(focus: Bool, preferences: WritingPreferences) throws -> Int {
        let width = DeskLayout.paperWidth(windowWidth: 1280, focusMode: focus, widerFocusPaper: preferences.widerFocusPaper)
        let rect = CGRect(x: 0, y: 0, width: width, height: 720)
        let letter = Page(markdown: "I walked past the **garden gate** just after dawn and stopped to read your " +
            "letter beside the old fountain. The page was still folded where you had tucked the *violets* " +
            "between the lines. By the time I reached home, the wind had lifted the morning mist.")
        weak var coordinator: PaperEditor.Coordinator?
        let host = NSHostingView(rootView: PaperEditor(page: letter, preferences: preferences,
            onChange: { _, _, _ in }, onCaret: { _ in }, onStroke: { _ in },
            onConnect: { coordinator = $0 as? PaperEditor.Coordinator }))
        let window = NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        host.sizingOptions = []
        host.frame = rect
        window.contentView = host
        let writingWidth = CGFloat(width - 2 * preferences.writingMargin)
        let deadline = Date(timeIntervalSinceNow: 2)
        repeat {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        } while coordinator?.editor?.textContainer?.containerSize.width != writingWidth && Date() < deadline
        guard let editor = coordinator?.editor, let layout = editor.layoutManager, let container = editor.textContainer,
              container.containerSize.width == writingWidth else { throw Failure("The writing desk did not lay out") }
        layout.ensureLayout(for: container)
        var live: [String] = []
        layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: container)) { _, _, _, glyphs, _ in
            let characters = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            let line = (editor.string as NSString).substring(with: characters)
            live.append(line.trimmingCharacters(in: .whitespaces))
        }
        let data = try LetterPDFExport.data(for: letter, preferences: preferences, paperSize: rect.size)
        guard let document = PDFDocument(data: data), document.pageCount == 1,
              let printed = document.page(at: 0)?.string else { throw Failure("Missing wrapped PDF text") }
        let lines = printed.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        try require(live.count > 1 && lines == live, "The PDF changed the editor's line breaks at \(width) pt")
        return lines.count
    }

    static func checkMarginStyles() throws {
        var preferences = WritingPreferences()
        preferences.wideMargins = false
        preferences.textureStrength = 0
        let letter = Page(markdown: "Dear Ada,\n\nI found your letter waiting on the writing desk.")
        let plain = try pixels(in: export(letter, preferences, name: "margin-none"))
        let width = Int(sheet.width), inset = Int(preferences.writingMargin)
        var silhouettes: [PaperMarginStyle: Set<Int>] = [:]
        for style in PaperMarginStyle.allCases where style != .none {
            preferences.marginStyle = style
            let decorated = try pixels(in: export(letter, preferences, name: "margin-" + style.rawValue))
            let ink = Set((0..<(plain.count / 4)).filter { pixel in
                let offset = pixel * 4
                return (0..<3).contains { abs(Int(decorated[offset + $0]) - Int(plain[offset + $0])) > 4 }
            })
            let left = ink.filter { $0 % width < inset }.count
            let right = ink.filter { $0 % width >= width - inset }.count
            try require(left > 100 && right > 100, "\(style) did not leave visible ink in both margins")
            try require(ink.count == left + right, "\(style) drew inside the narrow writing area")
            for (other, silhouette) in silhouettes {
                try require(ink.symmetricDifference(silhouette).count > 100, "\(style) looks the same as \(other)")
            }
            silhouettes[style] = ink
        }
        print("PASS: all \(silhouettes.count) decorative margins have distinct artwork and leave the writing area clear.")
    }

    static func checkFormatting(_ styled: NSAttributedString, preferences: WritingPreferences) throws {
        let bodyFont = try printedFont(for: "Dear Ada", in: styled)
        let expectedFont = preferences.writingFont.nsFont(size: preferences.fontSize)
        try require(bodyFont.familyName == expectedFont.familyName && bodyFont.pointSize == expectedFont.pointSize,
                    "The export substituted the chosen typeface or size")
        try require(try printedFont(for: "Garden notes", in: styled).pointSize > bodyFont.pointSize,
                    "The heading lost its size")
        let bold = try printedFont(for: "roses", in: styled)
        let italic = try printedFont(for: "violets", in: styled)
        try require(NSFontManager.shared.traits(of: bold).contains(.boldFontMask)
                    && NSFontManager.shared.traits(of: italic).contains(.italicFontMask),
                    "The export lost an inline Markdown style")
    }

    static func checkHandwriting() throws {
        let letter = Page(text: "Dear Ada,\nYours, Mira")
        var preferences = WritingPreferences()
        preferences.wornInk = true
        for font in WritingFont.allCases where font.isHandwriting {
            preferences.writingFont = font
            let pdf = try export(letter, preferences, name: "handwriting-" + font.rawValue)
            let data = try LetterExport.rtfData(for: letter, preferences: preferences)
            guard let printed = pdf.selectionForEntireDocument?.attributedString,
                  let editable = NSAttributedString(rtf: data, documentAttributes: nil) else {
                throw Failure("Could not read \(font.label) text from PDF or RTF")
            }
            for text in [printed, editable] {
                let actual = try printedFont(for: "Mira", in: text)
                try require(actual.familyName == font.label, "\(font.label) exported as \(actual.fontName)")
            }
        }
        print("PASS: PDF and RTF keep selectable text in each handwriting family.")
    }

    static func checkDevanagari() throws {
        let phrase = "नमस्ते दुनिया"
        let letter = Page(markdown: "Hi नमस्ते!\n\(phrase)\n**\(phrase)**")
        var preferences = WritingPreferences()
        for font in [WritingFont.kalam, .typewriterLight] {
            preferences.writingFont = font
            for textOnly in [false, true] {
                let name = "devanagari-" + font.rawValue + (textOnly ? "-text" : "")
                let document = try export(letter, preferences, name: name, textOnly: textOnly)
                let copied = document.selectionForEntireDocument?.string ?? ""
                try require(copied == letter.text, "\(name) changed the copied spelling to \(copied)")
                try require(document.findString("नमस्ते", withOptions: []).count == 3,
                            "\(name) lost a searchable conjunct")
            }
        }
        print("PASS: both PDFs keep Devanagari conjuncts and vowel signs searchable and copyable.")
    }

    static func checkRTF(_ preferences: WritingPreferences) throws {
        let literal = "~~~\n# literal\n~~~\n# \n> A quote\n- A list\n{café} \\ 🌱"
        var page = Page(markdown: "# Garden notes\nDear Ada, **roses** and *violets*.\n" +
            "## Meadow\n<u>under</u> ~~gone~~ `code`\n" + literal)
        page.seal = LetterSeal(text: "Secret", shape: .oval, color: .oxblood)
        page.setPrivateTitle("Private")
        let data = try LetterExport.rtfData(for: page, preferences: preferences)
        try data.write(to: output.appendingPathComponent("garden-notes.rtf"))
        guard let styled = NSAttributedString(rtf: data, documentAttributes: nil) else { throw Failure("Invalid RTF") }
        try require(styled.string == "Garden notes\nDear Ada, roses and violets.\nMeadow\nunder gone code\n" + literal,
                    "Unexpected RTF content: \(styled.string)")
        try checkFormatting(styled, preferences: preferences)
        for (word, key) in [("under", NSAttributedString.Key.underlineStyle),
                            ("gone", .strikethroughStyle), ("code", .backgroundColor)] {
            let start = (styled.string as NSString).range(of: word).location
            try require(styled.attribute(key, at: start, effectiveRange: nil) != nil, "RTF lost the style of \(word)")
        }
        let empty = try LetterExport.rtfData(for: Page(), preferences: preferences)
        try require(NSAttributedString(rtf: empty, documentAttributes: nil)?.length == 0, "Invalid empty RTF")
        print("PASS: editable RTF preserves visible text, Unicode, headings and inline styles.")
    }

    static func checkMultipleSheets(_ preferences: WritingPreferences) throws {
        let opening = "~~~\n# literal\n" + String(repeating: "Leaf\n", count: 45) + "First ending"
        let closing = "# Garden notes\nDear Ada, roses and violets."
        let source = [opening, "", closing, ""].joined(separator: Page.sheetSeparator)
        let body = source.replacingOccurrences(of: "# Garden notes", with: "Garden notes")
        let runs = [("roses", TextEmphasis.bold), ("violets", .italic)].map { word, emphasis in
            let range = (source as NSString).range(of: word)
            return TextFormatRun(location: range.location, length: range.length, emphasis: emphasis)
        }
        let letter = Page(text: source, formatting: runs, seal: LetterSeal(text: "M", shape: .oval, color: .oxblood))
        let data = try LetterExport.rtfData(for: letter, preferences: preferences)
        guard let styled = NSAttributedString(rtf: data, documentAttributes: nil) else {
            throw Failure("Invalid multi-page RTF")
        }
        try require(styled.string == body &&
                    String(decoding: data, as: UTF8.self).components(separatedBy: "\\page ").count == 4,
                    "The RTF lost a page break or changed a sheet's text")
        try checkFormatting(styled, preferences: preferences)

        let decorated = try export(letter, preferences, name: "multiple-sheets")
        let plain = try export(letter, preferences, name: "multiple-sheets-text", textOnly: true)
        for document in [decorated, plain] {
            let last = document.pageCount - 1
            try require(last >= 4 && document.page(at: last - 3)?.string?.contains("First ending") == true,
                        "An overflowing first sheet lost its ending")
            try require((document.page(at: last - 2)?.string ?? "").isEmpty &&
                        (document.page(at: last)?.string ?? "").isEmpty, "Blank sheets did not survive PDF export")
            guard let closingText = document.page(at: last - 1)?.attributedString else {
                throw Failure("Missing third sheet")
            }
            try require(closingText.string.hasPrefix("Garden notes"), "Code fence leaked across PDF pages")
            try checkFormatting(closingText, preferences: preferences)
        }
        for index in 0..<decorated.pageCount {
            let wax = redWaxPixels(try pixels(in: decorated, at: index))
            try require(index == decorated.pageCount - 1 ? wax > 1_000 : wax == 0,
                        "The seal should appear only on the final sheet, even when blank")
        }
        let blank = try export(Page(), preferences, name: "fresh-sheet")
        let repeated = try pixels(in: decorated, at: decorated.pageCount - 3)
        let fresh = try pixels(in: blank)
        try requireMatchingArtwork(repeated, fresh, "Fresh sheets did not repeat the chosen stationery")
        print("PASS: both PDFs and RTF keep manual breaks, blank sheets and independent formatting.")
    }

    static func checkImageSeal(_ letter: Page, preferences: WritingPreferences) throws {
        guard let artwork = InkrailResources.bundle.url(forResource: "maker-mark", withExtension: "png") else {
            throw Failure("Missing test artwork")
        }
        let png = try SealEmblem.load(from: artwork)
        let mark = LetterSeal(shape: .round, color: .oxblood, emblemPNG: png)
        guard let image = NSBitmapImageRep(data: png), mark.emblemPNG == png else {
            throw Failure("The emblem did not produce a usable PNG")
        }
        try require(max(image.pixelsWide, image.pixelsHigh) == LetterSeal.maximumEmblemDimension,
                    "The seal retained a full-size image")
        var stamped = letter
        stamped.seal = mark
        let restored = Page(markdown: stamped.markdownText)
        try require(restored.seal == mark, "The exported emblem did not survive Markdown import")
        let printed = try pixels(in: export(stamped, preferences, name: "image-seal"))
        stamped.seal = LetterSeal()
        let fallback = try pixels(in: export(stamped, preferences, name: "text-seal"))
        let changed = stride(from: 0, to: printed.count, by: 4).filter {
            abs(Int(printed[$0 + 1]) - Int(fallback[$0 + 1])) > 20
        }.count
        try require(redWaxPixels(printed) > 1_000 && changed > 150, "The PDF lost the wax or printed the text fallback")
        do {
            _ = try SealEmblem.load(from: output.appendingPathComponent("image-seal.pdf"))
            throw Failure("The emblem picker accepted a PDF")
        } catch SealEmblem.ImportError.unsupported {}
        print("PASS: a PNG becomes a portable emblem and prints in place of the inscription.")
    }

    static func checkPolaroids() throws {
        // Only the center square is blue. A stretched or uncropped photo
        // would introduce red into the first page before the actual seal.
        let url = output.appendingPathComponent("photo-source.png")
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1600, pixelsHigh: 800,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0), let context = NSGraphicsContext(bitmapImageRep: bitmap)?.cgContext
        else { throw Failure("Could not draw test photo") }
        context.setFillColor(NSColor.red.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 1600, height: 800))
        context.setFillColor(NSColor.blue.cgColor)
        context.fill(CGRect(x: 400, y: 0, width: 800, height: 800))
        try bitmap.representation(using: .png, properties: [:])?.write(to: url)
        let photo = try PolaroidPhoto.load(from: url).withCaption("Across the sea")
        let image = NSBitmapImageRep(data: photo.jpeg)
        try require(image?.pixelsWide == Polaroid.maximumDimension && image?.pixelsHigh == Polaroid.maximumDimension,
                    "The photo should be a bounded square JPEG")
        let letter = Page(seal: LetterSeal(), polaroids: Array(repeating: photo, count: 5))
        let printed = try export(letter, WritingPreferences(), name: "polaroids")
        let plain = try export(letter, WritingPreferences(), name: "polaroids-text", textOnly: true)
        try require(printed.pageCount == 2 && plain.pageCount == 1, "Photo rows must paginate only in styled PDFs")
        for index in 0..<2 {
            let rgba = try pixels(in: printed, at: index)
            let blue = stride(from: 0, to: rgba.count, by: 4).filter {
                rgba[$0] < 50 && rgba[$0 + 1] < 50 && rgba[$0 + 2] > 200
            }.count
            let expected = 152 * 152 * (index == 0 ? 4 : 1)
            try require(abs(blue - expected) < expected / 20, "Photos were missing or cut off on page \(index + 1)")
            try require(index == 0 ? redWaxPixels(rgba) == 0 : redWaxPixels(rgba) > 1_000,
                        "The crop or final seal placement was incorrect")
        }
        print("PASS: square photo crops, intact PDF rows, final seal and text-only omission.")
    }

    static func main() {
        do { try run() }
        catch {
            fputs("FAIL: \(error)\n", stderr)
            exit(1)
        }
    }

    static func run() throws {
        _ = NSApplication.shared.setActivationPolicy(.prohibited)
        try checkPolaroids()
        try checkMarginStyles()
        try checkHandwriting()
        try checkDevanagari()
        var preferences = WritingPreferences()
        preferences.paper = .cream
        preferences.paperTexture = .cotton
        preferences.paperEmbossing = .makerMark
        preferences.embossingDepth = 0.90
        preferences.writingFont = .georgia
        preferences.ribbon = .midnight
        preferences.marginStyle = .botanical
        try checkRTF(preferences)
        // Keep each character drawn once for the text extraction checks.
        preferences.wornInk = false
        try checkMultipleSheets(preferences)
        let regularLines = try checkWrapping(focus: false, preferences: preferences)
        var focusPaper = preferences
        focusPaper.wideMargins = false
        let focusLines = try checkWrapping(focus: true, preferences: focusPaper)
        try require(focusLines < regularLines, "The wider Focus paper did not reflow the paragraph")
        var letter = Page(markdown: "# Garden notes\n\nDear Ada,\n\nThe **roses** and *violets* have bloomed.\n\nYours,\nMira")
        letter.seal = LetterSeal(text: "M. A.", shape: .oval, color: .oxblood)
        let short = try export(letter, preferences, name: "garden-notes")
        try require(short.pageCount == 1, "A short letter should fit on one sheet")
        let printed = short.string ?? ""
        try require(printed.contains("Garden notes") && printed.contains("violets") && printed.contains("Mira"),
                    "The PDF lost the heading, body, or closing")
        try require(!printed.contains("#") && !printed.contains("*"), "Markdown source markers appeared on the page")
        guard let styled = short.selectionForEntireDocument?.attributedString else {
            throw Failure("PDFKit could not read the formatted text in garden-notes.pdf")
        }
        try checkFormatting(styled, preferences: preferences)
        let shortPixels = try pixels(in: short)
        try require(redWaxPixels(shortPixels) > 1_000, "The seal was missing from the rendered letter")
        try checkImageSeal(letter, preferences: preferences)

        var worn = preferences
        worn.wornInk = true
        let wornLetter = try export(letter, worn, name: "worn-ink")
        try require(wornLetter.string == printed, "Ink overprints changed the selectable text")
        let wornPixels = try pixels(in: wornLetter)
        try require(try !ArtworkDifference(wornPixels, shortPixels).matches, "The worn ink effect was lost")
        var night = worn
        night.nightMode = true
        let nightLetter = try export(letter, night, name: "worn-ink-night")
        try require(nightLetter.pageCount == wornLetter.pageCount && nightLetter.string == wornLetter.string,
                    "Night mode changed the printed text or pagination")
        try requireMatchingArtwork(pixels(in: nightLetter), wornPixels, "Night contrast changed printed ink")

        let clean = try export(letter, worn, name: "garden-notes-text", textOnly: true)
        try require(clean.pageCount == 1 && clean.string == printed, "The text-only PDF changed the letter body")
        guard let cleanText = clean.selectionForEntireDocument?.attributedString else {
            throw Failure("The text-only PDF has no selectable text")
        }
        try checkFormatting(cleanText, preferences: worn)
        var unsealed = letter
        unsealed.seal = nil
        var neutral = WritingPreferences()
        neutral.writingFont = worn.writingFont
        neutral.wornInk = false
        let reference = try export(unsealed, neutral, name: "garden-notes-neutral", textOnly: true)
        try require(try pixels(in: clean) == pixels(in: reference), "Desk styling or wax leaked into the text-only PDF")

        let blank = try export(Page(), preferences, name: "blank-letter")
        try require(blank.pageCount == 1 && (blank.string ?? "").isEmpty,
                    "An empty letter should export as one blank sheet")
        try require(redWaxPixels(try pixels(in: blank)) == 0, "An unsealed letter gained a seal")
        let empty = try export(Page(), worn, name: "blank-text", textOnly: true)
        let blankPixels = try pixels(in: empty)
        try require(empty.pageCount == 1 && (empty.string ?? "").isEmpty &&
                    stride(from: 0, to: blankPixels.count, by: 4).allSatisfy {
                        blankPixels[$0] == 255 && blankPixels[$0 + 1] == 255 && blankPixels[$0 + 2] == 255
                    }, "An empty text-only PDF should be one white sheet")
        var unembossed = preferences
        unembossed.paperEmbossing = .none
        let other = try pixels(in: export(letter, unembossed, name: "no-embossing"))
        let embossPixels = stride(from: 0, to: other.count, by: 4).filter {
            abs(Int(other[$0]) - Int(shortPixels[$0])) > 2
        }.count
        try require(embossPixels > 80, "The selected embossing did not affect the rendered paper")

        let entries = (1...80).map { String(format: "Entry%03d", $0) }
        // One long paragraph must be split at complete wrapped lines.
        var journal = Page(text: entries.map { "\($0) The leaves held the morning rain." }.joined(separator: " "))
        journal.seal = letter.seal
        preferences.paperMotion = .roll
        preferences.paperStartPosition = .bottom
        preferences.curvedPaper = true
        let rollDocument = try export(journal, preferences, name: "long-letter")
        try require(rollDocument.pageCount > 1, "The long letter was clipped to one page")
        let combined = rollDocument.string ?? ""
        let tokens = combined.components(separatedBy: .whitespacesAndNewlines).filter { $0.hasPrefix("Entry") }
        try require(tokens == entries, "PDF pagination skipped, duplicated, or reordered text")
        let longText = try export(journal, worn, name: "long-letter-text", textOnly: true)
        try require(longText.pageCount > 1 && longText.string == combined, "Text-only pagination changed the writing")
        print("PASS: text-only PDFs keep selectable formatted text across sheets and omit stationery, ink effects and wax.")
        var sheetDesk = preferences
        sheetDesk.paperMotion = .sheet
        sheetDesk.curvedPaper = false
        let sheetDocument = try export(journal, sheetDesk, name: "long-letter-desk-flat")
        try require(sheetDocument.pageCount == rollDocument.pageCount, "Rolling the desk paper changed PDF pagination")
        try require(sheetDocument.string == combined, "Rolling the desk paper changed the selectable text")
        let width = Int(sheet.width), height = Int(sheet.height)
        for index in 0..<rollDocument.pageCount {
            let image = try pixels(in: rollDocument, at: index)
            try requireMatchingArtwork(pixels(in: sheetDocument, at: index), image,
                                       "The on-desk curl or roller changed the exported artwork on page \(index + 1)")
            for y in [0, height - 1] {
                for x in [0, width - 1] {
                    let corner = (y * width + x) * 4
                    try require(Int(image[corner]) - Int(image[corner + 2]) > 20,
                                "The cream stock did not fill corner (\(x), \(y)) on page \(index + 1)")
                }
            }
            if index > 0 {
                // The continuation sheet has bare margins. Average across the grain to
                // distinguish a roller's dark side shadow from the stock's gentle gradient.
                let band = (height / 2)..<(height / 2 + 32)
                for (edge, interior) in [(0, 32), (width - 1, width - 33)] {
                    let difference = band.reduce(0) { sum, y in
                        sum + Int(image[(y * width + edge) * 4]) - Int(image[(y * width + interior) * 4])
                    }
                    try require(abs(difference) < band.count * 6, "The side of page \(index + 1) still has a curl shadow")
                }
            }
            let sealPixels = redWaxPixels(image)
            try require(index == rollDocument.pageCount - 1 ? sealPixels > 1_000 : sealPixels == 0,
                        "The wax seal was missing or appeared before the end (page \(index + 1))")
        }
        print("PASS: short letter styling, embossing, and \(rollDocument.pageCount) complete sheets with a single closing seal.")
        print("PASS: square, edge-to-edge stationery in Sheet and Roll modes.")
        print("PASS: PDF wrapping matches the live editor on regular (\(regularLines) lines) and wider Focus paper (\(focusLines) lines).")
    }
}
