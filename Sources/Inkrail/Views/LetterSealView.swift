import CoreText
import SwiftUI
import InkrailCore
import ImageIO
import UniformTypeIdentifiers

private extension SealColor {
    var wax: Color {
        switch self {
        case .oxblood: return Color(hex: 0x881B22)
        case .forest: return Color(hex: 0x104F3A)
        case .navy: return Color(hex: 0x163458)
        case .plum: return Color(hex: 0x622043)
        }
    }

    var inlay: Color {
        switch self {
        case .oxblood: return Color(hex: 0xD8B46F)
        case .forest: return Color(hex: 0xD6B779)
        case .navy: return Color(hex: 0xD8B87D)
        case .plum: return Color(hex: 0xDAB679)
        }
    }
}

struct LetterSealMark: View {
    let seal: LetterSeal
    var showImprint = true

    // Both desks use the same lit wax impressions. Crop the artwork once so
    // scrolling the letter or typing in the preview only lays out the text.
    private static let impressions: [SealShape: [SealColor: CGImage]] = {
        guard let atlas = InkrailResources.artwork("letter-seal-wax") else { return [:] }
        let rows: [SealShape] = [.round, .oval, .scalloped]
        let columns: [SealColor] = [.oxblood, .forest, .navy, .plum]
        let width = atlas.width / columns.count
        let height = atlas.height / rows.count
        var tiles: [SealShape: [SealColor: CGImage]] = [:]
        for (row, shape) in rows.enumerated() {
            for (column, color) in columns.enumerated() {
                let rect = CGRect(x: column * width, y: row * height, width: width, height: height)
                tiles[shape, default: [:]][color] = atlas.cropping(to: rect)
            }
        }
        return tiles
    }()

    var body: some View {
        let oval = seal.shape == .oval
        let description = seal.emblemPNG == nil ? seal.text : "Personal emblem"
        ZStack {
            if let impression = Self.impressions[seal.shape]?[seal.color] {
                Image(decorative: impression, scale: 1)
                    .resizable()
                    .interpolation(.high)
            } else {
                Ellipse().fill(seal.color.wax)
                    .frame(width: oval ? 111 : 86, height: oval ? 71 : 82)
            }
            if showImprint {
                if let data = seal.emblemPNG,
                   let source = CGImageSourceCreateWithData(data as CFData, nil),
                   let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                    Image(decorative: image, scale: 1)
                        .resizable().interpolation(.high).scaledToFit()
                        .frame(width: oval ? 65 : 50, height: oval ? 40 : 50)
                        .opacity(0.85)
                        .shadow(color: .black.opacity(0.58), radius: 0.35, x: -0.35, y: -0.6)
                        .shadow(color: .white.opacity(0.22), radius: 0.2, x: 0.35, y: 0.45)
                        .offset(y: -2.9)
                } else {
                    SealInscription(text: seal.text, oval: oval, gold: seal.color.inlay)
                }
            }
        }
        .frame(width: 120, height: 96)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(seal.color.rawValue.capitalized) \(seal.shape.rawValue) wax seal, \(showImprint ? description : "blank")")
    }
}

private struct SealInscription: View {
    let text: String
    let oval: Bool
    let gold: Color

    // Load the bundled face directly. Keep Cinzel out of the writing font menu
    // and let Core Text supply fallback glyphs for other scripts and emoji.
    private static let em: CGFloat = 50
    private static let font: CTFont = {
        if let url = InkrailResources.bundle.url(forResource: "CinzelDecorative-Bold", withExtension: "woff2"),
           let faces = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
           let face = faces.first {
            return CTFontCreateWithFontDescriptor(face, em, nil)
        }
        return CTFontCreateWithName("Georgia-Bold" as CFString, em, nil)
    }()

    private struct Row {
        let line: CTLine
        let bounds: CGRect
        let width: CGFloat

        init(_ text: String) {
            let string = NSAttributedString(string: text, attributes: [
                .font: SealInscription.font,
                NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
            ])
            line = CTLineCreateWithAttributedString(string)
            bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            width = max(bounds.width, CTLineGetTypographicBounds(line, nil, nil, nil))
        }
    }

    // The 24-character limit makes it inexpensive to try each break. Prefer
    // whole words, then split only between complete graphemes on long lines.
    private func layout() -> (rows: [Row], size: CGFloat) {
        let letters = Array(text)
        let maxSize: CGFloat = letters.count <= 2 ? 28 : letters.count == 3 ? 25 : 22
        var measured: [String: Row] = [:]
        var best: (rows: [Row], size: CGFloat) = ([], 0)
        var bestScore: CGFloat = 0
        func tryBreaks(_ breaks: [Int]) {
            let split = breaks.contains { letters[$0 - 1] != " " && letters[$0] != " " }
            let penalty = CGFloat(breaks.count) * (oval ? 0.128 : 0.069) + (split ? 0.285 : 0)
            var size = min(maxSize, (oval ? 30 : 34) / (1 + 1.03 * CGFloat(breaks.count)))
            guard size * (1 - penalty) > bestScore else { return }
            var rows: [Row] = []
            var start = 0
            for end in breaks + [letters.count] {
                let part = String(letters[start..<end]).trimmingCharacters(in: .whitespaces)
                guard !part.isEmpty else { return }
                let row = measured[part] ?? Row(part)
                measured[part] = row
                // Narrow only the rows that approach the inner ring.
                let inset: CGFloat
                switch breaks.count {
                case 1: inset = 0.92
                case 2: inset = rows.count == 1 ? 1 : 0.824
                default: inset = 1
                }
                size = min(size, (oval ? 66.6 : 52.4) * inset * Self.em / max(row.width, 1))
                guard size * (1 - penalty) > bestScore else { return }
                rows.append(row)
                start = end
            }
            bestScore = size * (1 - penalty)
            best = (rows, size)
        }
        tryBreaks([])
        for i in letters.indices.dropFirst() { tryBreaks([i]) }
        for i in letters.indices.dropFirst() {
            for j in (i + 1)..<letters.count { tryBreaks([i, j]) }
        }
        return best
    }

    var body: some View {
        let (rows, size) = layout()
        let mark = Canvas { context, _ in
            context.withCGContext { cg in
                cg.translateBy(x: 60, y: 45.1)
                cg.scaleBy(x: 1, y: -1)
                cg.setFillColor(NSColor(gold).cgColor)
                func diamond(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
                    cg.move(to: CGPoint(x: x - w, y: y))
                    cg.addLine(to: CGPoint(x: x, y: y + h))
                    cg.addLine(to: CGPoint(x: x + w, y: y))
                    cg.addLine(to: CGPoint(x: x, y: y - h))
                    cg.fillPath()
                }
                let offset: CGFloat = oval ? 18.85 : 22
                for y in [-offset, offset] {
                    diamond(0, y, 1.8, 2.35)
                    for side: CGFloat in [-1, 1] {
                        diamond(side * 7.32, y, 4.13, 0.385)
                        cg.fillEllipse(in: CGRect(x: side * 13 - 0.53, y: y - 0.53, width: 1.06, height: 1.06))
                    }
                }
                guard let first = rows.first, let last = rows.last else { return }
                // Leave room between tall swashes and combining marks.
                let leading = zip(rows, rows.dropFirst()).reduce(Self.em * 1.035) { spacing, pair in
                    max(spacing, pair.1.bounds.maxY - pair.0.bounds.minY + Self.em * 0.07)
                }
                let top = first.bounds.maxY
                let bottom = last.bounds.minY - CGFloat(rows.count - 1) * leading
                let scale = min(size / Self.em, (oval ? 29 : 34) / max(1, top - bottom))
                cg.scaleBy(x: scale, y: scale)
                cg.textMatrix = .identity
                for (index, row) in rows.enumerated() {
                    cg.textPosition = CGPoint(x: -row.bounds.midX, y: -(top + bottom) / 2 - CGFloat(index) * leading)
                    CTLineDraw(row.line, cg)
                }
            }
        }
        // The upper wall shades the inlay, with a fine glint on the lower
        // lip. Scale the recess down on fine inscriptions to keep them open.
        let depth = min(1, size / 19)
        ZStack {
            Color(hex: 0x805F30)
            // Keep the glyphs themselves so color emoji retain their detail.
            mark.overlay {
                LinearGradient(colors: [.clear, .white.opacity(0.14), .clear, .black.opacity(0.10), .clear],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .mask(mark.offset(x: 0.28 * depth, y: 0.42 * depth))
        }
        .mask(mark)
        .shadow(color: .black.opacity(0.7), radius: 0.18, x: -0.29 * depth, y: -0.43 * depth)
        .shadow(color: .white.opacity(0.22), radius: 0.14, x: 0.27 * depth, y: 0.4 * depth)
    }
}

private extension InteractiveLetterOptions.Destination {
    var actionTitle: String {
        switch self {
        case .html: return "Save HTML file…"
        case .readerLink: return "Copy reader link"
        case .qrCard: return "Preview QR card…"
        }
    }

    var explanation: String {
        switch self {
        case .html: return "A single file that opens in a browser, even offline."
        case .readerLink: return "Paste the link into a message. It contains your letter."
        case .qrCard: return "Preview a scannable card, then save it as a PNG."
        }
    }
}

struct LetterSealSheet: View {
    private typealias Destination = InteractiveLetterOptions.Destination
    @Environment(\.dismiss) private var dismiss
    @InkrailState private var text: String
    @InkrailState private var shape: SealShape
    @InkrailState private var color: SealColor
    @InkrailState private var useImage: Bool
    @InkrailState private var emblemPNG: Data?
    @InkrailState private var choosingImage = false
    @InkrailState private var importingImage = false
    @InkrailState private var imageError: String?
    @InkrailState private var effect = LetterEffect.none
    @InkrailState private var destination = Destination.html
    @InkrailState private var fanPhotos = InteractiveLetterOptions.defaultFanPhotos
    @InkrailState private var requirePassword = false
    @InkrailState private var password = ""
    @InkrailState private var confirmation = ""
    let existing: LetterSeal?
    let forExport: Bool
    let photoCount: Int
    let apply: (LetterSeal?, InteractiveLetterOptions?) -> Void

    init(existing: LetterSeal?, forExport: Bool = false, photoCount: Int = 0,
         apply: @escaping (LetterSeal?, InteractiveLetterOptions?) -> Void) {
        self.existing = existing
        self.forExport = forExport
        self.photoCount = photoCount
        self.apply = apply
        let draft = existing ?? LetterSeal()
        _text = InkrailState(initialValue: draft.text)
        _shape = InkrailState(initialValue: draft.shape)
        _color = InkrailState(initialValue: draft.color)
        _useImage = InkrailState(initialValue: draft.emblemPNG != nil)
        _emblemPNG = InkrailState(initialValue: draft.emblemPNG)
    }

    var body: some View {
        let inscription = LetterSeal.singleLine(text)
        let draft = LetterSeal(text: inscription, shape: shape, color: color, emblemPNG: useImage ? emblemPNG : nil)
        let hasImprint = useImage ? draft.emblemPNG != nil : !inscription.isEmpty
        let valid = hasImprint && (useImage ? !importingImage : inscription.count <= LetterSeal.maximumTextLength)
        let passwordsMatch = password.utf8.elementsEqual(confirmation.utf8)
        let canApply = valid && (!requirePassword || (!password.isEmpty && passwordsMatch))
        func finish() {
            let options = forExport ? InteractiveLetterOptions(
                effect: effect, password: requirePassword ? password : nil, fanPhotos: fanPhotos, destination: destination
            ) : nil
            apply(draft, options)
            dismiss()
        }
        return VStack(alignment: .leading, spacing: 16) {
            Text(forExport ? "Export interactive letter" : (existing == nil ? "Seal letter" : "Edit seal"))
                .font(.custom("Courier", size: 23))
            HStack(spacing: 22) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0xE6E1CE))
                    RoundedRectangle(cornerRadius: 6).strokeBorder(DeskPalette.ink.opacity(0.12))
                    LetterSealMark(seal: draft, showImprint: hasImprint)
                }
                #if os(iOS)
                .frame(width: 140, height: 240)
                #else
                .frame(width: 150)
                #endif
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Seal design", selection: $useImage) {
                        Text("Text").tag(false)
                        Text("Image").tag(true)
                    }
                    .labelsHidden().pickerStyle(.segmented)
                    // Keep the sheet at its original size while the importer closes.
                    Group {
                        if useImage { imageControls } else { inscriptionControls(inscription) }
                    }
                    .frame(height: 58, alignment: .leading)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Shape")
                        Picker("Shape", selection: $shape) {
                            ForEach(SealShape.allCases, id: \.self) { shape in
                                Text(shape.rawValue.capitalized).tag(shape)
                            }
                        }
                        .labelsHidden().pickerStyle(.segmented)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Wax color")
                        HStack(spacing: 7) {
                            ForEach(SealColor.allCases, id: \.self) { tint in
                                Button { color = tint } label: {
                                    Circle().fill(tint.wax)
                                        .frame(width: 18, height: 18)
                                        .padding(3)
                                        .overlay(Circle().strokeBorder(color == tint ? DeskPalette.ink : .clear, lineWidth: 1.5))
                                }
                                .buttonStyle(.plain)
                                .help(tint.rawValue.capitalized)
                                .accessibilityLabel(tint.rawValue.capitalized)
                                .accessibilityAddTraits(color == tint ? .isSelected : [])
                            }
                            Text(color.rawValue.capitalized).foregroundColor(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if forExport {
                HStack {
                    Text("After unfolding")
                    Spacer()
                    DeskPopUp(title: "After unfolding", selection: $effect,
                              choices: LetterEffect.allCases, label: { $0.label }, usesOliveHighlight: true)
                        .frame(width: 220, height: 26)
                }
                if photoCount >= 2 {
                    Toggle("Fan out photos on opening", isOn: $fanPhotos)
                        .help("Show all \(photoCount) photos together after the letter unfolds.")
                }
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Require a password", isOn: $requirePassword)
                        .onChange(of: requirePassword) { enabled in
                            if !enabled { password = ""; confirmation = "" }
                        }
                    HStack(spacing: 12) {
                        SecureField("Password", text: $password)
                        SecureField("Confirm password", text: $confirmation)
                    }
                    .disabled(!requirePassword)
                    if !requirePassword {
                        Text("Anyone with a copy can read this letter.").foregroundColor(.secondary)
                    } else if !confirmation.isEmpty && !passwordsMatch {
                        Text("The passwords don’t match.").foregroundColor(.red)
                    } else {
                        Text("Share the password separately. Inkrail can’t recover it.")
                            .foregroundColor(.secondary)
                    }
                }
                .textFieldStyle(.roundedBorder)
            }
            Divider()
            if forExport {
                HStack(alignment: .firstTextBaseline, spacing: 22) {
                    #if os(iOS)
                    Text("Export as")
                    #else
                    Text("Export as").frame(width: 150, alignment: .leading)
                    #endif
                    VStack(alignment: .leading, spacing: 6) {
                        Picker("Export as", selection: $destination) {
                            Text("HTML file").tag(Destination.html)
                            Text("Reader link").tag(Destination.readerLink)
                            Text("QR card").tag(Destination.qrCard)
                        }
                        .labelsHidden().pickerStyle(.segmented)
                        .help("Inkrail creates your export on this device. Nothing is uploaded.")
                        Text(destination.explanation)
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            HStack {
                if !forExport && existing != nil {
                    Button("Remove seal") { apply(nil, nil); dismiss() }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(forExport ? destination.actionTitle : (existing == nil ? "Apply seal" : "Save changes"), action: finish)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(DeskPrimaryButtonStyle())
                    .disabled(!canApply)
            }
        }
        .font(.system(size: 12))
        .foregroundColor(DeskPalette.ink)
        #if os(iOS)
        .frame(maxWidth: 530)
        .padding(24)
        .modifier(TabletPanel())
        #else
        .frame(width: forExport ? 510 : 412)
        .padding(24)
        .background { DeskPalette.paper.ignoresSafeArea() }
        .preferredColorScheme(.light)
        #endif
        .fileImporter(isPresented: $choosingImage, allowedContentTypes: [.png, .jpeg]) { result in
            importingImage = true
            imageError = nil
            Task { @MainActor in
                defer { importingImage = false }
                do {
                    let url = try result.get()
                    emblemPNG = try await Task.detached(priority: .userInitiated) {
                        try SealEmblem.load(from: url)
                    }.value
                } catch {
                    imageError = error.localizedDescription
                }
            }
        }
        .onDisappear {
            password = ""
            confirmation = ""
        }
    }

    private var imageControls: some View {
        let message = imageError ?? "PNG or JPEG, up to 10 MB. Transparent emblems work best."
        return VStack(alignment: .leading, spacing: 5) {
            Button { choosingImage = true } label: {
                Label(importingImage ? "Preparing image…" : (emblemPNG == nil ? "Choose image…" : "Replace image…"),
                      systemImage: "photo")
            }
            .disabled(importingImage)
            Text(message)
                .font(.system(size: 11))
                .foregroundColor(imageError == nil ? .secondary : .red)
                .lineLimit(2, reservesSpace: true)
                .help(message)
        }
    }

    private func inscriptionControls(_ inscription: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("Inscription")
                Spacer()
                Text("\(inscription.count)/\(LetterSeal.maximumTextLength)")
                    .foregroundColor(inscription.count > LetterSeal.maximumTextLength ? .red : .secondary)
                    .monospacedDigit()
                    .accessibilityLabel("\(inscription.count) of \(LetterSeal.maximumTextLength) characters")
            }
            TextField("Your text", text: $text)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Seal inscription")
        }
    }
}
