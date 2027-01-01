import Foundation

/// The importer and exporter share the editable range of each Markdown line.
/// The last argument distinguishes indented examples from fenced code.
@discardableResult
func forEachMarkdownLine(in source: NSString, _ visit: (NSRange, NSRange, Bool) -> Void) -> MarkdownFence? {
    var start = 0
    var fence: MarkdownFence?
    while start < source.length {
        var end = 0, contentsEnd = 0
        source.getLineStart(nil, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: start, length: 0))
        let line = NSRange(location: start, length: end - start)
        var first = start, indented = false
        if let boundary = MarkdownFence.delimiter(in: source, paragraph: line, closing: fence) {
            fence = fence == nil ? boundary : nil
            first = contentsEnd
        } else {
            let indent = source.substring(with: NSRange(location: start, length: min(4, contentsEnd - start)))
            indented = fence == nil && (indent == "    " || indent.hasPrefix("\t"))
            if fence != nil || indented { first = contentsEnd }
            while first < contentsEnd, let prefix = MarkdownBlockPrefix.read(
                in: source, paragraph: NSRange(location: first, length: contentsEnd - first)) {
                first = NSMaxRange(prefix.range)
            }
        }
        visit(line, NSRange(location: first, length: contentsEnd - first), indented)
        start = end
    }
    return fence
}

extension MarkdownFence {
    static func openAtEnd(of text: String) -> MarkdownFence? {
        guard text.contains("```") || text.contains("~~~") else { return nil }
        return forEachMarkdownLine(in: text as NSString) { _, _, _ in }
    }
}

extension Page {
    // Only our own explicitly escaped lines unescape unstyled text. In other
    // Markdown, indented code and handwritten backslashes stay literal.
    static let inlineMarker = "<!--inkrail-inline-->"

    // Read only the complete footer written by Inkrail. Keep malformed or
    // unfamiliar footer markup in the editable letter like any other HTML.
    private static let sealFooter = try! NSRegularExpression(pattern:
        #"(?:\r\n\r\n|\n\n|\A)(<p data-inkrail-seal="([a-z]+) ([a-z]+)"( data-inkrail-closed-fence)?(?: data-inkrail-emblem="([A-Za-z0-9+/=]+)")?>✦ ([^<>\r\n]+) ✦</p>)(?:\r?\n)?\z"#)
    private static let footerFence = try! NSRegularExpression(pattern: #"(?:\r\n\r\n|\n\n)(`{3,}|~{3,})\z"#)
    private static let photoFooter = try! NSRegularExpression(pattern:
        #"(?:\r\n\r\n|\n\n|\A)(<img data-inkrail-polaroid( data-inkrail-closed-fence)? src="data:image/jpeg;base64,([A-Za-z0-9+/=]+)" alt="([^"<>\r\n]*)">)(?:\r?\n)?\z"#)

    private static let sheetBreak = try! NSRegularExpression(pattern:
        #"(?:\r\n\r\n|\n\n)<hr data-inkrail-page-break( data-inkrail-closed-fence)?>(?:\r\n\r\n|\n\n)"#)

    /// Ignore markers inside fenced examples. Only undo an extra closing fence
    /// if the matching opening fence would otherwise remain open on this sheet.
    private static func bodyBeforeMarker(_ body: String, closesFence: Bool) -> String? {
        guard closesFence else { return MarkdownFence.openAtEnd(of: body) == nil ? body : nil }
        let encoded = body as NSString
        guard let closing = footerFence.firstMatch(in: body, range: NSRange(location: 0, length: encoded.length))
        else { return nil }
        let original = encoded.substring(to: closing.range.location)
        guard MarkdownFence.openAtEnd(of: original)?.marker == encoded.substring(with: closing.range(at: 1))
        else { return nil }
        return original
    }

    private static func splitSealFooter(_ markdown: String) -> (body: NSString, seal: LetterSeal?) {
        let source = markdown as NSString
        guard let match = sealFooter.firstMatch(in: markdown, range: NSRange(location: 0, length: source.length)),
              let shape = SealShape(rawValue: source.substring(with: match.range(at: 2))),
              let color = SealColor(rawValue: source.substring(with: match.range(at: 3))) else { return (source, nil) }
        let closesFence = match.range(at: 4).location != NSNotFound
        let image = match.range(at: 5)
        var emblemPNG: Data?
        if image.location != NSNotFound {
            guard image.length <= (LetterSeal.maximumEmblemBytes + 2) / 3 * 4 else { return (source, nil) }
            emblemPNG = Data(base64Encoded: source.substring(with: image))
        }
        let inscription = source.substring(with: match.range(at: 6))
            .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
        let seal = LetterSeal(text: inscription, shape: shape, color: color, emblemPNG: emblemPNG)
        guard seal.markdownFooter(closesFence: closesFence) == source.substring(with: match.range(at: 1)) else { return (source, nil) }
        guard let body = bodyBeforeMarker(source.substring(to: match.range.location), closesFence: closesFence)
        else { return (source, nil) }
        return (body as NSString, seal)
    }

    // Only consume complete Inkrail prints at the very end of a sheet.
    // Leave ordinary Markdown images and fenced examples untouched.
    private init(markdownSheet: String, photoLimit: Int) {
        var body = markdownSheet
        var photos: [Polaroid] = []
        while photos.count < photoLimit {
            let source = body as NSString
            guard let match = Self.photoFooter.firstMatch(in: body, range: NSRange(location: 0, length: source.length))
            else { break }
            let closesFence = match.range(at: 2).location != NSNotFound
            let image = match.range(at: 3)
            let caption = source.substring(with: match.range(at: 4))
                .replacingOccurrences(of: "&quot;", with: "\"")
                .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&amp;", with: "&")
            guard image.length <= (Polaroid.maximumBytes + 2) / 3 * 4,
                  let jpeg = Data(base64Encoded: source.substring(with: image)),
                  let photo = Polaroid(jpeg: jpeg, caption: caption),
                  photo.markdownPhoto(closesFence: closesFence) == source.substring(with: match.range(at: 1)),
                  let before = Self.bodyBeforeMarker(source.substring(to: match.range.location), closesFence: closesFence)
            else { break }
            photos.append(photo)
            body = before
        }
        let imported = Self.parseMarkdownBody(body as NSString)
        self.init(text: imported.text, formatting: imported.formatting)
        polaroids = photos.reversed()
    }

    /// Import the inline syntax Inkrail can edit. Other Markdown, including
    /// block markers, link destinations and fenced examples, stays in the text.
    public init(markdown: String) {
        let source = markdown as NSString
        var start = 0, remaining = Polaroid.maximumCount
        var parts: [Page] = []
        for match in Self.sheetBreak.matches(in: markdown, range: NSRange(location: 0, length: source.length)) {
            let before = source.substring(with: NSRange(start..<match.range.location))
            guard let body = Self.bodyBeforeMarker(before, closesFence: match.range(at: 1).location != NSNotFound)
            else { continue }
            let sheet = Page(markdownSheet: body, photoLimit: remaining)
            parts.append(sheet)
            remaining -= sheet.polaroids.count
            start = NSMaxRange(match.range)
        }
        let (last, seal) = Self.splitSealFooter(source.substring(from: start))
        self.init(markdownSheet: last as String, photoLimit: remaining)
        if !parts.isEmpty {
            parts.append(self)
            sheets = parts
        }
        self.seal = seal
    }

    static func parseMarkdownBody(_ source: NSString) -> (text: String, formatting: [TextFormatRun]) {
        var output = ""
        var formatting: [TextFormatRun] = []
        var outputLength = 0
        func append(_ range: NSRange, with emphasis: TextEmphasis = [], escaped: Bool = false) {
            guard range.length > 0 else { return }
            var piece = source.substring(with: range)
            if (escaped || !emphasis.isEmpty) && !emphasis.contains(.code) {
                piece = Self.unescapeStyledMarkdown(piece)
            }
            let length = piece.utf16.count
            if !emphasis.isEmpty {
                var start = outputLength
                if let last = formatting.last, last.emphasis == emphasis, last.location + last.length == start {
                    start = last.location
                    formatting.removeLast()
                }
                formatting.append(TextFormatRun(location: start, length: outputLength + length - start, emphasis: emphasis))
            }
            output += piece
            outputLength += length
        }

        forEachMarkdownLine(in: source) { line, inline, _ in
            if source.range(of: "<p data-inkrail-seal=", options: .anchored, range: line).location != NSNotFound ||
               source.range(of: "<img data-inkrail-polaroid", options: .anchored, range: line).location != NSNotFound {
                append(line)
                return
            }
            let escaped = source.range(of: Self.inlineMarker, options: .anchored, range: inline).location != NSNotFound
            let offset = escaped ? Self.inlineMarker.utf16.count : 0
            var boundaries: [(range: NSRange, style: TextEmphasis, delta: Int)] = []
            MarkdownShortcut.scan(in: source, range: (inline.location + offset)..<NSMaxRange(inline), importing: true) { span in
                var content = span.contentRange
                if span.emphasis == .code, content.length >= 2,
                   source.character(at: content.location) == 32, source.character(at: NSMaxRange(content) - 1) == 32,
                   source.rangeOfCharacter(from: Self.nonSpace, options: [], range: content).location != NSNotFound {
                    content.location += 1
                    content.length -= 2
                }
                let open = NSRange(location: span.range.location, length: content.location - span.range.location)
                let close = NSRange(location: NSMaxRange(content), length: NSMaxRange(span.range) - NSMaxRange(content))
                boundaries.append((open, span.emphasis, 1))
                boundaries.append((close, span.emphasis, -1))
            }
            append(NSRange(line.location..<inline.location))
            var cursor = inline.location + offset
            var emphasis: TextEmphasis = []
            var depth: [Int: Int] = [:]
            for boundary in boundaries.sorted(by: { $0.range.location < $1.range.location }) {
                append(NSRange(location: cursor, length: boundary.range.location - cursor), with: emphasis, escaped: escaped)
                for flag in Self.inlineFlags where boundary.style.contains(flag) {
                    depth[flag.rawValue, default: 0] += boundary.delta
                    if depth[flag.rawValue] == 0 { emphasis.remove(flag) } else { emphasis.insert(flag) }
                }
                cursor = NSMaxRange(boundary.range)
            }
            append(NSRange(location: cursor, length: NSMaxRange(line) - cursor), escaped: escaped)
        }
        return (output, formatting)
    }

    private static let inlineFlags: [TextEmphasis] = [.bold, .italic, .underline, .strikethrough, .code]
    private static let nonSpace = CharacterSet(charactersIn: " ").inverted

    private static func unescapeStyledMarkdown(_ source: String) -> String {
        guard source.contains("\\") || source.contains("&") else { return source }
        var result = ""
        var escaped = false
        for character in source {
            if escaped {
                if !character.isPunctuation && !character.isSymbol { result.append("\\") }
                result.append(character)
                escaped = false
            } else if character == "\\" { escaped = true }
            else { result.append(character) }
        }
        if escaped { result.append("\\") }
        return result.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&amp;", with: "&")
    }
}
