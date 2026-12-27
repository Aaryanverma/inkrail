/// Display colours, not a calibrated Kelvin/black-body simulation.
/// Kept outside SwiftUI so the slider mapping can be regression-tested.
public struct LampRGB: Equatable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    fileprivate func interpolated(to other: LampRGB, fraction: Double) -> LampRGB {
        LampRGB(red: red + (other.red - red) * fraction,
                green: green + (other.green - green) * fraction,
                blue: blue + (other.blue - blue) * fraction)
    }
}

public struct LampAppearance: Equatable, Sendable {
    public let warmth: Double
    public let intensity: Double

    public init(warmth: Double, intensity: Double) {
        self.warmth = min(1, max(0, warmth.isFinite ? warmth : WritingPreferences.defaults.lampWarmth))
        self.intensity = min(1, max(0.25, intensity.isFinite ? intensity : WritingPreferences.defaults.lampIntensity))
    }

    /// Slightly cool white -> warm white -> amber. Warmth changes RGB,
    /// not merely the opacity of the same yellow colour.
    public var lightRGB: LampRGB {
        let cool = LampRGB(red: 0.92, green: 0.96, blue: 1.00)
        let middle = LampRGB(red: 1.00, green: 0.86, blue: 0.65)
        let amber = LampRGB(red: 1.00, green: 0.64, blue: 0.30)
        if warmth <= 0.5 {
            return cool.interpolated(to: middle, fraction: warmth * 2)
        }
        return middle.interpolated(to: amber, fraction: (warmth - 0.5) * 2)
    }

    /// Independent of warmth and intensity. Spatial falloff comes from the
    /// shared light field; the dimming overlay controls overall illumination.
    public var paperTintOpacity: Double { 0.78 }
    // Preserve a readable writing field away from the capsule. Even the
    // dimmest beam needs some light to offset the amber multiply tint.
    public static let paperShade = 0.35
    public var beamStrength: Double { 0.35 + 0.65 * intensity }
    public var evenShade: Double { (0.36 - 0.20 * intensity) * (1 - 0.70 * warmth) }

    // Keep the variation in ribbon strength and individual impressions
    // within a narrower range on the dimmed sheet.
    public static func nightOpacity(_ opacity: Double) -> Double { 0.9 + 0.1 * opacity }

    public var emitterOpacity: Double { 0.55 + intensity * 0.45 }
    public var emitterGlowOpacity: Double { 0.20 + intensity * 0.40 }
}
