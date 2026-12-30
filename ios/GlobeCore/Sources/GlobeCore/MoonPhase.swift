import Foundation

/// The Moon's phase for the real current date (not the scrubbed simulated time), using the Moon's
/// age within the synodic month. Accurate to well within a day, plenty for a friendly "today's moon"
/// readout. Port of `kids/MoonPhase.kt`.
public struct MoonPhase: Sendable, Equatable {
    /// Raw values are the Android string names, which the translations are keyed by.
    public enum Name: String, Sendable {
        case new = "text_new_moon"
        case waxingCrescent = "text_waxing_crescent"
        case firstQuarter = "text_first_quarter"
        case waxingGibbous = "text_waxing_gibbous"
        case full = "text_full_moon"
        case waningGibbous = "text_waning_gibbous"
        case lastQuarter = "text_last_quarter"
        case waningCrescent = "text_waning_crescent"
    }

    public let emoji: String
    public let name: Name
    public let illuminationPercent: Int

    public init(nowMs: Int64) {
        let synodic = 29.530588853 // days between new moons
        let julianDate = Double(nowMs) / 86_400_000 + 2440587.5
        var age = (julianDate - 2451550.1).truncatingRemainder(dividingBy: synodic) // new moon of 2000-01-06
        if age < 0 { age += synodic }
        illuminationPercent = Int((1 - cos(2 * .pi * age / synodic)) / 2 * 100)
        (emoji, name) = switch age {
        case ..<1.85: ("🌑", .new)
        case ..<5.54: ("🌒", .waxingCrescent)
        case ..<9.23: ("🌓", .firstQuarter)
        case ..<12.91: ("🌔", .waxingGibbous)
        case ..<16.61: ("🌕", .full)
        case ..<20.30: ("🌖", .waningGibbous)
        case ..<23.99: ("🌗", .lastQuarter)
        case ..<27.68: ("🌘", .waningCrescent)
        default: ("🌑", .new)
        }
    }
}

/// Where the Moon is drawn, and a visibility aid for it that is separate from the sunlight on its
/// surface. Port of `moon/MoonGuide.kt`.
public enum MoonScene {
    /// Scene distance and size, much closer than the real Moon.
    public static let distance: Float = 30
    public static let radius: Float = 0.6

    /// Keeps the Moon in the middle of the view, seen from Earth's side.
    public static func lock(_ timeMs: Int64) -> OrbitCamera.Lock {
        let moon = Ephemeris.moonDirection(timeMs)
        return OrbitCamera.Lock(target: moon * distance, forward: moon)
    }

    /// Earth-facing illuminated fraction, from the directions used by the scene.
    public static func illumination(moon: SIMD3<Float>, sun: SIMD3<Float>) -> Float {
        (1 - dot(moon, sun).clamped(-1, 1)) / 2
    }

    /// Strength of the outline: full below 3 % lit, gone by 12 %, on either side of new Moon.
    public static func outlineStrength(illumination: Float) -> Float {
        let t = ((illumination - 0.03) / 0.09).clamped(0, 1)
        return 1 - t * t * (3 - 2 * t)
    }

    /// Places the Moon at its scene distance, turned so its near side (texture longitude 0, at the
    /// mesh's -X) faces Earth with lunar north toward the celestial pole, as the tidally locked Moon
    /// does (libration aside).
    public static func modelMatrix(_ moon: SIMD3<Float>) -> Matrix4 {
        let north = SIMD3<Float>(0, 1, 0) - moon * moon.y
        let y = length(north) > 1e-3 ? unit(north) : SIMD3(1, 0, 0)
        let z = cross(moon, y)
        return Matrix4(SIMD4(moon * radius, w: 0), SIMD4(y * radius, w: 0), SIMD4(z * radius, w: 0),
                       SIMD4(moon * distance, w: 1))
    }
}

/// Where the Sun is drawn.
public enum SunScene {
    public static let distance: Float = 80
    /// Half the width of its glow.
    public static let size: Float = 6
}
