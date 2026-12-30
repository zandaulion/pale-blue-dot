/// Whether an eclipse is happening, from the real shadow geometry: the Moon's penumbra on Earth
/// (solar) or the Moon inside Earth's penumbra (lunar). "Near" means the shadow passes within half
/// an Earth radius (solar) or one Moon diameter (lunar) of touching. Port of `EclipseDetector.kt`.
public enum EclipseState: Sendable {
    case none, nearSolar, nearLunar, solar, lunar

    public static func detect(_ timeMs: Int64) -> EclipseState {
        let bodies = Ephemeris.at(timeMs)
        if dot(bodies.sun, bodies.moon) > 0 {
            let margin = EclipseGeometry.shadow(bodies).penumbraMargin
            return margin < 0 ? .solar : margin < 0.5 ? .nearSolar : .none
        }
        let lunar = EclipseGeometry.lunarShadow(bodies)
        let margin = lunar.offset - lunar.penumbraRadius - lunar.moonRadius
        return margin < 0 ? .lunar : margin < 2 * lunar.moonRadius ? .nearLunar : .none
    }
}

/// What the Earth and Moon shaders need to draw eclipse shadows for one frame. Positions are true
/// geocentric distances in Earth radii; shading is skipped entirely unless a shadow is actually
/// near its target. Port of `EclipseShading.kt`.
public struct EclipseShading: Sendable {
    /// The Moon's penumbra reaches Earth.
    public let solar: Bool
    /// The Moon is inside, or nearly inside, Earth's penumbra.
    public let lunar: Bool
    public let sun: SIMD3<Float>
    public let moon: SIMD3<Float>

    public static let none = EclipseShading(solar: false, lunar: false, sun: .zero, moon: .zero)

    public static func at(_ timeMs: Int64) -> EclipseShading {
        let bodies = Ephemeris.at(timeMs)
        let solar = dot(bodies.sun, bodies.moon) > 0 && EclipseGeometry.shadow(bodies).penumbraMargin < 0.02
        let shadow = EclipseGeometry.lunarShadow(bodies)
        let lunar = !solar && shadow.offset < shadow.penumbraRadius + shadow.moonRadius + 0.02
        guard solar || lunar else { return .none }
        return EclipseShading(solar: solar, lunar: lunar, sun: SIMD3<Float>(bodies.sun), moon: SIMD3<Float>(bodies.moon))
    }

    /// Moon positions (Earth radii, app frame) defining where a lunar eclipse is visible on Earth.
    public struct LunarVisibility: Sendable {
        public let startMoon: SIMD3<Float>
        public let midMoon: SIMD3<Float>
        public let endMoon: SIMD3<Float>

        public init(_ contacts: [EclipseGeometry.Contact]) {
            let w = EclipseGeometry.lunarVisibilityWindow(contacts)
            startMoon = SIMD3<Float>(Ephemeris.at(w.startMs).moon)
            midMoon = SIMD3<Float>(Ephemeris.at(w.midMs).moon)
            endMoon = SIMD3<Float>(Ephemeris.at(w.endMs).moon)
        }
    }
}
