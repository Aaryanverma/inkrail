import AppKit
import InkrailCore
import SwiftUI

@MainActor private struct LibraryEditor: View {
    @ObservedObject var model: AppModel
    var snapshot: Page?

    var body: some View {
        if let page = snapshot ?? model.selectedSheet {
            PaperEditor(page: page, currentPage: { model.selectedSheet }, letterSeal: { model.selectedPage?.seal },
                        preferences: model.preferences, onChange: { model.edit($0, text: $1, formatting: $2) },
                        onRestoreSeal: { model.setSeal($1, for: $0) },
                        onCaret: { _ in }, onStroke: { _ in }, onConnect: { model.editor = $0 })
        }
    }
}

/// Verify committed files before SwiftUI has a chance to redraw between a menu action
/// and the next native keystroke. Uses a private window and a disposable library.
@MainActor func checkEditorStorage(_ check: (Bool, String) -> Void) throws {
    struct Failure: Error, CustomStringConvertible { let description: String }
    func findEditor(in view: NSView) -> InkTextView? {
        if let text = view as? InkTextView { return text }
        return view.subviews.lazy.compactMap { findEditor(in: $0) }.first
    }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("Inkrail-editor-storage-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let model = AppModel(defaults: MemoryDefaults(), defaultRootURL: root, schedulesAutosave: false)
    let source = model.selectedID!
    model.edit(source, text: "Old draft")
    model.createPage(text: "Styled letter")
    let destination = model.selectedID!
    let bold = TextFormatRun(location: 0, length: 6, emphasis: .bold)
    model.edit(destination, text: "Styled letter", formatting: [bold])
    model.select(source)

    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.contentView = nil; window.close() }
    let host = NSHostingView(rootView: LibraryEditor(model: model))
    let originalSnapshot = model.selectedPage
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))
    guard let editor = findEditor(in: host), window.makeFirstResponder(editor) else {
        throw Failure(description: "The native library editor did not mount.")
    }

    let selection = NSRange(location: NSNotFound, length: 0)
    func settle() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05)) }
    editor.setSelectedRange(NSRange(location: 0, length: 3))
    editor.setMarkedText("新的", selectedRange: NSRange(location: 2, length: 0), replacementRange: selection)
    model.select(destination)
    editor.insertText("!", replacementRange: selection)
    model.createPage()
    let newID = model.selectedID!
    editor.insertText("x", replacementRange: selection)
    host.rootView = LibraryEditor(model: model, snapshot: originalSnapshot)
    host.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    check(editor.string == "x", "queued SwiftUI updates keep the most recent letter and keystroke")
    check(model.saveNow(), "rapid page changes save successfully")
    let repo = try PageRepository(rootURL: root)
    let pages = try repo.load().pages
    check(pages.first { $0.id == source }?.text == "新的 draft",
              "changing letters preserves the pending input-method replacement in the original file")
    let saved = pages.first { $0.id == destination }
    check(saved?.text == "Styled letter!" && saved?.formatting == [bold],
              "the very next keystroke preserves the destination body and formatting")
    check(pages.first { $0.id == newID }?.text == "x",
              "the first keystroke after New Letter starts with an empty buffer")

    editor.setSelectedRange(NSRange(location: 0, length: 1))
    editor.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: selection)
    model.moveToTrash(newID)
    check(try repo.load(inTrash: true).pages.first { $0.id == newID }?.text == "に",
              "moving the selected letter to trash includes its pending composition")

    model.select(destination)
    let seal = LetterSeal(text: "Yours", shape: .oval, color: .forest)
    model.setSeal(seal, for: destination)
    editor.selectAll(nil)
    editor.setMarkedText(" ", selectedRange: NSRange(location: 1, length: 0), replacementRange: selection)
    check(model.selectedPage?.seal == seal, "provisional input-method whitespace keeps the letter seal")
    editor.insertText("Closing", replacementRange: selection)
    check(model.currentText == "Closing" && model.selectedPage?.seal == seal,
          "replacing the letter through an input method preserves the seal")
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    editor.selectAll(nil)
    editor.breakUndoCoalescing()
    editor.deleteBackward(nil)
    editor.breakUndoCoalescing()
    check(model.currentText.isEmpty && model.selectedPage?.seal == nil, "deleting the last writing clears its seal")
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    guard let undo = editor.undoManager, undo.canUndo else { throw Failure(description: "Deletion has no native undo") }
    undo.undo()
    check(model.currentText == "Closing" && model.selectedPage?.seal == seal, "Undo restores the writing and its original seal")
    let revised = LetterSeal(text: "Revised", shape: .scalloped, color: .plum)
    model.setSeal(revised, for: destination)
    undo.redo()
    check(model.currentText.isEmpty && model.selectedPage?.seal == nil, "Redo removes the writing and seal together")
    undo.undo()
    check(model.currentText == "Closing" && model.selectedPage?.seal == revised, "another Undo restores the most recently edited seal")
    model.setSeal(nil, for: destination)
    undo.redo()
    undo.undo()
    check(model.currentText == "Closing" && model.selectedPage?.seal == nil, "Undo honors an explicitly removed seal")
    model.setSeal(revised, for: destination)
    editor.selectAll(nil)
    editor.setMarkedText(" ", selectedRange: NSRange(location: 1, length: 0), replacementRange: selection)
    check(model.saveNow() && model.currentText == " " && model.selectedPage?.seal == nil,
          "saving a whitespace-only input-method commit removes the seal")

    model.createPage(text: "End")
    model.setSeal(seal, for: model.selectedID!)
    for _ in 0..<3 {
        editor.deleteBackward(nil)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.04))
    }
    check(model.currentText.isEmpty && model.selectedPage?.seal == nil, "repeated Backspace clears the seal")
    undo.undo()
    check(!model.currentText.isEmpty && model.selectedPage?.seal == seal,
          "one Undo restores the last writing and seal after repeated Backspace")

    model.createPage(text: "Start")
    let letterID = model.selectedID!
    editor.setMarkedText("一", selectedRange: NSRange(location: 1, length: 0), replacementRange: selection)
    model.addSheet()
    settle()
    editor.insertText("Deux", replacementRange: selection)
    check(model.currentText == "Start一\u{c}Deux" && editor.string == "Deux",
          "Add Page commits marked text before the next sheet's first keystroke")
    settle()
    model.selectSheet(0)
    check(undo.canUndo && editor.string == "Start一", "turning pages keeps native undo available")
    undo.undo()
    check(editor.string == "" && model.sheetIndex == 1 && model.currentText == "Start一\u{c}",
          "Undo returns to the edited sheet without applying its ranges to a neighbor")
    model.selectSheet(0)
    undo.redo()
    check(editor.string == "Deux" && model.sheetIndex == 1 && model.currentText == "Start一\u{c}Deux",
          "Redo follows its edit across another page turn")
    model.selectSheet(0)
    editor.insertText("!", replacementRange: selection)
    model.addSheet()
    model.removeBlankSheet()
    editor.insertText(".", replacementRange: selection)
    check(model.currentText == "Start一!\u{c}Deux." && model.saveNow(),
          "a removed middle sheet cannot consume the following keystroke")
    check(try repo.load().pages.first { $0.id == letterID }?.text == model.currentText,
          "all sheet changes were written to the same file")
    editor.insertText("\u{c}Third", replacementRange: selection)
    editor.insertText("!", replacementRange: selection)
    check(model.selectedSheets.map(\.text) == ["Start一!", "Deux.", "Third!"] && editor.string == "Third!",
          "pasted form feeds switch sheets before further typing")
    // Applying a seal and deleting the page are separate keyboard events.
    editor.breakUndoCoalescing()
    model.setSeal(seal, for: letterID)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    editor.selectAll(nil)
    editor.deleteBackward(nil)
    editor.breakUndoCoalescing()
    check(model.selectedPage?.seal == seal && model.selectedSheet?.seal == seal,
          "clearing just the last sheet leaves the seal on the letter")
    model.setSeal(revised, for: letterID)
    undo.undo()
    check(model.selectedSheet?.text == "Third!" && model.selectedPage?.seal == revised,
          "undoing a page edit keeps later edits to the letter seal")
    model.createPage(text: "Writing")
    model.addSheet()
    settle()
    model.setSeal(seal, for: model.selectedID!)
    model.selectSheet(0)
    editor.selectAll(nil)
    editor.deleteBackward(nil)
    editor.breakUndoCoalescing()
    check(model.selectedPage?.seal == nil, "clearing the only written sheet also removes the seal")
    settle()
    model.selectSheet(1)
    undo.undo()
    check(model.selectedSheet?.text == "Writing" && model.selectedSheet?.seal == nil && model.selectedSheets.last?.seal == seal,
          "Undo restores the seal to the final sheet even when editing the first")

    // Use a private pasteboard so the native read path never touches the user's clipboard.
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    // Some build sandboxes have no connection to the macOS pasteboard service.
    // Still exercise the same mounted text view and undo manager in that case.
    let hasPasteboard = !pasteboard.name.rawValue.isEmpty
    if !hasPasteboard { print("Private pasteboard unavailable. Testing native insertText with decoded selections.") }
    func paste(_ text: String) {
        if hasPasteboard {
            pasteboard.clearContents()
            check(pasteboard.setString(text, forType: .string) && editor.readSelection(from: pasteboard, type: .string),
                  "a plain text paste is accepted")
        } else {
            editor.insertText(text, replacementRange: selection)
        }
    }
    let paragraphs = "One 🌊\n\nTwo\n\n\nThree"
    model.createPage()
    paste(paragraphs)
    check(editor.string == paragraphs && model.currentText == paragraphs,
          "plain paste keeps single and repeated blank lines")
    do {
        // Browsers can put paragraph spacing in RTF and literal blank lines in plain text.
        let source = NSMutableAttributedString(string: "One 🌊\nTwo\nThree")
        let lastWord = (source.string as NSString).range(of: "Three")
        source.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: lastWord)
        let mismatch = editor.styledPaste(source, plainText: "One 🌊\n\nOther\nThree")
        check(mismatch.string == source.string && mismatch.letterFormatRuns.first?.location == lastWord.location,
              "unrelated plain text cannot replace the RTF writing or shift its emphasis")
        let windowsText = "\r\nOne 🌊\r\n\r\nTwo\r\nThree\r\n\r\n"
        let windows = editor.styledPaste(source, plainText: windowsText)
        check(windows.string == windowsText
              && windows.letterFormatRuns.first?.location == (windowsText as NSString).range(of: "Three").location,
              "leading, interior and trailing blank lines keep their CRLF endings and UTF-16 offsets")
        model.createPage(text: "AoriginalB")
        let id = model.selectedID!
        editor.setSelectedRange(NSRange(location: 1, length: 8))
        settle()
        if hasPasteboard {
            let rtf = try source.data(from: NSRange(location: 0, length: source.length),
                                      documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
            pasteboard.clearContents()
            check(pasteboard.setData(rtf, forType: .rtf) && pasteboard.setString(paragraphs, forType: .string)
                  && editor.readSelection(from: pasteboard, type: .rtf), "a rich paragraph paste is accepted")
        } else {
            editor.insertText(editor.styledPaste(source, plainText: paragraphs), replacementRange: selection)
        }
        let expected = "A" + paragraphs + "B"
        let underline = TextFormatRun(location: (expected as NSString).range(of: "Three").location,
                                      length: 5, emphasis: .underline)
        check(editor.string == expected && editor.formattingRuns == [underline]
              && editor.selectedRange() == NSRange(location: expected.utf16.count - 1, length: 0),
              "RTF paste keeps plain text blank lines, emphasis and caret before the suffix")
        settle()
        undo.undo()
        check(model.currentText == "AoriginalB", "one Undo restores text replaced by a paragraph paste")
        undo.redo()
        check(model.saveNow(), "redone paragraph paste saves")
        let saved = try repo.load().pages.first { $0.id == id }
        check(saved?.text == expected && saved?.formatting == [underline],
              "blank lines and emphasis survive Redo and reopening the saved letter")
    }

    model.createPage(text: "AoriginalB")
    let pastedID = model.selectedID!
    model.setSeal(seal, for: pastedID)
    let original = NSRange(location: 1, length: 8)
    editor.setSelectedRange(original)
    editor.toggleEmphasis(.bold)
    let originalFormatting = model.selectedPage?.formatting
    settle()
    paste("X\u{c}Y")
    check(model.currentText == "AX\u{c}YB" && model.sheetIndex == 1 && editor.string == "YB"
          && editor.selectedRange() == NSRange(location: 1, length: 0),
          "the caret follows the last pasted character before the original suffix")
    settle()
    check(undo.canUndo, "a multi-page paste has an undo action")
    model.selectSheet(0)
    undo.undo()
    check(model.currentText == "AoriginalB" && model.sheetIndex == 0 && editor.selectedRange() == original
          && originalFormatting == [TextFormatRun(location: 1, length: 8, emphasis: .bold)]
          && editor.formattingRuns == originalFormatting && model.selectedPage?.seal == seal,
          "one Undo restores the replaced text, formatting, selection and seal")
    undo.redo()
    editor.insertText("!", replacementRange: selection)
    check(model.currentText == "AX\u{c}Y!B" && model.selectedPage?.seal == seal,
          "typing immediately after Redo inserts before the suffix")
    settle()
    undo.undo()
    check(model.currentText == "AX\u{c}YB", "typing after a multi-page paste is independently undoable")
    model.setSeal(revised, for: pastedID)
    undo.undo()
    check(editor.selectedRange() == original && model.selectedPage?.seal == revised,
          "undoing the paste preserves a subsequent seal edit")
    undo.redo()
    undo.redo()
    check(model.currentText == "AX\u{c}Y!B" && model.saveNow()
          && model.selectedPage?.seal == revised, "Redo restores both paste and typing")
    let persisted = try repo.load().pages.first { $0.id == pastedID }
    check(persisted?.text == model.currentText && persisted?.formatting == model.selectedPage?.formatting
          && persisted?.seal == revised, "the redone multi-page paste and seal persist together")

    model.createPage(text: "Before\u{c}AoriginalB\u{c}After")
    model.selectSheet(1)
    editor.setSelectedRange(original)
    let rich = LetterSelection(text: "X\u{c}\u{c}🌊", formatting: [
        TextFormatRun(location: 0, length: 1, emphasis: .italic),
        TextFormatRun(location: 3, length: 2, emphasis: .underline)
    ])
    let encoded = try JSONEncoder().encode(rich)
    if hasPasteboard {
        pasteboard.clearContents()
        check(pasteboard.setData(encoded, forType: LetterSelection.pasteboardType)
              && editor.readSelection(from: pasteboard, type: LetterSelection.pasteboardType),
              "a formatted multi-page paste is accepted")
    } else if let decoded = editor.decodeSelection(encoded) {
        editor.insertText(decoded, replacementRange: selection)
    }
    check(model.selectedSheets.map(\.text) == ["Before", "AX", "", "🌊B", "After"] && model.sheetIndex == 3
          && model.selectedSheets[1].formatting == [TextFormatRun(location: 1, length: 1, emphasis: .italic)]
          && editor.formattingRuns == [TextFormatRun(location: 0, length: 2, emphasis: .underline)]
          && editor.selectedRange() == NSRange(location: 2, length: 0),
          "a rich paste keeps adjacent breaks, surrounding sheets, local formatting and UTF-16 caret")
    editor.insertText("!", replacementRange: selection)
    check(editor.string == "🌊!B" && editor.formattingRuns == [TextFormatRun(location: 0, length: 3, emphasis: .underline)],
          "the very next keystroke follows the pasted emoji and its style")

    model.createPage(text: "Last writing")
    model.setSeal(seal, for: model.selectedID!)
    editor.selectAll(nil)
    paste("\u{c}")
    check(model.currentText == "\u{c}" && model.selectedPage?.seal == nil,
          "a blank multi-page paste removes the last writing and seal")
    settle()
    undo.undo()
    check(model.currentText == "Last writing" && model.selectedPage?.seal == seal,
          "Undo restores the seal removed by a blank paste")
    undo.redo()
    check(model.currentText == "\u{c}" && model.selectedPage?.seal == nil,
          "Redo removes the last writing and seal together")

    model.createPage(text: "Long 🌿 passage\u{c}B\u{c}C")
    let multiID = model.selectedID!
    check(!undo.canUndo && !undo.canRedo, "a new letter has no undo actions from the previous one")
    editor.insertText("x", replacementRange: selection)
    settle()
    editor.insertText("y", replacementRange: selection)
    settle()
    model.selectSheet(1)
    editor.selectAll(nil)
    editor.toggleEmphasis(.italic)
    settle()
    model.selectSheet(2)
    check(model.saveNow(), "save succeeds with native edits on separate sheets")
    undo.undo()
    check(model.sheetIndex == 1 && editor.string == "B" && editor.formattingRuns.isEmpty,
          "Undo returns to the latest formatted sheet")
    undo.undo()
    check(model.sheetIndex == 0 && model.currentText == "Long 🌿 passage\u{c}B\u{c}C" && !undo.canUndo,
          "Undo follows the chronology of edits and keeps native typing coalesced")
    model.selectSheet(2)
    undo.redo()
    undo.redo()
    check(model.sheetIndex == 1 && model.currentText == "Long 🌿 passagexy\u{c}B\u{c}C"
          && editor.formattingRuns == [TextFormatRun(location: 0, length: 1, emphasis: .italic)],
          "Redo restores typing and local emphasis on their original sheets")

    model.selectSheet(0)
    let priorSelection = NSRange(location: 5, length: 2)
    editor.setSelectedRange(priorSelection)
    model.addSheet()
    settle()
    model.removeBlankSheet()
    settle()
    model.selectSheet(2)
    undo.undo()
    check(model.sheetIndex == 1 && editor.string.isEmpty && model.selectedSheets.count == 4,
          "Undo returns a removed middle sheet to its original position")
    undo.undo()
    check(model.sheetIndex == 0 && editor.selectedRange() == priorSelection && model.selectedSheets.count == 3,
          "Undo Add Page restores the original UTF-16 selection")
    model.selectSheet(2)
    undo.redo()
    undo.redo()
    check(model.sheetIndex == 1 && editor.string == "B" && editor.formattingRuns.first?.emphasis == .italic,
          "Redo adds and removes a middle page without changing its neighbors")
    undo.undo()
    model.selectSheet(3)
    editor.insertText("!", replacementRange: selection)
    settle()
    check(!undo.canRedo && model.currentText == "Long 🌿 passagexy\u{c}\u{c}B\u{c}C!" && model.saveNow(),
          "a fresh edit on another page replaces only the redo branch")
    let restored = try repo.load().pages.first { $0.id == multiID }
    check(restored?.text == model.currentText && restored?.formatting == model.selectedPage?.formatting,
          "all restored sheets and their formatting persist")
    model.select(source)
    check(!undo.canUndo && !undo.canRedo, "switching letters resets both native history stacks")

    model.createPage(text: "Dear 🌷 friend\u{c}")
    let originalLetter = model.currentText
    model.setSeal(seal, for: model.selectedID!)
    editor.selectAll(nil)
    editor.deleteBackward(nil)
    settle()
    check(model.saveNow(), "save after selecting and deleting the only writing")
    editor.insertText("x", replacementRange: selection)
    settle()
    check(model.saveNow(), "save the single replacement character")
    model.selectSheet(1)
    undo.undo()
    if model.currentText == Page.sheetSeparator { undo.undo() }
    check(model.sheetIndex == 0 && model.currentText == originalLetter && model.selectedPage?.seal == seal,
          "Undo recovers a deleted letter after two saves and a page turn")

    let photo = try fixturePolaroid()
    model.createPage(text: "A🌷B\u{c}Next")
    let photoID = model.selectedID!
    let caret = NSRange(location: 3, length: 0)
    editor.setSelectedRange(caret)
    settle()
    model.setPolaroids([photo], for: photoID, on: 0)
    settle()
    check(editor.selectedRange() == caret && editor.string == "A🌷B", "adding a photo preserves text and UTF-16 caret")
    model.selectSheet(1)
    undo.undo()
    check(model.sheetIndex == 0 && model.selectedPage?.polaroids.isEmpty == true, "Undo finds the page with the photo")
    undo.redo()
    check(model.selectedSheet?.polaroids == [photo] && editor.selectedRange() == caret, "Redo restores photo and caret")
    settle()
    paste("X\u{c}Y")
    settle()
    check(model.selectedSheets.map(\.polaroids) == [[], [photo], []] && editor.string == "YB",
          "a multi-page paste keeps photos with the suffix")
    undo.undo()
    check(model.selectedSheets.map(\.polaroids) == [[photo], []], "undoing the paste reunites the original page and photo")
    model.createPage()
    let blankID = model.selectedID!
    model.setPolaroids([photo], for: blankID, on: 0)
    model.setSeal(seal, for: blankID)
    settle()
    model.setPolaroids([], for: blankID, on: 0)
    settle()
    check(model.selectedPage?.seal == nil, "removing the only photo unseals an empty letter")
    undo.undo()
    check(model.selectedPage?.polaroids == [photo] && model.selectedPage?.seal == seal,
          "Undo restores both the photo and its seal")

    // A menu action can commit an input method before the current event closes.
    model.createPage(text: "A long opening\u{c}B")
    editor.insertText("!", replacementRange: selection)
    model.selectSheet(1)
    editor.insertText("?", replacementRange: selection)
    settle()
    undo.undo()
    check(model.currentText == "A long opening\u{c}B", "a single native group can span a page turn safely")
    undo.redo()
    check(model.currentText == "A long opening!\u{c}B?", "Redo routes each range in a shared event to its own sheet")
}
