import AppKit
import InkrailCore

@MainActor final class StorageFixtureClock {
    var now: Date
    init(_ now: Date) { self.now = now }
}

@main @MainActor struct StorageModelCheck {
    static var checks = 0
    static let fm = FileManager.default
    static let locationKey = "letter-storage-folder-v1"
    static let star = "iVBORw0KGgoAAAANSUhEUgAAAAkAAAAJCAYAAADgkQYQAAAAKklEQVR4nGNgQAMfb+1+iC6GAQgqAimAYYIKMBRikyRJMXluItp3uBQBADW+Yqwo5MF2AAAAAElFTkSuQmCC"

    static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        checks += 1
        guard condition() else {
            fputs("FAIL: \(message)\n", stderr)
            exit(1)
        }
    }

    static func main() throws {
        let temporary = fm.temporaryDirectory.appendingPathComponent("Inkrail-storage-model-\(UUID().uuidString)")
        try fm.createDirectory(at: temporary, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: temporary) }
        try formattingSurvivesRestart(in: temporary)
        try earlierVersions(in: temporary)
        try multiPageLetter(in: temporary)
        try privateTitles(in: temporary)
        try letterSeals(in: temporary)
        try polaroids(in: temporary)
        try photoStorage(in: temporary)
        try partialPhotoSync(in: temporary)
        checkLetterPreviews()
        checkMarkdownExport()
        checkInlineMarkdownShortcuts()
        try checkMarkdownImport(in: temporary)
        try successfulCopyAndRestart(in: temporary)
        try missingLocation(in: temporary)
        try failedPendingSave(in: temporary)
        try restoreExternallyDeletedLetter(in: temporary)
        try retentionStartupAndLegacyGrace(in: temporary)
        try retentionMaintenanceSchedule(in: temporary)
        try retentionRestoreAndDeleteAgain(in: temporary)
        try retentionOpeningAndExpiredRestore(in: temporary)
        try retentionAfterLocationChange(in: temporary)
        print("PASS: \(checks)/\(checks) production AppModel storage checks. Disposable libraries and in-memory defaults only; no picker or live app interaction.")
    }

    static func earlierVersions(in temporary: URL) throws {
        let root = temporary.appendingPathComponent("Versions"), defaults = MemoryDefaults()
        let model = AppModel(defaults: defaults, defaultRootURL: root, schedulesAutosave: false)
        model.createPage()
        let id = model.selectedID!
        let original = "🌷 Dear June,\nI still have your letter."
        let style = TextFormatRun(location: 0, length: 2, emphasis: .italic)
        let seal = LetterSeal(text: "June", color: .forest)
        model.edit(id, text: original, formatting: [style])
        model.setSeal(seal, for: id)
        model.rename(id, to: "Private title")
        check(model.flush(), "saved the letter before Select All")
        model.edit(id, text: "")
        check(model.flush(), "autosave after deleting everything")
        model.edit(id, text: "x")
        check(model.flush(), "autosave after typing a single character")

        let reopened = AppModel(defaults: defaults, defaultRootURL: root, schedulesAutosave: false)
        let versions = reopened.earlierVersions(id)
        check(versions?.pages.map(\.text) == [original] && versions?.warnings.isEmpty == true,
              "earlier writing survives restart after both autosaves, without empty versions")
        check(reopened.currentText == "x" && !reopened.isDirty, "browsing does not replace or dirty the current version")
        reopened.openCopy(of: versions!.pages[0])
        let copy = reopened.selectedPage!
        check(copy.id != id && copy.text == original && copy.formatting == [style] && copy.seal == seal &&
              copy.privateTitle == "Private title", "recovery makes a complete independent copy")
        reopened.addSheet()
        reopened.edit(copy.id, text: "Last page")
        check(reopened.flush(), "saved a second sheet")
        reopened.edit(copy.id, text: "Revised ending")
        let recent = reopened.earlierVersions(copy.id)?.pages.first
        check(recent?.text == original + Page.sheetSeparator + "Last page" && recent?.seal == seal &&
              recent?.formatting == [style], "opening history flushes edits and includes the complete previous letter")
        let final = AppModel(defaults: defaults, defaultRootURL: root, schedulesAutosave: false)
        check(final.pages.first(where: { $0.id == id })?.text == "x" && final.selectedID == copy.id &&
              final.currentText == original + Page.sheetSeparator + "Revised ending",
              "current and recovered letters have independent saved contents after restart")
    }

    static func multiPageLetter(in temporary: URL) throws {
        let root = temporary.appendingPathComponent("Sheets"), defaults = MemoryDefaults()
        let model = AppModel(defaults: defaults, defaultRootURL: root, schedulesAutosave: false)
        let id = model.selectedID!
        let first = TextFormatRun(location: 0, length: 2, emphasis: .bold)
        let last = TextFormatRun(location: 0, length: 3, emphasis: .italic)
        let seal = LetterSeal(text: "With love")
        model.edit(id, text: "🌷 Hello", formatting: [first])
        model.rename(id, to: "Private file label")
        model.setSeal(seal, for: id)
        model.addSheet()
        check(model.selectedSheet?.text == "" && model.sheetIndex == 1 && model.canRemoveSheet,
              "Add Page moves to a blank sheet inside the same letter")
        check(model.selectedSheets.first?.seal == nil && model.selectedSheet?.seal == seal,
              "the seal moves to the end, including an empty final sheet")
        model.edit(id, text: "Bye", formatting: [last])
        model.removeBlankSheet()
        check(model.selectedSheets.count == 2 && !model.canRemoveSheet, "a written sheet cannot be removed as blank")
        model.selectSheet(0)
        model.addSheet()
        check(model.selectedSheets.map(\.text) == ["🌷 Hello", "", "Bye"], "insert after the active sheet")
        model.removeBlankSheet()
        check(model.selectedSheet?.text == "Bye" && model.selectedSheet?.formatting == [last],
              "removing the blank sheet restores its neighbor with local emphasis")
        model.selectSheet(0)
        model.edit(id, text: "🌷 A longer beginning", formatting: [first])
        model.selectSheet(1)
        let letter = model.selectedPage!
        check(letter.formatting.last?.location == "🌷 A longer beginning".utf16.count + 1,
              "editing an earlier sheet shifts later UTF-16 ranges")
        check(letter.wordCount == 5 && letter.characterCount == "🌷 A longer beginningBye".count,
              "counts include all writing and exclude sheet separators")
        check(model.pages.count == 1 && model.saveNow(), "one complete letter autosaves across sheets")
        model.createPage()
        model.select(id)
        check(model.selectedSheet?.text == "Bye", "switching letters remembers the sheet")
        let reopened = AppModel(defaults: defaults, defaultRootURL: root, schedulesAutosave: false)
        check(reopened.selectedPage?.text == letter.text && reopened.selectedPage?.formatting == letter.formatting
              && reopened.selectedPage?.seal == seal && reopened.selectedPage?.privateTitle == "Private file label",
              "all sheets, formatting, private title and final seal survive restart")
        let crossing = Page(text: "a\u{c}\u{c}🎈", formatting: [TextFormatRun(location: 0, length: 5, emphasis: .bold)])
        check(crossing.sheets.map(\.formatting) == [[TextFormatRun(location: 0, length: 1, emphasis: .bold)], [], [first]],
              "formatting across a form feed splits safely around empty sheets and emoji")
        let file = temporary.appendingPathComponent("Pages.md")
        var exported = letter
        exported.sheets = [Page(), letter.sheets[0], Page(text: "~~~\n**literal**"), Page(), letter.sheets[1], Page()]
        let markdown = exported.markdownText
        check(!markdown.contains("Private file label") && markdown.components(separatedBy: "data-inkrail-page-break").count == 6,
              "Markdown writes one break between sheets and omits private metadata")
        try markdown.write(to: file, atomically: true, encoding: .utf8)
        try reopened.importText(from: file)
        check(reopened.currentText == exported.text && reopened.selectedPage?.formatting == exported.formatting
              && reopened.selectedPage?.seal == seal, "Markdown import restores empty sheets, open fences, formatting and one seal")
        let literal = "~~~html\n\n<hr data-inkrail-page-break>\n\n~~~"
        check(Page(markdown: literal).text == literal, "a page marker in a code sample is literal")
        check(exported.plainText.hasSuffix("✦ With love ✦"), "plain text ends with the letter's seal")
        exported.seal = nil
        let plainFile = temporary.appendingPathComponent("Pages.txt")
        try exported.plainText.write(to: plainFile, atomically: true, encoding: .utf8)
        try reopened.importText(from: plainFile)
        check(reopened.currentText == exported.text, "plain text preserves the form feeds on import")
    }

    static func polaroids(in temporary: URL) throws {
        let root = temporary.appendingPathComponent("Polaroids"), defaults = MemoryDefaults()
        let model = AppModel(defaults: defaults, defaultRootURL: root, schedulesAutosave: false)
        let photo = try fixturePolaroid()
        let seal = LetterSeal(text: "Home")
        model.createPage()
        let id = model.selectedID!
        model.openPolaroidEditor()
        check(model.polaroidEditorPage?.id == id, "blank letters can accept photos")
        model.setPolaroids([photo], for: id, on: 0)
        model.setSeal(seal, for: id)
        check(model.isDirty && model.flush(), "photo-only letters autosave")
        model.addSheet()
        model.setPolaroids([], for: id, on: 0)
        model.setPolaroids(Array(repeating: photo, count: Polaroid.maximumCount), for: id, on: 1)
        check(model.selectedPage?.polaroids == [photo], "stale sheet edits and excess photos are rejected")
        model.selectSheet(0)
        check(!model.canRemoveSheet, "a photo-only sheet cannot be removed as blank")
        model.selectSheet(1)
        let second = photo.withCaption("A new print")
        model.setPolaroids([second], for: id, on: 1)
        model.edit(id, text: "From the cabin")
        model.selectSheet(0)
        model.addSheet()
        check(model.selectedPage?.polaroids.map(\.sheet) == [0, 2], "adding a page preserves photo placement")
        model.removeBlankSheet()
        check(model.selectedSheet?.polaroids == [second] && model.saveNow(), "removing a blank page preserves photos")
        let reopened = AppModel(defaults: defaults, defaultRootURL: root, schedulesAutosave: false)
        check(reopened.selectedSheets.map(\.polaroids) == [[photo], [second]] && reopened.selectedPage?.seal == seal,
              "the full letter and seal survive a restart")
        let imported = Page(markdown: reopened.selectedPage!.markdownText)
        check(imported.polaroids == reopened.selectedPage?.polaroids && imported.text == reopened.currentText
              && imported.seal == seal, "portable Markdown preserves captions, photos, seal and page breaks")
        let prior = reopened.earlierVersions(id)!.pages.first!
        reopened.openCopy(of: prior)
        check(reopened.selectedPage?.polaroids == [photo] && reopened.selectedPage?.seal == seal,
              "Open Copy restores a photo-only version")
        reopened.moveToTrash(id)
        reopened.restore(id)
        reopened.select(id)
        check(reopened.selectedSheets.map(\.polaroids) == [[photo], [second]], "photos survive trash and restore")
    }

    static func photoStorage(in temporary: URL) throws {
        let root = temporary.appendingPathComponent("PhotoStore")
        let store = try PageRepository(rootURL: root)
        let photo = try fixturePolaroid()
        let hash = "363af580bd16df067f18996b3a8afe72efc0e31024a7ada76aae24f4edf3466d"
        let folder = root.appendingPathComponent("Photos")
        let jpeg = folder.appendingPathComponent(hash + ".jpg")
        let date = Date(timeIntervalSince1970: 100)
        var page = Page(createdAt: date, text: "First", polaroids: [photo, photo.withCaption("Second")])
        let primary = store.fileURL(for: page.id)
        try store.save(page)
        let files = try fm.contentsOfDirectory(atPath: folder.path)
        let bytes = try Data(contentsOf: jpeg)
        check(files == [hash + ".jpg"] && bytes == photo.jpeg, "duplicate prints share one exact JPEG by SHA-256")
        try fm.setAttributes([.modificationDate: date], ofItemAtPath: jpeg.path)
        page.text = "Second"
        try store.save(page)
        page.polaroids = []
        try store.save(page)
        let backup = primary.appendingPathExtension("bak")
        let history = root.appendingPathComponent("History/\(page.id.uuidString)")
        let snapshots = try fm.contentsOfDirectory(at: history, includingPropertiesForKeys: nil)
        check(snapshots.count == 1, "the oldest photo version reached history")
        for url in [backup] + snapshots {
            let json = try String(contentsOf: url, encoding: .utf8)
            check(json.contains(hash) && !json.contains("\"jpeg\""), "backups and history contain references only")
        }
        let changed = try fm.attributesOfItem(atPath: jpeg.path)[.modificationDate] as? Date
        check(changed == date, "typing and history do not rewrite a shared JPEG")
        page.text = "Third"
        try store.save(page)
        _ = try store.cleanupRecentlyDeleted()
        let versions = try store.versions(for: page.id)
        check(versions.pages.last?.polaroids == [photo, photo.withCaption("Second")],
              "cleanup keeps photos referenced exclusively by history")

        // A legacy file is upgraded on save. Its backup remains byte-exact.
        let other = Page(createdAt: date, text: "Old format", polaroids: [photo])
        let legacy = store.fileURL(for: other.id)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let inline = try encoder.encode(other)
        try inline.write(to: legacy)
        let loaded = try store.load()
        check(loaded.pages.contains(other), "letters with embedded photos still open")
        try store.save(other)
        let compact = try Data(contentsOf: legacy)
        let old = try Data(contentsOf: legacy.appendingPathExtension("bak"))
        check(old == inline && String(decoding: compact, as: UTF8.self).contains(hash), "upgrade preserves the inline backup")
        let copy = try store.copyLibrary(to: temporary.appendingPathComponent("PhotoCopy"))
        let copied = try copy.load()
        check(copied.pages.contains(other), "relocation copies photo files along with references")

        let expired = date.addingTimeInterval(PageRepository.trashRetentionInterval)
        try store.moveToTrash(page.id, at: date)
        _ = try store.cleanupRecentlyDeleted(now: expired)
        check(fm.fileExists(atPath: jpeg.path), "expiring history cannot remove another letter's photo")
        try store.moveToTrash(other.id, at: date)
        _ = try store.cleanupRecentlyDeleted(now: date)
        check(fm.fileExists(atPath: jpeg.path), "Recently Deleted still owns its photos")
        let recovery = root.appendingPathComponent("Recovery")
        try fm.createDirectory(at: recovery, withIntermediateDirectories: false)
        let conflict = recovery.appendingPathComponent("saved.conflict")
        try compact.write(to: conflict)
        _ = try store.cleanupRecentlyDeleted(now: expired)
        check(fm.fileExists(atPath: jpeg.path), "a photo used only by a conflict copy is still needed")
        try Data("{".utf8).write(to: conflict)
        let incomplete = try store.cleanupRecentlyDeleted()
        check(!incomplete.warnings.isEmpty && fm.fileExists(atPath: jpeg.path), "failed scans leave photos untouched")
        try fm.removeItem(at: conflict)
        let first = Date(timeIntervalSince1970: 1_800_000_000)
        let grace = PageRepository.trashRetentionInterval
        _ = try store.cleanupRecentlyDeleted(now: first)
        check(fm.fileExists(atPath: jpeg.path), "an old file gets a fresh grace period after the last reference disappears")
        let restarted = try PageRepository(rootURL: root)
        _ = try restarted.cleanupRecentlyDeleted(now: first.addingTimeInterval(grace - 1))
        check(fm.fileExists(atPath: jpeg.path), "unused photos survive a restart until the 30-day boundary")
        _ = try restarted.cleanupRecentlyDeleted(now: first.addingTimeInterval(grace))
        check(!fm.fileExists(atPath: jpeg.path), "a second complete scan can collect an expired unreferenced photo")

        let copiedJPEG = copy.rootURL.appendingPathComponent("Photos/\(hash).jpg")
        var altered = bytes
        altered[15] ^= 1
        try altered.write(to: copiedJPEG)
        let damaged = try copy.load()
        check(damaged.pages.contains { $0.id == other.id && $0.text == other.text && $0.polaroids.isEmpty }
              && !damaged.warnings.isEmpty, "a hash mismatch leaves writing readable and warns the writer")
        do {
            try copy.save(other)
            check(false, "a changed photo must block replacement")
        } catch {
            let retained = try Data(contentsOf: copy.fileURL(for: other.id))
            check(retained == compact, "photo write failure leaves the primary intact")
        }

        // Removing a shared file while a letter is open must not leave the
        // next successful save pointing at a missing photo.
        try fm.removeItem(at: copiedJPEG)
        try copy.save(other)
        let repaired = try Data(contentsOf: copiedJPEG)
        check(repaired == bytes, "the editor's copy restores a missing photo before saving")

        let outside = temporary.appendingPathComponent("Outside.jpg")
        try fm.moveItem(at: copiedJPEG, to: outside)
        try fm.createSymbolicLink(at: copiedJPEG, withDestinationURL: outside)
        let linked = try copy.load()
        check(!linked.warnings.isEmpty && linked.pages.allSatisfy { $0.polaroids.isEmpty },
              "a photo link cannot read a JPEG outside the library")
        var edited = linked.pages.first { $0.id == other.id }!
        edited.text += "!"
        try copy.save(edited)
        edited.text += "!"
        try copy.save(edited)
        let prior = try copy.versions(for: other.id)
        check(prior.pages.contains { $0.text == other.text && $0.photoCount == 1 && $0.polaroids.isEmpty },
              "rotating a backup with an unavailable photo keeps its place in Earlier Versions")
        try fm.removeItem(at: copiedJPEG)
        try fm.moveItem(at: outside, to: copiedJPEG)
        let repairedPages = try copy.load()
        check(repairedPages.pages.contains { $0.id == other.id && $0.polaroids == [photo] && $0.text == edited.text },
              "a repaired JPEG reappears alongside edits made while the file was unavailable")
    }

    static func partialPhotoSync(in temporary: URL) throws {
        let sender = try PageRepository(rootURL: temporary.appendingPathComponent("Sender"))
        let photo = try fixturePolaroid()
        let seal = LetterSeal()
        var draft = Page(text: "Existing draft")
        let receiver = try PageRepository(rootURL: temporary.appendingPathComponent("PhotoFirst"))
        try receiver.save(draft)
        draft.polaroids = [photo, photo.withCaption("Same image, second print")]
        draft.seal = seal
        try sender.save(draft)
        let source = sender.rootURL.appendingPathComponent("Photos")
        let json = try Data(contentsOf: sender.fileURL(for: draft.id))
        let photos = receiver.rootURL.appendingPathComponent("Photos")
        try fm.copyItem(at: source, to: photos)
        let time = Date(timeIntervalSince1970: 1_800_000_000)
        let grace = PageRepository.trashRetentionInterval
        let model = AppModel(defaults: MemoryDefaults(), defaultRootURL: receiver.rootURL,
                             schedulesAutosave: false, nowProvider: { time })
        check(model.currentText == draft.text && model.trashMaintenanceWarning == nil, "the existing draft opens during sync")
        let tracker = receiver.rootURL.appendingPathComponent(".inkrail-unused-photos-v1.json")
        check(fm.fileExists(atPath: tracker.path), "the first complete scan starts a grace period")
        try json.write(to: receiver.fileURL(for: draft.id), options: .atomic)
        _ = try receiver.cleanupRecentlyDeleted(now: time.addingTimeInterval(grace))
        let loaded = try receiver.load()
        check(loaded.warnings.isEmpty && loaded.pages.first?.polaroids == draft.polaroids,
              "startup preserves a JPEG that arrives before the updated letter")
        check(!fm.fileExists(atPath: tracker.path), "a late reference cancels collection")

        for writes in [0, 2] {
            let root = temporary.appendingPathComponent("LetterFirst-\(writes)")
            let store = try PageRepository(rootURL: root)
            try json.write(to: store.fileURL(for: draft.id))
            let editor = AppModel(defaults: MemoryDefaults(), defaultRootURL: root, schedulesAutosave: false)
            check(editor.errorMessage != nil && editor.selectedPage?.photoCount == 2 &&
                  editor.selectedPage?.polaroids.isEmpty == true, "missing prints are reserved without rendering bad data")
            for index in 0..<writes {
                editor.edit(draft.id, text: "Edit \(index)")
                check(editor.flush(), "autosave works while the Photos folder is unavailable")
            }
            editor.edit(draft.id, text: "")
            check(editor.selectedPage?.seal == seal, "a temporarily photo-only letter keeps its seal")
            editor.addSheet()
            editor.selectSheet(0)
            check(!editor.canRemoveSheet, "a sheet with missing photos cannot be removed as blank")
            editor.edit(draft.id, text: "First\(Page.sheetSeparator)Final")
            try fm.copyItem(at: source, to: root.appendingPathComponent("Photos"))
            check(editor.flush(), "save succeeds even if the JPEG returns after the original load")
            let fresh = try store.load()
            let restored = fresh.pages.first
            check(fresh.warnings.isEmpty && restored?.text == "First\(Page.sheetSeparator)Final\(Page.sheetSeparator)" &&
                  restored?.sheets[1].polaroids == draft.polaroids && restored?.seal == seal,
                  "late photos return with caption order, placement, seal and all text edits intact")
            var version = editor.selectedPage!
            version.formatting = [TextFormatRun(location: 0, length: 9, emphasis: .bold)]
            version.setPrivateTitle("Original title")
            editor.openCopy(of: version)
            let copy = try store.load().pages.first { $0.id == editor.selectedPage?.id }
            check(copy?.id != version.id && copy?.sheets[1].polaroids == draft.polaroids &&
                  copy?.formatting == version.formatting && copy?.privateTitle == version.privateTitle &&
                  copy?.seal == seal, "copying a partial version keeps photo references and formatting across sheet breaks")
        }
    }

    static func checkLetterPreviews() {
        let longSentence = String(repeating: "a long letter ", count: 15) + "arrived."
        let samples: [(String, String)] = [
            ("Dear Mum,\r\nWe're home.\n\nit snowed. More later.", "Dear Mum, We're home. it snowed..."),
            ("Dr. Lee paid 3.14. “Really?” She nodded.", "Dr. Lee paid 3.14. “Really?”..."),
            ("春天来了。你听见了吗？第三句。", "春天来了。你听见了吗？..."),
            (longSentence + " Another followed. More later.", longSentence + " Another followed..."),
            ("Just one.", "Just one..."),
            ("One. Still writing", "One. Still writing..."),
            ("An unfinished thought", "An unfinished thought..."),
            (String(repeating: "x", count: 200), String(repeating: "x", count: 140) + "..."),
            (" \n\t ", "")
        ]
        for (body, expected) in samples {
            check(Page(text: body).preview == expected, "letter preview should read \(expected.debugDescription)")
        }
    }

    static func checkMarkdownExport() {
        let before = "# Journal\n\n[home](notes.md)\npre"
        let selected = "🖋_x*<&>  \r\n \r\nnext"
        let after = "fix and raw_code"
        let text = before + selected + after
        check(Page(text: text).markdownText.utf8.elementsEqual(text.utf8),
              "unambiguous Markdown exports the exact handwritten source")
        let run = TextFormatRun(location: before.utf16.count, length: selected.utf16.count,
                                emphasis: [.bold, .italic, .underline])
        let page = Page(text: text, formatting: [run])
        let firstLine = "<strong><em><u>🖋\\_x\\*&lt;&amp;&gt;</u></em></strong>"
        let secondLine = "<strong><em><u>next</u></em></strong>"
        let expected = before + firstLine + "  \r\n \r\n" + secondLine + after
        check(page.markdownText.utf8.elementsEqual(expected.utf8),
              "Markdown retains intraword emphasis, Unicode, original paragraphs and literal styled punctuation")
        check(page.text.utf8.elementsEqual(text.utf8), "the plain-text export source keeps the original words")

        let literal = Page(text: "def __init__(self):\r\nI _really_ mean it\n`raw_code` ~~old~~ <em>word</em>")
        let restored = Page(markdown: literal.markdownText)
        check(restored.text == literal.text && restored.formatting.isEmpty,
              "literal inline Markdown survives export and import without adding styles")

        let simpleStyles: [(TextEmphasis, String)] = [(.bold, "**word**"), (.italic, "*word*"),
                                                       (.strikethrough, "~~word~~"), (.code, "`word`")]
        for (emphasis, expected) in simpleStyles {
            let styled = Page(text: "word", formatting: [TextFormatRun(location: 0, length: 4, emphasis: emphasis)])
            check(styled.markdownText == expected, "straightforward emphasis exports conventional Markdown markers")
        }
        let code = Page(text: "`x` &", formatting: [TextFormatRun(location: 0, length: 5, emphasis: .code)])
        check(code.markdownText == "`` `x` & ``", "inline code with literal backticks round trips with a longer fence")
        let blocks = "# title\n> - item\n```\n*literal*\n```"
        let styledBlocks = Page(text: blocks, formatting: [TextFormatRun(location: 0, length: blocks.utf16.count, emphasis: .bold)])
        check(styledBlocks.markdownText == "# **title**\n> - **item**\n```\n*literal*\n```",
              "whole-line styling preserves heading, nested quote/list markers and fenced examples")

        var sealed = Page(text: "Love,\r\n", formatting: [TextFormatRun(location: 0, length: 4, emphasis: .italic)])
        sealed.seal = LetterSeal(text: "A < B & 👩🏽‍🎨 **", shape: .scalloped, color: .plum)
        let footer = #"<p data-inkrail-seal="scalloped plum">✦ A &lt; B &amp; 👩🏽‍🎨 ** ✦</p>"#
        check(sealed.plainText == "Love,\r\n\n\n✦ A < B & 👩🏽‍🎨 ** ✦", "text export includes a literal seal inscription")
        check(sealed.markdownText == "*Love*,\r\n\n\n" + footer, "Markdown exports a visible HTML-safe inscription")
        let reopened = Page(markdown: sealed.markdownText)
        check(reopened.seal == sealed.seal && reopened.text == sealed.text && reopened.formatting == sealed.formatting,
              "a formatted letter and its seal round trip independently")
        let emblem = LetterSeal(text: "Private draft", shape: .oval, color: .navy, emblemPNG: Data(base64Encoded: star))
        check(emblem.emblemPNG != nil && emblem.text == "Sealed", "an image seal discards the hidden inscription")
        for body in ["A closing.", "~~~\nA literal example"] {
            let page = Page(text: body, seal: emblem)
            let markdown = page.markdownText
            let restored = Page(markdown: markdown)
            check(restored.text == body && restored.seal == emblem && markdown.contains("data-inkrail-emblem=\"\(star)\""),
                  "Markdown restores a personal seal, including after a code example")
            check(page.plainText == body + "\n\n✦ Sealed ✦", "plain text never includes the image bytes")
            let corrupt = markdown.replacingOccurrences(of: star, with: "AAAA")
            let literal = Page(markdown: corrupt)
            check(literal.seal == nil && literal.text == corrupt, "invalid image footers remain literal")
        }
        let invalid = "Dear reader,\n\n" + footer.replacingOccurrences(of: "scalloped", with: "unknown")
            .replacingOccurrences(of: "👩🏽‍🎨 **", with: "**reader**")
        check(Page(markdown: invalid).seal == nil && Page(markdown: invalid).text == invalid,
              "unrecognized seal markup stays in the letter body")
        let example = "~~~~html\nA literal seal footer\n\n" + footer
        check(Page(markdown: example).seal == nil && Page(markdown: example).text == example,
              "seal markup inside an open code fence stays literal")
        let sealedExample = Page(text: example, seal: LetterSeal(text: "&lt; © &amp;"))
        let importedExample = Page(markdown: sealedExample.markdownText)
        check(importedExample.text == example && importedExample.seal == sealedExample.seal,
              "sealing a letter ending in a code example preserves its fence and literal entities")
    }

    static func checkInlineMarkdownShortcuts() {
        let prefix = "Earlier paragraph\n🖋 "
        let examples: [(String, TextEmphasis)] = [("*", .italic), ("_", .italic), ("**", .bold), ("__", .bold),
                                                 ("***", [.bold, .italic]), ("___", [.bold, .italic]),
                                                 ("~~", .strikethrough), ("`", .code)]
        for (marker, emphasis) in examples {
            let content = "नमस्ते🖋"
            let keys = marker + content + marker
            var text = prefix
            var matches: [MarkdownShortcut] = []
            for key in keys {
                text.append(key)
                if let match = MarkdownShortcut.match(in: text as NSString, at: text.utf16.count) { matches.append(match) }
            }
            check(matches.count == 1 && matches[0].emphasis == emphasis
                  && matches[0].range == NSRange(location: prefix.utf16.count, length: keys.utf16.count)
                  && matches[0].contentRange == NSRange(location: prefix.utf16.count + marker.count, length: content.utf16.count),
                  "\(marker) finishes once on the final closing keystroke with UTF-16 ranges")
        }
        for literal in [#"\*escaped*"#, #"**open\**"#, "snake_case_more_", "_ leading_",
                        "*trailing *", "*first\nsecond*", "`**literal**", "half***", "old **done** then**"] {
            check(MarkdownShortcut.match(in: literal as NSString, at: literal.utf16.count) == nil,
                  "literal input stays intact: \(literal.debugDescription)")
        }
        let inside = "use `a * b` here"
        let insertion = (inside as NSString).range(of: "` here").location + 1
        let match = MarkdownShortcut.match(in: inside as NSString, at: insertion)
        check(match?.emphasis == .code && match?.contentRange == NSRange(location: 5, length: 5),
              "inline code can be completed in the middle of a letter")
    }

    static func checkMarkdownImport(in temporary: URL) throws {
        let model = AppModel(defaults: MemoryDefaults(), defaultRootURL: temporary.appendingPathComponent("Imports"),
                             schedulesAutosave: false)
        let example = "\n> - [**label**](https://example.com/a_(b))\r\n\n~~~swift\n*literal*\n~~~\n    **example**\n\\*escaped*"
        let source = "# **Heading**\nBold **one *two* end** and `a**b`." + example
        let file = temporary.appendingPathComponent("Handwritten.MD")
        try source.write(to: file, atomically: true, encoding: .utf8)
        try model.importText(from: file)
        let expected = "# Heading\nBold one two end and a**b." + example
        check(model.currentText == expected, "Markdown import retains block prefixes, links, fences, escapes and line endings")
        let ascii = expected as NSString
        let runs = [("Heading", TextEmphasis.bold), ("one ", .bold), ("two", [.bold, .italic]), (" end", .bold), ("a**b", .code)]
        check(model.selectedPage?.formatting == runs.map { word, style in
            let range = ascii.range(of: word)
            return TextFormatRun(location: range.location, length: range.length, emphasis: style)
        }, "nested Markdown import restores independent editable spans")

        let plain = temporary.appendingPathComponent("Handwritten.txt")
        try source.write(to: plain, atomically: true, encoding: .utf8)
        try model.importText(from: plain)
        check(model.currentText.utf8.elementsEqual(source.utf8) && model.selectedPage?.formatting == [],
              "plain-text import retains typed markers verbatim")

        let word = "🖋_x*<&>"
        let literal = "`x` &"
        let richText = "pre" + word + "fix " + literal
        let original = Page(text: richText, formatting: [
            TextFormatRun(location: 3, length: word.utf16.count, emphasis: [.bold, .italic, .underline]),
            TextFormatRun(location: richText.utf16.count - literal.utf16.count, length: literal.utf16.count, emphasis: .code)
        ])
        let imported = Page(markdown: original.markdownText)
        check(imported.text == original.text && imported.formatting == original.formatting,
              "exported intraword underline, combined emphasis, escaped punctuation and backticks round trip")

        let endings: [(String, TextEmphasis)] = [
            ("Mum types 4*", .bold), ("two stars**", .italic), ("ends in ~~", .strikethrough),
            (#"literal \*"#, .bold), (#"ends in \"#, .code)
        ]
        for (body, emphasis) in endings {
            let styled = Page(text: body, formatting: [
                TextFormatRun(location: 0, length: body.utf16.count, emphasis: emphasis)
            ])
            let reopened = Page(markdown: styled.markdownText)
            check(reopened.text == body && reopened.formatting == styled.formatting,
                  "a closing delimiter next to literal punctuation preserves the text and style of \(body)")
        }
    }

    static func formattingSurvivesRestart(in temporary: URL) throws {
        let root = temporary.appendingPathComponent("Formatted letters")
        let defaults = MemoryDefaults()
        let model = AppModel(defaults: defaults, defaultRootURL: root, schedulesAutosave: false)
        let words = "A🖋 letter"
        model.createPage(text: words)
        let repository = try PageRepository(rootURL: root)
        let file = repository.fileURL(for: model.selectedID!)
        let plainData = try Data(contentsOf: file)
        var json = try JSONSerialization.jsonObject(with: plainData) as! [String: Any]
        check(json["formatting"] == nil, "plain letters retain the original JSON fields")
        let legacy = try repository.load().pages.first { $0.id == model.selectedID }
        check(legacy?.text == words && legacy?.formatting == [], "legacy letters load without emphasis")

        let pen = TextFormatRun(location: 1, length: 2, emphasis: [.bold, .italic])
        let word = TextFormatRun(location: 4, length: 6, emphasis: .underline)
        model.edit(model.selectedID!, text: words, formatting: [pen, word])
        check(model.isDirty && model.flush(), "an emphasis-only edit is saved")
        let reopened = AppModel(defaults: defaults, defaultRootURL: root, schedulesAutosave: false)
        check(reopened.currentText == words && reopened.selectedPage?.formatting == [pen, word],
              "combined emphasis, UTF-16 ranges and plain words survive a restart")
        reopened.edit(reopened.selectedID!, text: words, formatting: [pen, word])
        check(!reopened.isDirty, "identical words and emphasis retain the saved state")
        reopened.edit(reopened.selectedID!, text: words, formatting: [])
        check(reopened.isDirty && reopened.flush(), "clearing emphasis is saved")
        let cleared = try repository.load().pages.first { $0.id == model.selectedID }
        check(cleared?.formatting == [], "reopening restores cleared emphasis")

        json["formatting"] = [
            ["location": -1, "length": 1, "emphasis": 1],
            ["location": 2, "length": 1, "emphasis": 2],
            ["location": 4, "length": 6, "emphasis": 4],
            ["location": 9, "length": Int.max, "emphasis": 1]
        ]
        try JSONSerialization.data(withJSONObject: json).write(to: file, options: .atomic)
        let repaired = try repository.load().pages.first { $0.id == model.selectedID }
        check(repaired?.text == words && repaired?.formatting == [word],
              "invalid UTF-16 ranges leave the letter and its valid emphasis readable")
    }

    static func letterSeals(in temporary: URL) throws {
        let root = temporary.appendingPathComponent("Sealed letters")
        let defaults = MemoryDefaults()
        let model = AppModel(defaults: defaults, defaultRootURL: root, schedulesAutosave: false)
        model.createPage(text: "Dear Ria,\nLove from home.")
        let firstID = model.selectedID!
        let format = [TextFormatRun(location: 5, length: 3, emphasis: .italic)]
        model.edit(firstID, text: model.currentText, formatting: format)
        let original = model.selectedPage!
        let seal = LetterSeal(text: "With love", shape: .oval, color: .forest)
        model.openSealEditor()
        check(model.sealEditorPage?.id == firstID, "the seal editor opens for the selected letter")
        model.setSeal(seal, for: firstID)
        check(model.isDirty && model.flush(), "applying a seal saves the letter")
        model.createPage(text: "   ")
        model.openSealEditor()
        let blankID = model.selectedID!
        model.setSeal(seal, for: blankID)
        model.setSeal(nil, for: firstID)
        check(model.sealEditorPage == nil && model.selectedPage?.seal == nil && !model.isDirty,
              "switching dismisses the seal editor and rejects stale or blank-letter changes")

        let reopened = AppModel(defaults: defaults, defaultRootURL: root, schedulesAutosave: false)
        reopened.select(firstID)
        let saved = reopened.selectedPage!
        check(saved.seal == seal && saved.text == original.text && saved.formatting == original.formatting &&
              saved.wordCount == original.wordCount && saved.characterCount == original.characterCount,
              "a seal survives restart on its own letter without changing its writing, formatting, or counts")
        let revised = LetterSeal(shape: .scalloped, color: .navy, emblemPNG: Data(base64Encoded: star))
        reopened.setSeal(revised, for: firstID)
        check(reopened.flush(), "replacing an inscription with an emblem saves the letter")
        let reloaded = try PageRepository(rootURL: root).load().pages.first { $0.id == firstID }
        check(reloaded?.seal?.emblemPNG?.base64EncodedString() == star, "the saved image is self-contained")
        reopened.moveToTrash(firstID)
        check(reopened.deletedPages().first { $0.id == firstID }?.seal == revised, "an edited seal follows its letter into trash")
        reopened.restore(firstID)
        reopened.select(firstID)
        check(reopened.selectedPage?.seal == revised, "restoring the letter restores its edited seal")
        reopened.setSeal(nil, for: firstID)
        check(reopened.isDirty && reopened.flush(), "removing a seal saves the change")

        let file = try PageRepository(rootURL: root).fileURL(for: firstID)
        var legacy = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        check(legacy["seal"] == nil, "letters without a seal keep the original saved format")
        let whitespace = "\n\t\u{00A0}"
        for blank in ["", whitespace] {
            reopened.edit(firstID, text: "One last line.")
            reopened.setSeal(revised, for: firstID)
            reopened.edit(firstID, text: "Another closing.")
            check(reopened.selectedPage?.seal == revised, "replacing the writing keeps the seal")
            reopened.edit(firstID, text: blank)
            check(reopened.selectedPage?.seal == nil && reopened.selectedPage?.markdownText == blank && reopened.flush(),
                  "clearing the writing removes the seal from the letter, export and save")
            let reader = AppModel(defaults: defaults, defaultRootURL: root, schedulesAutosave: false)
            check(reader.selectedPage?.id == firstID && reader.selectedPage?.canApplySeal == false && reader.selectedPage?.seal == nil,
                  "reopened blank letters stay unsealed")
            reopened.edit(firstID, text: "A new beginning.")
            check(reopened.selectedPage?.seal == nil && reopened.flush(), "new writing starts without the cleared seal")
        }
        var oversized = Data(base64Encoded: star)!
        oversized[19] = 193
        for metadata: Any? in [nil, ["text": "Unknown wax", "shape": "unknown", "color": "navy"], 4,
                               ["text": "Sealed", "shape": "oval", "color": "navy", "emblemPNG": "AAAA"],
                               ["text": "Sealed", "shape": "oval", "color": "navy", "emblemPNG": oversized.base64EncodedString()]] {
            legacy["seal"] = metadata
            try JSONSerialization.data(withJSONObject: legacy).write(to: file, options: .atomic)
            let reader = AppModel(defaults: defaults, defaultRootURL: root, schedulesAutosave: false)
            check(reader.selectedPage?.id == firstID && reader.selectedPage?.seal == nil &&
                  reader.selectedPage?.text == original.text && reader.selectedPage?.formatting == format,
                  "missing or unreadable seal metadata leaves the saved letter intact")
        }
        legacy["text"] = whitespace
        legacy["seal"] = ["text": "With love", "shape": "oval", "color": "forest"]
        try JSONSerialization.data(withJSONObject: legacy).write(to: file, options: .atomic)
        let oldBlank = AppModel(defaults: defaults, defaultRootURL: root, schedulesAutosave: false).selectedPage
        check(oldBlank?.text == whitespace && oldBlank?.seal == nil && oldBlank?.plainText == whitespace,
              "opening an older blank sealed letter keeps its whitespace and clears the stale seal")
    }

    static func privateTitles(in temporary: URL) throws {
        let root = temporary.appendingPathComponent("Private titles")
        let repository = try PageRepository(rootURL: root)
        let id = UUID()
        let letter: [String: Any] = [
            "id": id.uuidString, "createdAt": "2020-01-02T12:00:00Z", "modifiedAt": "2021-03-04T12:00:00Z",
            "text": "Dear Mum,\nHappy birthday."
        ]
        try JSONSerialization.data(withJSONObject: letter).write(to: repository.fileURL(for: id))
        let defaults = MemoryDefaults()
        let model = AppModel(defaults: defaults, defaultRootURL: root, schedulesAutosave: false)
        check(model.selectedPage?.title == "Dear Mum," && model.selectedPage?.privateTitle == nil,
              "letters saved before private titles use their opening line")
        model.edit(model.selectedID!, text: model.currentText, formatting: [TextFormatRun(location: 0, length: 4, emphasis: .bold)])
        let original = model.selectedPage!
        model.createPage(text: "Another letter")
        let activeID = model.selectedID
        model.showLibrary = true
        let title = "Mum’s birthday"
        model.rename(id, to: "  \(title)  ")
        check(model.selectedID == activeID && model.showLibrary, "renaming another letter keeps the desk and letter box in place")
        let renamed = model.pages.first { $0.id == id }!
        check(renamed.title == title && renamed.privateTitle == title, "a trimmed private title labels the letter")
        check(renamed.createdAt == original.createdAt && renamed.modifiedAt == original.modifiedAt,
              "renaming preserves the letter's writing dates")
        check(renamed.text == original.text && renamed.formatting == original.formatting &&
              renamed.markdownText == original.markdownText && renamed.exportName == "Dear Mum,",
              "renaming preserves the formatted letter and excludes its private title from exports and their filenames")
        check(model.flush(), "the private title saves")

        let reopened = AppModel(defaults: defaults, defaultRootURL: root, schedulesAutosave: false)
        check(reopened.pages.first { $0.id == id }?.privateTitle == title, "the private title survives relaunch")
        reopened.moveToTrash(id)
        check(reopened.deletedPages().first { $0.id == id }?.title == title, "Recently Deleted shows the private title")
        reopened.restore(id)
        reopened.select(id)
        reopened.edit(reopened.selectedID!, text: "A new opening")
        check(reopened.selectedPage?.title == title, "the restored title stays attached when the opening line is edited")
        reopened.rename(id, to: " \t ")
        check(reopened.flush(), "clearing the private title saves")
        let cleared = try repository.load().pages.first { $0.id == id }
        check(cleared?.title == "A new opening" && cleared?.privateTitle == nil,
              "clearing the title restores the current opening line across reloads")
    }

    static func successfulCopyAndRestart(in temporary: URL) throws {
        let oldRoot = temporary.appendingPathComponent("Original")
        let newRoot = temporary.appendingPathComponent("Custom Library")
        let defaults = MemoryDefaults()
        let model = AppModel(defaults: defaults, defaultRootURL: oldRoot, schedulesAutosave: false)
        check(model.storageAvailable, "default library is available")
        check(model.rootURL == oldRoot, "injected default root is used")
        check(defaults.string(forKey: locationKey) == nil, "startup does not invent a custom path")
        check(model.pages.count == 1, "first launch creates welcome letter")
        let id = model.selectedID!
        model.edit(model.selectedID!, text: "First saved version")
        check(model.flush(), "initial edit saves")
        model.createPage(text: "A deleted letter")
        let deletedID = model.selectedID!
        model.moveToTrash(deletedID)
        check(model.deletedPages().map(\.id).contains(deletedID), "deleted letter is prepared")
        model.select(id)
        model.preferences.fontSize = 23
        model.preferences.soundEnabled = false
        let savedPreferences = defaults.data(forKey: "writing-preferences-v1")
        let recovery = oldRoot.appendingPathComponent("Recovery")
        try fm.createDirectory(at: recovery, withIntermediateDirectories: false)
        let recoveryBytes = Data("preserved damaged bytes".utf8)
        try recoveryBytes.write(to: recovery.appendingPathComponent("original.damaged"))
        model.edit(model.selectedID!, text: "Latest unsaved writing before the move\nनमस्ते 世界")
        check(model.isDirty, "pending edits exist before relocation")
        let latestText = model.currentText
        check(model.changeStorageLocation(to: newRoot), "relocation succeeds")
        check(model.rootURL.path == newRoot.resolvingSymlinksInPath().path, "current root changes to destination")
        check(defaults.string(forKey: locationKey) == model.rootURL.path, "successful location is persisted")
        check(!model.isDirty, "pending edits were flushed before copy")
        check(model.selectedID == id, "selected letter is unchanged")
        check(model.currentText == latestText, "in-memory writing is preserved")
        check(model.storageMessage?.contains(oldRoot.path) == true, "success identifies retained original")
        check(model.saveState == "Saved on this Mac", "successful move keeps truthful saved status")
        check(defaults.data(forKey: "writing-preferences-v1") == savedPreferences, "appearance preferences remain unchanged")
        let original = try PageRepository(rootURL: oldRoot)
        let copied = try PageRepository(rootURL: newRoot)
        let originalReport = try original.load()
        let copiedReport = try copied.load()
        check(originalReport.pages.first(where: { $0.id == id })?.text == latestText, "original includes final flushed edit")
        check(copiedReport.pages.first(where: { $0.id == id })?.text == latestText, "copy includes final flushed edit")
        check(model.deletedPages().map(\.id).contains(deletedID), "deleted letter survives relocation")
        check(fm.fileExists(atPath: copied.fileURL(for: id).appendingPathExtension("bak").path), "previous valid copy survives relocation")
        let copiedRecovery = try Data(contentsOf: newRoot.appendingPathComponent("Recovery/original.damaged"))
        check(copiedRecovery == recoveryBytes, "recovery bytes survive relocation")

        model.edit(model.selectedID!, text: "Writing after the move")
        check(model.flush(), "future saves succeed")
        let originalAfterEdit = try original.load()
        let copiedAfterEdit = try copied.load()
        check(originalAfterEdit.pages.first(where: { $0.id == id })?.text == latestText, "old copy receives no future edits")
        check(copiedAfterEdit.pages.first(where: { $0.id == id })?.text == "Writing after the move", "new location receives future edits")
        model.restore(deletedID)
        check(model.pages.contains(where: { $0.id == deletedID }), "restore works after relocation")
        check(!model.deletedPages().contains(where: { $0.id == deletedID }), "restore removes from new trash")
        let originalTrash = try original.load(inTrash: true)
        check(originalTrash.pages.contains(where: { $0.id == deletedID }), "restore does not mutate old copy")
        model.moveToTrash(deletedID)
        check(!model.pages.contains(where: { $0.id == deletedID }), "delete works after relocation")
        check(model.deletedPages().contains(where: { $0.id == deletedID }), "delete uses new trash")

        let restoredDefaults = MemoryDefaults(values: defaults.values)
        let unusedDefault = temporary.appendingPathComponent("Unused restart default")
        let reopened = AppModel(defaults: restoredDefaults, defaultRootURL: unusedDefault, schedulesAutosave: false)
        check(reopened.storageAvailable, "custom library opens on next model launch")
        check(reopened.rootURL.path == model.rootURL.path, "saved custom path wins over default")
        check(reopened.selectedID == id, "selection survives restart")
        check(reopened.currentText == "Writing after the move", "next launch loads custom writing")
        check(reopened.preferences.fontSize == 23 && !reopened.preferences.soundEnabled, "preferences survive restart")
        check(!fm.fileExists(atPath: unusedDefault.path), "restart does not create default library")

        let occupied = temporary.appendingPathComponent("Occupied")
        try fm.createDirectory(at: occupied, withIntermediateDirectories: false)
        let marker = occupied.appendingPathComponent("keep.txt")
        try Data("Keep me".utf8).write(to: marker)
        check(!reopened.changeStorageLocation(to: occupied), "nonempty destination is refused")
        check(reopened.rootURL.path == model.rootURL.path, "failed change retains current root")
        check(restoredDefaults.string(forKey: locationKey) == model.rootURL.path, "failed change retains persisted root")
        let markerBytes = try Data(contentsOf: marker)
        check(markerBytes == Data("Keep me".utf8), "existing destination data is untouched")
        check(reopened.storageMessage?.contains("not changed") == true, "failure is reported")
        reopened.edit(reopened.selectedID!, text: "Still writing to custom library")
        check(reopened.flush(), "current repository still saves after refusal")
        let reportAfterRefusal = try copied.load()
        check(reportAfterRefusal.pages.first(where: { $0.id == id })?.text == reopened.currentText, "failed change retains repository")
        check(!reopened.changeStorageLocation(to: reopened.rootURL), "same location is refused")
        check(reopened.storageAvailable, "refusal does not disable healthy storage")
    }

    static func missingLocation(in temporary: URL) throws {
        let missing = temporary.appendingPathComponent("Disconnected disk/Custom library")
        let fallback = temporary.appendingPathComponent("Must not create fallback")
        let defaults = MemoryDefaults(values: [locationKey: missing.path])
        let model = AppModel(defaults: defaults, defaultRootURL: fallback, schedulesAutosave: false)
        check(!model.storageAvailable, "missing custom location reports unavailable")
        check(model.rootURL.path == missing.path, "missing custom path remains selected")
        check(!fm.fileExists(atPath: missing.path), "missing custom path is not recreated")
        check(!fm.fileExists(atPath: fallback.path), "missing custom path does not fall back")
        check(model.errorMessage?.contains(missing.path) == true, "startup error identifies missing path")
        check(defaults.string(forKey: locationKey) == missing.path, "startup failure retains preference")
        model.edit(model.selectedID!, text: "Unsaved emergency writing")
        check(model.isDirty, "writing while unavailable stays dirty")
        check(!model.flush(), "unavailable storage does not report successful save")
        check(model.currentText == "Unsaved emergency writing", "unsaved text remains in memory")
        let destination = temporary.appendingPathComponent("Unavailable change destination")
        check(!model.changeStorageLocation(to: destination), "unavailable library cannot be silently abandoned")
        check(!fm.fileExists(atPath: destination.path), "unavailable change does not create destination")

        let partial = temporary.appendingPathComponent("Incomplete library")
        try fm.createDirectory(at: partial, withIntermediateDirectories: false)
        try fm.createDirectory(at: partial.appendingPathComponent("Letters"), withIntermediateDirectories: false)
        let partialModel = AppModel(defaults: MemoryDefaults(values: [locationKey: partial.path]),
                                    defaultRootURL: fallback, schedulesAutosave: false)
        check(!partialModel.storageAvailable, "incomplete custom library reports unavailable")
        check(!fm.fileExists(atPath: partial.appendingPathComponent("Recently Deleted").path), "incomplete custom library is not reinitialized")
    }

    static func failedPendingSave(in temporary: URL) throws {
        let source = temporary.appendingPathComponent("Save failure source")
        let defaults = MemoryDefaults()
        let model = AppModel(defaults: defaults, defaultRootURL: source, schedulesAutosave: false)
        let letters = source.appendingPathComponent("Letters")
        let preserved = source.appendingPathComponent("Preserved Letters")
        try fm.moveItem(at: letters, to: preserved)
        try Data("A file blocks the Letters directory".utf8).write(to: letters)
        model.edit(model.selectedID!, text: "This pending edit must not be lost")
        let destination = temporary.appendingPathComponent("Must not copy after save failure")
        check(!model.changeStorageLocation(to: destination), "failed pending save aborts location change")
        check(model.rootURL == source, "save failure keeps root")
        check(defaults.string(forKey: locationKey) == nil, "save failure does not persist new location")
        check(model.isDirty, "failed edit remains dirty")
        check(model.currentText == "This pending edit must not be lost", "failed edit stays in memory")
        check(model.saveState.contains("Save failed"), "failed edit is not labeled saved")
        check(model.storageMessage?.contains("pending writing could not be saved") == true, "location failure explains pending save")
        check(!fm.fileExists(atPath: destination.path), "save failure aborts before creating destination")
        check(fm.fileExists(atPath: preserved.path), "prior saved letters remain preserved")
    }

    static func restoreExternallyDeletedLetter(in temporary: URL) throws {
        final class Editor: LetterEditor {
            var displayed: Page?
            var selection: NSRange?
            var currentSheetIndex: (() -> Int)?
            var onSelectSheet: ((Int) -> Void)?
            var onPasteSheets: ((NSRange, String, [TextFormatRun]) -> Void)?
            func turnSheet(_ page: Page, from previous: Int) {
                fatalError("Restoring a letter must reset the native buffer")
            }
            func displaySheetEdit(_ page: Page, selection: NSRange, action: String, undo: @escaping @MainActor () -> Void) {
                fatalError("Restoring a letter must reset the native buffer")
            }
            func commitComposition() {}
            func display(_ page: Page, forceSwitch: Bool) { if forceSwitch { displayed = page } }
        }
        let root = temporary.appendingPathComponent("External deletion")
        let defaults = MemoryDefaults()
        let model = AppModel(defaults: defaults, defaultRootURL: root, schedulesAutosave: false)
        let id = model.selectedID!
        model.edit(id, text: "Early draft")
        model.addSheet()
        model.edit(id, text: "Old ending")
        check(model.flush(), "saved the original two-page draft")
        let editor = Editor()
        model.editor = editor
        let external = try PageRepository(rootURL: root)
        let stale = try PageRepository(rootURL: root)
        _ = try stale.load()
        var updated = try external.load().pages.first!
        updated.text = "Newer passage"
        updated.setPrivateTitle("From another device")
        updated.seal = LetterSeal(text: "Signed")
        try external.save(updated)
        try external.moveToTrash(id)
        do {
            _ = try stale.restore(id)
            check(false, "a client with the older open letter must opt into refreshing it")
        } catch RepositoryError.changedOnDisk {}
        check(model.deletedPages().first?.text == updated.text, "the external deletion appears in Recently Deleted")
        model.restore(id)
        check(model.pages.count == 1 && model.selectedID == id && model.selectedSheet == updated
              && model.sheetIndex == 0 && editor.displayed == updated && !model.isDirty,
              "restore refreshes the active letter and editor even when the sheet count shrinks")
        for suffix in ["X", "Y"] {
            model.edit(id, text: model.selectedSheet!.text + suffix)
            check(model.flush(), "edits after restore save normally")
        }
        let reopened = AppModel(defaults: defaults, defaultRootURL: root, schedulesAutosave: false)
        let backup = external.fileURL(for: id).appendingPathExtension("bak")
        let previous = try JSONSerialization.jsonObject(with: Data(contentsOf: backup)) as! [String: Any]
        check(reopened.currentText == "Newer passageXY" && previous["text"] as? String == "Newer passageX",
              "the restored passage survives both saves in the primary and backup")

        var newer = try external.load().pages.first!
        newer.text = "External second revision"
        try external.save(newer)
        try external.moveToTrash(id)
        reopened.edit(id, text: "Local unsaved edits")
        reopened.restore(id)
        check(reopened.errorMessage?.contains("Export") == true && reopened.isDirty &&
              reopened.currentText == "Local unsaved edits", "a dirty restore keeps local edits and explains recovery")
        check(!reopened.flush() && reopened.deletedPages().first?.text == newer.text &&
              !fm.fileExists(atPath: external.fileURL(for: id).path),
              "the deleted copy and revision remain protected against subsequent autosave")
    }

    static let retention: TimeInterval = 30 * 24 * 60 * 60

    static func retentionStartupAndLegacyGrace(in temporary: URL) throws {
        let root = temporary.appendingPathComponent("Retention startup")
        let repo = try PageRepository(rootURL: root)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = StorageFixtureClock(start)
        var active = Page(text: "Active letter remains")
        try repo.save(active)
        active.text = "Current active writing"
        try repo.save(active)
        let activeBytes = try Data(contentsOf: repo.fileURL(for: active.id))
        let activeBackup = repo.fileURL(for: active.id).appendingPathExtension("bak")
        let activeBackupBytes = try Data(contentsOf: activeBackup)
        let created = start.addingTimeInterval(-2 * retention)
        var expired = Page(createdAt: created, text: "Expired previous version")
        try repo.save(expired)
        expired.text = "Expired latest version"
        try repo.save(expired)
        try repo.moveToTrash(expired.id, at: start.addingTimeInterval(-retention))
        let recent = Page(createdAt: created, text: "One second remains")
        try repo.save(recent)
        try repo.moveToTrash(recent.id, at: start.addingTimeInterval(-retention + 1))
        let legacy = Page(createdAt: Date(timeIntervalSince1970: 10), text: "Legacy deleted letter")
        try repo.save(legacy)
        try fm.moveItem(at: repo.fileURL(for: legacy.id), to: repo.fileURL(for: legacy.id, inTrash: true))
        try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 10)],
                             ofItemAtPath: repo.fileURL(for: legacy.id, inTrash: true).path)
        let legacyBytes = try Data(contentsOf: repo.fileURL(for: legacy.id, inTrash: true))

        let model = AppModel(defaults: MemoryDefaults(), defaultRootURL: root,
                             schedulesAutosave: false, nowProvider: { clock.now })
        check(model.storageAvailable, "retention startup preserves healthy storage")
        check(!fm.fileExists(atPath: repo.fileURL(for: expired.id, inTrash: true).path), "startup removes a letter at exactly 30 days")
        check(!fm.fileExists(atPath: repo.fileURL(for: expired.id, inTrash: true).appendingPathExtension("bak").path), "startup removes the expired deleted letter's backup")
        check(fm.fileExists(atPath: repo.fileURL(for: recent.id, inTrash: true).path), "startup retains a letter before its deadline")
        check(fm.fileExists(atPath: repo.fileURL(for: legacy.id, inTrash: true).path), "legacy letter gets a fresh grace period despite old edit and file dates")
        let retainedLegacyBytes = try Data(contentsOf: repo.fileURL(for: legacy.id, inTrash: true))
        check(retainedLegacyBytes == legacyBytes, "legacy grace period does not rewrite letter content")
        let retainedActive = try Data(contentsOf: repo.fileURL(for: active.id))
        let retainedActiveBackup = try Data(contentsOf: activeBackup)
        check(retainedActive == activeBytes && retainedActiveBackup == activeBackupBytes, "cleanup does not alter active writing or its previous saved copy")
        check(model.pages.map(\.id) == [active.id], "startup loads only the existing active letter")
        clock.now = start.addingTimeInterval(retention - 1)
        model.performTrashMaintenance(force: true)
        check(fm.fileExists(atPath: repo.fileURL(for: legacy.id, inTrash: true).path), "legacy grace lasts the full 30 days")
        clock.now = start.addingTimeInterval(retention)
        model.performTrashMaintenance(force: true)
        check(!fm.fileExists(atPath: repo.fileURL(for: legacy.id, inTrash: true).path), "legacy letter expires after its own 30-day grace period")
    }

    static func retentionMaintenanceSchedule(in temporary: URL) throws {
        let root = temporary.appendingPathComponent("Retention maintenance")
        let start = Date(timeIntervalSince1970: 1_810_000_000)
        let clock = StorageFixtureClock(start)
        let model = AppModel(defaults: MemoryDefaults(), defaultRootURL: root,
                             schedulesAutosave: false, nowProvider: { clock.now })
        let deletedID = model.selectedID!
        model.moveToTrash(deletedID)
        let repo = try PageRepository(rootURL: root)
        let deletedFile = repo.fileURL(for: deletedID, inTrash: true)
        check(fm.fileExists(atPath: deletedFile.path), "new deletion starts retained")
        clock.now = start.addingTimeInterval(retention - 600)
        model.performTrashMaintenance(force: true)
        let revisionBeforeExpiry = model.trashRevision
        clock.now = start.addingTimeInterval(retention + 1)
        model.performTrashMaintenance()
        check(fm.fileExists(atPath: deletedFile.path), "periodic maintenance is throttled within an hour")
        check(model.trashRevision == revisionBeforeExpiry, "skipped maintenance does not signal a false deletion")
        clock.now = start.addingTimeInterval(retention + 3000)
        model.performTrashMaintenance()
        check(!fm.fileExists(atPath: deletedFile.path), "next hourly maintenance removes expired writing")
        check(model.trashRevision > revisionBeforeExpiry, "successful cleanup publishes a trash refresh")
        check(model.storageAvailable && model.saveState == "Saved on this Mac", "cleanup leaves active autosave healthy")
    }

    static func retentionRestoreAndDeleteAgain(in temporary: URL) throws {
        let root = temporary.appendingPathComponent("Retention restoration")
        let start = Date(timeIntervalSince1970: 1_820_000_000)
        let clock = StorageFixtureClock(start)
        let model = AppModel(defaults: MemoryDefaults(), defaultRootURL: root,
                             schedulesAutosave: false, nowProvider: { clock.now })
        let id = model.selectedID!
        model.edit(model.selectedID!, text: "Restore this writing")
        check(model.flush(), "restorable writing is saved")
        let savedReport = try PageRepository(rootURL: root).load()
        let originalModifiedAt = savedReport.pages.first(where: { $0.id == id })!.modifiedAt
        model.moveToTrash(id)
        clock.now = start.addingTimeInterval(retention - 1)
        model.restore(id)
        check(model.pages.contains(where: { $0.id == id && $0.text == "Restore this writing" }), "restore works just before the deadline")
        check(model.pages.first(where: { $0.id == id })?.modifiedAt == originalModifiedAt, "restoration does not change the letter's edit date")
        clock.now = start.addingTimeInterval(retention + 1)
        model.performTrashMaintenance(force: true)
        let repo = try PageRepository(rootURL: root)
        check(fm.fileExists(atPath: repo.fileURL(for: id).path), "restored letter survives its previous expiry date")
        model.moveToTrash(id)
        let secondDeletion = clock.now
        clock.now = secondDeletion.addingTimeInterval(retention - 1)
        model.performTrashMaintenance(force: true)
        check(fm.fileExists(atPath: repo.fileURL(for: id, inTrash: true).path), "deleting again starts a new full retention period")
        clock.now = secondDeletion.addingTimeInterval(retention)
        model.performTrashMaintenance(force: true)
        check(!fm.fileExists(atPath: repo.fileURL(for: id, inTrash: true).path), "second deletion expires at its new deadline")
    }

    static func retentionOpeningAndExpiredRestore(in temporary: URL) throws {
        let root = temporary.appendingPathComponent("Retention list and restore")
        let start = Date(timeIntervalSince1970: 1_830_000_000)
        let clock = StorageFixtureClock(start)
        let model = AppModel(defaults: MemoryDefaults(), defaultRootURL: root,
                             schedulesAutosave: false, nowProvider: { clock.now })
        let first = model.selectedID!
        model.moveToTrash(first)
        clock.now = start.addingTimeInterval(retention - 60)
        model.performTrashMaintenance(force: true)
        clock.now = start.addingTimeInterval(retention)
        check(!model.deletedPages().contains(where: { $0.id == first }), "opening Recently Deleted forces cleanup even within the hourly throttle")
        let repo = try PageRepository(rootURL: root)
        check(!fm.fileExists(atPath: repo.fileURL(for: first, inTrash: true).path), "opening Recently Deleted removes the expired file")
        let second = model.selectedID!
        model.moveToTrash(second)
        let secondDeletion = clock.now
        clock.now = secondDeletion.addingTimeInterval(retention - 60)
        model.performTrashMaintenance(force: true)
        let activeIDs = model.pages.map(\.id)
        clock.now = secondDeletion.addingTimeInterval(retention)
        model.restore(second)
        check(model.pages.map(\.id) == activeIDs, "an expired restore cannot bring the letter into active writing")
        check(!fm.fileExists(atPath: repo.fileURL(for: second).path), "expired restore does not recreate an active file")
        check(!fm.fileExists(atPath: repo.fileURL(for: second, inTrash: true).path), "restore action enforces the deletion deadline")
    }

    static func retentionAfterLocationChange(in temporary: URL) throws {
        let originalRoot = temporary.appendingPathComponent("Retention old library")
        let customRoot = temporary.appendingPathComponent("Retention custom library")
        let start = Date(timeIntervalSince1970: 1_840_000_000)
        let clock = StorageFixtureClock(start)
        let defaults = MemoryDefaults()
        let model = AppModel(defaults: defaults, defaultRootURL: originalRoot,
                             schedulesAutosave: false, nowProvider: { clock.now })
        let id = model.selectedID!
        model.moveToTrash(id)
        clock.now = start.addingTimeInterval(retention / 2)
        check(model.changeStorageLocation(to: customRoot), "library with retained letters can change location")
        let original = try PageRepository(rootURL: originalRoot)
        let copied = try PageRepository(rootURL: customRoot)
        check(fm.fileExists(atPath: original.fileURL(for: id, inTrash: true).path), "relocation preserves the old deleted letter")
        check(fm.fileExists(atPath: copied.fileURL(for: id, inTrash: true).path), "relocation copies the retained deleted letter")
        clock.now = start.addingTimeInterval(retention)
        let restoredDefaults = MemoryDefaults(values: defaults.values)
        let unusedDefault = temporary.appendingPathComponent("Retention restart unused")
        let reopened = AppModel(defaults: restoredDefaults, defaultRootURL: unusedDefault,
                                schedulesAutosave: false, nowProvider: { clock.now })
        check(reopened.storageAvailable, "custom location stays available during startup cleanup")
        check(!fm.fileExists(atPath: copied.fileURL(for: id, inTrash: true).path), "custom location preserves the original deletion deadline across copy and restart")
        check(fm.fileExists(atPath: original.fileURL(for: id, inTrash: true).path), "cleanup never revisits the old library safety copy")
        check(!fm.fileExists(atPath: unusedDefault.path), "custom cleanup does not create or touch a fallback library")
    }
}
