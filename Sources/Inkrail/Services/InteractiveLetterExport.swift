import CommonCrypto
import CryptoKit
import Foundation
import InkrailCore
import Security
import SwiftUI
import zlib

enum InteractiveLetterExport {
    // Keep the URL, limits and v1 packet layout in sync with the Pages reader (share.js).
    struct ReaderLetter: Sendable {
        static let address = "https://aaryanverma.github.io/inkrail/reader/"
        static let maxBytes = 16 * 1024 * 1024
        let fragment: String
        // Keep the selected wax alongside the packet for drawing the card.
        // A protected fragment cannot supply it without unlocking the letter.
        let seal: LetterSeal
        var link: String { Self.address + "#" + fragment }
        var file: String { "inkrail:" + fragment }
        var linkLength: Int { Self.address.utf8.count + 1 + fragment.utf8.count }
        var suggestFile: Bool { linkLength > 2_000 }
        var canCopy: Bool { linkLength <= 1_900_000 }
    }

    private static func resource(_ name: String, _ ext: String) throws -> URL {
        guard let url = InkrailResources.bundle.url(forResource: name, withExtension: ext) else {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: name + "." + ext])
        }
        return url
    }

    static func html(for page: Page, preferences: WritingPreferences, seal: LetterSeal,
                     effect: LetterEffect = .none, password: String? = nil,
                     fanPhotos: Bool = InteractiveLetterOptions.defaultFanPhotos) throws -> String {
        let template = try String(contentsOf: resource("InteractiveLetter", "html"), encoding: .utf8)
        let result = try render(template, for: page, preferences: preferences, seal: seal,
                                effect: effect, fanPhotos: fanPhotos)
        if let password { return try protectedHTML(result, password: password) }
        return result
    }

    private static func stationery(_ preferences: WritingPreferences, seal: LetterSeal) -> [String: Any] {
        [
            "seal": ["text": seal.text, "shape": seal.shape.rawValue, "color": seal.color.rawValue],
            "paper": preferences.paper.rawValue, "ribbon": preferences.ribbon.rawValue,
            "writingFont": preferences.writingFont.rawValue, "fontSize": preferences.fontSize,
            "wideMargins": preferences.wideMargins, "paperTexture": preferences.paperTexture.rawValue,
            "textureStrength": preferences.textureStrength, "paperEmbossing": preferences.paperEmbossing.rawValue,
            "embossingDepth": preferences.embossingDepth, "marginStyle": preferences.marginStyle.rawValue,
            "inkStrength": preferences.inkStrength
        ]
    }

    static func render(_ template: String, for page: Page, preferences: WritingPreferences, seal: LetterSeal,
                       effect: LetterEffect = .none, fanPhotos: Bool = InteractiveLetterOptions.defaultFanPhotos) throws -> String {
        let appearance = stationery(preferences, seal: seal)
        let json = try JSONSerialization.data(withJSONObject: appearance, options: [.sortedKeys])
        // A JSON script is a raw-text element: escaping '<' keeps a seal inscription inside it.
        let settings = String(decoding: json, as: UTF8.self).replacingOccurrences(of: "<", with: "\\u003c")
        // Both halves of the wax and the signature share a single embedded PNG, even without scripts.
        let emblem = seal.emblemPNG.map {
            #"url("data:image/png;base64,\#($0.base64EncodedString())")"#
        }
        let inscription = emblem == nil ? escaped(seal.text) : "Personal emblem"
        let mark = emblem == nil
            ? #"<span class="imprint"><span dir="auto">\#(inscription)</span></span>"#
            : #"<span class="emblem"></span>"#
        let wax = "letter-seal-\(seal.shape.rawValue)-\(seal.color.rawValue)"
        let writing = body(for: page)
        let embossing = preferences.paperEmbossing
        let opacity = embossing.opacity(at: preferences.embossingDepth)
        let makerMark: String
        if embossing == .makerMark && opacity > 0 {
            let png = try Data(contentsOf: resource("maker-mark", "png"))
            makerMark = #"url("data:image/png;base64,\#(png.base64EncodedString())")"#
        } else {
            makerMark = "none"
        }

        func effectHTML(_ name: String) throws -> String {
            try String(contentsOf: resource("LetterEffect-\(name)", "html"), encoding: .utf8)
        }
        let photoCount = page.polaroids.count
        let photoViewer = photoCount > 0 ? try effectHTML("photoViewer") : ""
        let photoFan = fanPhotos && photoCount >= 2 ? try effectHTML("photoFan") : ""
        let preview = effect == .none ? "" : try effectHTML(effect.rawValue)

        let replacements: [String: String] = [
            "__INKRAIL_EFFECT__": effect.rawValue,
            "__INKRAIL_PHOTO_VIEWER__": photoViewer,
            "__INKRAIL_PHOTO_FAN__": photoFan,
            "__INKRAIL_PREVIEW__": preview,
            "__INKRAIL_PAPER__": preferences.paper.rawValue,
            "__INKRAIL_RIBBON__": preferences.ribbon.rawValue,
            "__INKRAIL_FONT__": preferences.writingFont.rawValue,
            "__INKRAIL_FONT_CSS__": try fontCSS(for: preferences.writingFont, body: writing, inscription: emblem == nil),
            "__INKRAIL_SIZE__": String(preferences.fontSize),
            "__INKRAIL_WIDE__": String(preferences.wideMargins),
            "__INKRAIL_TEXTURE__": preferences.paperTexture.rawValue,
            "__INKRAIL_TEXTURE_STRENGTH__": String(preferences.textureStrength),
            "__INKRAIL_EMBOSS__": opacity > 0 ? embossing.rawValue : "none",
            "__INKRAIL_EMBOSS_OPACITY__": String(opacity),
            "__INKRAIL_EMBOSS_PATH__": opacity > 0 ? embossPath(for: embossing) : "",
            "__INKRAIL_MAKER_MARK__": makerMark,
            "__INKRAIL_MARGIN__": preferences.marginStyle.rawValue,
            "__INKRAIL_INK_STRENGTH__": String(preferences.inkStrength),
            "__INKRAIL_WAX_COLOR__": seal.color.rawValue,
            "__INKRAIL_WAX_SHAPE__": seal.shape.rawValue,
            "__INKRAIL_SEAL_SIZE__": sealLetterSize(for: seal.text),
            "__INKRAIL_PAYLOAD__": settings,
            "__INKRAIL_EMBLEM__": emblem ?? "none",
            "__INKRAIL_MARK__": mark,
            "__INKRAIL_INSCRIPTION__": inscription,
            "__INKRAIL_BODY__": writing,
            "__INKRAIL_WAX__": try Data(contentsOf: resource(wax, "png")).base64EncodedString(),
            "__INKRAIL_GRAIN__": try Data(contentsOf: resource("paper-grain", "webp")).base64EncodedString(),
            "__INKRAIL_OPENING__": try Data(contentsOf: resource("letter-opening", "mp3")).base64EncodedString()
        ]
        // Match only the original template. A writer can literally type any of the tokens.
        let template = template as NSString
        let tokens = try NSRegularExpression(pattern: "__INKRAIL_[A-Z_]+__")
        var result = "", offset = 0, found = Set<String>()
        for token in tokens.matches(in: template as String, range: NSRange(location: 0, length: template.length)) {
            let key = template.substring(with: token.range)
            guard let value = replacements[key] else { throw CocoaError(.fileReadCorruptFile) }
            result += template.substring(with: NSRange(location: offset, length: token.range.location - offset))
            result += value
            found.insert(key)
            offset = NSMaxRange(token.range)
        }
        guard found.count == replacements.count else { throw CocoaError(.fileReadCorruptFile) }
        result += template.substring(from: offset)
        return result
    }

    // Serialize the flat desk contour once. Only numeric coordinates and SVG
    // commands from the shape enter the template, never the writer's text.
    private static func embossPath(for style: PaperEmbossing) -> String {
        let path = EmbossingMotif(style: style).path(in: CGRect(x: 0, y: 0, width: 96, height: 96))
        func point(_ p: CGPoint) -> String { String(format: "%.3f %.3f", p.x, p.y) }
        var result = ""
        path.forEach { element in
            switch element {
            case .move(let p): result += "M\(point(p))"
            case .line(let p): result += "L\(point(p))"
            case .quadCurve(let p, let c): result += "Q\(point(c)) \(point(p))"
            case .curve(let p, let c1, let c2): result += "C\(point(c1)) \(point(c2)) \(point(p))"
            case .closeSubpath: result += "Z"
            }
        }
        return result
    }

    // Prefer the Mac face on the recipient's machine, then use the same
    // portable family as the Windows and Linux desks. Never copy a system font.
    private static func fontCSS(for font: WritingFont, body: String, inscription: Bool) throws -> String {
        let family: String, generic: String
        switch font {
        case .courier: family = "Courier Prime"; generic = "monospace"
        case .courierNew: family = "Cousine"; generic = "monospace"
        case .menlo: family = "IBM Plex Mono"; generic = "monospace"
        case .monaco: family = "Inconsolata"; generic = "monospace"
        case .georgia: family = "Gelasio"; generic = "serif"
        case .americanTypewriter, .typewriterLight, .typewriterCondensed:
            family = "Roboto Serif"; generic = "serif"
        case .caveat, .kalam, .laBelleAurore, .ooohBaby: family = font.label; generic = "cursive"
        }

        let base = family.replacingOccurrences(of: " ", with: "")
        func license(_ base: String) throws -> String {
            let notice = try String(contentsOf: resource(base + "-OFL", "txt"), encoding: .utf8)
                .replacingOccurrences(of: "*/", with: "* /").replacingOccurrences(of: "<", with: "&lt;")
            return "/* \(notice) */"
        }
        let alias = font.isHandwriting ? family : "Inkrail " + family
        var rules = [try license(base)]
        func embed(_ file: String, weight: String = "400", italic: Bool = false, stretch: String = "normal",
                   family: String? = nil) throws {
            let bytes = try Data(contentsOf: resource(file, "woff2")).base64EncodedString()
            let style = italic ? "italic" : "normal"
            rules.append("""
            @font-face{font-family:"\(family ?? alias)";font-weight:\(weight);font-style:\(style);font-stretch:\(stretch);src:url("data:font/woff2;base64,\(bytes)") format("woff2")}
            """)
        }

        // Tags come from the renderer. Literal author text has already been escaped.
        let italic = body.contains("<em>")
        let bold = body.contains("<strong>") || body.contains("<h")
        var stack = "\"\(alias)\",\(generic)"
        if let file = font.handwritingResource {
            try embed(file, weight: font == .caveat ? "400 700" : "400")
        } else {
            var local = font.label
            switch font {
            case .americanTypewriter, .typewriterLight, .typewriterCondensed:
                try embed(base, weight: "100 900", stretch: "50% 150%")
                if italic { try embed(base + "-Italic", weight: "100 900", italic: true, stretch: "50% 150%") }
                // Light and Condensed are styles, not portable family names.
                // Match their PostScript names even in browsers that ignore font-stretch for local fonts.
                local = "Inkrail Local Typewriter"
                let condensed = font == .typewriterCondensed
                let suffix = condensed ? "-Condensed" : (font == .typewriterLight ? "-Light" : "")
                let width = condensed ? "condensed" : "normal"
                let weight = font == .typewriterLight ? 300 : 400
                rules.append("""
                @font-face{font-family:"\(local)";font-weight:\(weight);font-stretch:\(width);src:local("AmericanTypewriter\(suffix)")}
                @font-face{font-family:"\(local)";font-weight:700;font-stretch:\(width);src:local("AmericanTypewriter-\(condensed ? "CondensedBold" : "Bold")")}
                :root{--weight:\(weight);--stretch:\(width)}
                """)
            case .georgia:
                try embed(base, weight: "400 700")
                if italic { try embed(base + "-Italic", weight: "400 700", italic: true) }
            case .monaco:
                try embed(base, weight: "200 900")
            default:
                try embed(base + "-Regular")
                if bold { try embed(base + "-Bold", weight: "700") }
                if italic { try embed(base + "-Italic", italic: true) }
                if bold && italic { try embed(base + "-BoldItalic", weight: "700", italic: true) }
            }
            stack = "\"\(local)\"," + stack
        }
        if font != .caveat, body.contains("<figcaption") {
            rules.append(try license("Caveat"))
            try embed("Caveat", weight: "400 700", family: "Caveat")
        }
        if inscription {
            rules.append(try license("CinzelDecorative"))
            try embed("CinzelDecorative-Bold", weight: "700", family: "Inkrail Cinzel Decorative")
        }
        rules.append(":root{--font:\(stack)}")
        return rules.joined(separator: "\n")
    }

    // Script-free letter previews use the same initial sizes as letter-template.js.
    private static func sealLetterSize(for inscription: String) -> String {
        switch inscription.unicodeScalars.count {
        case ...2: return "0.22"
        case 3: return "0.16"
        case 4...6: return "0.106"
        case 7...10: return "0.09"
        case 11...15: return "0.074"
        case 16...20: return "0.059"
        default: return "0.049"
        }
    }

    private static func encrypt(_ data: Data, password: String) throws -> (salt: Data, iv: Data, ciphertext: Data) {
        guard !password.isEmpty else {
            throw CocoaError(.fileWriteUnknown, userInfo: [
                NSLocalizedDescriptionKey: "Enter a password to protect this letter."
            ])
        }
        var salt = [UInt8](repeating: 0, count: 16)
        let randomStatus = SecRandomCopyBytes(kSecRandomDefault, salt.count, &salt)
        guard randomStatus == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(randomStatus)) }
        var key = Data(count: 32)
        defer { key.resetBytes(in: 0..<key.count) }
        let status = password.withCString { bytes in
            key.withUnsafeMutableBytes { (output: UnsafeMutableRawBufferPointer) in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), bytes, password.utf8.count,
                                     salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                                     600_000, output.bindMemory(to: UInt8.self).baseAddress, output.count)
            }
        }
        guard status == kCCSuccess else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "The letter could not be encrypted."])
        }
        // CryptoKit generates a fresh 96-bit nonce. Web Crypto expects the tag after the ciphertext.
        let box = try AES.GCM.seal(data, using: SymmetricKey(data: key))
        return (Data(salt), Data(box.nonce), box.ciphertext + box.tag)
    }

    private static func protectedHTML(_ letter: String, password: String) throws -> String {
        let wrapper = try String(contentsOf: resource("ProtectedInteractiveLetter", "html"), encoding: .utf8)
        let slot = "__INKRAIL_ENCRYPTED__"
        guard let range = wrapper.range(of: slot), wrapper.range(of: slot, options: .backwards) == range else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let box = try encrypt(Data(letter.utf8), password: password)
        let package: [String: Any] = [
            "version": 1, "salt": box.salt.base64EncodedString(), "iv": box.iv.base64EncodedString(),
            "ciphertext": box.ciphertext.base64EncodedString()
        ]
        let json = try JSONSerialization.data(withJSONObject: package, options: [.withoutEscapingSlashes])
        return wrapper.replacingCharacters(in: range, with: String(decoding: json, as: UTF8.self))
    }

    // Share only the filled-in slots. The Pages reader supplies its own trusted
    // template, scripts, fonts, sound and artwork. Never encode the library Page.
    static func readerLetter(for page: Page, preferences: WritingPreferences, seal: LetterSeal,
                             options: InteractiveLetterOptions) throws -> ReaderLetter {
        var payload: [String: Any] = [
            "settings": stationery(preferences, seal: seal), "body": body(for: page),
            "effect": options.effect.rawValue, "fanPhotos": options.fanPhotos && page.polaroids.count > 1,
            "mac": true
        ]
        if let emblem = seal.emblemPNG { payload["emblemPNG"] = emblem.base64EncodedString() }
        let json = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys, .withoutEscapingSlashes])
        guard json.count <= ReaderLetter.maxBytes else {
            throw CocoaError(.fileWriteUnknown, userInfo: [
                NSLocalizedDescriptionKey: "This letter is too large for the reader. Export it as interactive HTML instead."
            ])
        }
        let compact = try gzip(json)
        let bytes: Data, version: String
        if let password = options.password {
            let box = try encrypt(compact, password: password)
            bytes = box.salt + box.iv + box.ciphertext
            version = "p1."
        } else {
            bytes = compact
            version = "v1."
        }
        let base64 = bytes.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return ReaderLetter(fragment: version + base64, seal: seal)
    }

    private static func gzip(_ data: Data) throws -> Data {
        // MAX_WBITS + 16 requests the gzip wrapper used by DecompressionStream.
        var stream = z_stream()
        guard deflateInit2_(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, MAX_WBITS + 16, 8,
                           Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw CocoaError(.fileWriteUnknown)
        }
        defer { deflateEnd(&stream) }
        var bytes = Data(count: Int(deflateBound(&stream, uLong(data.count))))
        let status = data.withUnsafeBytes { input in
            bytes.withUnsafeMutableBytes { output in
                stream.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: Bytef.self).baseAddress)
                stream.avail_in = uInt(input.count)
                stream.next_out = output.bindMemory(to: Bytef.self).baseAddress
                stream.avail_out = uInt(output.count)
                return deflate(&stream, Z_FINISH)
            }
        }
        guard status == Z_STREAM_END else { throw CocoaError(.fileWriteUnknown) }
        bytes.count = Int(stream.total_out)
        return bytes
    }

    static func body(for page: Page) -> String {
        // The template opens the first sheet and places one signature on the last.
        // Render each sheet separately so a Markdown fence never crosses a page break.
        page.sheets.enumerated().map { index, sheet in
            let next = index == 0 ? "" : #"</section><section class="sheet" aria-label="Page \#(index + 1)">"#
            return """
            \(next)
            <span class="margin left" aria-hidden="true"></span><span class="margin right" aria-hidden="true"></span><span class="emboss" aria-hidden="true"><span></span></span>
            <div class="writing">\(writing(for: sheet))</div>\(polaroids(sheet.polaroids))
            """
        }.joined(separator: "\n")
    }

    private static func polaroids(_ photos: [Polaroid]) -> String {
        guard !photos.isEmpty else { return "" }
        let prints = photos.map { photo in
            let caption = photo.caption.isEmpty ? "" : #"<figcaption dir="auto">\#(escaped(photo.caption))</figcaption>"#
            return #"<figure><img alt="Polaroid" src="data:image/jpeg;base64,\#(photo.jpeg.base64EncodedString())">\#(caption)</figure>"#
        }
        return #"<div class="polaroids">\#(prints.joined())</div>"#
    }

    private static func writing(for page: Page) -> String {
        let source = page.text as NSString
        let runs = page.formatting
        var runIndex = 0, start = 0
        var output = "", fence: MarkdownFence?
        // Keep UTF-16 offsets from the editor, including when a styled run crosses lines.
        func inline(_ visible: NSRange) -> String {
            var result = "", offset = visible.location
            let end = NSMaxRange(visible)
            while runIndex < runs.count {
                let run = runs[runIndex]
                guard run.location < end else { break }
                let span = NSRange(location: run.location, length: run.length)
                let intersection = NSIntersectionRange(visible, span)
                if intersection.length > 0 {
                    result += escaped(source.substring(with: NSRange(location: offset, length: intersection.location - offset)))
                    var styled = escaped(source.substring(with: intersection))
                    for (mark, tag) in inlineTags.reversed() where run.emphasis.contains(mark) {
                        styled = "<\(tag)>" + styled + "</\(tag)>"
                    }
                    result += styled
                    offset = NSMaxRange(intersection)
                }
                guard NSMaxRange(span) <= end else { break }
                runIndex += 1
            }
            return result + escaped(source.substring(with: NSRange(location: offset, length: end - offset)))
        }
        while start < source.length {
            var end = 0, contentEnd = 0
            source.getLineStart(nil, end: &end, contentsEnd: &contentEnd, for: NSRange(location: start, length: 0))
            let line = NSRange(location: start, length: contentEnd - start)
            let boundary = MarkdownFence.delimiter(in: source, paragraph: line, closing: fence)
            let indented = source.range(of: "    ", options: .anchored, range: line).location != NSNotFound
                || source.range(of: "\t", options: .anchored, range: line).location != NSNotFound
            var tag = "p", attributes = "", visible = line
            if fence != nil || boundary != nil || indented {
                attributes = " class=\"literal-line\""
            } else if let prefix = MarkdownBlockPrefix.read(in: source, paragraph: line) {
                let after = NSMaxRange(prefix.range)
                let content = NSRange(location: after, length: contentEnd - after)
                if source.rangeOfCharacter(from: .whitespacesAndNewlines.inverted, options: [], range: content).location != NSNotFound {
                    switch prefix.kind {
                    case .heading(let level): tag = "h\(level)"; visible = content
                    case .quote: tag = "blockquote"
                    case .list: attributes = " class=\"list-line\""
                    }
                }
            }
            output += "<\(tag)\(attributes) dir=\"auto\">"
            output += visible.length == 0 ? "<br>" : inline(visible)
            output += "</\(tag)>\n"
            if let boundary { fence = fence == nil ? boundary : nil }
            start = end
            if start == source.length && end != contentEnd { output += "<p dir=\"auto\"><br></p>\n" }
        }
        return output
    }

    private static let inlineTags: [(TextEmphasis, String)] = [
        (.bold, "strong"), (.italic, "em"), (.underline, "u"), (.strikethrough, "del"), (.code, "code")
    ]

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
