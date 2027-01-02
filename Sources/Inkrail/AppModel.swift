#if os(iOS)
import UIKit
#else
import AppKit
#endif
import Combine
import UniformTypeIdentifiers
import SwiftUI
import InkrailCore

extension Notification.Name {
    static let inkrailFocusEditor = Notification.Name("Inkrail.FocusEditor")
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var pages: [Page] = []
    // Keep the editor's local text and ranges ready for synchronous AppKit
    // callbacks. Only the whole letter goes to the library and exporters.
    private(set) var selectedSheets: [Page] = []
    @Published private(set) var sheetIndex = 0
    private var rememberedSheets: [UUID: Int] = [:]
    @Published private(set) var selectedID: UUID? {
        didSet {
            if selectedID != oldValue {
                polaroidEditorPage = nil
                sealEditorPage = nil
                interactiveExportPage = nil
                if let oldValue { rememberedSheets[oldValue] = sheetIndex }
                selectedSheets = selectedPage?.sheets ?? []
                let remembered = selectedID.flatMap { rememberedSheets[$0] } ?? 0
                sheetIndex = selectedSheets.indices.contains(remembered) ? remembered : 0
                if let selectedSheet { editor?.display(selectedSheet, forceSwitch: true) }
            }
        }
    }
    weak var editor: (any LetterEditor)? {
        didSet {
            editor?.currentSheetIndex = { [weak self] in self?.sheetIndex ?? 0 }
            editor?.onSelectSheet = { [weak self] in self?.selectSheet($0) }
            editor?.onPasteSheets = { [weak self] range, text, formatting in
                self?.pasteSheets(in: range, text: text, formatting: formatting)
            }
        }
    }
    @Published var paperSizeForExport: CGSize?
    @Published var preferences: WritingPreferences {
        didSet {
            if (oldValue.soundEnabled && !preferences.soundEnabled)
                || oldValue.typewriterSound != preferences.typewriterSound
                || (oldValue.soundVolume > 0 && preferences.soundVolume == 0) {
                SoundEngine.shared.stopAll()
            }
            if let bytes = try? JSONEncoder().encode(preferences) {
                defaults.set(bytes, forKey: "writing-preferences-v1")
            }
        }
    }
    @Published var showLibrary = false
    enum StudioRequest { case sound, storage, checkForUpdates }
    private(set) var studioRequest: StudioRequest?
    @Published var showStudio = false {
        didSet { if !showStudio { studioRequest = nil } }
    }
    func openStudio(_ request: StudioRequest) {
        studioRequest = request
        showStudio = true
    }
    @Published var sealEditorPage: Page?
    @Published var polaroidEditorPage: Page?
    @Published var interactiveExportPage: Page?
    @Published var focusMode = false
    @Published var errorMessage: String?
    #if os(iOS)
    static let savedMessage = "Saved on this iPad"
    let files = TabletFiles()
    #else
    static let savedMessage = "Saved on this Mac"
    #endif
    @Published private(set) var saveState = AppModel.savedMessage
    @Published private(set) var storageAvailable = true
    @Published private(set) var storageMessage: String?
    @Published private(set) var rootURL: URL
    @Published private(set) var trashRevision = 0
    @Published private(set) var trashMaintenanceWarning: String?

    private let defaults: UserDefaults
    private let nowProvider: () -> Date
    private static let storageLocationKey = "letter-storage-folder-v1"
    private var repository: PageRepository?
    private var dirty = Set<UUID>()
    private var lastSaveFailures: [UUID: String] = [:]
    private var saveWork: DispatchWorkItem?
    private var periodicSave: Timer?
    private var lastTrashMaintenance: Date?
    private var pendingExports = 0
    private var exportCompletion: ((Bool) -> Void)?

    // Register synchronously, before the task can be overtaken by a quit request.
    func beginExport() { pendingExports += 1 }

    func finishExport(succeeded: Bool) {
        pendingExports -= 1
        guard !succeeded || pendingExports == 0 else { return }
        let reply = exportCompletion
        exportCompletion = nil
        reply?(succeeded)
    }

    func waitForExports(_ completion: @escaping (Bool) -> Void) -> Bool {
        guard pendingExports > 0 else { return false }
        exportCompletion = completion
        return true
    }

    init(defaults: UserDefaults = .standard, defaultRootURL: URL? = nil,
         schedulesAutosave: Bool = true, nowProvider: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.nowProvider = nowProvider
        var prefs = defaults.data(forKey: "writing-preferences-v1")
            .flatMap { try? JSONDecoder().decode(WritingPreferences.self, from: $0) } ?? WritingPreferences()
        prefs.clamp()
        preferences = prefs
        #if os(iOS)
        let support = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let savedPath = defaults.string(forKey: Self.storageLocationKey)
        let localRoot = defaultRootURL ?? support.appendingPathComponent("Inkrail", isDirectory: true)
        rootURL = localRoot
        #else
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let savedPath = defaults.string(forKey: Self.storageLocationKey)
        rootURL = savedPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? defaultRootURL ?? support.appendingPathComponent("Inkrail", isDirectory: true)
        #endif
        do {
            #if os(iOS)
            if let savedPath {
                rootURL = URL(fileURLWithPath: savedPath, isDirectory: true)
                rootURL = try files.resolveLibrary(in: defaults)
            }
            #endif
            // A disconnected or renamed custom folder must never become a new,
            // empty library or silently fall back to the default location.
            if savedPath != nil { try LibraryLocation.validateExistingLibrary(at: rootURL) }
            let repo = try PageRepository(rootURL: rootURL)
            repository = repo
            let report = try repo.load()
            pages = report.pages
            if !report.warnings.isEmpty { errorMessage = report.warnings.joined(separator: "\n\n") }
            if let saved = defaults.string(forKey: "selected-letter"),
               let id = UUID(uuidString: saved), pages.contains(where: { $0.id == id }) {
                selectedID = id
            } else {
                selectedID = pages.first?.id
            }
            if pages.isEmpty { createPage(text: Self.welcomeText) }
        } catch {
            // Never pretend that an unwritable store is a successful autosave.
            repository = nil
            storageAvailable = false
            saveState = "Storage unavailable — export your writing"
            errorMessage = "Inkrail could not open its letters at \(rootURL.path). Reconnect the drive or use Locate Library in Storage settings. You can still write and export, but autosave is unavailable.\n\n\(error.localizedDescription)"
            let page = Page()
            pages = [page]
            selectedID = page.id
        }
        selectedSheets = selectedPage?.sheets ?? []
        performTrashMaintenance(force: true)
        if schedulesAutosave {
            periodicSave = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    _ = self.flush()
                    self.performTrashMaintenance()
                }
            }
        }
    }

    static let welcomeText = """
    A small room for your thoughts.

    No feeds. No noise.
    Just the next sentence.

    Make yourself at home.
    """

    var selectedPage: Page? { pages.first { $0.id == selectedID } }
    var selectedSheet: Page? { selectedSheets.indices.contains(sheetIndex) ? selectedSheets[sheetIndex] : nil }
    var currentText: String { selectedPage?.text ?? "" }
    var isDirty: Bool { !dirty.isEmpty }

    var canRemoveSheet: Bool {
        selectedSheets.count > 1 && selectedSheet?.canApplySeal == false
    }

    func selectSheet(_ position: Int) {
        editor?.commitComposition()
        guard selectedSheets.indices.contains(position), position != sheetIndex else { return }
        let previous = sheetIndex
        sheetIndex = position
        editor?.turnSheet(selectedSheets[position], from: previous)
        focusEditor()
    }

    func addSheet() {
        editor?.commitComposition()
        guard let sheet = selectedSheet else { return }
        let position = sheetIndex + 1
        replaceSheets(position..<position, with: [Page(id: sheet.id)], action: "Add Page",
                      destination: (position, NSRange()), origin: (sheetIndex, editor?.selection))
    }

    func removeBlankSheet() {
        editor?.commitComposition()
        guard canRemoveSheet else { return }
        let position = min(sheetIndex, selectedSheets.count - 2)
        replaceSheets(sheetIndex..<(sheetIndex + 1), with: [], action: "Remove Blank Page",
                      destination: (position, nil), origin: (sheetIndex, editor?.selection))
    }

    private func updateSheets(_ parts: [Page], restoringSeal: LetterSeal? = nil) {
        guard let index = pages.firstIndex(where: { $0.id == selectedID }) else { return }
        var letter = pages[index]
        letter.sheets = parts
        if let restoringSeal { letter.seal = restoringSeal }
        letter.modifiedAt = nowProvider()
        autosave(letter, at: index)
    }

    private func pasteSheets(in range: NSRange, text: String, formatting: [TextFormatRun]) {
        guard let sheet = selectedSheet else { return }
        var edited = sheet
        edited.text = text
        edited.formatting = formatting
        let replacement = edited.sheets
        // The original suffix follows the paste on its last sheet. AppKit
        // selection coordinates and formatting offsets both count UTF-16 units.
        let suffix = sheet.text.utf16.count - NSMaxRange(range)
        guard let last = replacement.last, suffix >= 0, suffix <= last.text.utf16.count else { return }
        let caret = NSRange(location: last.text.utf16.count - suffix, length: 0)
        replaceSheets(sheetIndex..<(sheetIndex + 1), with: replacement, action: "Paste",
                      destination: (sheetIndex + replacement.count - 1, caret), origin: (sheetIndex, range))
    }

    private typealias SheetSelection = (index: Int, range: NSRange?)

    private func replaceSheets(_ range: Range<Int>, with replacement: [Page], action: String,
                               destination: SheetSelection, origin: SheetSelection, restoringSeal: LetterSeal? = nil) {
        guard let letter = selectedPage, range.upperBound <= selectedSheets.count else { return }
        let original = Array(selectedSheets[range])
        var parts = selectedSheets
        parts.replaceSubrange(range, with: replacement)
        updateSheets(parts, restoringSeal: restoringSeal)
        // A later, explicit seal change must survive Undo. Only remember the
        // seal if replacing the last writing with blank sheets removed it.
        let removedSeal = selectedPage?.seal == nil ? letter.seal : nil
        let end = range.lowerBound + replacement.count
        sheetIndex = destination.index
        let sheet = selectedSheets[sheetIndex]
        let caret = destination.range ?? NSRange(location: sheet.text.utf16.count, length: 0)
        editor?.displaySheetEdit(sheet, selection: caret, action: action) {
            [weak self, id = letter.id] in
            guard let self, self.selectedID == id else { return }
            self.replaceSheets(range.lowerBound..<end, with: original, action: action, destination: origin,
                               origin: destination, restoringSeal: removedSeal)
        }
    }

    func edit(_ id: UUID, text: String, formatting: [TextFormatRun] = []) {
        guard var sheet = selectedSheet, sheet.id == id else { return }
        guard !sheet.text.utf8.elementsEqual(text.utf8) || sheet.formatting != formatting else { return }
        sheet.text = text
        sheet.formatting = formatting
        var parts = selectedSheets
        parts[sheetIndex] = sheet
        // A paste can itself contain form feeds. Switch to the last pasted
        // sheet immediately so another keystroke cannot duplicate its contents.
        let breaks = sheet.sheetCount - 1
        updateSheets(parts)
        if breaks > 0 {
            // A native input method bypassed pasteSheets. Its original range
            // spans the new sheets and cannot be applied to a local buffer.
            sheetIndex += breaks
            editor?.display(selectedSheets[sheetIndex], forceSwitch: true)
        }
    }

    func rename(_ id: UUID, to title: String) {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return }
        var page = pages[index]
        page.setPrivateTitle(title)
        guard page.privateTitle != pages[index].privateTitle else { return }
        autosave(page, at: index)
    }

    func openPolaroidEditor() {
        editor?.commitComposition()
        polaroidEditorPage = selectedSheet
    }

    func setPolaroids(_ photos: [Polaroid], for id: UUID, on index: Int) {
        guard index == sheetIndex, var sheet = selectedSheet, sheet.id == id, let letter = selectedPage,
              letter.photoCount - sheet.polaroids.count + photos.count <= Polaroid.maximumCount,
              sheet.polaroids != photos else { return }
        sheet.polaroids = photos
        let selection = (index, editor?.selection)
        replaceSheets(index..<(index + 1), with: [sheet], action: "Edit Polaroids",
                      destination: selection, origin: selection)
    }

    func openSealEditor() {
        editor?.commitComposition()
        guard let page = selectedPage, page.canApplySeal else { return }
        sealEditorPage = page
    }

    func setSeal(_ seal: LetterSeal?, for id: UUID) {
        guard selectedID == id, let index = pages.firstIndex(where: { $0.id == id }) else { return }
        var page = pages[index]
        guard page.canApplySeal, page.seal != seal else { return }
        page.seal = seal
        page.modifiedAt = nowProvider()
        autosave(page, at: index)
    }

    private func autosave(_ page: Page, at index: Int) {
        pages[index] = page
        if page.id == selectedID { selectedSheets = page.sheets }
        dirty.insert(page.id)
        saveState = storageAvailable ? "Saving…" : "Not saved — export your writing"
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in _ = self?.flush() }
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
    }

    @discardableResult
    func saveNow() -> Bool {
        editor?.commitComposition()
        return flush()
    }

    @discardableResult
    func flush() -> Bool {
        saveWork?.cancel()
        guard !dirty.isEmpty else { return true }
        guard let repo = repository, storageAvailable else { return false }
        var failures: [UUID: String] = [:]
        for id in Array(dirty) {
            guard let page = pages.first(where: { $0.id == id }) else { dirty.remove(id); continue }
            do {
                try repo.save(page)
                dirty.remove(id)
            } catch {
                failures[id] = error.localizedDescription
            }
        }
        if !failures.isEmpty {
            saveState = "Save failed — export your writing"
            // The inferred title changes on each keystroke in the first line.
            if failures != lastSaveFailures {
                errorMessage = "Your writing is still in memory. Export a copy before closing the app.\n\n" + failureDetails(failures)
            }
            lastSaveFailures = failures
            return false
        }
        lastSaveFailures.removeAll()
        saveState = Self.savedMessage
        return true
    }

    private func failureDetails(_ failures: [UUID: String]) -> String {
        pages.compactMap { page in
            failures[page.id].map { "Could not save “\(page.title)”. \($0)" }
        }.joined(separator: "\n\n")
    }

    func createPage(text: String = "") {
        createPage(Page(text: text))
    }

    private func createPage(_ page: Page) {
        saveNow()
        pages.insert(page, at: 0)
        selectedID = page.id
        rememberSelection()
        dirty.insert(page.id)
        _ = flush()
        showLibrary = false
        focusEditor()
    }

    func select(_ id: UUID) {
        guard pages.contains(where: { $0.id == id }) else { return }
        saveNow()
        selectedID = id
        rememberSelection()
        showLibrary = false
        focusEditor()
    }

    func moveToTrash(_ id: UUID) {
        guard saveNow(), let repo = repository, storageAvailable else {
            let detail = storageAvailable ? failureDetails(lastSaveFailures) : "The letters folder is unavailable."
            errorMessage = "The letter was not moved to Recently Deleted. Export unsaved writing before closing Inkrail.\n\n" + detail
            return
        }
        do {
            try repo.moveToTrash(id, at: nowProvider())
            pages.removeAll { $0.id == id }
            dirty.remove(id)
            if selectedID == id { selectedID = pages.first?.id }
            if pages.isEmpty { createPage() }
            rememberSelection()
        } catch { errorMessage = error.localizedDescription }
    }

    func earlierVersions(_ id: UUID) -> LoadReport? {
        guard let repository, storageAvailable else {
            errorMessage = "Reconnect your library to see earlier versions."
            return nil
        }
        // Flush first so the version preceding even a very recent edit is
        // available. Browsing does not select a letter or replace its buffer.
        saveNow()
        guard !dirty.contains(id) else { return nil }
        do { return try repository.versions(for: id) }
        catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func openCopy(of version: Page) {
        createPage(Page(copying: version, createdAt: nowProvider()))
    }

    func deletedPages() -> [Page] {
        performTrashMaintenance(force: true)
        do {
            let report = try repository?.load(inTrash: true)
            if let warnings = report?.warnings, !warnings.isEmpty {
                errorMessage = warnings.joined(separator: "\n\n")
            }
            return report?.pages ?? []
        } catch {
            errorMessage = error.localizedDescription
            return []
        }
    }

    func restore(_ id: UUID) {
        guard let repo = repository else { return }
        if selectedID == id { editor?.commitComposition() }
        guard !dirty.contains(id) else {
            errorMessage = "This letter has unsaved edits. Export those edits first, then reopen Inkrail to restore the other copy from Recently Deleted."
            return
        }
        guard !performTrashMaintenance(force: true).contains(id) else {
            errorMessage = "This letter's 30-day restore window has ended and it has been permanently deleted."
            return
        }
        do {
            let index = pages.firstIndex { $0.id == id }
            let page = try repo.restore(id, replacingOpenLetter: index != nil)
            if page.photoCount > page.polaroids.count { errorMessage = repo.photoWarning }
            if let index { pages[index] = page } else { pages.append(page) }
            pages.sort { $0.modifiedAt > $1.modifiedAt }
            // A sync service may have moved a newer version to trash while
            // this ID stayed selected. Reset the editor and its undo history.
            if selectedID == id {
                selectedSheets = page.sheets
                sheetIndex = min(sheetIndex, selectedSheets.count - 1)
                if let selectedSheet { editor?.display(selectedSheet, forceSwitch: true) }
            }
        } catch { errorMessage = error.localizedDescription }
    }

    /// Uses the active library only. The app checks hourly while running, plus
    /// at launch and before displaying/restoring deleted letters.
    @discardableResult
    func performTrashMaintenance(force: Bool = false) -> [UUID] {
        guard storageAvailable, let repo = repository else { return [] }
        let now = nowProvider()
        if !force, let lastTrashMaintenance,
           now >= lastTrashMaintenance, now.timeIntervalSince(lastTrashMaintenance) < 3_600 {
            return []
        }
        lastTrashMaintenance = now
        do {
            let report = try repo.cleanupRecentlyDeleted(now: now)
            trashMaintenanceWarning = report.warnings.isEmpty ? nil : report.warnings.joined(separator: "\n\n")
            if !report.removedIDs.isEmpty { trashRevision += 1 }
            return report.removedIDs
        } catch {
            trashMaintenanceWarning = "Recently Deleted could not be checked. Inkrail will try again.\n\n\(error.localizedDescription)"
            return []
        }
    }

    #if os(macOS)
    func revealStorage() { NSWorkspace.shared.open(rootURL) }

    func chooseStorageLocation() {
        let panel = NSOpenPanel()
        panel.title = storageAvailable ? "Choose where to save your letters" : "Locate your Inkrail library"
        panel.message = storageAvailable
            ? "Choose a new or empty folder. Inkrail copies all letters, recently deleted letters and backups there. Your current folder stays intact."
            : "Choose an existing library containing Letters and Recently Deleted. Writing from this session will be saved there as new letters."
        panel.prompt = storageAvailable ? "Use This Folder" : "Open Library"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = storageAvailable
        panel.allowsMultipleSelection = false
        panel.directoryURL = rootURL.deletingLastPathComponent()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if storageAvailable { _ = changeStorageLocation(to: url) }
        else { _ = locateLibrary(at: url) }
    }

    #else
    func revealStorage() { files.browsing = true }
    func chooseStorageLocation() { files.choosingFolder = true }

    func folderPicked(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url): useFolder(url)
        case .failure(let error): storageMessage = error.localizedDescription
        }
    }

    private func useFolder(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        var adopted = false
        defer { if access && !adopted { url.stopAccessingSecurityScopedResource() } }
        do {
            // Secure persistent access before committing a library change.
            let bookmark = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil,
                                                relativeTo: nil)
            adopted = storageAvailable ? changeStorageLocation(to: url) : locateLibrary(at: url)
            if adopted { files.adopt(url, scoped: access, bookmark: bookmark, in: defaults) }
        } catch { storageMessage = error.localizedDescription }
    }
    #endif

    /// An unavailable launch only has fresh local drafts. Never merge a
    /// previously opened library with another or replace a matching ID.
    @discardableResult
    func locateLibrary(at url: URL) -> Bool {
        guard !storageAvailable else { return false }
        editor?.commitComposition()
        do {
            let next = try LibraryLocation.openExistingLibrary(at: url)
            let report = try next.load()
            let drafts = pages.filter { dirty.contains($0.id) }
            for draft in drafts {
                for inTrash in [false, true] {
                    let file = next.fileURL(for: draft.id, inTrash: inTrash)
                    if FileManager.default.fileExists(atPath: file.path) ||
                        FileManager.default.fileExists(atPath: file.appendingPathExtension("bak").path) {
                        throw RepositoryError.alreadyExists
                    }
                }
            }
            let selectedDraft = selectedID.flatMap { dirty.contains($0) ? $0 : nil }
            repository = next
            rootURL = next.rootURL
            defaults.set(rootURL.path, forKey: Self.storageLocationKey)
            storageAvailable = true
            pages = drafts + report.pages
            selectedID = selectedDraft ?? pages.first?.id
            if pages.isEmpty { createPage() }
            rememberSelection()
            saveState = Self.savedMessage
            let saved = flush()
            var messages = [saved ? "Your library is open. Letters now save here." :
                "Your library is open, but some writing could not be saved. Export a copy before closing."]
            messages.append(contentsOf: report.warnings)
            storageMessage = messages.joined(separator: "\n\n")
            performTrashMaintenance(force: true)
            return true
        } catch {
            storageMessage = "Could not open that library. Your writing is still on the desk.\n\n\(error.localizedDescription)"
            return false
        }
    }

    /// Commit the preference only after pending edits and the complete copy
    /// have succeeded. The source remains available as a safety copy.
    @discardableResult
    func changeStorageLocation(to destination: URL) -> Bool {
        storageMessage = nil
        guard storageAvailable, let current = repository else {
            storageMessage = "Reconnect your current letters folder and reopen Inkrail before changing its location. Export any unsaved writing first."
            return false
        }
        guard saveNow() else {
            storageMessage = "The location was not changed because pending writing could not be saved. Export a copy before closing Inkrail."
            return false
        }
        performTrashMaintenance(force: true)
        do {
            let next = try current.copyLibrary(to: destination)
            let previous = rootURL
            repository = next
            rootURL = next.rootURL
            defaults.set(rootURL.path, forKey: Self.storageLocationKey)
            saveState = Self.savedMessage
            storageMessage = "Letters now save here. Your previous copy remains at \(previous.path); it will no longer receive changes."
            return true
        } catch {
            storageMessage = "The location was not changed. Inkrail is still using \(rootURL.path).\n\n\(error.localizedDescription)"
            return false
        }
    }

    #if os(macOS)
    func export(markdown: Bool = false) {
        exportPage { try LetterExport.saveText($0, markdown: markdown) }
    }

    func exportRTF() {
        exportPage { try LetterExport.saveRTF($0, preferences: preferences) }
    }

    func exportPDF(textOnly: Bool = false) {
        guard let paperSizeForExport else { return }
        exportPage {
            try LetterExport.savePDF($0, preferences: preferences, paperSize: paperSizeForExport, textOnly: textOnly)
        }
    }

    #endif

    func exportPage(_ save: (Page) throws -> Void) {
        editor?.commitComposition()
        guard let page = selectedPage else { return }
        do { try save(page) }
        catch { errorMessage = error.localizedDescription }
        focusEditor()
    }

    static let markdownExtensions = ["md", "markdown", "mdown", "mkd"]

    func importText() {
        #if os(iOS)
        editor?.commitComposition()
        files.importing = true
        #else
        let panel = NSOpenPanel()
        panel.title = "Bring a letter to your desk"
        panel.allowedContentTypes = [.plainText] + Self.markdownExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { focusEditor(); return }
        do {
            try importText(from: url)
        } catch { errorMessage = error.localizedDescription }
        #endif
    }

    func importText(from url: URL) throws {
        let suffix = url.pathExtension.lowercased()
        let isMarkdown = Self.markdownExtensions.contains(suffix)
        guard isMarkdown || suffix.isEmpty || suffix == "txt" || UTType(filenameExtension: suffix)?.conforms(to: .plainText) == true else {
            throw NSError(domain: "Inkrail.Import", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Choose a plain text or Markdown file. Convert formatted documents to .txt or .md before importing."])
        }
        var encoding = String.Encoding.utf8
        var text = try String(contentsOf: url, usedEncoding: &encoding)
        if text.unicodeScalars.first == "\u{FEFF}" { text.unicodeScalars.removeFirst() }
        createPage(isMarkdown ? Page(markdown: text) : Page(plainText: text))
    }

    func focusEditor() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            NotificationCenter.default.post(name: .inkrailFocusEditor, object: nil)
        }
    }

    private func rememberSelection() {
        defaults.set(selectedID?.uuidString, forKey: "selected-letter")
    }
}
