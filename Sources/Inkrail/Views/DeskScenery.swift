import ImageIO
import InkrailCore
import SwiftUI

/// The study stays behind the writing surface. Its media layers are local
/// to the firebox and glass, so resizing never changes the sheet or feed.
struct DeskScenery: View {
    var scene: DeskSceneLayout
    var nightMode: Bool
    var animated = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    private static let hearthStudy = InkrailResources.artwork("desk-hearth-study")
    private static let rainStudy = InkrailResources.artwork("desk-rain-study")
    private static let window = InkrailResources.artwork("desk-rainy-window")
    private static let poster = InkrailResources.artwork("desk-fireplace")

    private var fire: Bool { scene.finish == .fireplace }

    var body: some View {
        let study = scene.study
        let opening = study.opening
        let moving = animated && !reduceMotion && phase == .active
        ZStack(alignment: .topLeading) {
            if let room = fire ? Self.hearthStudy : Self.rainStudy {
                // The caps contain the masonry, window jambs and bookcases.
                let caps = EdgeInsets(top: 0, leading: study.leftCap,
                                      bottom: 0, trailing: study.rightCap)
                Image(decorative: room, scale: 1 / study.scale)
                    .resizable(capInsets: caps)
                    .interpolation(.high)
                    .frame(width: study.wall.width, height: study.wall.height)
                    .offset(x: study.wall.minX, y: study.wall.minY)
            }

            Group {
                if fire {
                    Hearth(poster: Self.poster, moving: moving, opening: opening.size)
                } else if let image = Self.window {
                    ZStack {
                        Canvas { context, size in
                            // Align the distant streetlights with the exposed panes.
                            let w = size.height * CGFloat(image.width) / CGFloat(image.height)
                            context.opacity = 0.85
                            context.draw(Image(decorative: image, scale: 1),
                                         in: CGRect(x: (size.width - w) * 0.90, y: 0, width: w, height: size.height))
                        }
                        if moving { WindowRain() }
                    }
                    .clipShape(WindowPanes())
                }
            }
            .frame(width: opening.width, height: opening.height)
            .overlay {
                // A narrow penumbra inside the reveal softens the join between
                // the image and the footage, especially below the coals.
                let shade = Gradient(stops: [
                    .init(color: .black.opacity(fire ? 0.76 : 0.38), location: 0),
                    .init(color: .clear, location: fire ? 0.11 : 0.05),
                    .init(color: .clear, location: fire ? 0.89 : 0.95),
                    .init(color: .black.opacity(fire ? 0.76 : 0.38), location: 1)
                ])
                LinearGradient(gradient: shade, startPoint: .top, endPoint: .bottom)
                LinearGradient(gradient: shade, startPoint: .leading, endPoint: .trailing)
            }
            .offset(x: opening.minX, y: opening.minY)

            Color.black.opacity(nightMode ? 0.36 : 0.15)
            // Keep the header and page controls readable against both rooms.
            LinearGradient(stops: [
                .init(color: .black.opacity(0.62), location: 0),
                .init(color: .clear, location: 0.16),
                .init(color: .clear, location: 0.86),
                .init(color: .black.opacity(0.75), location: 1)
            ], startPoint: .top, endPoint: .bottom)
        }
        .frame(width: scene.windowWidth, height: scene.windowHeight, alignment: .topLeading)
        .clipped()
    }
}

/// Keep the sash in front of the water. All four panes share a single view
/// outside and a single animation clock.
private struct WindowPanes: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for x in [0.0, 205.0] {
            path.addRect(CGRect(x: x, y: 0, width: x == 0 ? 193 : 190, height: 290))
            path.addRect(CGRect(x: x, y: 306, width: x == 0 ? 193 : 190, height: 295))
        }
        return path.applying(CGAffineTransform(scaleX: rect.width / 395, y: rect.height / 601))
    }
}

private struct Hearth: View {
    var poster: CGImage?
    var moving: Bool
    var opening: CGSize

    var body: some View {
        Color.black.overlay {
            if let poster {
                Image(decorative: poster, scale: 1).resizable().scaledToFill()
            }
        }
        .clipped()
        .overlay {
            if moving {
                // The glow extends beyond the firebox onto the bricks and floor.
                HearthMovie(opening: opening)
                    .frame(width: opening.width * 3.2, height: opening.width * 3.2)
            }
        }
    }
}

/// The desk and the settings preview share two decoded sheets while visible.
/// A random starting point changes each session without seeking a video decoder.
final class HearthFrames {
    static let width = 256, height = 240
    let sheets: [CGImage]
    let edits: [UInt8]
    let start = ProcessInfo.processInfo.systemUptime
    let first: Int

    init?() {
        let bundle = InkrailResources.bundle
        guard let timing = bundle.url(forResource: "desk-hearth", withExtension: "bin"),
              let data = try? Data(contentsOf: timing), !data.isEmpty, data.count % 40 == 0 else { return nil }
        var images: [CGImage] = []
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        for index in 1...2 {
            guard let url = bundle.url(forResource: "desk-fire-\(index)", withExtension: "webp"),
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, options),
                  image.width == 10 * Self.width, image.height == 10 * Self.height else { return nil }
            images.append(image)
        }
        sheets = images
        edits = Array(data)
        first = 4 * Int.random(in: 0..<(data.count / 40))
    }

    @MainActor private static weak var cache: HearthFrames?
    @MainActor private static var loading: Task<HearthFrames?, Never>?

    @MainActor static func load() async -> HearthFrames? {
        if let cache { return cache }
        if let loading { return await loading.value }
        let task = Task.detached(priority: .userInitiated) { HearthFrames() }
        loading = task
        let result = await task.value
        cache = result
        loading = nil
        return result
    }

    func show(_ index: UInt8, in layer: CALayer) {
        let frame = Int(index)
        guard frame < 200 else { return }
        let sheet = sheets[frame / 100]
        if layer.contents as AnyObject? !== sheet { layer.contents = sheet }
        // Core Animation measures from the bottom on macOS. Sheets start at the top.
        #if os(iOS)
        let row = frame / 10 % 10
        #else
        let row = 9 - (frame / 10 % 10)
        #endif
        layer.contentsRect = CGRect(x: CGFloat(frame % 10) / 10, y: CGFloat(row) / 10,
                                    width: 0.1, height: 0.1)
    }

    // Each shade sample spans four frames. Match hearth.js by fading from
    // the previous sample on the flame clock, including across the loop.
    func shade(at frame: Int) -> Float {
        let index = frame * 10 + 9
        let previous = Float(edits[(index + edits.count - 40) % edits.count])
        let current = Float(edits[index])
        return (previous + (current - previous) * Float(frame % 4) / 4) / 100
    }
}

#if os(iOS)
private struct HearthMovie: UIViewRepresentable {
    var opening: CGSize
    func makeUIView(context: Context) -> HearthView {
        let view = HearthView()
        view.isUserInteractionEnabled = false
        view.start()
        return view
    }
    func updateUIView(_ view: HearthView, context: Context) {
        if view.opening != opening {
            view.opening = opening
            view.setNeedsLayout()
        }
    }
    static func dismantleUIView(_ view: HearthView, coordinator: ()) { view.stop() }
}
private typealias HearthBase = UIView
#else
private typealias HearthBase = NSView
private struct HearthMovie: NSViewRepresentable {
    var opening: CGSize

    func makeNSView(context: Context) -> HearthView {
        let view = HearthView()
        view.start()
        return view
    }

    func updateNSView(_ view: HearthView, context: Context) {
        if view.opening != opening {
            view.opening = opening
            view.needsLayout = true
        }
    }

    static func dismantleNSView(_ view: HearthView, coordinator: ()) { view.stop() }
}

#endif

private final class HearthView: HearthBase {
    var opening: CGSize = .zero
    private let shade = CAGradientLayer()
    private let firebox = CALayer()
    // The upper two regions feather into the lower one along the static logs.
    // Only contents rectangles and opacity change during playback.
    private let regions = (0..<3).map { _ in (group: CALayer(), base: CALayer(), blend: CALayer()) }
    private var frames: HearthFrames?
    private var loading: Task<Void, Never>?
    private var timer: Timer?
    private var previous = -1

    private static func mask(_ weight: (Double, Double) -> Double) -> CGImage? {
        let width = HearthFrames.width, height = HearthFrames.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
              let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        // Match the 512 × 480 reference used by the generator and hearth.js.
        let scaleX = 512 / Double(width), scaleY = 480 / Double(height)
        for y in 0..<height {
            for x in 0..<width {
                bytes[(y * width + x) * 4 + 3] = UInt8(255 * weight((Double(x) + 0.5) * scaleX, (Double(y) + 0.5) * scaleY))
            }
        }
        return context.makeImage()
    }

    private static func ramp(_ value: Double) -> Double {
        let t = min(1, max(0, value))
        return t*t*(3-2*t)
    }

    func start() {
        #if os(iOS)
        let root = layer
        #else
        wantsLayer = true
        guard let root = layer else { return }
        #endif
        shade.type = .radial
        shade.startPoint = CGPoint(x: 0.5, y: 0.5)
        shade.endPoint = CGPoint(x: 1, y: 1)
        shade.colors = [NSColor.black.cgColor, NSColor.black.withAlphaComponent(0.7).cgColor, NSColor.clear.cgColor]
        shade.locations = [0.25, 0.625, 1]
        shade.opacity = 0
        root.addSublayer(shade)
        firebox.masksToBounds = true
        root.addSublayer(firebox)
        guard let top = Self.mask({ x, y in Self.ramp((314-0.46*x-y)/33) * Self.ramp((351-x)/61) }),
              let right = Self.mask({ x, y in Self.ramp((x-256-0.22*(y-184))/39) }) else { return }
        for index in regions.indices.reversed() {
            let region = regions[index]
            firebox.addSublayer(region.group)
            region.group.addSublayer(region.base)
            region.group.addSublayer(region.blend)
            if index != 2 {
                let mask = CALayer()
                mask.contents = index == 0 ? top : right
                region.group.mask = mask
            }
        }
        loading = Task { [weak self] in
            guard let frames = await HearthFrames.load(), !Task.isCancelled, let self else { return }
            self.frames = frames
            self.tick()
            let timer = Timer(timeInterval: 1.0/24, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    #if os(iOS)
    override func layoutSubviews() {
        super.layoutSubviews()
        layoutFire()
    }
    #else
    override func layout() {
        super.layout()
        layoutFire()
    }
    #endif

    private func layoutFire() {
        let aspect = CGFloat(HearthFrames.width) / CGFloat(HearthFrames.height)
        let width = max(opening.width, opening.height * aspect)
        let height = width / aspect
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shade.frame = bounds
        firebox.bounds = CGRect(origin: .zero, size: opening)
        firebox.position = CGPoint(x: bounds.midX, y: bounds.midY)
        for region in regions {
            region.group.frame = CGRect(x: (opening.width - width) / 2, y: (opening.height - height) / 2,
                                        width: width, height: height)
            region.base.frame = region.group.bounds
            region.blend.frame = region.group.bounds
            region.group.mask?.frame = region.group.bounds
        }
        CATransaction.commit()
    }

    private func tick() {
        guard let frames else { return }
        let elapsed = ProcessInfo.processInfo.systemUptime - frames.start
        let frame = (frames.first + Int(elapsed*24)) % (frames.edits.count / 10)
        guard previous != frame else { return }
        let offset = frame * 10
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shade.opacity = frames.shade(at: frame)
        for index in regions.indices {
            let region = regions[index]
            let i = offset + index*3
            frames.show(frames.edits[i], in: region.base)
            let alpha = frames.edits[i+2]
            if alpha > 0 { frames.show(frames.edits[i+1], in: region.blend) }
            region.blend.opacity = Float(alpha)/255
        }
        CATransaction.commit()
        previous = frame
    }

    func stop() {
        timer?.invalidate()
        loading?.cancel()
        frames = nil
        for region in regions {
            region.base.contents = nil
            region.blend.contents = nil
        }
    }
}

private struct WindowRain: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                guard size.height > 0, size.width > 0 else { return }
                // Scale the rain with the pane so the beads stay proportional
                // to the drops on the glass, even in the small settings preview.
                let scale = size.height / 600
                context.scaleBy(x: scale, y: scale)
                Self.draw(in: &context, width: size.width / scale, height: 600, time: time)
            }
        }
    }

    // Fixed offsets keep neighbouring frames coherent and avoid per-frame RNG.
    private static func sample(_ index: Int, _ salt: Int) -> Double {
        let n = sin(Double(index * 73 + salt * 397)) * 43758.5453
        return n - floor(n)
    }

    private static func draw(in context: inout GraphicsContext, width: Double, height: Double,
                             time: Double) {
        // Three depths of motion blur outside the pane. A faint breeze tilts
        // the rain in unison without moving the beads on the glass.
        let slope = 0.075 + 0.024 * sin(time * 0.7)
        for depth in 0..<3 {
            let d = Double(depth)
            var streaks = Path()
            let count = min(500, Int((width + 30) * height / 7600))
            for i in 0..<count {
                let id = i * 3 + depth
                let speed = 510 + d * 225 + sample(id, 3) * 210
                let length = 12 + d * 9 + sample(id, 5) * 10
                let y = (time * speed + sample(id, 7) * height).truncatingRemainder(dividingBy: height + 50)
                let distance = time * speed * 0.075
                let x = (distance + sample(id, 9) * width).truncatingRemainder(dividingBy: width + 30)
                streaks.move(to: CGPoint(x: width - x, y: y))
                streaks.addLine(to: CGPoint(x: width - x + length * slope, y: y - length))
            }
            context.stroke(streaks, with: .color(Color(hex: 0xBBDDF0).opacity(0.09 + d * 0.06)),
                           style: StrokeStyle(lineWidth: 0.7 + 0.35 * d, lineCap: .round))
        }

        for i in 0..<Int(ceil(width / 43)) {
            let id = i
            let radius = 2 + 3 * sample(id, 13)
            let speed = 25 + 19 * radius
            let period = height + 180
            let phase = time * (1.6 + sample(id, 33)) + Double(id)
            // Vary descent as the contact line catches and releases. The trail
            // follows the same path as the bead instead of swinging with it.
            let travel = speed * time + 23 * sin(phase) + sample(id, 17) * period
            let y = travel.truncatingRemainder(dividingBy: period) - 12
            let origin = (Double(i) + 0.18 + sample(id + Int(floor(travel / period)), 29) * 0.64)
                         * width / ceil(width / 43)
            func x(_ h: Double) -> Double {
                origin + 2.1 * sin(h * 0.067 + Double(id)) + 0.8 * sin(h * 0.19 + Double(id))
            }
            let length = 32 + 86 * sample(id, 23)
            let center = CGPoint(x: x(y), y: y)
            var trail = Path()
            trail.move(to: center)
            for step in 1...24 {
                let h = y - length * Double(step) / 24
                trail.addLine(to: CGPoint(x: x(h), y: h))
            }
            let end = CGPoint(x: center.x, y: y - length)
            context.stroke(trail, with: .linearGradient(Gradient(colors: [.black.opacity(0.6), .clear]),
                                                      startPoint: center, endPoint: end), lineWidth: radius * 0.85)
            var rim = context
            rim.translateBy(x: radius * 0.31, y: 0)
            rim.stroke(trail, with: .linearGradient(Gradient(colors: [.white.opacity(0.45), .clear]),
                                                  startPoint: center, endPoint: end), lineWidth: 0.85)
            var bead = context
            bead.translateBy(x: center.x, y: center.y)
            bead.scaleBy(x: radius, y: radius * (1.25 + 0.16 * cos(phase)))
            let body = Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2))
            bead.fill(body, with: .linearGradient(Gradient(stops: [
                .init(color: .black.opacity(0.8), location: 0),
                .init(color: Color(hex: 0x081826).opacity(0.85), location: 0.5),
                .init(color: Color(hex: 0x90C7EF), location: 0.85),
                .init(color: Color(hex: 0x24475F), location: 1)
            ]), startPoint: CGPoint(x: -0.2, y: -1), endPoint: CGPoint(x: 0.2, y: 1)))
            bead.stroke(body, with: .color(.black.opacity(0.65)), lineWidth: 0.18)
            bead.fill(Path(ellipseIn: CGRect(x: -0.65, y: -0.54, width: 0.33, height: 0.26)),
                      with: .color(.white.opacity(0.9)))
        }
    }
}
