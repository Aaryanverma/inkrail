import CoreImage
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import zlib

/// Keep the QR targets, artwork and PNG packet in sync with qr-card.js and qr-data.js.
struct LetterQRCard: Sendable {
    let png: Data
    let direct: Bool

    @MainActor init(_ letter: InteractiveLetterExport.ReaderLetter) async throws {
        // Render only the small seal on the main actor. Reuse the desk's
        // impression, including its text layout and custom emblem treatment.
        let renderer = ImageRenderer(content: LetterSealMark(seal: letter.seal).environment(\.colorScheme, .light))
        renderer.scale = 5
        guard let seal = renderer.cgImage else { throw Self.drawingError }
        let direct = !letter.suggestFile
        self.direct = direct
        png = try await Task.detached(priority: .userInitiated) {
            let url = direct ? letter.link : InteractiveLetterExport.ReaderLetter.address + "#card"
            let image = try Self.draw(url: url, direct: direct, seal: seal)
            return try Self.embed(letter.file, in: image)
        }.value
    }

    private static var drawingError: CocoaError {
        CocoaError(.fileWriteUnknown, userInfo: [
            NSLocalizedDescriptionKey: "Couldn’t create the QR card. Try sharing a link or an .inkrail file."
        ])
    }

    private static func draw(url: String, direct: Bool, seal: CGImage) throws -> CGImage {
        let parameters: [String: Any] = ["inputMessage": Data(url.utf8), "inputCorrectionLevel": "M"]
        guard let qr = CIFilter(name: "CIQRCodeGenerator", parameters: parameters)?.outputImage,
              let bitmap = qr.cgImage ?? CIContext().createCGImage(qr, from: qr.extent),
              let paper = InkrailResources.artwork(direct ? "ReaderCard-direct" : "ReaderCard-file"),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let canvas = CGContext(data: nil, width: 2048, height: 3072, bitsPerComponent: 8,
                                     bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw drawingError }
        canvas.interpolationQuality = .high
        canvas.draw(paper, in: CGRect(x: 0, y: 0, width: canvas.width, height: canvas.height))
        canvas.saveGState()
        canvas.translateBy(x: 1024, y: 3072 - 1104)
        canvas.rotate(by: -.pi / 60)
        canvas.setShadow(offset: CGSize(width: 3, height: -11), blur: 12,
                         color: CGColor(red: 72/255, green: 52/255, blue: 36/255, alpha: 1/3))
        canvas.draw(seal, in: CGRect(x: -278, y: -222.5, width: 556, height: 445))
        canvas.restoreGState()

        let width = bitmap.width
        var pixels = [UInt8](repeating: 255, count: width * width)
        try pixels.withUnsafeMutableBytes { buffer in
            guard let grid = CGContext(data: buffer.baseAddress, width: width, height: width, bitsPerComponent: 8,
                                       bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                       bitmapInfo: CGImageAlphaInfo.none.rawValue) else { throw drawingError }
            grid.draw(bitmap, in: CGRect(x: 0, y: 0, width: width, height: width))
        }
        // Strip Core Image's margin, then center an integer grid with at least
        // four blank modules on every side. Pixel rows start at the top.
        guard let first = pixels.firstIndex(where: { $0 < 128 }) else { throw drawingError }
        let inset = first / width
        let size = width - 2 * inset
        guard (21...177).contains(size), size % 4 == 1 else { throw drawingError }
        // Six pixels per module even for a 169-module, 2,000-byte link.
        let step = (direct ? 1062 : 920) / (size + 8)
        let left = (canvas.width - step * size) / 2
        let top = (2 * 2144 - step * size) / 2
        canvas.translateBy(x: CGFloat(left), y: CGFloat(canvas.height - top))
        canvas.scaleBy(x: CGFloat(step), y: -CGFloat(step))
        canvas.setShouldAntialias(false)
        canvas.setFillColor(CGColor(red: 20/255, green: 44/255, blue: 34/255, alpha: 1))
        for row in 0..<size {
            for col in 0..<size where pixels[(row + inset) * width + col + inset] < 128 {
                canvas.fill(CGRect(x: col, y: row, width: 1, height: 1))
            }
        }
        guard let image = canvas.makeImage() else { throw drawingError }
        return image
    }

    // Insert one standard tEXt chunk before IEND. Use the same ASCII packet
    // as a saved .inkrail file, including its existing password protection.
    private static func embed(_ packet: String, in image: CGImage) throws -> Data {
        let output = NSMutableData()
        guard let writer = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)
        else { throw drawingError }
        CGImageDestinationAddImage(writer, image, nil)
        guard CGImageDestinationFinalize(writer) else { throw drawingError }
        var png = output as Data
        let end = Data([0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130])
        guard png.suffix(end.count) == end else { throw drawingError }
        var chunk = Data("tEXtInkrail\0".utf8)
        // Include the chunk length and CRC in the reader's 32 MiB file limit.
        guard png.count + chunk.count + packet.utf8.count + 8 <= 32 * 1024 * 1024 else {
            throw CocoaError(.fileWriteUnknown, userInfo: [
                NSLocalizedDescriptionKey: "This letter is too large for a QR card. Save the .inkrail file instead."
            ])
        }
        png.removeLast(end.count)
        chunk.append(contentsOf: packet.utf8)
        let checksum = chunk.withUnsafeBytes { crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt($0.count)) }
        withUnsafeBytes(of: UInt32(chunk.count - 4).bigEndian) { png.append(contentsOf: $0) }
        png.append(chunk)
        withUnsafeBytes(of: UInt32(checksum).bigEndian) { png.append(contentsOf: $0) }
        png.append(end)
        return png
    }
}
