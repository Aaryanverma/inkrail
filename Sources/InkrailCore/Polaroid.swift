import Foundation

/// A small square print at the end of a sheet. Only the rendered JPEG and
/// its caption travel with the letter, never a reference to the source file.
public struct Polaroid: Codable, Equatable, Sendable {
    public static let maximumCount = 8
    public static let maximumBytes = 256 * 1024
    public static let maximumDimension = 640
    public static let maximumCaptionLength = 32

    public var sheet: Int
    public let jpeg: Data
    // Moving a print or editing its caption never changes the rendered bytes.
    let sha256: String?
    public private(set) var caption: String

    public init?(sheet: Int = 0, jpeg: Data, caption: String = "") {
        guard sheet >= 0, Self.validJPEG(jpeg) else { return nil }
        self.sheet = sheet
        self.jpeg = jpeg
        self.sha256 = LibraryPhotos.digest(jpeg)
        self.caption = Self.normalizedCaption(caption)
    }

    private static func normalizedCaption(_ caption: String) -> String {
        LetterSeal.singleLine(caption).prefix(maximumCaptionLength)
            .trimmingCharacters(in: .whitespaces)
    }

    public func withCaption(_ value: String) -> Self {
        var copy = self
        copy.caption = Self.normalizedCaption(value)
        return copy
    }

    func onSheet(_ position: Int) -> Self {
        var copy = self
        copy.sheet = position
        return copy
    }

    private enum CodingKeys: String, CodingKey { case sheet, jpeg, sha256, caption }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(sheet, forKey: .sheet)
        try values.encode(caption, forKey: .caption)
        if let library = encoder.userInfo[LibraryPhotos.key] as? LibraryPhotos {
            try values.encode(library.store(self), forKey: .sha256)
        } else {
            // Standalone Codable values and exports remain self-contained.
            try values.encode(jpeg, forKey: .jpeg)
        }
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let sheet = try values.decode(Int.self, forKey: .sheet)
        let caption = try values.decodeIfPresent(String.self, forKey: .caption) ?? ""
        if let library = decoder.userInfo[LibraryPhotos.key] as? LibraryPhotos, values.contains(.sha256) {
            let hash = try values.decode(String.self, forKey: .sha256)
            self = try library.read(hash).onSheet(sheet).withCaption(caption)
            return
        }
        let encoded = try values.decode(String.self, forKey: .jpeg)
        guard encoded.utf8.count <= (Self.maximumBytes + 2) / 3 * 4,
              let bytes = Data(base64Encoded: encoded),
              let photo = Self(sheet: sheet, jpeg: bytes, caption: caption)
        else { throw DecodingError.dataCorruptedError(forKey: .jpeg, in: values, debugDescription: "Invalid Polaroid") }
        self = photo
    }

    // Check the JPEG frame before allowing a saved or imported image into
    // a decoder. Skip variable-length APP segments (including EXIF) by size.
    private static func validJPEG(_ data: Data) -> Bool {
        guard data.count <= maximumBytes, data.starts(with: [0xff, 0xd8]),
              data.suffix(2).elementsEqual([0xff, 0xd9]) else { return false }
        func word(_ i: Int) -> Int { Int(data[i]) << 8 | Int(data[i + 1]) }
        var i = data.startIndex + 2
        var frame = false
        while i + 4 < data.endIndex, data[i] == 0xff {
            while i < data.endIndex, data[i] == 0xff { i += 1 }
            guard i + 3 <= data.endIndex else { return false }
            let marker = data[i]
            i += 1
            let length = word(i)
            guard length >= 2, i + length <= data.endIndex - 2 else { return false }
            if marker == 0xda { return frame && length >= 8 && i + length < data.endIndex - 2 }
            if (0xc0...0xcf).contains(marker), ![0xc4, 0xc8, 0xcc].contains(marker) {
                guard !frame, length >= 11, (1...maximumDimension).contains(word(i + 3)),
                      word(i + 3) == word(i + 5) else { return false }
                frame = true
            }
            i += length
        }
        return false
    }
}
