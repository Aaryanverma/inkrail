import CoreGraphics
import Foundation
import ImageIO
import InkrailCore
import UniformTypeIdentifiers

/// Turn a local photo or drawing into a small, translucent gold wax impression.
enum SealEmblem {
    enum ImportError: LocalizedError {
        case unsupported, tooLarge, transparent

        var errorDescription: String? {
            switch self {
            case .unsupported: return "Couldn’t read this image. Choose a PNG or JPEG."
            case .tooLarge: return "Choose an image up to 10 MB and 50 megapixels."
            case .transparent: return "This image is fully transparent. Choose a visible design."
            }
        }
    }

    static func load(from url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let file = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard file.isRegularFile == true, let size = file.fileSize else { throw ImportError.unsupported }
        guard size <= 10 * 1024 * 1024 else { throw ImportError.tooLarge }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let type = CGImageSourceGetType(source) as String?,
              type == UTType.png.identifier || type == UTType.jpeg.identifier,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, width > 0,
              let height = info[kCGImagePropertyPixelHeight] as? Int, height > 0 else { throw ImportError.unsupported }
        guard width <= 50_000_000 / height else { throw ImportError.tooLarge }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(max(width, height), LetterSeal.maximumEmblemDimension)
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ImportError.unsupported
        }
        return try impression(of: image)
    }

    private static func impression(of image: CGImage) throws -> Data {
        let width = image.width, height = image.height
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { throw ImportError.unsupported }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Premultiplied RGB already weights the ink by its coverage. Use the border
        // to distinguish transparent logos, line art on paper and ordinary photos.
        var alpha = 0.0, light = 0.0, edgeAlpha = 0.0, edgeLight = 0.0, edgeCount = 0.0
        func luminance(_ i: Int) -> Double {
            0.2126 * Double(pixels[i]) + 0.7152 * Double(pixels[i + 1]) + 0.0722 * Double(pixels[i + 2])
        }
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                let a = Double(pixels[i + 3]), l = luminance(i)
                alpha += a
                light += l
                if x == 0 || x == width - 1 || y == 0 || y == height - 1 {
                    edgeAlpha += a
                    edgeLight += l
                    edgeCount += 1
                }
            }
        }
        guard alpha > 0 else { throw ImportError.transparent }
        let transparent = edgeAlpha < edgeCount * 255 * 0.9
        let background = edgeLight / max(1, edgeAlpha)
        var peak = 0.0
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                let a = Double(pixels[i + 3]), l = luminance(i)
                var strength: Double
                if transparent {
                    strength = light > alpha / 2 ? (a + l) / 2 : a - l / 2
                } else {
                    strength = background > 0.8 ? a - l : l
                    if (0.15...0.8).contains(background) {
                        // Soften the corners of a photo into the surrounding wax.
                        let radius = hypot((Double(x) * 2 + 1) / Double(width) - 1,
                                           (Double(y) * 2 + 1) / Double(height) - 1)
                        strength *= min(1, max(0, (1 - radius) * 10))
                    }
                }
                peak = max(peak, strength)
                pixels[i + 3] = UInt8(clamping: Int(strength.rounded()))
            }
        }
        for i in stride(from: 0, to: width * height * 4, by: 4) {
            if !transparent && peak < 255 * 0.05 { pixels[i + 3] = 255 }
            let opacity = Double(pixels[i + 3]) / 255
            pixels[i] = UInt8((241 * opacity).rounded())
            pixels[i + 1] = UInt8((218 * opacity).rounded())
            pixels[i + 2] = UInt8((187 * opacity).rounded())
        }

        // Encode a new bitmap so the letter never includes EXIF, location or the original file.
        let png = NSMutableData()
        guard let result = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil)
        else { throw ImportError.unsupported }
        CGImageDestinationAddImage(destination, result, nil)
        guard CGImageDestinationFinalize(destination), png.length <= LetterSeal.maximumEmblemBytes else {
            throw ImportError.unsupported
        }
        return png as Data
    }
}
