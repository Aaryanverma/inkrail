import AVFoundation
import InkrailCore
import SwiftUI

/// The study stays behind the writing surface. Its media layers are local
/// to the firebox and glass, so resizing never changes the sheet or feed.
struct DeskScenery: View {
    var finish: DeskFinish
    var accent: DeskAccent
    var scene: DeskSceneLayout
    var nightMode: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    private static let hearthStudy = InkrailResources.artwork("desk-hearth-study")
    private static let rainStudy = InkrailResources.artwork("desk-rain-study")
    private static let window = InkrailResources.artwork("desk-rainy-window")
    private static let poster = InkrailResources.artwork("desk-fireplace")

    private var fire: Bool { finish == .fireplace }

    var body: some View {
        let study = scene.study(finish: finish, accent: accent)
        let opening = study.opening
        let moving = !reduceMotion && phase == .active
        ZStack(alignment: .topLeading) {
            if let room = fire ? Self.hearthStudy : Self.rainStudy {
                // The caps contain the masonry, window jambs and bookcases.
                let caps = EdgeInsets(top: 0, leading: study.leftCap,
                                      bottom: 0, trailing: study.rightCap)
                Image(decorative: room, scale: 1 / study.scale)
                    .resizable(capInsets: caps)
                    .interpolation(.high)
                    .frame(width: study.wall.width, height: study.wall.height)
                    .offset(x: study.wall.minX)
            }

            Group {
                if fire {
                    Hearth(poster: Self.poster, moving: moving, width: opening.width)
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
        .scaleEffect(x: study.mirrored ? -1 : 1, y: 1)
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
    var width: CGFloat
    @InkrailState private var shade = 0.0

    var body: some View {
        ZStack {
            if let poster {
                Color.black.overlay {
                    Image(decorative: poster, scale: 1).resizable().scaledToFill()
                }
            }
            if moving { HearthMovie(shade: $shade) }
        }
        .clipped()
        .background {
            // Modulate only the nearby bricks and the reflection on the floor.
            RadialGradient(colors: [.black, .black.opacity(0.7), .clear],
                           center: .center, startRadius: width * 0.4, endRadius: width * 1.6)
                .frame(width: width * 3.2, height: width * 3.2)
                .opacity(moving ? shade : 0)
                .animation(.linear(duration: 1.0 / 6), value: shade)
        }
    }
}

private struct HearthMovie: NSViewRepresentable {
    @Binding var shade: Double

    // Inverse mean luminance of the bundled 24 fps clip in four-frame groups,
    // normalized to 0–16% shade. Playback time keeps the light in sync on loops.
    private static let shadows: [Double] = [
        0, 4, 9, 6, 14, 9, 3, 11, 13, 8, 6, 4, 9, 3, 8, 9, 4, 5, 6, 8, 1, 9, 8, 12, 8,
        9, 7, 4, 11, 4, 8, 9, 8, 10, 7, 11, 8, 2, 12, 9, 11, 5, 6, 4, 16, 9, 7, 15, 7, 3
    ]

    final class Coordinator {
        let player = AVQueuePlayer()
        var looper: AVPlayerLooper?
        var timeObserver: Any?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        guard let url = InkrailResources.bundle.url(forResource: "desk-fireplace", withExtension: "mp4") else { return view }
        let player = context.coordinator.player
        player.isMuted = true
        context.coordinator.looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        let film = AVPlayerLayer(player: player)
        film.videoGravity = .resizeAspectFill
        film.masksToBounds = true
        view.layer = film
        view.wantsLayer = true
        context.coordinator.timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 6), queue: .main
        ) { time in
            guard time.isNumeric, time.seconds >= 0 else { return }
            let index = Int((time.seconds * 6).rounded()) % Self.shadows.count
            shade = Self.shadows[index] / 100
        }
        player.play()
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        if let observer = coordinator.timeObserver { coordinator.player.removeTimeObserver(observer) }
        coordinator.player.pause()
        coordinator.looper?.disableLooping()
        (view.layer as? AVPlayerLayer)?.player = nil
        coordinator.player.removeAllItems()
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
