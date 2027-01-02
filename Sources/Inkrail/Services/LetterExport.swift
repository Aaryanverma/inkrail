#if os(iOS)
import UIKit
#else
import AppKit
#endif
import UniformTypeIdentifiers
import InkrailCore

@MainActor
enum LetterExport {
    #if os(macOS)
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

    #endif

    static func rtfData(for page: Page, preferences: WritingPreferences) throws -> Data {
        let editor = InkTextView(frame: .zero)
        let body = NSMutableAttributedString()
        // AppKit writes each form feed as an RTF \page control. Style the
        // sheets independently so headings and code fences reset at each break.
        let pageBreak = NSAttributedString(string: Page.sheetSeparator)
        for (index, sheet) in page.sheets.enumerated() {
            if index > 0 { body.append(pageBreak) }
            prepareText(in: editor, page: sheet, preferences: preferences, textOnly: true)
            body.append(editor.letterStorage ?? NSAttributedString(string: ""))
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
        #if os(iOS)
        editor.text = page.text
        #else
        editor.isRichText = true
        editor.string = page.text
        #endif
        editor.applyWritingStyle(style, runs: page.formatting, restoreTypingFromText: true)
        guard textOnly, let storage = editor.letterStorage else { return }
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

    #if os(macOS)
    static func savePDF(_ page: Page, preferences: WritingPreferences, paperSize: CGSize, textOnly: Bool) throws {
        let suffix = textOnly ? " (Text Only).pdf" : ".pdf"
        guard let url = destination(filename: page.exportName + suffix, type: .pdf) else { return }
        let data = try LetterPDFExport.data(for: page, preferences: preferences, paperSize: paperSize, textOnly: textOnly)
        try data.write(to: url, options: .atomic)
    }

    static func saveInteractive(_ page: Page, preferences: WritingPreferences, seal: LetterSeal,
                                options: InteractiveLetterOptions) async throws {
        if options.destination != .html {
            let letter = try await Task.detached(priority: .userInitiated) {
                try InteractiveLetterExport.readerLetter(for: page, preferences: preferences, seal: seal, options: options)
            }.value
            if options.destination == .qrCard {
                let card = try await LetterQRCard(letter)
                guard try LetterQRPreview.confirm(card, protected: options.password != nil),
                      let url = destination(filename: "A letter for you.png", type: .png) else { return }
                try card.png.write(to: url, options: .atomic)
            } else {
                try share(letter, protected: options.password != nil)
            }
            return
        }
        guard let url = destination(filename: "A letter for you.html", type: .html) else { return }
        try await Task.detached(priority: .userInitiated) {
            let html = try InteractiveLetterExport.html(for: page, preferences: preferences, seal: seal,
                                                        effect: options.effect, password: options.password,
                                                        fanPhotos: options.fanPhotos)
            try html.write(to: url, atomically: true, encoding: .utf8)
        }.value
    }

    private static func share(_ letter: InteractiveLetterExport.ReaderLetter, protected: Bool) throws {
        var savedFile = false
        if letter.suggestFile {
            let alert = NSAlert()
            alert.messageText = letter.canCopy ? "This link may be cut short" : "This letter is too large for a link"
            alert.informativeText = """
            The link is \(letter.linkLength.formatted()) characters long. Email and messaging apps may cut off long links.

            Save the whole letter as an .inkrail file and copy the reader’s address to send with it.
            """
            alert.addButton(withTitle: "Save .inkrail…")
            alert.addButton(withTitle: "Cancel")
            if letter.canCopy { alert.addButton(withTitle: "Copy anyway") }
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                let type = UTType(filenameExtension: "inkrail") ?? .data
                guard let url = destination(filename: "A letter for you.inkrail", type: type) else { return }
                try letter.file.write(to: url, atomically: true, encoding: .utf8)
                savedFile = true
            case .alertThirdButtonReturn where letter.canCopy:
                break
            default:
                return
            }
        }

        let address = InteractiveLetterExport.ReaderLetter.address
        let clipboard = NSPasteboard.general
        clipboard.clearContents()
        guard clipboard.setString(savedFile ? address : letter.link, forType: .string) else {
            let message = savedFile ? "File saved. Send it with the reader address \(address)" : "Couldn’t copy the reader link."
            throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: message])
        }
        let alert = NSAlert()
        alert.messageText = savedFile ? "File saved and reader address copied" : "Reader link copied"
        alert.informativeText = savedFile
            ? "Attach the .inkrail file and paste the reader address into your message. Your recipient can open the file there."
            : "Paste the link into a message. It contains the letter, so there’s no need to attach a file."
        if protected { alert.informativeText += " Share the password separately." }
        alert.runModal()
    }

    private static func destination(filename: String, type: UTType) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = filename
        panel.title = "Keep a copy of your letter"
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }
    #endif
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

    #if os(macOS)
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
    #endif
}
