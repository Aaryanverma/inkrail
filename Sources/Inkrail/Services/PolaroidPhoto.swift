import CoreGraphics
import Foundation
import ImageIO
import InkrailCore
import UniformTypeIdentifiers

/// Apply the same limits and EXIF orientation handling to photos and wax emblems.
enum LocalImage {
    enum ImportError: LocalizedError {
        case unsupported, tooLarge, transparent

        var errorDescription: String? {
            switch self {
            case .unsupported: return "Couldn’t read this image. Try a PNG or JPEG."
            case .tooLarge: return "Choose an image up to 10 MB and 50 megapixels."
            case .transparent: return "This image is fully transparent. Choose a visible design."
            }
        }
    }

    static func thumbnail(from url: URL, types: [UTType], maxSide: (Int, Int) -> Int) throws -> CGImage {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let file = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard file.isRegularFile == true, let size = file.fileSize else { throw ImportError.unsupported }
        guard size <= 10 * 1024 * 1024 else { throw ImportError.tooLarge }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let type = CGImageSourceGetType(source) as String?,
              types.contains(where: { $0.identifier == type }),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, width > 0,
              let height = info[kCGImagePropertyPixelHeight] as? Int, height > 0 else { throw ImportError.unsupported }
        guard width <= 50_000_000 / height else { throw ImportError.tooLarge }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(max(width, height), maxSide(width, height))
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ImportError.unsupported
        }
        return image
    }
}

enum PolaroidPhoto {
    static let types: [UTType] = [.png, .jpeg, .heic, .heif]

    static func load(from url: URL) throws -> Polaroid {
        let image = try LocalImage.thumbnail(from: url, types: types) { width, height in
            // Keep the short side sharp after cropping, with a ceiling for panoramas.
            let side = Polaroid.maximumDimension
            return min(side * 4, side * max(width, height) / min(width, height))
        }
        let crop = min(image.width, image.height)
        let side = min(crop, Polaroid.maximumDimension)
        let square = CGRect(x: (image.width - crop) / 2, y: (image.height - crop) / 2, width: crop, height: crop)
        guard let cropped = image.cropping(to: square), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw LocalImage.ImportError.unsupported }

        // Flatten transparency onto paper and encode only the visible pixels.
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(bounds)
        context.interpolationQuality = .high
        context.draw(cropped, in: bounds)
        guard let bitmap = context.makeImage() else { throw LocalImage.ImportError.unsupported }
        for quality in [0.86, 0.72, 0.55, 0.38] {
            let data = NSMutableData()
            guard let writer = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
            else { throw LocalImage.ImportError.unsupported }
            CGImageDestinationAddImage(writer, bitmap, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            if CGImageDestinationFinalize(writer), let photo = Polaroid(jpeg: data as Data) { return photo }
        }
        throw LocalImage.ImportError.unsupported
    }
}
