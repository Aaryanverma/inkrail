import AppKit
import UniformTypeIdentifiers
import InkrailCore

@MainActor
enum LetterExport {
    static func saveText(_ page: Page, markdown: Bool) throws {
        let type = markdown ? (UTType(filenameExtension: "md") ?? .plainText) : .plainText
        guard let url = destination(filename: page.exportName + (markdown ? ".md" : ".txt"), type: type) else { return }
        let content = markdown ? page.markdownText : page.plainText
        try content.write(to: url, atomically: true, encoding: .utf8)
    }

    static func saveRTF(_ page: Page, preferences: WritingPreferences) throws {
        guard let url = destination(filename: page.exportName + ".rtf", type: .rtf) else { return }
        try rtfData(for: page, preferences: preferences).write(to: url, options: .atomic)
    }

    static func rtfData(for page: Page, preferences: WritingPreferences) throws -> Data {
        let editor = InkTextView(frame: .zero)
        let body = NSMutableAttributedString()
        // AppKit writes each form feed as an RTF \page control. Style the
        // sheets independently so headings and code fences reset at each break.
        let pageBreak = NSAttributedString(string: Page.sheetSeparator)
        for (index, sheet) in page.sheets.enumerated() {
            if index > 0 { body.append(pageBreak) }
            prepareText(in: editor, page: sheet, preferences: preferences, textOnly: true)
            body.append(editor.attributedString())
        }
        return try body.data(from: NSRange(location: 0, length: body.length),
                             documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    }

    // Style a detached copy so both exports use the editor's emphasis, paragraph
    // styles and code-fence rules without changing the original UTF-16 ranges.
    static func prepareText(in editor: InkTextView, page: Page, preferences: WritingPreferences, textOnly: Bool) {
        var style = preferences
        style.nightMode = false // Night contrast belongs only to the live desk.
        if textOnly { style.wornInk = false }
        editor.isRichText = true
        editor.string = page.text
        editor.applyWritingStyle(style, runs: page.formatting, restoreTypingFromText: true)
        guard textOnly, let storage = editor.textStorage else { return }
        let all = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        storage.addAttribute(.foregroundColor, value: NSColor.black, range: all)
        // RTF readers may ignore alpha, so give inline code an opaque light gray.
        storage.enumerateAttribute(.backgroundColor, in: all) { color, range, _ in
            if color != nil {
                storage.addAttribute(.backgroundColor, value: NSColor(white: 0.91, alpha: 1), range: range)
            }
        }
        // The editor hides heading prefixes with null glyphs. RTF stores characters.
        storage.enumerateAttribute(headingMarkerKey, in: all, options: .reverse) { marker, range, _ in
            if marker != nil { storage.deleteCharacters(in: range) }
        }
        storage.endEditing()
    }

    static func savePDF(_ page: Page, preferences: WritingPreferences, paperSize: CGSize, textOnly: Bool) throws {
        let suffix = textOnly ? " (Text Only).pdf" : ".pdf"
        guard let url = destination(filename: page.exportName + suffix, type: .pdf) else { return }
        let data = try LetterPDFExport.data(for: page, preferences: preferences, paperSize: paperSize, textOnly: textOnly)
        try data.write(to: url, options: .atomic)
    }

    static func saveInteractive(_ page: Page, preferences: WritingPreferences, seal: LetterSeal,
                                options: InteractiveLetterOptions) async throws {
        guard let url = destination(filename: "A letter for you.html", type: .html) else { return }
        try await Task.detached(priority: .userInitiated) {
            let html = try InteractiveLetterExport.html(for: page, preferences: preferences, seal: seal,
                                                        effect: options.effect, password: options.password,
                                                        fanPhotos: options.fanPhotos)
            try html.write(to: url, atomically: true, encoding: .utf8)
        }.value
    }

    private static func destination(filename: String, type: UTType) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = filename
        panel.title = "Keep a copy of your letter"
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }
}

@MainActor
extension AppModel {
    var canSealSelectedPage: Bool {
        selectedPage?.canApplySeal == true && !showStudio && !showLibrary
            && sealEditorPage == nil && interactiveExportPage == nil && polaroidEditorPage == nil
    }

    func exportInteractiveLetter() {
        editor?.commitComposition()
        guard canSealSelectedPage, let page = selectedPage else { return }
        interactiveExportPage = page
    }

    func saveInteractiveLetter(_ page: Page, seal: LetterSeal, options: InteractiveLetterOptions) {
        let appearance = preferences
        beginExport()
        Task {
            do {
                try await LetterExport.saveInteractive(page, preferences: appearance, seal: seal, options: options)
                finishExport(succeeded: true)
            } catch {
                finishExport(succeeded: false)
                errorMessage = error.localizedDescription
            }
            focusEditor()
        }
    }
}
