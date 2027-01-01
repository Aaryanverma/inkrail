import Foundation

public struct TextEmphasis: OptionSet, Codable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let bold = Self(rawValue: 1 << 0)
    public static let italic = Self(rawValue: 1 << 1)
    public static let underline = Self(rawValue: 1 << 2)
    public static let strikethrough = Self(rawValue: 1 << 3)
    public static let code = Self(rawValue: 1 << 4)
}

/// A span in the letter's UTF-16 text, matching NSTextStorage coordinates.
public struct TextFormatRun: Codable, Equatable, Sendable {
    public let location: Int
    public let length: Int
    public let emphasis: TextEmphasis

    public init(location: Int, length: Int, emphasis: TextEmphasis) {
        self.location = location
        self.length = length
        self.emphasis = emphasis
    }
}

public struct Page: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public var modifiedAt: Date
    public private(set) var privateTitle: String?
    private var storedSeal: LetterSeal?
    public var seal: LetterSeal? {
        get { storedSeal }
        set { storedSeal = newValue != nil && canApplySeal ? newValue : nil }
    }
    private(set) var storedPolaroids: [StoredPolaroid]?
    /// Includes prints waiting for their JPEG, which still occupy a slot.
    public var photoCount: Int { storedPolaroids?.count ?? 0 }
    public var polaroids: [Polaroid] {
        get { storedPolaroids?.compactMap(\.photo) ?? [] }
        set {
            let missing = (storedPolaroids ?? []).enumerated().filter { $0.element.photo == nil }
            var updated = newValue.prefix(Polaroid.maximumCount - missing.count).map(StoredPolaroid.available)
            for (index, entry) in missing { updated.insert(entry, at: min(index, updated.count)) }
            replacePhotos(updated)
            if storedSeal != nil && !canApplySeal { storedSeal = nil }
        }
    }

    private mutating func replacePhotos(_ entries: [StoredPolaroid]) {
        let candidates = entries.prefix(Polaroid.maximumCount)
        let count = candidates.contains { $0.sheet > 0 } ? sheetCount : 1
        let photos = candidates.filter { (0..<count).contains($0.sheet) }.sorted { $0.sheet < $1.sheet }
        storedPolaroids = photos.isEmpty ? nil : photos
    }
    var hasContent: Bool { storedPolaroids != nil || text.contains { !$0.isWhitespace } }
    public var canApplySeal: Bool { hasContent }
    public var text: String {
        didSet {
            storedFormatting = nil
            if let storedPolaroids, text.utf8.contains(0x0C) || oldValue.utf8.contains(0x0C) {
                // Pasting a page break into one editor leaves its photos after the suffix.
                let last = sheetCount - 1
                let split = !oldValue.utf8.contains(0x0C)
                self.storedPolaroids = storedPolaroids.map { $0.onSheet(split ? last : min(last, $0.sheet)) }
            }
            if storedSeal != nil && !canApplySeal { storedSeal = nil }
        }
    }
    private var storedFormatting: [TextFormatRun]?
    public var formatting: [TextFormatRun] {
        get { storedFormatting ?? [] }
        set {
            let runs = Self.validated(newValue, for: text)
            storedFormatting = runs.isEmpty ? nil : runs
        }
    }

    public init(id: UUID = UUID(), createdAt: Date = Date(), modifiedAt: Date? = nil,
                text: String = "", formatting: [TextFormatRun] = [], seal: LetterSeal? = nil,
                polaroids: [Polaroid] = []) {
        self.id = id
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt ?? createdAt
        self.text = text
        self.formatting = formatting
        self.polaroids = polaroids
        self.seal = seal
    }

    /// A new letter keeps the exact formatting and all photo references of the version.
    public init(copying version: Page, createdAt: Date = Date()) {
        self.init(createdAt: createdAt, text: version.text)
        storedFormatting = version.storedFormatting
        storedPolaroids = version.storedPolaroids
        storedSeal = version.storedSeal
        privateTitle = version.privateTitle
    }

    private enum CodingKeys: String, CodingKey {
        case id, createdAt, modifiedAt, text, privateTitle
        case storedSeal = "seal"
        case storedFormatting = "formatting"
        case storedPolaroids = "polaroids"
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // Letters written before emphasis was supported have no formatting key.
        // Unreadable styling should never cost the writer their text.
        let formatting = (try? values.decode([TextFormatRun].self, forKey: .storedFormatting)) ?? []
        // A damaged photo should leave the writing and other prints intact.
        var photos: [StoredPolaroid] = []
        if var items = try? values.nestedUnkeyedContainer(forKey: .storedPolaroids) {
            while !items.isAtEnd, items.currentIndex < Polaroid.maximumCount {
                guard let item = try? items.superDecoder() else { break }
                if let photo = try? StoredPolaroid(from: item) { photos.append(photo) }
            }
        }
        self.init(id: try values.decode(UUID.self, forKey: .id),
                  createdAt: try values.decode(Date.self, forKey: .createdAt),
                  modifiedAt: try values.decode(Date.self, forKey: .modifiedAt),
                  text: try values.decode(String.self, forKey: .text),
                  formatting: formatting)
        replacePhotos(photos)
        seal = try? values.decode(LetterSeal.self, forKey: .storedSeal)
        if let title = try? values.decode(String.self, forKey: .privateTitle) {
            setPrivateTitle(title)
        }
    }

    private static func validated(_ runs: [TextFormatRun], for text: String) -> [TextFormatRun] {
        guard !runs.isEmpty else { return [] }
        let source = text as NSString
        let supported: TextEmphasis = [.bold, .italic, .underline, .strikethrough, .code]
        var result: [TextFormatRun] = []
        var end = 0
        for run in runs.sorted(by: { $0.location < $1.location }) {
            let emphasis = run.emphasis.intersection(supported)
            guard !emphasis.isEmpty, run.location >= end, run.length > 0,
                  run.location < source.length, run.length <= source.length - run.location else { continue }
            let nextEnd = run.location + run.length
            guard !UTF16.isTrailSurrogate(source.character(at: run.location)),
                  nextEnd == source.length || !UTF16.isTrailSurrogate(source.character(at: nextEnd)) else { continue }
            result.append(TextFormatRun(location: run.location, length: run.length, emphasis: emphasis))
            end = nextEnd
        }
        return result
    }

    public mutating func setPrivateTitle(_ title: String) {
        let singleLine = title.split(whereSeparator: \.isNewline).joined(separator: " ")
        let trimmed = singleLine.trimmingCharacters(in: .whitespacesAndNewlines)
        privateTitle = trimmed.isEmpty ? nil : trimmed
    }

    public var title: String { privateTitle ?? openingLineTitle }

    private var openingLineTitle: String {
        let first = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty }) ?? "Untitled letter"
        return String(first.prefix(64))
    }

    // A period needs a word boundary so decimals and domains stay together.
    // Other sentence marks, such as 。 and ！, can run into the next word.
    private static let sentenceEnding = try! NSRegularExpression(pattern: #"""
        (?:
            (?<!\b(?:Mr|Mrs|Ms|Dr|Prof|Sr|Jr|\p{L}\.\p{L}))
            \. (?=[\s\p{Pe}\p{Pf}"']|$)
          | [\p{Sentence_Terminal}&&[^.]]
        )
        [\p{Sentence_Terminal}]* [\p{Pe}\p{Pf}"']*
        """#, options: [.allowCommentsAndWhitespace, .caseInsensitive])

    public var preview: String {
        let body = text as NSString
        var excerptRange = NSRange(location: 0, length: body.length)
        var sentenceCount = 0
        Self.sentenceEnding.enumerateMatches(in: text, range: excerptRange) { match, _, stop in
            guard let match else { return }
            sentenceCount += 1
            if sentenceCount == 2 {
                excerptRange.length = NSMaxRange(match.range)
                stop.pointee = true
            }
        }

        var excerpt = body.substring(with: excerptRange).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !excerpt.isEmpty else { return "" }
        // A single completed sentence can be followed by an entire draft.
        excerpt = String(excerpt.prefix(sentenceCount == 0 ? 140 : 240)).trimmingCharacters(in: .whitespaces)
        while excerpt.last == "." { excerpt.removeLast() }
        return excerpt + "..."
    }

    public var exportName: String {
        let invalid = CharacterSet(charactersIn: "/\\:?%*|\"<>\n\r\t")
        let cleaned = openingLineTitle.components(separatedBy: invalid).joined(separator: "-")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.init(charactersIn: ".")))
        // Leave room for the longest export suffix, including " (Text Only).pdf".
        var name = ""
        for character in cleaned.prefix(64) {
            guard name.utf8.count + character.utf8.count <= 230 else { break }
            name.append(character)
        }
        return name.isEmpty ? "Untitled letter" : name
    }
}

extension Page {
    /// A library Page is one letter. Form feeds keep its sheets in the same
    /// searchable text and UTF-16 coordinate space as existing saved letters.
    public static let sheetSeparator = "\u{000C}"
    public var sheetCount: Int { 1 + text.utf8.lazy.filter { $0 == 0x0C }.count }

    /// Editor and export views use local offsets. Split crossing runs at the
    /// boundary, keeping leading, adjacent and trailing blank sheets intact.
    public var sheets: [Page] {
        get {
            guard text.utf8.contains(0x0C) else { return [self] }
            let parts = text.components(separatedBy: Self.sheetSeparator)
            let runs = formatting
            var start = 0, index = 0
            return parts.enumerated().map { position, part in
                let end = start + part.utf16.count
                var local: [TextFormatRun] = []
                while index < runs.count, runs[index].location < end {
                    let run = runs[index]
                    let lower = max(start, run.location)
                    let upper = min(end, run.location + run.length)
                    if lower < upper {
                        local.append(TextFormatRun(location: lower - start, length: upper - lower,
                                                   emphasis: run.emphasis))
                    }
                    if run.location + run.length > end { break }
                    index += 1
                }
                start = end + 1
                var sheet = self
                sheet.storedPolaroids = nil
                sheet.text = part
                if let storedPolaroids {
                    sheet.replacePhotos(storedPolaroids.filter { $0.sheet == position }.map { $0.onSheet(0) })
                }
                sheet.storedFormatting = local.isEmpty ? nil : local
                // The letter may have a seal even when its last sheet is blank.
                sheet.storedSeal = position == parts.count - 1 ? seal : nil
                return sheet
            }
        }
        set {
            var runs: [TextFormatRun] = []
            var photos: [StoredPolaroid] = []
            let hasPhotos = newValue.contains { $0.storedPolaroids != nil }
            var offset = 0
            var position = 0
            for sheet in newValue {
                for run in sheet.formatting {
                    runs.append(TextFormatRun(location: offset + run.location, length: run.length,
                                              emphasis: run.emphasis))
                }
                if hasPhotos {
                    for photo in sheet.storedPolaroids ?? [] { photos.append(photo.onSheet(position + photo.sheet)) }
                    position += sheet.sheetCount
                }
                offset += sheet.text.utf16.count + 1
            }
            // Revalidate the letter's seal after replacing both the writing and prints.
            let previousSeal = seal
            storedPolaroids = nil
            text = newValue.map(\.text).joined(separator: Self.sheetSeparator)
            storedFormatting = runs.isEmpty ? nil : runs
            replacePhotos(photos)
            seal = previousSeal
        }
    }
}

public enum PaperKind: String, Codable, CaseIterable, Sendable {
    case ivory, cream, white
    public var label: String { rawValue.capitalized }
}
/// Stable identifiers for where a letter's first writing line begins.
public enum PaperStartPosition: String, Codable, CaseIterable, Identifiable, Sendable {
    case top, bottom

    public var id: String { rawValue }
    public var label: String { rawValue.capitalized }

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: value) ?? WritingPreferences.defaults.paperStartPosition
    }
}
public enum CapsuleFinish: String, Codable, CaseIterable, Sendable {
    case porcelain, sage, cobalt, terracotta, graphite
    public var label: String { rawValue.capitalized }
}
public enum RailFinish: String, Codable, CaseIterable, Sendable {
    case steel, brass, charcoal
    public var label: String { rawValue.capitalized }
}
public enum RibbonColor: String, Codable, CaseIterable, Sendable {
    case carbon, midnight, oxblood
    public var label: String { rawValue.capitalized }
}

/// Global preferences. Additive keys retain the existing v1 storage location.
public struct WritingPreferences: Codable, Equatable, Sendable {
    public static let defaults = WritingPreferences()

    public var mechanismStyle: MechanismStyle = .walnut
    public var matchRailToStyle: Bool = true
    public var paper: PaperKind = .ivory
    public var paperStartPosition: PaperStartPosition = .bottom
    public var paperMotion: PaperMotion = .roll
    public var paperTexture: PaperTexture = .classic
    public var textureStrength: Double = 0.70
    public var paperEmbossing: PaperEmbossing = .makerMark
    public var embossingDepth: Double = 0.70
    public var capsule: CapsuleFinish = .porcelain
    public var rail: RailFinish = .steel
    public var ribbon: RibbonColor = .carbon
    public var fontSize: Double = 20
    public var writingFont: WritingFont = .courier
    public var inkStrength: Double = 0.88
    public var wornInk: Bool = true
    public var inkBuildup: Double = 0.55
    public var wideMargins: Bool = true
    public var curvedPaper: Bool = true
    public var marginStyle: PaperMarginStyle = .none
    /// Compatibility with the original Botanical margins toggle.
    public var garden: Bool {
        get { marginStyle == .botanical }
        set {
            if newValue { marginStyle = .botanical }
            else if marginStyle == .botanical { marginStyle = .none }
        }
    }
    public var deskFinish: DeskFinish = .charcoal
    public var deskAccent: DeskAccent = .none
    public var widerFocusPaper: Bool = true
    public var hideMachineInFocus: Bool = false
    public var soundEnabled: Bool = true
    public var soundVolume: Double = 0.55
    public var typewriterSound: TypewriterSound = .classic
    // Remember the mix, but every launch starts with ambient playback off.
    public var ambientSound: AmbientSound = .rain
    public var ambientVolume: Double = 0.25
    public var nightMode: Bool = false
    public var lampIntensity: Double = 0.85
    public var lampWarmth: Double = 0.55
    public init() {}

    /// Paper motion changes drawing and feed timing, never the chosen
    /// starting position. Both Sheet and Roll honor Top and Bottom.
    public var effectivePaperStartPosition: PaperStartPosition {
        paperStartPosition
    }

    /// Distance from the sheet edge to the writing area, in points.
    public var writingMargin: Double { wideMargins ? 76 : 46 }

    private enum CodingKeys: String, CodingKey {
        case mechanismStyle
        case matchRailToStyle
        case paper
        case paperStartPosition
        case paperMotion
        case paperTexture
        case textureStrength
        case paperEmbossing
        case embossingDepth
        case capsule
        case rail
        case ribbon
        case fontSize
        case writingFont
        case inkStrength
        case wornInk
        case inkBuildup
        case wideMargins
        case curvedPaper
        case marginStyle
        case deskFinish
        case deskAccent
        case widerFocusPaper
        case hideMachineInFocus
        case soundEnabled
        case soundVolume
        case typewriterSound
        case ambientSound
        case ambientVolume
        case nightMode
        case lampIntensity
        case lampWarmth
    }

    private enum LegacyCodingKeys: String, CodingKey { case garden }

    /// Decode additive fields independently so new layout or style options never
    /// reset the user's existing paper, sound or lamp preferences.
    public init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        mechanismStyle = try values.decodeIfPresent(MechanismStyle.self, forKey: .mechanismStyle) ?? mechanismStyle
        matchRailToStyle = try values.decodeIfPresent(Bool.self, forKey: .matchRailToStyle) ?? matchRailToStyle
        paper = try values.decodeIfPresent(PaperKind.self, forKey: .paper) ?? paper
        paperStartPosition = try values.decodeIfPresent(PaperStartPosition.self, forKey: .paperStartPosition) ?? paperStartPosition
        paperMotion = try values.decodeIfPresent(PaperMotion.self, forKey: .paperMotion) ?? paperMotion
        paperTexture = try values.decodeIfPresent(PaperTexture.self, forKey: .paperTexture) ?? paperTexture
        textureStrength = try values.decodeIfPresent(Double.self, forKey: .textureStrength) ?? textureStrength
        paperEmbossing = try values.decodeIfPresent(PaperEmbossing.self, forKey: .paperEmbossing) ?? paperEmbossing
        embossingDepth = try values.decodeIfPresent(Double.self, forKey: .embossingDepth) ?? embossingDepth
        capsule = try values.decodeIfPresent(CapsuleFinish.self, forKey: .capsule) ?? capsule
        rail = try values.decodeIfPresent(RailFinish.self, forKey: .rail) ?? rail
        ribbon = try values.decodeIfPresent(RibbonColor.self, forKey: .ribbon) ?? ribbon
        fontSize = try values.decodeIfPresent(Double.self, forKey: .fontSize) ?? fontSize
        writingFont = try values.decodeIfPresent(WritingFont.self, forKey: .writingFont) ?? writingFont
        inkStrength = try values.decodeIfPresent(Double.self, forKey: .inkStrength) ?? inkStrength
        wornInk = try values.decodeIfPresent(Bool.self, forKey: .wornInk) ?? wornInk
        inkBuildup = try values.decodeIfPresent(Double.self, forKey: .inkBuildup) ?? inkBuildup
        wideMargins = try values.decodeIfPresent(Bool.self, forKey: .wideMargins) ?? wideMargins
        curvedPaper = try values.decodeIfPresent(Bool.self, forKey: .curvedPaper) ?? curvedPaper
        if let style = try values.decodeIfPresent(PaperMarginStyle.self, forKey: .marginStyle) {
            marginStyle = style
        } else {
            let legacy = try decoder.container(keyedBy: LegacyCodingKeys.self)
            if try legacy.decodeIfPresent(Bool.self, forKey: .garden) == true {
                marginStyle = .botanical
            }
        }
        deskFinish = try values.decodeIfPresent(DeskFinish.self, forKey: .deskFinish) ?? deskFinish
        deskAccent = try values.decodeIfPresent(DeskAccent.self, forKey: .deskAccent) ?? deskAccent
        widerFocusPaper = try values.decodeIfPresent(Bool.self, forKey: .widerFocusPaper) ?? widerFocusPaper
        hideMachineInFocus = try values.decodeIfPresent(Bool.self, forKey: .hideMachineInFocus) ?? hideMachineInFocus
        soundEnabled = try values.decodeIfPresent(Bool.self, forKey: .soundEnabled) ?? soundEnabled
        soundVolume = try values.decodeIfPresent(Double.self, forKey: .soundVolume) ?? soundVolume
        typewriterSound = try values.decodeIfPresent(TypewriterSound.self, forKey: .typewriterSound) ?? typewriterSound
        ambientSound = try values.decodeIfPresent(AmbientSound.self, forKey: .ambientSound) ?? ambientSound
        ambientVolume = try values.decodeIfPresent(Double.self, forKey: .ambientVolume) ?? ambientVolume
        nightMode = try values.decodeIfPresent(Bool.self, forKey: .nightMode) ?? nightMode
        lampIntensity = try values.decodeIfPresent(Double.self, forKey: .lampIntensity) ?? lampIntensity
        lampWarmth = try values.decodeIfPresent(Double.self, forKey: .lampWarmth) ?? lampWarmth
        clamp()
    }

    public mutating func clamp() {
        textureStrength = min(1, max(0, textureStrength.isFinite ? textureStrength : Self.defaults.textureStrength))
        embossingDepth = min(1, max(0, embossingDepth.isFinite ? embossingDepth : Self.defaults.embossingDepth))
        fontSize = min(28, max(15, fontSize.isFinite ? fontSize : Self.defaults.fontSize))
        inkStrength = min(1, max(0.35, inkStrength.isFinite ? inkStrength : Self.defaults.inkStrength))
        inkBuildup = min(1, max(0, inkBuildup.isFinite ? inkBuildup : Self.defaults.inkBuildup))
        soundVolume = min(1, max(0, soundVolume.isFinite ? soundVolume : Self.defaults.soundVolume))
        ambientVolume = min(1, max(0, ambientVolume.isFinite ? ambientVolume : Self.defaults.ambientVolume))
        lampIntensity = min(1, max(0.25, lampIntensity.isFinite ? lampIntensity : Self.defaults.lampIntensity))
        lampWarmth = min(1, max(0, lampWarmth.isFinite ? lampWarmth : Self.defaults.lampWarmth))
    }
}
