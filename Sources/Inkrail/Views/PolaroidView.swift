import SwiftUI
import InkrailCore
import ImageIO
#if os(iOS)
import PhotosUI

/// The Photos picker grants access only to the selected items. Use the
/// same bounded decoder as the Files importer before the grant expires.
private struct PickedPrint: Transferable {
    let photo: Polaroid
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { file in
            try PickedPrint(photo: PolaroidPhoto.load(from: file.file))
        }
    }
}
#endif

private struct PolaroidStock: View {
    var body: some View {
        Color(hex: 0xF6F3EB)
            .overlay {
                if let grain = PaperTextureTiles.classic {
                    Image(decorative: grain, scale: 2)
                        .resizable(resizingMode: .tile)
                        .opacity(0.4)
                }
            }
    }
}

@MainActor
private struct PhotoImage: View {
    let photo: Polaroid
    let side: CGFloat

    // Scrolling and the paper feed redraw at display rate. Decode once per
    // photo, retaining at most one full letter's worth of square thumbnails.
    private static let cache: NSCache<NSData, CGImage> = {
        let cache = NSCache<NSData, CGImage>()
        cache.countLimit = Polaroid.maximumCount
        return cache
    }()

    private var image: CGImage? {
        let key = photo.jpeg as NSData
        if let cached = Self.cache.object(forKey: key) { return cached }
        guard let source = CGImageSourceCreateWithData(key, nil),
              let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        Self.cache.setObject(cg, forKey: key)
        return cg
    }

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().interpolation(.high)
            } else {
                Image(systemName: "photo").foregroundColor(DeskPalette.mutedInk)
            }
        }
        .frame(width: side, height: side)
        .overlay {
            // Clip the soft stroke at its centre so only a 1pt shadow falls on the photo.
            Rectangle()
                .stroke(Color(hex: 0x302416, opacity: 0.24), lineWidth: 2)
                .blur(radius: 0.5)
                .clipped()
        }
    }
}

@MainActor
struct PolaroidPrint: View {
    static let size = CGSize(width: 170, height: 206)
    let photo: Polaroid

    var body: some View {
        VStack(spacing: 0) {
            PhotoImage(photo: photo, side: 152)
            Text(verbatim: photo.caption)
                .font(WritingFont.caveat.font(size: 17))
                .multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.5)
                .foregroundColor(Color(hex: 0x353834))
                .frame(width: 152, height: 43)
        }
        .padding(.top, 9)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .background(PolaroidStock().shadow(color: .black.opacity(0.2), radius: 3, y: 3))
        .overlay(Rectangle().strokeBorder(.black.opacity(0.1), lineWidth: 0.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(photo.caption.isEmpty ? "Polaroid" : "Polaroid, \(photo.caption)")
    }
}

/// A fixed row keeps each pair together in the editor and across PDF page breaks.
@MainActor
struct PolaroidRow: View {
    static let size = CaretPosition.polaroidRowSize
    let photos: [Polaroid]

    var body: some View {
        HStack(spacing: 20) {
            ForEach(photos.indices, id: \.self) { index in
                PolaroidPrint(photo: photos[index])
                    .rotationEffect(.degrees(index == 0 ? -3 : 2.5))
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }
}

@MainActor
struct PolaroidSheet: View {
    // Resizing while the file importer closes can leave the sheet's content
    // offset. Reserve the preview's full height even in the empty chooser.
    private static let editorHeight: CGFloat = 244

    @Environment(\.dismiss) private var dismiss
    @InkrailState private var drafts: [Draft]
    @InkrailState private var selected = 0
    @InkrailState private var choosing = false
    #if os(iOS)
    @InkrailState private var photoSelection: [PhotosPickerItem] = []
    #endif
    @InkrailState private var loading = false
    @InkrailState private var error: String?

    private struct Draft {
        let photo: Polaroid
        var caption: String
        init(_ photo: Polaroid) { self.photo = photo; caption = photo.caption }
        var result: Polaroid { photo.withCaption(caption) }
    }

    let pageNumber: Int
    let existing: [Polaroid]
    let otherCount: Int
    let apply: ([Polaroid]) -> Void

    init(pageNumber: Int, existing: [Polaroid], otherCount: Int, apply: @escaping ([Polaroid]) -> Void) {
        self.pageNumber = pageNumber
        self.existing = existing
        self.otherCount = otherCount
        self.apply = apply
        _drafts = InkrailState(initialValue: existing.map(Draft.init))
    }

    private var remaining: Int { Polaroid.maximumCount - otherCount - drafts.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Polaroids").font(.custom("Courier", size: 23))
                Spacer()
                Text("Page \(pageNumber)  ·  \(otherCount + drafts.count) of \(Polaroid.maximumCount) in letter")
                    .foregroundColor(.secondary)
            }
            if drafts.isEmpty {
                Button { choosing = true } label: {
                    VStack(spacing: 10) {
                        Image(systemName: "photo.on.rectangle.angled").font(.system(size: 32, weight: .light))
                        Text(loading ? "Preparing photos…" : "Choose photos…").font(.headline)
                        Text("JPEG, PNG or HEIC up to 10 MB each").foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity).frame(height: Self.editorHeight)
                    .background(DeskPalette.ink.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(DeskPalette.ink.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(loading || remaining == 0)
            } else {
                HStack(spacing: 20) {
                    PolaroidPrint(photo: drafts[selected].result)
                        .rotationEffect(.degrees(selected.isMultiple(of: 2) ? -3 : 2.5))
                        .frame(width: 206, height: Self.editorHeight)
                        .background(DeskPalette.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 20) {
                        HStack {
                            Button { choosing = true } label: {
                                Label(loading ? "Preparing…" : "Add photos…", systemImage: "plus")
                            }
                            .disabled(loading || remaining == 0)
                            Spacer()
                            Button("Remove") {
                                drafts.remove(at: selected)
                                selected = max(0, min(selected, drafts.count - 1))
                                error = nil
                            }
                            .disabled(loading)
                            .accessibilityLabel("Remove photo \(selected + 1)")
                        }
                        thumbnails
                        VStack(spacing: 6) {
                            HStack {
                                Text("Caption (optional)")
                                Spacer()
                                Text("\(drafts[selected].caption.count)/\(Polaroid.maximumCaptionLength)")
                                    .monospacedDigit().foregroundColor(.secondary)
                            }
                            TextField("A note on the print", text: captionBinding(for: selected))
                                .textFieldStyle(.roundedBorder)
                                .accessibilityLabel("Caption for photo \(selected + 1)")
                        }
                    }
                    .frame(height: Self.editorHeight)
                }
            }
            #if os(iOS)
            PhotosPicker(selection: $photoSelection, maxSelectionCount: max(1, remaining),
                         selectionBehavior: .ordered, matching: .images, preferredItemEncoding: .current) {
                Label("Choose from Photos", systemImage: "photo.stack")
            }
            .disabled(loading || remaining == 0)
            .onChange(of: photoSelection) { _, items in
                guard !items.isEmpty, items.count <= remaining else { return }
                photoSelection = []
                loading = true
                error = nil
                Task { @MainActor in
                    defer { loading = false }
                    do {
                        var prints = [Draft]()
                        for item in items {
                            guard let print = try await item.loadTransferable(type: PickedPrint.self) else {
                                throw LocalImage.ImportError.unsupported
                            }
                            prints.append(Draft(print.photo))
                        }
                        selected = drafts.count
                        drafts.append(contentsOf: prints)
                    } catch { self.error = error.localizedDescription }
                }
            }
            #endif
            status
                .lineLimit(2)
                .frame(height: 32, alignment: .leading)
            Divider()
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(existing.isEmpty ? (drafts.count > 1 ? "Add Polaroids" : "Add Polaroid") : "Save changes") {
                    apply(drafts.map(\.result))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(DeskPrimaryButtonStyle())
                .disabled(loading || drafts.map(\.result) == existing)
            }
        }
        .font(.system(size: 12))
        .foregroundColor(DeskPalette.ink)
        #if os(iOS)
        .frame(maxWidth: 500)
        .padding(24)
        .modifier(TabletPanel())
        #else
        .frame(width: 452)
        .padding(24)
        .background { DeskPalette.paper.ignoresSafeArea() }
        .preferredColorScheme(.light)
        #endif
        .fileImporter(isPresented: $choosing, allowedContentTypes: PolaroidPhoto.types,
                      allowsMultipleSelection: true, onCompletion: importPhotos)
    }

    @ViewBuilder private var status: some View {
        if let error {
            Text(error).foregroundColor(.red).help(error)
        } else if remaining == 0 {
            Text("This letter has all \(Polaroid.maximumCount) photos. Remove one to add another.")
        } else {
            Text("Inkrail saves a square crop below your writing on this page.").foregroundColor(.secondary)
        }
    }

    // AppKit can finish editing after the associated thumbnail was removed.
    private func captionBinding(for index: Int) -> Binding<String> {
        Binding(get: { drafts.indices.contains(index) ? drafts[index].caption : "" }, set: { text in
            guard drafts.indices.contains(index) else { return }
            drafts[index].caption = String(text.prefix(Polaroid.maximumCaptionLength))
        })
    }

    private var thumbnails: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(50), spacing: 8), count: 4),
                  alignment: .leading, spacing: 8) {
            ForEach(drafts.indices, id: \.self) { index in
                Button { selected = index } label: {
                    PhotoImage(photo: drafts[index].photo, side: 42)
                        .padding(4)
                        .background(PolaroidStock())
                        .overlay(Rectangle().strokeBorder(index == selected ? DeskPalette.accent : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Photo \(index + 1)")
                .accessibilityAddTraits(index == selected ? .isSelected : [])
            }
        }
    }

    private func importPhotos(_ result: Result<[URL], Error>) {
        error = nil
        loading = true
        Task { @MainActor in
            defer { loading = false }
            do {
                let urls = try result.get()
                guard !urls.isEmpty else { return }
                guard urls.count <= remaining else {
                    error = remaining == 1 ? "Choose one more photo." : "Choose up to \(remaining) more photos."
                    return
                }
                let photos = try await Task.detached(priority: .userInitiated) {
                    try urls.map { try PolaroidPhoto.load(from: $0) }
                }.value
                let first = drafts.count
                drafts.append(contentsOf: photos.map(Draft.init))
                selected = first
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
