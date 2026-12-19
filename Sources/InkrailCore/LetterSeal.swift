import Foundation

public enum SealShape: String, CaseIterable, Codable, Sendable {
    case round, oval, scalloped
}

public enum SealColor: String, CaseIterable, Codable, Sendable {
    case oxblood, forest, navy, plum
}

/// A wax impression attached to the end of one letter.
public struct LetterSeal: Codable, Equatable, Sendable {
    public static let maximumTextLength = 24
    public static let maximumEmblemDimension = 192
    public static let maximumEmblemBytes = 128 * 1024
    public let text: String
    public let shape: SealShape
    public let color: SealColor
    /// Small, self-contained impression. The original photo and its file path stay out of the letter.
    public let emblemPNG: Data?

    public static func singleLine(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    public init(text: String = "Sealed", shape: SealShape = .round, color: SealColor = .oxblood,
                emblemPNG: Data? = nil) {
        self.emblemPNG = emblemPNG.flatMap { Self.validEmblem($0) ? $0 : nil }
        // Plain text exports and older readers get a neutral fallback, never a hidden inscription.
        let inscription = self.emblemPNG == nil ? Self.singleLine(text) : ""
        self.text = inscription.isEmpty ? "Sealed" : inscription.prefix(Self.maximumTextLength).trimmingCharacters(in: .whitespaces)
        self.shape = shape
        self.color = color
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let text = Self.singleLine(try values.decode(String.self, forKey: .text))
        guard !text.isEmpty, text.count <= Self.maximumTextLength else {
            throw DecodingError.dataCorruptedError(forKey: .text, in: values, debugDescription: "Invalid seal inscription")
        }
        let image = try values.decodeIfPresent(Data.self, forKey: .emblemPNG)
        self.init(text: text, shape: try values.decode(SealShape.self, forKey: .shape),
                  color: try values.decode(SealColor.self, forKey: .color), emblemPNG: image)
        if image != nil && emblemPNG == nil {
            throw DecodingError.dataCorruptedError(forKey: .emblemPNG, in: values, debugDescription: "Invalid seal image")
        }
    }

    // Bound imported PNGs before passing them to an image decoder on either desk.
    private static func validEmblem(_ data: Data) -> Bool {
        guard (57...maximumEmblemBytes).contains(data.count),
              data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82]),
              data.suffix(12).elementsEqual([0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130]),
              data.dropFirst(37).range(of: Data("IDAT".utf8)) != nil else { return false }
        let dimensions = data.dropFirst(16).prefix(8)
        let width = dimensions.prefix(4).reduce(0) { $0 << 8 | Int($1) }
        let height = dimensions.suffix(4).reduce(0) { $0 << 8 | Int($1) }
        return (1...maximumEmblemDimension).contains(width) && (1...maximumEmblemDimension).contains(height)
    }
}
