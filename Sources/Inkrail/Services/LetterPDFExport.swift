#if os(iOS)
import UIKit
#else
import AppKit
#endif
import SwiftUI
import InkrailCore

@MainActor
enum LetterPDFExport {
    private struct Fragment {
        let glyphs: NSRange
        let textTop: CGFloat
        var artwork: [(image: CGImage, bottom: CGFloat, size: CGSize)] = []
    }

    static func data(for page: Page, preferences: WritingPreferences, paperSize: CGSize,
                     textOnly: Bool = false) throws -> Data {
        let width = paperSize.width
        let writingWidth = width - 2 * preferences.writingMargin
        guard writingWidth > 0, width.isFinite, paperSize.height.isFinite, paperSize.height > 0 else {
            throw CocoaError(.fileWriteUnknown)
        }
        let height = max(paperSize.height, ceil(width * 11 / 8.5))
        var media = CGRect(x: 0, y: 0, width: width, height: height)
        let top = PaperFeedLayout.topInset(viewportHeight: height, lineHeight: preferences.fontSize, position: .top)
        let bottom: CGFloat = 28

        // Use daylight for both the paper artwork and the ink.
        var flat = preferences
        flat.paperMotion = .sheet
        flat.nightMode = false

        // A detached TextKit stack keeps the live caret, composition and scroll position intact.
        // Reuse it at the desk's exact writing width for each manually added sheet.
        let storage = NSTextStorage()
        let layout = InkLayoutManager()
        layout.outlinesInkSpread = true
        layout.delegate = layout
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: CGSize(width: writingWidth, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = false
        container.heightTracksTextView = false
        layout.addTextContainer(container)
        let editor = InkTextView(frame: CGRect(x: 0, y: 0, width: writingWidth, height: height), textContainer: container)
        editor.textContainerInset = .zero
        let firstPaper = textOnly ? nil : try paper(flat, size: media.size)
        var continuationPaper: CGImage?

        let bytes = NSMutableData()
        guard let consumer = CGDataConsumer(data: bytes),
              let pdf = CGContext(consumer: consumer, mediaBox: &media, nil) else { throw CocoaError(.fileWriteUnknown) }
        for sheet in page.sheets {
            LetterExport.prepareText(in: editor, page: sheet, preferences: flat, textOnly: textOnly)
            markDevanagariWords(in: storage)
            layout.ensureLayout(for: container)
            let seal = try (textOnly ? nil : sheet.seal).map {
                try image(of: LetterSealMark(seal: $0))
            }
            let fragments = try paginate(layout, in: container, writingHeight: height - top - bottom,
                                         photos: textOnly ? [] : sheet.polaroids, seal: seal)
            // Each new sheet starts on fresh stationery. Only automatic overflow uses plain margins.
            if fragments.count > 1, !textOnly, continuationPaper == nil {
                var continuation = flat
                continuation.paperEmbossing = .none
                continuation.marginStyle = .none
                continuationPaper = continuation == flat ? firstPaper : try paper(continuation, size: media.size)
            }
            for (part, fragment) in fragments.enumerated() {
                autoreleasepool {
                    pdf.beginPDFPage(nil)
                    if let stock = part == 0 ? firstPaper : continuationPaper {
                        pdf.draw(stock, in: media)
                    }
                    let origin = CGPoint(x: flat.writingMargin, y: top - fragment.textTop)
                    drawText(fragment.glyphs, layout: layout, at: origin, in: pdf, height: height)
                    for (image, bottom, size) in fragment.artwork {
                        pdf.draw(image, in: CGRect(x: (width - size.width) / 2, y: height - origin.y - bottom,
                                                   width: size.width, height: size.height))
                    }
                    pdf.endPDFPage()
                }
            }
        }
        withExtendedLifetime(editor) { pdf.closePDF() }
        return bytes as Data
    }

    // Preserve the original spelling alongside each shaped word in the
    // detached PDF layout. Quartz can map conjuncts to private-use characters
    // or omit them entirely, and vowel signs can precede their consonants.
    private static func markDevanagariWords(in storage: NSTextStorage) {
        let source = storage.string
        let marks = CharacterSet(charactersIn: "\u{093A}"..."\u{094F}")
        guard source.rangeOfCharacter(from: marks) != nil,
              let words = try? NSRegularExpression(pattern: #"[\u0900-\u097F]+"#) else { return }
        storage.beginEditing()
        for word in words.matches(in: source, range: NSRange(location: 0, length: storage.length))
        where storage.mutableString.rangeOfCharacter(from: marks, range: word.range).location != NSNotFound {
            storage.addAttribute(InkLayoutManager.pdfWord, value: NSValue(range: word.range), range: word.range)
        }
        storage.endEditing()
    }

    private static func drawText(_ glyphs: NSRange, layout: InkLayoutManager, at origin: CGPoint,
                                 in pdf: CGContext, height: CGFloat) {
        pdf.saveGState()
        pdf.translateBy(x: 0, y: height)
        pdf.scaleBy(x: 1, y: -1)
        #if os(iOS)
        UIGraphicsPushContext(pdf)
        defer { UIGraphicsPopContext() }
        #else
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: pdf, flipped: true)
        #endif
        layout.drawBackground(forGlyphRange: glyphs, at: origin)
        layout.drawGlyphs(forGlyphRange: glyphs, at: origin)
        #if os(macOS)
        NSGraphicsContext.restoreGraphicsState()
        #endif
        pdf.restoreGState()
    }

    private static func paginate(_ layout: InkLayoutManager, in container: NSTextContainer, writingHeight: CGFloat,
                                 photos: [Polaroid], seal: CGImage?) throws -> [Fragment] {
        let all = NSRange(location: 0, length: layout.numberOfGlyphs)
        var cursor = layout.usedRect(for: container).maxY
        if layout.extraLineFragmentTextContainer === container {
            cursor = max(cursor, layout.extraLineFragmentRect.maxY)
        }
        let sealHeight = seal == nil ? 0 : CaretPosition.sealSpacing + CaretPosition.sealSize.height
        let sealBottom = seal != nil && photos.isEmpty ? cursor + sealHeight : nil
        var fragments: [Fragment] = []
        var start = 0
        var top: CGFloat = 0
        layout.enumerateLineFragments(forGlyphRange: all) { line, _, _, glyphs, _ in
            // Keep the last line and its seal together, including the space
            // occupied by a trailing Return. Every glyph belongs to exactly one page.
            let bottom = NSMaxRange(glyphs) == all.length ? (sealBottom ?? line.maxY) : line.maxY
            if bottom - top > writingHeight, glyphs.location > start {
                fragments.append(Fragment(glyphs: NSRange(start..<glyphs.location), textTop: top))
                start = glyphs.location
                top = line.minY
            }
        }
        var fragment = Fragment(glyphs: NSRange(start..<all.length), textTop: top)
        // Rows stay intact across automatic page breaks. With photos, the wax
        // travels with the last row instead of the final line of writing.
        if !photos.isEmpty {
            let size = PolaroidRow.size
            let scale = min(1, container.size.width / size.width, (writingHeight - sealHeight) / size.height)
            guard scale > 0 else { throw CocoaError(.fileWriteUnknown) }
            let row = CGSize(width: size.width * scale, height: size.height * scale)
            if all.length == 0 { cursor = 0 }
            for first in stride(from: 0, to: photos.count, by: 2) {
                let end = min(first + 2, photos.count)
                let reserve = end == photos.count ? sealHeight : 0
                if cursor + row.height + reserve - fragment.textTop > writingHeight,
                   fragment.glyphs.length > 0 || !fragment.artwork.isEmpty {
                    fragments.append(fragment)
                    fragment = Fragment(glyphs: NSRange(), textTop: cursor)
                }
                let prints = PolaroidRow(photos: Array(photos[first..<end]))
                cursor += row.height
                fragment.artwork.append((try image(of: prints, scale: 3), cursor, row))
            }
        }
        if let seal { fragment.artwork.append((seal, cursor + sealHeight, CaretPosition.sealSize)) }
        fragments.append(fragment)
        return fragments
    }

    private static func paper(_ preferences: WritingPreferences, size: CGSize) throws -> CGImage {
        let stationery = PaperStock(preferences: preferences)
            .frame(width: size.width, height: size.height)
            .clipped()
        return try image(of: stationery)
    }

    // Reuse stationery across sheets and render photo rows separately. Even
    // a long letter never requires a letter-sized bitmap.
    private static func image<V: View>(of view: V, scale: CGFloat = 2) throws -> CGImage {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .light))
        renderer.scale = scale
        guard let image = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
        return image
    }
}
