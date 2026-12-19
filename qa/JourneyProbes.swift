import Foundation
import InkrailCore

/// Regression checks on synthetic letters. Fail by throwing so defer cleans up the temporary folder.
@main @MainActor
private enum JourneyProbes {
    private struct Failure: Error, CustomStringConvertible { let description: String }
    static func check(_ passed: Bool, _ message: String) throws {
        guard passed else { throw Failure(description: message) }
    }

    static func main() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("Inkrail-QA-\(UUID())")
        try fm.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: base) }
        try restore(base.appendingPathComponent("restore"))
        try retention(base.appendingPathComponent("retention"))
        try conflict(base.appendingPathComponent("conflict"))
        try unavailable(base.appendingPathComponent("unavailable"))
        try interchange(base.appendingPathComponent("interchange"))
        try exportLifecycle(base.appendingPathComponent("exports"))
        print("PASS: recovery, offline drafts, autosave, text transfer, previews, counts, names and pending exports.")
    }

    static func open(_ root: URL) -> AppModel {
        AppModel(defaults: MemoryDefaults(), defaultRootURL: root, schedulesAutosave: false)
    }

    static func restore(_ root: URL) throws {
        let desk = open(root)
        let id = desk.selectedID!
        desk.edit(id, text: "Early draft")
        try check(desk.saveNow(), "Could not save the initial draft")
        let external = try PageRepository(rootURL: root)
        var synced = try external.load().pages.first!
        synced.text = "Newer passage"
        synced.modifiedAt = Date()
        try external.save(synced)
        try external.moveToTrash(id)
        try check(desk.deletedPages().first?.text == "Newer passage", "Newer passage missing from trash")
        desk.restore(id)
        try check(desk.currentText == "Newer passage" && desk.selectedSheet?.text == "Newer passage", "Stale desk after restore")
        for letter in ["X", "Y"] {
            desk.edit(id, text: desk.currentText + letter)
            try check(desk.flush(), "Could not save after restore")
        }
        let disk = try external.load().pages.first(where: { $0.id == id })
        let url = external.fileURL(for: id).appendingPathExtension("bak")
        let backup = try? JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        try check(disk?.text == "Newer passageXY" && backup?["text"] as? String == "Newer passageX",
                  "The restored passage was lost after two saves")
    }

    static func retention(_ root: URL) throws {
        let library = try PageRepository(rootURL: root)
        let now = Date()
        for seconds in [now.timeIntervalSince1970, 0, -1e25] {
            let page = Page(text: "Created today")
            try library.save(page)
            try library.moveToTrash(page.id, at: now)
            let receipt = library.trashURL.appendingPathComponent(page.id.uuidString + ".trashinfo")
            let record: [String: Any] = ["version": 1, "id": page.id.uuidString, "deletedAt": seconds]
            try JSONSerialization.data(withJSONObject: record).write(to: receipt, options: .atomic)
            let cleanup = try library.cleanupRecentlyDeleted(now: now)
            try check(!cleanup.removedIDs.contains(page.id), "Fresh letter expired for timestamp \(seconds)")
            try check(cleanup.warnings.isEmpty == (seconds == now.timeIntervalSince1970), "Incorrect deletion warning")
        }
    }

    static func conflict(_ root: URL) throws {
        let desk = open(root)
        let first = desk.selectedID!
        desk.createPage(text: "Unrelated letter")
        let second = desk.selectedID!
        let external = try PageRepository(rootURL: root)
        var newer = try external.load().pages.first(where: { $0.id == first })!
        newer.text = "External change"
        try external.save(newer)
        desk.rename(first, to: "Private")
        try check(!desk.flush() && desk.errorMessage != nil, "Missing save conflict")
        desk.errorMessage = nil
        desk.moveToTrash(second)
        try check(desk.pages.contains { $0.id == second } && desk.errorMessage?.contains("Private") == true,
                  "Blocked deletion needs to identify the unsaved letter")
    }

    static func unavailable(_ root: URL) throws {
        let settings = MemoryDefaults()
        let desk = AppModel(defaults: settings, defaultRootURL: root, schedulesAutosave: false)
        let custom = root.appendingPathExtension("custom")
        let offline = root.appendingPathExtension("moved")
        try check(desk.changeStorageLocation(to: custom), "Could not set a custom library")
        try FileManager.default.moveItem(at: custom, to: offline)
        for text in ["A", "Ab", "Abc"] {
            desk.errorMessage = nil
            desk.edit(desk.selectedID!, text: text)
            try check(!desk.flush() && (desk.errorMessage != nil) == (text == "A"), "Save warning repeated for \(text)")
        }
        let reopened = AppModel(defaults: settings, defaultRootURL: root, schedulesAutosave: false)
        try check(!reopened.storageAvailable, "Missing location incorrectly available")
        reopened.edit(reopened.selectedID!, text: "First offline draft")
        reopened.createPage(text: "Second offline draft")
        let draft = reopened.selectedID
        let fresh = root.appendingPathExtension("fresh")
        try check(!reopened.locateLibrary(at: fresh) && !FileManager.default.fileExists(atPath: fresh.path),
                  "Locate created an empty replacement")
        try check(reopened.isDirty && reopened.selectedID == draft, "Failed Locate changed a pending draft")
        let conflict = try PageRepository(rootURL: root.appendingPathExtension("conflict"))
        let duplicate = Page(id: draft!, text: "Deleted elsewhere")
        try conflict.save(duplicate)
        try conflict.moveToTrash(duplicate.id)
        try check(!reopened.locateLibrary(at: conflict.rootURL) && reopened.isDirty,
                  "Locate ignored a matching ID in Recently Deleted")
        try check(try conflict.load(inTrash: true).pages.first?.text == duplicate.text, "Locate changed a deleted letter")
        try check(reopened.locateLibrary(at: offline) && reopened.storageAvailable && !reopened.isDirty,
                  "Could not reconnect the moved library and save offline drafts")
        let restored = AppModel(defaults: settings, defaultRootURL: root, schedulesAutosave: false)
        try check(restored.selectedID == draft && Set(restored.pages.map(\.text)) ==
                  [AppModel.welcomeText, "First offline draft", "Second offline draft"], "Lost writing after reconnect")
    }

    static func interchange(_ root: URL) throws {
        let desk = open(root)
        for (line, word) in [("Dear Name,", "Name"), ("Dear [Name],", "Name"),
                             ("Dear [unfinished Name", "Name"),
                             ("    Yours truly", "Yours"), ("\tYours truly", "Yours")] {
            let range = (line as NSString).range(of: word)
            let bold = TextFormatRun(location: range.location, length: range.length, emphasis: .bold)
            let original = Page(text: line, formatting: [bold])
            let copy = Page(markdown: original.markdownText)
            try check(line == copy.text && copy.formatting == [bold], "Markdown transfer changed \(line)")
        }
        let formula = Page(text: "6*7*8")
        try check(MarkdownShortcut.match(in: "6*7*", at: 4) == nil &&
                  Page(markdown: formula.markdownText).text == formula.text, "Multiplication became italics")
        let plain = Page(text: "A\u{c}B").plainText
        for delimiter in ["\n", "\r\n"] {
            let edited = plain.replacingOccurrences(of: "\n", with: delimiter)
            try check(Page(plainText: edited).sheets.map(\.text) == ["A", "B"], "Blank lines appeared at a page break")
        }
        for (suffix, contents) in [("rtf", #"{\rtf1\ansi Dear friend}"#), ("html", "<p>Dear friend</p>")] {
            let file = root.appendingPathComponent("letter." + suffix)
            try Data(contents.utf8).write(to: file)
            let count = desk.pages.count
            do {
                try desk.importText(from: file)
                throw Failure(description: "Accepted raw \(suffix) markup")
            } catch let error as NSError where error.domain == "Inkrail.Import" {
                try check(desk.pages.count == count, "Created a letter for unsupported input")
            }
        }
        for encoding in [String.Encoding.utf8, .utf16LittleEndian, .utf16BigEndian] {
            let file = root.appendingPathComponent("empty-\(encoding.rawValue).md")
            // String.write supplies the macOS text encoding attribute as well as the bytes.
            try "\u{feff}".write(to: file, atomically: true, encoding: encoding)
            try desk.importText(from: file)
            try check(desk.selectedPage?.wordCount == 0 && desk.selectedPage?.canApplySeal == false, "Invisible BOM counted")
            try "\u{feff}# Hello".write(to: file, atomically: true, encoding: encoding)
            try desk.importText(from: file)
            try check(desk.currentText == "# Hello", "BOM interfered with a heading")
        }
        for first in ["Hello ", "Hello. "] {
            let page = Page(text: first + String(repeating: "word ", count: 1500))
            try check(page.preview.count <= 243, "Unbounded letter preview")
        }
        let heading = Page(text: "# Hello")
        try check(heading.wordCount == 1 && heading.characterCount == 5, "Hidden marker counted")
        try check(Page(text: "~~~\n# Code\n~~~\u{c}## Hi").characterCount == 16, "Literal code or sheet count changed")
        try check(Page(text: "# ").characterCount == 2, "Visible unfinished heading was hidden")
        let name = Page(text: String(repeating: "👨‍👩‍👧‍👦", count: 64)).exportName + ".txt"
        try Data("sample".utf8).write(to: root.appendingPathComponent(name))
        try check(name.utf8.count <= 255 && name.hasPrefix("👨‍👩‍👧‍👦"), "Invalid export filename")
    }

    static func exportLifecycle(_ root: URL) throws {
        let model = open(root)
        var results: [Bool] = []
        try check(!model.waitForExports { results.append($0) }, "Quit blocked without an export")
        model.beginExport()
        model.beginExport()
        try check(model.waitForExports { results.append($0) }, "Quit did not wait for pending exports")
        model.finishExport(succeeded: true)
        try check(results.isEmpty, "Quit allowed before last write")
        model.finishExport(succeeded: true)
        try check(results == [true], "Quit was not resumed after success")
        model.beginExport()
        try check(model.waitForExports { results.append($0) }, "Missing quit callback")
        model.finishExport(succeeded: false)
        try check(results == [true, false], "Failed export did not cancel quit")
    }
}
