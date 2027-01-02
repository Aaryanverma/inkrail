import XCTest
import PDFKit
import InkrailCore
@testable import Inkrail

@MainActor
final class TabletTests: XCTestCase {
    func testEditorFormattingPagesUndoAndRecovery() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            try? FileManager.default.removeItem(at: root)
            defaults.removePersistentDomain(forName: suite)
        }
        let model = AppModel(defaults: defaults, defaultRootURL: root, schedulesAutosave: false)
        model.createPage()
        let sheet = try XCTUnwrap(model.selectedSheet)
        let editor = InkTextView(frame: CGRect(x: 0, y: 0, width: 640, height: 380))
        editor.connect(PaperEditor(page: sheet, currentPage: { model.selectedSheet }, letterSeal: { model.selectedPage?.seal },
            preferences: model.preferences, onChange: { model.edit($0, text: $1, formatting: $2) },
            onRestoreSeal: { model.setSeal($1, for: $0) }, onCaret: { _ in }, onStroke: { _ in },
            onEmphasisChange: { _ in }, onConnect: { _ in }))
        model.editor = editor
        defer { editor.disconnect() }
        for character in "**Ink**" { editor.insertText(String(character)) }
        XCTAssertEqual(model.currentText, "Ink")
        XCTAssertEqual(model.selectedSheet?.formatting.first?.emphasis, .bold)
        editor.selectedRange = NSRange(location: 0, length: 3)
        editor.toggleEmphasis(.underline)
        XCTAssertEqual(model.selectedSheet?.formatting.first?.emphasis, [.bold, .underline])
        model.addSheet()
        editor.insertText("Two")
        XCTAssertEqual(model.currentText, "Ink" + Page.sheetSeparator + "Two")
        model.selectSheet(0)
        editor.undoManager?.undo()
        XCTAssertEqual(model.sheetIndex, 1)
        XCTAssertEqual(editor.text, "")
        editor.undoManager?.undo()
        XCTAssertEqual(model.selectedSheets.count, 1)
        editor.undoManager?.redo()
        editor.undoManager?.redo()
        XCTAssertEqual(model.selectedSheet?.text, "Two")
        editor.insertText(Page.sheetSeparator + "Three")
        XCTAssertEqual(model.selectedSheets.count, 3)
        editor.undoManager?.undo()
        XCTAssertEqual(model.selectedSheets.count, 2)
        XCTAssertTrue(model.saveNow())
        let reopened = AppModel(defaults: defaults, defaultRootURL: root, schedulesAutosave: false)
        XCTAssertEqual(reopened.currentText, "Ink" + Page.sheetSeparator + "Two")
        XCTAssertEqual(reopened.selectedSheets.first?.formatting.first?.emphasis, [.bold, .underline])
        reopened.moveToTrash(sheet.id)
        XCTAssertTrue(reopened.deletedPages().contains { $0.id == sheet.id })
        reopened.restore(sheet.id)
        XCTAssertTrue(reopened.pages.contains { $0.id == sheet.id })
    }

    func testFilesLibraryAndExports() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            try? FileManager.default.removeItem(at: base)
            defaults.removePersistentDomain(forName: suite)
        }
        let model = AppModel(defaults: defaults, defaultRootURL: base.appendingPathComponent("Original"), schedulesAutosave: false)
        let source = base.appendingPathComponent("From Mac.md")
        try "# Notes\nA **bold** start".write(to: source, atomically: true, encoding: .utf8)
        try model.importText(from: source)
        model.export(markdown: true)
        let md = try XCTUnwrap(model.files.output)
        XCTAssertTrue(md.name.hasSuffix(".md"))
        XCTAssertTrue(ExportDocument.writableContentTypes.contains(md.type))
        XCTAssertEqual(Page(markdown: String(decoding: md.bytes, as: UTF8.self)).text, model.currentText)
        model.export()
        let plain = try XCTUnwrap(model.files.output)
        XCTAssertEqual(plain.bytes, Data(model.selectedPage!.plainText.utf8))
        let newFolder = base.appendingPathComponent("Copy", isDirectory: true)
        try FileManager.default.createDirectory(at: newFolder, withIntermediateDirectories: true)
        model.folderPicked(.success(newFolder))
        XCTAssertEqual(model.rootURL.lastPathComponent, "Copy")
        let next = AppModel(defaults: defaults, schedulesAutosave: false)
        XCTAssertTrue(next.storageAvailable)
        XCTAssertEqual(next.currentText, model.currentText)
        XCTAssertEqual(next.selectedPage?.formatting, model.selectedPage?.formatting)
    }

    func testResourcesAndFonts() throws {
        for font in WritingFont.allCases {
            let resolved = font.nsFont(size: 22)
            print("Writing face", font.label, resolved.fontName)
            if font.isHandwriting {
                XCTAssertTrue(resolved.fontName.hasPrefix(font.label.replacingOccurrences(of: " ", with: "")))
            }
        }
        for sound in AmbientSound.allCases {
            _ = try AmbientMixer(sound.rawValue, bundle: InkrailResources.bundle).render(frames: 1024)
        }
        for sound in TypewriterSound.allCases {
            XCTAssertTrue(SoundEngine.shared.prepare(style: sound))
        }
        XCTAssertNotNil(HearthFrames())
    }

    func testPDFRichTextAndMarkdown() throws {
        let image = try XCTUnwrap(InkrailResources.bundle.url(forResource: "desk-fireplace", withExtension: "png"))
        let photo = try PolaroidPhoto.load(from: image).withCaption("January")
        let seal = LetterSeal(text: "IR", shape: .scalloped, color: .plum, emblemPNG: try SealEmblem.load(from: image))
        let page = Page(text: "# Title\nHello" + Page.sheetSeparator + "Second", formatting: [
            TextFormatRun(location: 8, length: 5, emphasis: .italic)
        ], seal: seal, polaroids: [photo])
        let imported = Page(markdown: page.markdownText)
        XCTAssertEqual(imported.text, page.text)
        XCTAssertEqual(imported.seal, page.seal)
        XCTAssertEqual(imported.polaroids, page.polaroids)
        let rtf = try LetterExport.rtfData(for: page, preferences: .defaults)
        let rich = try NSAttributedString(data: rtf, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
        XCTAssertTrue(rich.string.contains("Hello") && rich.string.contains("Second"))
        for plain in [true, false] {
            let pdf = try LetterPDFExport.data(for: page, preferences: .defaults,
                                               paperSize: CGSize(width: 720, height: 640), textOnly: plain)
            let document = try XCTUnwrap(PDFDocument(data: pdf))
            XCTAssertEqual(document.pageCount, 2)
            XCTAssertTrue(document.page(at: 0)?.string?.contains("Hello") == true)
            XCTAssertTrue(document.page(at: 1)?.string?.contains("Second") == true)
        }
    }

    func testInteractiveExports() async throws {
        let seal = LetterSeal(text: "IR")
        let page = Page(text: "Private letter", seal: seal)
        for effect in LetterEffect.allCases {
            let html = try InteractiveLetterExport.html(for: page, preferences: .defaults, seal: seal, effect: effect)
            XCTAssertTrue(html.contains("Private letter"))
        }
        let protected = try InteractiveLetterExport.html(for: page, preferences: .defaults, seal: seal, password: "test-password")
        XCTAssertFalse(protected.contains("Private letter"))
        let link = try InteractiveLetterExport.readerLetter(for: page, preferences: .defaults, seal: seal,
            options: InteractiveLetterOptions(effect: .snow, password: "test-password", destination: .qrCard))
        let card = try await LetterQRCard(link)
        XCTAssertNotNil(UIImage(data: card.png))
        XCTAssertNotNil(card.png.range(of: Data(link.file.utf8)))
        XCTAssertTrue(link.link.hasPrefix(InteractiveLetterExport.ReaderLetter.address))
    }
}
