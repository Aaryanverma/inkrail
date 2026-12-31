// Run with Swift on macOS. Only the rendered stationery ships, never system
// fonts. The two exporters add the selected wax and the QR at double size.
import AppKit
import CoreText
import ImageIO
import UniformTypeIdentifiers

let scripts = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let resources = scripts.deletingLastPathComponent().appendingPathComponent("Sources/Inkrail/Resources")
let source = scripts.appendingPathComponent("fixtures/reader-stationery.png")
guard let image = CGImageSourceCreateWithURL(source as CFURL, nil),
      let paper = CGImageSourceCreateImageAtIndex(image, 0, nil),
      paper.width == 1024, paper.height == 1536,
      let space = CGColorSpace(name: CGColorSpace.sRGB),
      let canvas = CGContext(data: nil, width: paper.width, height: paper.height, bitsPerComponent: 8,
                             bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
else { fatalError("Expected a 1024 × 1536 stationery PNG") }

let forest = CGColor(red: 26/255, green: 48/255, blue: 38/255, alpha: 1)
let oxblood = CGColor(srgbRed: 129/255, green: 32/255, blue: 29/255, alpha: 1)
let gold = CGColor(srgbRed: 152/255, green: 112/255, blue: 53/255, alpha: 1)
typealias Run = (String, String, CGFloat, CGColor, CGFloat)

let captionFont = resources.appendingPathComponent("IBMPlexMono-Regular.woff2")
CTFontManagerRegisterFontsForURL(captionFont as CFURL, .process, nil)

func line(at baseline: CGFloat, _ runs: Run...) {
    let text = NSMutableAttributedString()
    for (value, name, size, ink, tracking) in runs {
        let font = CTFontCreateWithName(name as CFString, size, nil)
        precondition(CTFontCopyPostScriptName(font) as String == name, "Missing typeface \(name)")
        text.append(NSAttributedString(string: value, attributes: [.font: font, .foregroundColor: ink, .kern: tracking]))
    }
    let line = CTLineCreateWithAttributedString(text)
    let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    canvas.textMatrix = .identity
    canvas.textPosition = CGPoint(x: 512 - bounds.midX, y: 1536 - baseline)
    CTLineDraw(line, canvas)
}

func caption(_ text: String, at baseline: CGFloat) {
    // The reference has a 25 px ascender and a 21.2 px character pitch.
    line(at: baseline, (text, "IBMPlexMono-Regular", 34, forest, 0.8))
}

// Each corner is two recessed rules with a small diamond. Keep even the
// inner rule outside the full QR square, including its four-module margin.
func frame(qrSide: CGFloat) {
    // The 29 pt inner arc reaches about 21 pt inward along the diagonal.
    let half = qrSide / 2 + 24
    for x: CGFloat in [-1, 1] {
        for y: CGFloat in [-1, 1] {
            canvas.saveGState()
            canvas.translateBy(x: 512 - x * half, y: 1536 - 1072 - y * half)
            canvas.scaleBy(x: x, y: y)
            canvas.setStrokeColor(gold)
            canvas.setFillColor(gold)
            canvas.setLineWidth(2.2)
            for inset: CGFloat in [0, 7] {
                let length = inset == 0 ? 76.0 : 61.0
                let radius = 22 + inset
                let angle = asin(inset / radius)
                canvas.move(to: CGPoint(x: length, y: inset))
                canvas.addArc(center: .zero, radius: radius, startAngle: angle,
                              endAngle: .pi / 2 - angle, clockwise: false)
                canvas.addLine(to: CGPoint(x: inset, y: length))
                canvas.strokePath()
            }
            canvas.move(to: CGPoint(x: 4, y: -4))
            canvas.addLine(to: CGPoint(x: 11, y: 4))
            canvas.addLine(to: CGPoint(x: 4, y: 12))
            canvas.addLine(to: CGPoint(x: -3, y: 4))
            canvas.fillPath()
            canvas.restoreGState()
        }
    }
}

for mode in ["direct", "file"] {
    canvas.draw(paper, in: CGRect(x: 0, y: 0, width: paper.width, height: paper.height))
    line(at: 759, ("A letter ", "Baskerville", 109, forest, -2.2),
         ("for you.", "Baskerville-Italic", 109, oxblood, -1.9))
    frame(qrSide: mode == "direct" ? 531 : 460)
    if mode == "direct" {
        caption("Scan, then tap the seal", at: 1410)
    } else {
        caption("Save the original PNG.", at: 1367)
        caption("Scan, then choose that file.", at: 1410)
    }
    line(at: 1486, ("inkrail", "AmericanTypewriter-Bold", 42, forest, -2.6),
         (".", "AmericanTypewriter-Bold", 42, oxblood, 0))
    let url = resources.appendingPathComponent("ReaderCard-\(mode).png")
    guard let result = canvas.makeImage(),
          let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { fatalError("Cannot create \(url.path)") }
    CGImageDestinationAddImage(output, result, nil)
    precondition(CGImageDestinationFinalize(output), "Cannot write \(url.path)")
}
