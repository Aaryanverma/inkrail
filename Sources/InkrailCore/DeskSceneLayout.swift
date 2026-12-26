import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// One coordinate system for the physical lamp, its desktop pool and the
/// grazing light on the paper. Coordinates are window points, never text
/// offsets, so typing and paper feed cannot move the desk light sources.
public struct DeskSceneLayout: Hashable, Sendable {
    public let windowWidth: Double
    public let windowHeight: Double
    public let paperWidth: Double
    public let paperTop: Double
    public let finish: DeskFinish
    public let visibleAccent: DeskAccent
    public let linen: Bool
    /// Whether the lamp pair and its light fields should be drawn.
    public var isVisible: Bool { visibleAccent == .brassLamps || visibleAccent == .linenLamps }
    public var hasTabletop: Bool { finish.isScenery && visibleAccent != .none }
    public var tabletopTop: Double { windowHeight * 0.82 }
    public let lampScale: Double
    public let leftLampX: Double
    public let lampTop: Double

    public static let lampWidth = 160.0
    public static let lampHeight = 270.0
    // Projected from the original 3D asset camera, in its 160 × 270 canvas.
    public static let emitterX = 112.5853
    public static let emitterY = 67.0969
    public static let footX = 46.8735
    public static let footY = 225.5433
    public static let paperReach = 42.0

    public init(windowWidth: Double, windowHeight: Double, paperWidth: Double,
                paperTop: Double = 58, finish: DeskFinish = .charcoal,
                accent: DeskAccent = .brassLamps, enabled: Bool = true) {
        self.windowWidth = windowWidth.isFinite ? max(1, windowWidth) : 1
        self.windowHeight = windowHeight.isFinite ? max(1, windowHeight) : 1
        self.paperWidth = paperWidth.isFinite ? max(1, paperWidth) : 1
        self.paperTop = paperTop.isFinite ? max(0, paperTop) : 58
        self.finish = finish
        self.linen = accent == .linenLamps
        let gutter = max(0, (self.windowWidth - self.paperWidth) / 2)
        visibleAccent = enabled && gutter >= 156 && self.windowHeight >= 400 ? accent : .none
        let scale = min(1.52, max(0.1, (gutter - 44) / Self.lampWidth))
        if finish.isScenery && visibleAccent != .none {
            // The top of either shade sits less than 190pt above its foot at
            // full scale. Keep both shades below the hearth and window sill.
            lampScale = min(scale, self.windowHeight / 880)
            lampTop = self.windowHeight * 0.915 - Self.footY * lampScale
        } else {
            lampScale = scale
            lampTop = max(70, min(self.windowHeight - Self.lampHeight * lampScale - 48,
                                 self.windowHeight * 0.61 - Self.footY * lampScale))
        }
        leftLampX = max(12, gutter - 26 - Self.lampWidth * lampScale)
    }

    public var gutter: Double { max(0, (windowWidth - paperWidth) / 2) }
    public var rightLampX: Double { windowWidth - leftLampX - Self.lampWidth * lampScale }
    public var leftEmitterX: Double { leftLampX + (linen ? 60.0325 : Self.emitterX) * lampScale }
    public var rightEmitterX: Double { windowWidth - leftEmitterX }
    public var emitterY: Double { lampTop + (linen ? 100.1217 : Self.emitterY) * lampScale }
    public var leftFootX: Double { leftLampX + Self.footX * lampScale }
    public var footY: Double { lampTop + Self.footY * lampScale }
    public var edgeLightCenterY: Double { emitterY + 100 * lampScale }

    /// Items lying on a room's desk appear foreshortened. Turn the sprig
    /// along the grain and leave clearance for its tips on narrow desks.
    public struct ObjectPlacement {
        public let x, y, angle, scaleX, scaleY: Double
    }

    public var objectPlacement: ObjectPlacement? {
        let flatY, flatAngle, tabletopAngle: Double
        switch visibleAccent {
        case .sprig: (flatY, flatAngle, tabletopAngle) = (0.66, -13, 63)
        case .paperclip: (flatY, flatAngle, tabletopAngle) = (0.34, 19, 37)
        case .envelope: (flatY, flatAngle, tabletopAngle) = (0.73, -9, -10)
        case .none, .brassLamps, .linenLamps: return nil
        }
        let right = visibleAccent == .paperclip
        if !hasTabletop {
            let left = min((gutter - 22) / 2, 128)
            return ObjectPlacement(x: right ? windowWidth - left : left, y: windowHeight * flatY,
                                   angle: flatAngle, scaleX: 1, scaleY: 1)
        }
        let inset = min(gutter / 2, 104)
        let scale = min(1, windowHeight / 680, visibleAccent == .sprig ? (inset - 14) / 90 : 1)
        return ObjectPlacement(x: right ? windowWidth - gutter + inset : gutter - inset,
                               y: windowHeight * 0.91, angle: tabletopAngle,
                               scaleX: scale, scaleY: scale * 0.62)
    }

    /// Original projected area-light approximation. The broad source grows
    /// into a soft downward pool with inverse-distance attenuation; there is
    /// no clipped triangle or circular radial halo behind the lamp.
    public static func desktopLight(x: Double, y: Double, linen: Bool = false) -> Double {
        guard x.isFinite, y.isFinite else { return 0 }
        let rise = max(0, y)
        let width = (linen ? 55.0 : 32.0) + rise * (linen ? 0.72 : 0.53)
        let axis = 8 + rise * (linen ? 0.32 : 0.22)
        let cross = (x - axis) / width
        let spread = exp(-1.9 * cross * cross)
        let falloff = 1 / (1 + pow(rise / 158, 2))
        return spread * falloff * smooth(-12, 20, y) * (1 - smooth(235, 370, y))
    }

    /// Paper catches oblique light at its curled outside edge. The field is
    /// bounded to 42pt, before even the narrow 46pt native writing inset.
    public func paperLight(distance: Double, sceneY: Double) -> Double {
        guard isVisible, distance.isFinite, sceneY.isFinite,
              distance >= 0, distance < Self.paperReach else { return 0 }
        let y = (sceneY - emitterY) / lampScale
        let atEdge = Self.desktopLight(x: (gutter - leftEmitterX) / lampScale, y: y, linen: linen)
        let grazing = exp(-distance / 13) * (1 - Self.smooth(27, Self.paperReach, distance))
        return min(1, atEdge * 2.25) * grazing
    }

    private static func smooth(_ low: Double, _ high: Double, _ value: Double) -> Double {
        let t = min(1, max(0, (value - low) / (high - low)))
        return t * t * (3 - 2 * t)
    }
}

extension DeskSceneLayout {
    /// The end sections of each 1536 × 1024 study keep their proportions.
    /// Only the plain wall between them stretches as the window widens.
    public struct Study {
        public let scale: Double
        public let wall: CGRect
        public let leftCap: Double
        public let rightCap: Double
        public let opening: CGRect
    }

    public var study: Study {
        let fire = finish == .fireplace
        // Move the wall and its media as one, keeping the room on the same
        // side when objects change. The walnut surface covers the bottom.
        let top = hasTabletop ? -windowHeight * (fire ? 0.095 : 0.025) : 0
        let scale = windowHeight / 1024
        let aperture = fire ? CGRect(x: 105, y: 476, width: 331, height: 322)
                            : CGRect(x: 989, y: 80, width: 395, height: 601)
        // Slide the room toward the outside edge as the paper gets closer.
        // Keep the flames or glass visible in a 52pt gap, but never let the
        // other end of the opening peek out on the far side of the paper.
        let jamb = fire ? aperture.minX : 1536 - aperture.maxX
        let width = aperture.width * scale
        let crop = max(0, jamb * scale - gutter * 0.20,
                       (fire ? 260 : 255) * scale - gutter * 0.94,
                       jamb * scale + width - (windowWidth - gutter))
        let wallWidth = windowWidth + crop
        let wall = CGRect(x: fire ? windowWidth - wallWidth : 0, y: top, width: wallWidth, height: windowHeight)

        // In portrait the two ends can overlap. Trim their inner edges behind
        // the paper, leaving a strip of wall between them. The shorter end
        // keeps its full width until both ends need trimming.
        let leftCrop = fire ? crop : 0
        let rightCrop = fire ? 0 : crop
        let left = (fire ? 650.0 : 280.0) * scale - leftCrop
        let right = (fire ? 286.0 : 666.0) * scale - rightCrop
        let available = windowWidth - min(windowWidth * 0.08, paperWidth * 0.25)
        let leftCap = min(left, max(available / 2, available - right)) + leftCrop
        let rightCap = min(right, max(available / 2, available - left)) + rightCrop

        let edge = jamb * scale - crop
        let opening = CGRect(x: fire ? edge : windowWidth - edge - width,
                             y: top + aperture.minY * scale, width: width, height: aperture.height * scale)
        return Study(scale: scale, wall: wall, leftCap: leftCap, rightCap: rightCap,
                     opening: opening)
    }
}
