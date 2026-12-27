import SwiftUI
import InkrailCore

struct PaperOutline: Shape {
    var curved = true
    var feedOffset: CGFloat = 0

    static func curlDepth(width: CGFloat) -> CGFloat { min(104, max(56, width * 0.13)) }

    // Long, tangent shoulders turn into the face of the sheet instead of a
    // rounded-rectangle corner. A very shallow crown softens the upper lip.
    func upperEdge(in rect: CGRect) -> Path {
        let depth = Self.curlDepth(width: rect.width)
        let inset = min(64, max(22, rect.width * 0.09))
        let lift = min(depth, max(0, feedOffset.isFinite ? feedOffset : 0))
        let top = rect.minY - lift
        let left = rect.minX
        let right = rect.maxX
        var edge = Path()
        edge.move(to: CGPoint(x: left, y: top + depth))
        edge.addCurve(to: CGPoint(x: left + inset, y: top + 4),
                      control1: CGPoint(x: left, y: top + depth * 0.48),
                      control2: CGPoint(x: left + inset * 0.42, y: top + 4))
        edge.addCurve(to: CGPoint(x: right - inset, y: top + 4),
                      control1: CGPoint(x: left + rect.width * 0.34, y: top - 1),
                      control2: CGPoint(x: left + rect.width * 0.66, y: top - 1))
        edge.addCurve(to: CGPoint(x: right, y: top + depth),
                      control1: CGPoint(x: right - inset * 0.42, y: top + 4),
                      control2: CGPoint(x: right, y: top + depth * 0.48))
        return edge
    }

    func path(in rect: CGRect) -> Path {
        guard curved else { return Path(roundedRect: rect, cornerRadius: 3) }
        var path = upperEdge(in: rect)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

private struct PaperLip: Shape {
    var feedOffset: CGFloat
    func path(in rect: CGRect) -> Path { PaperOutline(feedOffset: feedOffset).upperEdge(in: rect) }
}

@MainActor
struct PaperStock: View {
    var preferences: WritingPreferences
    var feed: CGFloat = 0

    var body: some View {
        ZStack {
            preferences.paper.color
            LinearGradient(stops: [
                .init(color: .white.opacity(0.05), location: 0),
                .init(color: .white.opacity(0.22), location: 0.43),
                .init(color: Color(hex: 0x918766).opacity(0.08), location: 1)
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
            GeometryReader { geometry in
                // 1280 is a whole number of both the original 640pt grain
                // and the new 256pt tiles. Keep a bounded surface even for a
                // long letter; the native scroll view owns its exact motion.
                if preferences.paperMotion == .roll {
                    RolledPaperTexture(preferences: preferences, feed: feed)
                } else {
                    PaperTextureLayer(preferences: preferences)
                        .frame(width: geometry.size.width, height: geometry.size.height + 1280)
                        .offset(y: -feed.truncatingRemainder(dividingBy: 1280))
                }
            }.clipped()
            PaperEmbossingLayer(preferences: preferences, feedOffset: feed)
            if preferences.marginStyle != .none {
                PaperMargins(style: preferences.marginStyle)
                    .offset(y: -feed)
            }
        }
    }
}

@MainActor
struct PaperSurface: View {
    var preferences: WritingPreferences
    var feedOffset: CGFloat = 0

    private var feed: CGFloat { max(0, feedOffset.isFinite ? feedOffset : 0) }
    private var rolling: Bool { preferences.paperMotion == .roll }

    var body: some View {
        ZStack {
            PaperStock(preferences: preferences, feed: feed)
            if preferences.curvedPaper {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(0.12), .white.opacity(0.07), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 28)
                    Spacer(minLength: 0)
                    LinearGradient(colors: [.clear, .white.opacity(0.05), .black.opacity(0.11)], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 28)
                }
                GeometryReader { geometry in
                    let depth = PaperOutline.curlDepth(width: geometry.size.width)
                    LinearGradient(stops: [
                        .init(color: Color(hex: 0x756D54).opacity(0.18), location: 0),
                        .init(color: .white.opacity(0.28), location: 0.12),
                        .init(color: .white.opacity(0.12), location: 0.38),
                        .init(color: .clear, location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                    .frame(height: depth * 1.65)
                    .offset(y: rolling ? 0 : -feed)
                    PaperLip(feedOffset: rolling ? 0 : feed)
                        .stroke(.white.opacity(0.46), lineWidth: 1)
                        .offset(y: 0.7)
                        .blur(radius: 0.5)
                }
            }
        }
        .clipShape(PaperOutline(curved: preferences.curvedPaper, feedOffset: rolling ? 0 : feed))
        .clipped()
        .animation(nil, value: feedOffset)
        .accessibilityHidden(true)
    }
}

/// The relief and the light on its bevel share a position as the paper feeds and bends.
@MainActor
private struct PaperEmbossingLayer: View {
    var preferences: WritingPreferences
    var feedOffset: CGFloat
    var highlightOnly = false

    var body: some View {
        let feed = max(0, feedOffset.isFinite ? feedOffset : 0)
        let rolling = preferences.paperMotion == .roll
        if preferences.paperEmbossing != .none && preferences.embossingDepth > 0 && feed < (rolling ? 310 : 130) {
            GeometryReader { geometry in
                let projection = PaperRollProjection(width: geometry.size.width,
                    viewportHeight: PaperFeedLayout.editorHeight(paperHeight: geometry.size.height,
                        position: preferences.effectivePaperStartPosition, motion: .roll))
                let markY = 77 - feed
                let markX = max(60, geometry.size.width - 77)
                PaperEmbossingMark(style: preferences.paperEmbossing, depth: preferences.embossingDepth,
                                   highlightOnly: highlightOnly)
                    .frame(width: 96, height: 96)
                    .scaleEffect(x: rolling ? projection.horizontalScale(at: markY) : 1,
                                 y: rolling ? max(0.02, (projection.projectY(markY + 48)
                                     - projection.projectY(markY - 48)) / 96) : 1)
                    .position(x: rolling ? projection.projectX(markX, at: markY) : markX,
                              y: rolling ? projection.projectY(markY) : markY)
            }
        }
    }
}

/// Project decorative grain through the same curve as the native ink. Canvas
/// resolves one texture symbol, then draws thin bands from it. Only this
/// decoration is rasterized; editable text stays in the AppKit text system.
@MainActor
private struct RolledPaperTexture: View {
    var preferences: WritingPreferences
    var feed: CGFloat

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let projection = PaperRollProjection(width: size.width,
                viewportHeight: PaperFeedLayout.editorHeight(paperHeight: size.height,
                    position: preferences.effectivePaperStartPosition, motion: .roll))
            let extra = projection.bendHeight
            let phase = (feed + 1280 - extra).truncatingRemainder(dividingBy: 1280)
            Canvas { context, canvasSize in
                guard let texture = context.resolveSymbol(id: 0) else { return }
                // Below the curved portion a single draw is sufficient.
                for y in stride(from: 0.0, to: extra, by: 2) {
                    let bottom = min(extra, y + 2)
                    let sourceTop = projection.unprojectY(y)
                    let sourceBottom = projection.unprojectY(bottom)
                    let scaleY = (bottom - y) / max(0.001, sourceBottom - sourceTop)
                    let scaleX = projection.horizontalScale(at: (sourceTop + sourceBottom) / 2)
                    var band = context
                    band.clip(to: Path(CGRect(x: 0, y: y, width: canvasSize.width, height: bottom - y)))
                    band.translateBy(x: canvasSize.width * (1 - scaleX) / 2,
                                     y: y - (sourceTop + extra) * scaleY)
                    band.scaleBy(x: scaleX, y: scaleY)
                    band.draw(texture, at: .zero, anchor: .topLeading)
                }
                var flat = context
                flat.clip(to: Path(CGRect(x: 0, y: extra, width: canvasSize.width,
                                         height: max(0, canvasSize.height - extra))))
                flat.draw(texture, at: CGPoint(x: 0, y: -extra), anchor: .topLeading)
            } symbols: {
                PaperTextureLayer(preferences: preferences)
                    .frame(width: size.width, height: size.height + 1280 + extra * 2)
                    .offset(y: -phase)
                    .frame(width: size.width, height: size.height + extra * 2, alignment: .top)
                    .clipped().tag(0)
            }
        }
    }
}

// A continuous, original light field rather than a blurred triangle. Generate
// its alpha once; caret motion only moves the cached image, and sliders never
// regenerate pixels. The same field drives paper tint and darkness removal.
private struct LampFootprint: View {
    var headX: CGFloat
    var railY: CGFloat

    private static let mask: CGImage? = {
        let width = LampBeamProfile.width
        let height = LampBeamProfile.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let alpha = UInt8((LampBeamProfile.illumination(
                    x: Double(x) + 0.5 - Double(width) / 2,
                    rise: LampBeamProfile.sourceY - Double(y) - 0.5
                ) * 255).rounded())
                let offset = (y * width + x) * 4
                // Premultiplied white, so the image can be used as an alpha mask.
                for channel in 0..<4 { pixels[offset + channel] = alpha }
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8,
                       bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true,
                       intent: .defaultIntent)
    }()

    var body: some View {
        if let mask = Self.mask {
            Image(decorative: mask, scale: 1)
                .interpolation(.high)
                .frame(width: CGFloat(LampBeamProfile.width), height: CGFloat(LampBeamProfile.height))
                .position(x: headX,
                          y: railY + LampBeamProfile.emitterOffsetY
                            - LampBeamProfile.sourceY + Double(LampBeamProfile.height) / 2)
        }
    }
}

extension LampAppearance {
    var lightColor: Color {
        let rgb = lightRGB
        return Color(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue, opacity: 1)
    }
}

/// Tint ONLY the paper, beneath the native editor. Multiplication preserves
/// grain and doesn't paint a milky coloured overlay over the ink. Keep this
/// compositing group off the AppKit editor: it contains SwiftUI surfaces only.
@MainActor
struct LitPaperSurface: View {
    var size: CGSize
    var headX: CGFloat
    var railY: CGFloat
    var preferences: WritingPreferences
    var feedOffset: CGFloat = 0
    var deskScene: DeskSceneLayout? = nil
    var showsMachine = true

    var body: some View {
        let lamp = LampAppearance(warmth: preferences.lampWarmth, intensity: preferences.lampIntensity)
        ZStack {
            if let scene = deskScene, scene.isVisible {
                DeskLitPaperMaterial(scene: scene, size: size, preferences: preferences,
                                     feedOffset: feedOffset)
            } else {
                PaperSurface(preferences: preferences, feedOffset: feedOffset)
            }
            if preferences.nightMode {
                let tint = lamp.lightColor
                    .opacity(lamp.paperTintOpacity)
                    .frame(width: size.width, height: size.height)
                if showsMachine {
                    tint.mask(LampFootprint(headX: headX, railY: railY))
                        .blendMode(.multiply)
                } else {
                    // Light the whole sheet evenly and keep the ink above the dimming layer.
                    tint.blendMode(.multiply)
                    Color.black.opacity(lamp.evenShade)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .compositingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

@MainActor
struct NightLighting: View {
    var size: CGSize
    var headX: CGFloat
    var railY: CGFloat
    var preferences: WritingPreferences
    var feedOffset: CGFloat = 0
    var deskScene: DeskSceneLayout? = nil
    var showsCapsuleLight = true
    var shadesControls = false

    var body: some View {
        let lamp = LampAppearance(warmth: preferences.lampWarmth, intensity: preferences.lampIntensity)
        ZStack {
            // Only the area below the editor needs a dark backing for the
            // light toolbar icons. The settings previews have no toolbar.
            let shade = Color.black.opacity(LampAppearance.paperShade)
            if shadesControls {
                LinearGradient(colors: [shade, .black.opacity(0.80)],
                               startPoint: UnitPoint(x: 0.5, y: 1 - 144 / max(1, size.height)),
                               endPoint: UnitPoint(x: 0.5, y: 1 - 54 / max(1, size.height)))
            } else {
                shade
            }
            if showsCapsuleLight {
                LampFootprint(headX: headX, railY: railY)
                    .opacity(lamp.beamStrength)
                    .blendMode(.destinationOut)
            }
            if let scene = deskScene, scene.isVisible {
                DeskPaperLightMask(scene: scene, size: size)
                    .opacity(lamp.intensity * 0.92)
                    .blendMode(.destinationOut)
            }
            // Grazing light reveals the lower lip through the veil, including any ink on it.
            PaperEmbossingLayer(preferences: preferences, feedOffset: feedOffset, highlightOnly: true)
                .opacity(0.22 + 0.28 * lamp.intensity)
                .blendMode(.destinationOut)
        }
        .compositingGroup()
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The settings sheet covers the desk. Reuse the actual paper, mask and lamp
/// here so a warmth adjustment can be inspected without dismissing the sheet.
@MainActor
struct NightLampPreview: View {
    var preferences: WritingPreferences

    var body: some View {
        GeometryReader { geometry in
            let headX = geometry.size.width * 0.55
            let railY = geometry.size.height - 42
            ZStack(alignment: .topLeading) {
                LitPaperSurface(size: geometry.size, headX: headX, railY: railY, preferences: preferences)
                Text("A little light.\nA quieter desk.")
                    .font(preferences.writingFont.font(size: 14))
                    .lineSpacing(6)
                    .foregroundColor(Color(nsColor: preferences.writingInk))
                    .position(x: headX, y: 61)
                if preferences.nightMode {
                    NightLighting(size: geometry.size, headX: headX, railY: railY, preferences: preferences)
                }
                RailView(finish: preferences.effectiveRailFinish, style: preferences.mechanismStyle,
                         marginStopInset: preferences.writingMargin + 2)
                    .frame(width: geometry.size.width + 4)
                    .position(x: geometry.size.width / 2, y: railY)
                    .brightness(preferences.nightMode ? -0.22 : 0)
                CapsuleView(finish: preferences.capsule, style: preferences.mechanismStyle, lampOn: preferences.nightMode,
                            lampWarmth: preferences.lampWarmth, lampIntensity: preferences.lampIntensity)
                    .position(x: headX, y: railY)
            }
        }
        .frame(height: 178)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(DeskPalette.ink.opacity(0.15), lineWidth: 0.5))
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Night lamp preview")
        .accessibilityValue(preferences.nightMode ? "Warmth \(Int(preferences.lampWarmth * 100)) percent" : "Lamp off")
    }
}

@MainActor
private struct PaperMargins: View {
    var style: PaperMarginStyle

    var body: some View {
        Canvas { context, size in
            switch style {
            case .none: break
            case .botanical:
                // A short settings preview shows a crop of the vine at writing-desk scale.
                drawBotanical(in: context, size: CGSize(width: size.width, height: max(430, size.height)))
            case .ledger: drawEdges(in: context, size: size, draw: drawLedger)
            case .artDeco: drawEdges(in: context, size: size, draw: drawArtDeco)
            case .celestial: drawEdges(in: context, size: size, draw: drawCelestial)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawEdges(in context: GraphicsContext, size: CGSize, draw: (GraphicsContext, CGFloat) -> Void) {
        draw(context, size.height)
        var right = context
        right.translateBy(x: size.width, y: 0)
        right.scaleBy(x: -1, y: 1)
        draw(right, size.height)
    }

    private func line(_ points: [(CGFloat, CGFloat)], closed: Bool = false) -> Path {
        Path { path in
            path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
            if closed { path.closeSubpath() }
        }
    }

    private func drawLedger(in edge: GraphicsContext, height: CGFloat) {
        let oxblood = Color(hex: 0x8C514D)
        edge.stroke(line([(16, 0), (16, height)]), with: .color(oxblood.opacity(0.64)), lineWidth: 0.95)
        edge.stroke(line([(20, 0), (20, height)]), with: .color(oxblood.opacity(0.36)), lineWidth: 0.6)
    }

    private func drawArtDeco(in edge: GraphicsContext, height: CGFloat) {
        let brass = Color(hex: 0x91754A)
        var frame = line([(18, 22), (14, 26), (14, 31), (9, 36), (9, 60), (14, 65), (14, 70), (18, 74),
                          (22, 70), (22, 65), (27, 60), (27, 36), (22, 31), (22, 26)], closed: true)
        frame.addPath(line([(18, 0), (18, 22)]))
        frame.addPath(line([(18, 74), (18, 96)]))
        let diamond = line([(18, 36), (23, 48), (18, 60), (13, 48)], closed: true)
        let center = line([(18, 44.5), (19.6, 48), (18, 51.5), (16.4, 48)], closed: true)
        var tile = edge
        for _ in stride(from: CGFloat.zero, to: height, by: 96) {
            tile.stroke(frame, with: .color(brass.opacity(0.76)), lineWidth: 0.9)
            tile.stroke(diamond, with: .color(brass.opacity(0.68)), lineWidth: 0.75)
            tile.fill(center, with: .color(brass))
            tile.translateBy(x: 0, y: 96)
        }
    }

    private func drawCelestial(in edge: GraphicsContext, height: CGFloat) {
        let slate = Color(hex: 0x586879)
        let constellation = line([(12, 18), (24, 36), (16, 54), (23, 67)])
        let northStar = line([(24, 31), (25, 35), (28, 36), (25, 37), (24, 41), (23, 37),
                              (20, 36), (23, 35)], closed: true)
        var stars = Path()
        let dots: [(CGFloat, CGFloat, CGFloat)] = [(12, 18, 1.6), (16, 54, 1.2), (23, 67, 1.8),
                                                   (11, 87, 0.9), (24, 98, 0.65)]
        for (x, y, radius) in dots {
            stars.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
        }
        var tile = edge
        for _ in stride(from: CGFloat.zero, to: height, by: 112) {
            tile.stroke(constellation, with: .color(slate.opacity(0.52)), lineWidth: 0.75)
            tile.fill(stars, with: .color(slate.opacity(0.83)))
            tile.fill(northStar, with: .color(Color(hex: 0xA1804D)))
            tile.translateBy(x: 0, y: 112)
        }
    }

    private func drawBotanical(in context: GraphicsContext, size: CGSize) {
        for side in 0..<2 {
            let edge: CGFloat = side == 0 ? 13 : size.width - 13
            let sign: CGFloat = side == 0 ? 1 : -1
            var stem = Path()
            stem.move(to: CGPoint(x: edge, y: 32))
            for i in 1...28 {
                let x = edge + sin(CGFloat(i) * 0.8) * 7
                let y = CGFloat(i) * size.height / 28
                stem.addLine(to: CGPoint(x: x, y: y))
            }
            context.stroke(stem, with: .color(Color(hex: 0x65724B).opacity(0.65)), lineWidth: 1.1)
            for i in 1...25 {
                let y = CGFloat(i) * (size.height - 30) / 26 + 13
                let x = edge + sin(CGFloat(i) * 0.8) * 7
                let length: CGFloat = 12 + CGFloat(i % 4) * 2
                let direction = i % 2 == 0 ? sign : -sign * 0.55
                var leaf = Path()
                leaf.move(to: CGPoint(x: x, y: y))
                leaf.addQuadCurve(to: CGPoint(x: x + direction * length, y: y - 17), control: CGPoint(x: x + direction * (length + 7), y: y - 1))
                leaf.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x + direction * 2, y: y - 19))
                context.fill(leaf, with: .linearGradient(Gradient(colors: [Color(hex: 0x7C8B55), Color(hex: 0x3C5940)]), startPoint: CGPoint(x: x, y: y - 18), endPoint: CGPoint(x: x + length, y: y)))
                if i % 6 == 2 {
                    let flowerX = x + sign * 15
                    for petal in 0..<5 {
                        let angle = CGFloat(petal) * .pi * 2 / 5
                        let rect = CGRect(x: flowerX + cos(angle) * 4 - 3, y: y + sin(angle) * 4 - 3, width: 6, height: 7)
                        context.fill(Path(ellipseIn: rect), with: .color(Color(hex: side == 0 ? 0xA99BB2 : 0xDFD9BD)))
                    }
                    context.fill(Path(ellipseIn: CGRect(x: flowerX - 1.5, y: y - 1.5, width: 3, height: 3)), with: .color(Color(hex: 0xB8A064)))
                }
            }
        }
    }
}
