import Foundation

extension LetterSeal {
    func markdownFooter(closesFence: Bool) -> String {
        let inscription = text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
        let fenceAttribute = closesFence ? " data-inkrail-closed-fence" : ""
        let emblem = emblemPNG.map { " data-inkrail-emblem=\"\($0.base64EncodedString())\"" } ?? ""
        return "<p data-inkrail-seal=\"\(shape.rawValue) \(color.rawValue)\"\(fenceAttribute)\(emblem)>✦ \(inscription) ✦</p>"
    }
}

extension Polaroid {
    func markdownPhoto(closesFence: Bool) -> String {
        let alt = caption.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
        let attribute = closesFence ? " data-inkrail-closed-fence" : ""
        return "<img data-inkrail-polaroid\(attribute) src=\"data:image/jpeg;base64,\(jpeg.base64EncodedString())\" alt=\"\(alt)\">"
    }
}

extension Page {
    // Only nonempty headings hide their prefix. Literal examples in fenced
    // blocks, lists and quotes keep their visible markers. Fences reset per sheet.
    private var countedText: String {
        guard text.contains("#") else { return text }
        return text.components(separatedBy: Self.sheetSeparator).map { sheet in
            let source = sheet as NSString
            var start = 0, cursor = 0, result = ""
            var fence: MarkdownFence?
            while start < source.length {
                let line = source.paragraphRange(for: NSRange(location: start, length: 0))
                if let marker = MarkdownFence.delimiter(in: source, paragraph: line, closing: fence) {
                    fence = fence == nil ? marker : nil
                } else if fence == nil, let prefix = MarkdownBlockPrefix.read(in: source, paragraph: line),
                          case .heading = prefix.kind,
                          source.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted, options: [],
                              range: NSRange(NSMaxRange(prefix.range)..<NSMaxRange(line))).location != NSNotFound {
                    result += source.substring(with: NSRange(cursor..<start))
                    cursor = NSMaxRange(prefix.range)
                }
                start = NSMaxRange(line)
            }
            return result + source.substring(from: cursor)
        }.joined(separator: Self.sheetSeparator)
    }

    public var wordCount: Int { countedText.split(whereSeparator: \.isWhitespace).count }
    public var characterCount: Int { countedText.count - (sheetCount - 1) }

    public init(plainText: String) {
        // A Windows editor can convert both sides of the exported break to CRLF.
        // Preserve the original line endings everywhere else in the letter.
        self.init(text: plainText.replacingOccurrences(of: #"\r\n\f\r\n|\n\f\n|\r\f\r"#,
                                                      with: Self.sheetSeparator, options: .regularExpression))
    }

    public var plainText: String {
        let body = text.replacingOccurrences(of: Self.sheetSeparator, with: "\n\u{000C}\n")
        guard let seal else { return body }
        return body + (body.isEmpty ? "" : "\n\n") + "✦ \(seal.text) ✦"
    }

    public var markdownText: String {
        let parts = sheets
        var output = ""
        for (index, sheet) in parts.enumerated() {
            let body = sheet.markdownBody
            output += body
            let last = index == parts.count - 1
            guard !last || seal != nil || !sheet.polaroids.isEmpty else { break }
            var fence = MarkdownFence.openAtEnd(of: body)
            if let fence { output += "\n\n" + fence.marker }
            var separator = body.isEmpty ? "" : "\n\n"
            for photo in sheet.polaroids {
                output += separator + photo.markdownPhoto(closesFence: fence != nil)
                fence = nil
                separator = "\n\n"
            }
            if last {
                if let seal { output += separator + seal.markdownFooter(closesFence: fence != nil) }
            } else {
                let closed = fence == nil ? "" : " data-inkrail-closed-fence"
                output += "\n\n<hr data-inkrail-page-break\(closed)>\n\n"
            }
        }
        return output
    }

    // Possible inline delimiters, including the start of the Inkrail marker.
    private static let inlineDelimiters = CharacterSet(charactersIn: "*_~`<")

    /// Keep handwritten Markdown as source unless importing it would consume
    /// literal text or hide explicit styling.
    private var markdownBody: String {
        let runs = formatting
        let source = text as NSString
        guard !runs.isEmpty || source.rangeOfCharacter(from: Self.inlineDelimiters).location != NSNotFound
        else { return text }
        var output = ""
        var index = 0
        forEachMarkdownLine(in: source) { line, editable, indented in
            // Preserve explicit styling on an indented signature, but keep
            // imported code examples (including fenced lines) untouched.
            let end = NSMaxRange(editable)
            let styledIndent = indented && index < runs.count && runs[index].location < end
            let inline = styledIndent ? NSRange(line.location..<end) : editable
            let escaped = styledIndent || Self.needsInlineEscaping(source, in: inline, runs: runs[index...])
            var cursor = inline.location
            output += source.substring(with: NSRange(line.location..<cursor))
            if escaped { output += Self.inlineMarker }
            func plain(until limit: Int) -> String {
                let span = NSRange(cursor..<limit)
                return escaped ? Self.markdownSpan(source, range: span, emphasis: []) : source.substring(with: span)
            }
            while index < runs.count {
                let run = runs[index]
                let range = NSRange(location: run.location, length: run.length)
                guard range.location < NSMaxRange(line) else { break }
                let visible = NSIntersectionRange(range, inline)
                if visible.length > 0 {
                    output += plain(until: visible.location)
                    output += Self.markdownSpan(source, range: visible, emphasis: run.emphasis)
                    cursor = NSMaxRange(visible)
                }
                if NSMaxRange(range) > NSMaxRange(line) { break }
                index += 1
            }
            output += plain(until: NSMaxRange(line))
        }
        return output
    }

    private static func needsInlineEscaping(_ source: NSString, in inline: NSRange,
                                            runs: ArraySlice<TextFormatRun>) -> Bool {
        guard inline.length > 0 else { return false }
        if source.range(of: inlineMarker, options: .anchored, range: inline).location != NSNotFound { return true }
        let end = NSMaxRange(inline)
        // An odd backslash in the plain text would escape the generated opening tag.
        if let first = runs.first, first.location < end,
           source.range(of: "\\", options: .literal, range: inline).location != NSNotFound {
            var plainStart = inline.location
            for run in runs {
                if run.location >= end { break }
                if MarkdownShortcut.escaped(in: source, at: run.location, since: plainStart) { return true }
                plainStart = run.location + run.length
            }
        }
        guard source.rangeOfCharacter(from: inlineDelimiters, options: [], range: inline).location != NSNotFound
        else { return false }
        var matched = false
        var index = runs.startIndex
        let unclosed = MarkdownShortcut.scan(in: source, range: inline.location..<end, importing: true) { span in
            guard !matched else { return }
            // The scanner emits spans in closing order. Only a run covering
            // both delimiters already protects the entire span in markdownSpan.
            while index < runs.endIndex, runs[index].location + runs[index].length < NSMaxRange(span.range) {
                index += 1
            }
            matched = index == runs.endIndex || runs[index].location > span.range.location
        }
        guard !matched, let unclosed else { return matched }
        // A stray backtick could pair with a generated code delimiter, and
        // an unfinished tag could swallow a generated opening marker.
        return runs.prefix(while: { $0.location < end }).contains { $0.location > unclosed }
    }

    private static func markdownSpan(_ source: NSString, range: NSRange, emphasis: TextEmphasis) -> String {
        let line = source.substring(with: range)
        guard let first = line.firstIndex(where: { !$0.isWhitespace }),
              let last = line.lastIndex(where: { !$0.isWhitespace }) else { return line }
        func isBoundary(_ index: Int) -> Bool {
            guard index >= 0, index < source.length else { return true }
            let range = source.rangeOfComposedCharacterSequence(at: index)
            guard let adjacent = source.substring(with: range).first else { return true }
            return adjacent.isWhitespace || ".,;:!?()".contains(adjacent)
        }
        let tags: [(TextEmphasis, String)] = [(.bold, "strong"), (.italic, "em"),
                                              (.underline, "u"), (.strikethrough, "del")]
        let names = tags.compactMap { emphasis.contains($0.0) ? $0.1 : nil }
        var marker: String?
        if isBoundary(range.location - 1), isBoundary(NSMaxRange(range)) {
            switch emphasis {
            case .bold: marker = "**"
            case .italic: marker = "*"
            case .strikethrough: marker = "~~"
            default: break
            }
        }
        var output = String(line[..<first]) + (marker ?? names.map { "<\($0)>" }.joined())
        let content = line[first...last]
        if emphasis.contains(.code) {
            let ticks = content.split(whereSeparator: { $0 != "`" }).map(\.count).max() ?? 0
            let fence = String(repeating: "`", count: ticks + 1)
            let space = content.first == "`" || content.last == "`" ? " " : ""
            output += fence + space + content + space + fence
        } else {
            for scalar in content.unicodeScalars {
                switch scalar {
                case "&": output += "&amp;"
                case "<": output += "&lt;"
                case ">": output += "&gt;"
                case "\\", "`", "*", "_", "[", "]", "~", "|":
                    output += "\\"
                    output.unicodeScalars.append(scalar)
                default: output.unicodeScalars.append(scalar)
                }
            }
        }
        output += marker ?? names.reversed().map { "</\($0)>" }.joined()
        output += line[line.index(after: last)...]
        return output
    }
}
