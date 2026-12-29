import SwiftUI
import InkrailCore
import ImageIO
import UniformTypeIdentifiers

private extension SealColor {
    var wax: Color {
        switch self {
        case .oxblood: return Color(hex: 0x923E36)
        case .forest: return Color(hex: 0x466653)
        case .navy: return Color(hex: 0x3F526E)
        case .plum: return Color(hex: 0x734964)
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
                        .offset(y: -2)
                } else {
                    VStack {
                        diamond
                        Spacer()
                        diamond
                    }
                    .frame(height: oval ? 45 : 51)
                    Text(verbatim: seal.text)
                        .font(.custom("Georgia-Bold", size: seal.text.count <= 3 ? 24 : 15))
                        .foregroundColor(Color(hex: 0xF1DABB).opacity(0.80))
                        .shadow(color: .black.opacity(0.58), radius: 0.35, x: -0.35, y: -0.6)
                        .shadow(color: .white.opacity(0.22), radius: 0.2, x: 0.35, y: 0.45)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .minimumScaleFactor(0.42)
                        .frame(width: oval ? 77 : 61, height: 37)
                }
            }
        }
        .frame(width: 120, height: 96)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(seal.color.rawValue.capitalized) \(seal.shape.rawValue) wax seal, \(showImprint ? description : "blank")")
    }

    private var diamond: some View {
        Rectangle().fill(Color(hex: 0xF1DABB).opacity(0.62))
            .frame(width: 2, height: 2)
            .rotationEffect(.degrees(45))
    }
}

struct LetterSealSheet: View {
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
        VStack(alignment: .leading, spacing: 16) {
            Text(forExport ? "Export interactive letter" : (existing == nil ? "Seal letter" : "Edit seal"))
                .font(.custom("Courier", size: 23))
            HStack(spacing: 22) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0xE6E1CE))
                    RoundedRectangle(cornerRadius: 6).strokeBorder(DeskPalette.ink.opacity(0.12))
                    LetterSealMark(seal: draft, showImprint: hasImprint)
                }
                .frame(width: 150)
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
                    Picker("After unfolding", selection: $effect) {
                        ForEach(LetterEffect.allCases, id: \.self) { effect in
                            Text(effect.label).tag(effect)
                        }
                    }
                    .labelsHidden().pickerStyle(.menu)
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
                        Text("Anyone with the file can open the letter.").foregroundColor(.secondary)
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
            HStack {
                if existing != nil && !forExport {
                    Button("Remove seal") { apply(nil, nil); dismiss() }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(forExport ? "Continue to export…" : (existing == nil ? "Apply seal" : "Save changes")) {
                    let options = forExport ? InteractiveLetterOptions(
                        effect: effect, password: requirePassword ? password : nil, fanPhotos: fanPhotos
                    ) : nil
                    apply(draft, options)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(DeskPrimaryButtonStyle())
                .disabled(!valid || (requirePassword && (password.isEmpty || !passwordsMatch)))
            }
        }
        .font(.system(size: 12))
        .foregroundColor(DeskPalette.ink)
        .frame(width: 412)
        .padding(24)
        .background { DeskPalette.paper.ignoresSafeArea() }
        .preferredColorScheme(.light)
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
