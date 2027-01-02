import SwiftUI
import UniformTypeIdentifiers
import InkrailCore

/// Holds the access grant for as long as the repository uses the chosen folder.
/// URLs inside the sandbox can change when an app is updated.
@MainActor
final class TabletFiles: ObservableObject {
    @Published var importing = false
    @Published var choosingFolder = false
    @Published var browsing = false
    @Published var output: ExportDocument?
    @Published var preview: CardPreview?
    @Published var longLink: ReaderLink?
    @Published var notice: String?
    @Published var rendering = false
    private var scopedFolder: URL?
    private let bookmarkKey = "library-bookmark-v1"

    deinit { scopedFolder?.stopAccessingSecurityScopedResource() }

    func resolveLibrary(in defaults: UserDefaults) throws -> URL {
        guard let bookmark = defaults.data(forKey: bookmarkKey) else { throw CocoaError(.fileReadNoPermission) }
        var stale = false
        let url = try URL(resolvingBookmarkData: bookmark, options: .withoutUI, relativeTo: nil,
                          bookmarkDataIsStale: &stale)
        if url.startAccessingSecurityScopedResource() { scopedFolder = url }
        if stale, let updated = try? url.bookmarkData(options: .minimalBookmark,
                                                      includingResourceValuesForKeys: nil, relativeTo: nil) {
            defaults.set(updated, forKey: bookmarkKey)
        }
        return url
    }

    func adopt(_ url: URL, scoped: Bool, bookmark: Data, in defaults: UserDefaults) {
        scopedFolder?.stopAccessingSecurityScopedResource()
        scopedFolder = scoped ? url : nil
        defaults.set(bookmark, forKey: bookmarkKey)
    }

    struct ReaderLink {
        let letter: InteractiveLetterExport.ReaderLetter
        let protected: Bool
    }

    struct CardPreview: Identifiable {
        let id = UUID()
        let card: LetterQRCard
        let protected: Bool
    }

    func copyLink(_ link: ReaderLink) {
        UIPasteboard.general.string = link.letter.link
        notice = "Reader link copied. Paste it into a message to share the letter."
            + (link.protected ? " Send the password separately." : "")
    }
}

struct ExportDocument: FileDocument {
    static let readableContentTypes: [UTType] = []
    static let writableContentTypes: [UTType] = [.plainText, .rtf, .pdf, .html, .png, .data]
        + ["md", "inkrail"].compactMap { UTType(filenameExtension: $0) }
    let bytes: Data
    let name: String
    let type: UTType
    let copyReaderAddress: Bool

    init(_ data: Data, name: String, type: UTType, copyReaderAddress: Bool = false) {
        bytes = data
        self.name = name
        self.type = type
        self.copyReaderAddress = copyReaderAddress
    }

    init(configuration: ReadConfiguration) throws { throw CocoaError(.fileReadUnsupportedScheme) }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

struct ImportLetter: ViewModifier {
    @EnvironmentObject var model: AppModel
    @ObservedObject var files: TabletFiles
    var fromLibrary = false

    func body(content: Content) -> some View {
        content.fileImporter(isPresented: Binding(
            get: { model.showLibrary == fromLibrary && files.importing },
            set: { files.importing = $0 }
        ), allowedContentTypes: [.plainText] + AppModel.markdownExtensions.compactMap { UTType(filenameExtension: $0) }) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                try model.importText(from: url)
            } catch { model.errorMessage = error.localizedDescription }
        }
    }
}

struct LibraryFolderPicker: ViewModifier {
    @EnvironmentObject var model: AppModel
    @ObservedObject var files: TabletFiles
    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $files.choosingFolder, allowedContentTypes: [.folder]) { result in
                model.folderPicked(result)
            }
            .sheet(isPresented: $files.browsing) { FolderBrowser(folder: model.rootURL) }
    }
}

private struct FolderBrowser: UIViewControllerRepresentable {
    let folder: URL
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item])
        picker.directoryURL = folder
        return picker
    }
    func updateUIViewController(_ view: UIDocumentPickerViewController, context: Context) {}
}

extension AppModel {
    func export(markdown: Bool = false) {
        exportPage { page in
            let type = markdown ? UTType(filenameExtension: "md") ?? .plainText : .plainText
            files.output = ExportDocument(Data((markdown ? page.markdownText : page.plainText).utf8),
                                          name: page.exportName + (markdown ? ".md" : ".txt"), type: type)
        }
    }

    func exportRTF() {
        exportPage { page in
            files.output = try ExportDocument(LetterExport.rtfData(for: page, preferences: preferences),
                                              name: page.exportName + ".rtf", type: .rtf)
        }
    }

    func exportPDF(textOnly: Bool = false) {
        guard let size = paperSizeForExport else { return }
        exportPage { page in
            let data = try LetterPDFExport.data(for: page, preferences: preferences, paperSize: size, textOnly: textOnly)
            files.output = ExportDocument(data, name: page.exportName + (textOnly ? " (Text Only).pdf" : ".pdf"), type: .pdf)
        }
    }

    func saveInteractiveLetter(_ page: Page, seal: LetterSeal, options: InteractiveLetterOptions) {
        let appearance = preferences
        files.rendering = true
        Task {
            defer { files.rendering = false }
            do {
                if options.destination == .html {
                    let data = try await Task.detached(priority: .userInitiated) {
                        try Data(InteractiveLetterExport.html(for: page, preferences: appearance, seal: seal,
                            effect: options.effect, password: options.password, fanPhotos: options.fanPhotos).utf8)
                    }.value
                    files.output = ExportDocument(data, name: "A letter for you.html", type: .html)
                    return
                }
                let letter = try await Task.detached(priority: .userInitiated) {
                    try InteractiveLetterExport.readerLetter(for: page, preferences: appearance, seal: seal, options: options)
                }.value
                if options.destination == .qrCard {
                    files.preview = try await TabletFiles.CardPreview(card: LetterQRCard(letter), protected: options.password != nil)
                } else {
                    let link = TabletFiles.ReaderLink(letter: letter, protected: options.password != nil)
                    if letter.suggestFile { files.longLink = link }
                    else { files.copyLink(link) }
                }
            } catch { errorMessage = error.localizedDescription }
        }
    }
}

struct DeskFiles: ViewModifier {
    @EnvironmentObject var model: AppModel
    @ObservedObject var files: TabletFiles
    @State private var pendingCard: Data?

    func body(content: Content) -> some View {
        content
            .modifier(ImportLetter(files: files))
            .overlay {
                if files.rendering {
                    ZStack {
                        Color.black.opacity(0.3).ignoresSafeArea()
                        ProgressView("Preparing letter…").padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
            }
            .sheet(item: $files.preview, onDismiss: {
                if let png = pendingCard {
                    pendingCard = nil
                    files.output = ExportDocument(png, name: "A letter for you.png", type: .png)
                }
            }) { preview in
                if let image = UIImage(data: preview.card.png) {
                    ScrollView {
                        LetterQRPreview(image: image, direct: preview.card.direct, protected: preview.protected) {
                            if $0 { pendingCard = preview.card.png }
                            files.preview = nil
                        }
                    }.background(DeskPalette.paper)
                }
            }
            .alert("Sharing your letter", isPresented: .presenting($files.notice)) {
                Button("OK") { files.notice = nil }
            } message: { Text(files.notice ?? "") }
            .alert("This link may be cut short", isPresented: .presenting($files.longLink), presenting: files.longLink) { link in
                Button("Save .inkrail…") {
                    files.output = ExportDocument(Data(link.letter.file.utf8), name: "A letter for you.inkrail",
                        type: UTType(filenameExtension: "inkrail") ?? .data, copyReaderAddress: true)
                }
                if link.letter.canCopy { Button("Copy anyway") { files.copyLink(link) } }
                Button("Cancel", role: .cancel) {}
            } message: { link in
                Text("The link is \(link.letter.linkLength.formatted()) characters long. Save the whole letter as a file and send it with the reader address.")
            }
            .fileExporter(isPresented: .presenting($files.output), document: files.output,
                          contentType: files.output?.type ?? .data, defaultFilename: files.output?.name) { [output = files.output] result in
                switch result {
                case .failure(let error): model.errorMessage = error.localizedDescription
                case .success:
                    if output?.copyReaderAddress == true {
                        UIPasteboard.general.string = InteractiveLetterExport.ReaderLetter.address
                        files.notice = "File saved. Send it with the reader address copied to your clipboard. Share any password separately."
                    }
                }
            }
    }
}

private extension Binding where Value == Bool {
    static func presenting<T>(_ item: Binding<T?>) -> Self {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }
}
