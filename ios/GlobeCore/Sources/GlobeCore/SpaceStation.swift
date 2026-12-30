import Foundation

/// An illustration of the space station's orbit: its true height, tilt and speed, but not its true
/// position. Port of `iss/ISSOrbitRenderer.kt`.
public enum SpaceStation {
    static let radius = 1.064
    private static let tilt = radians(51.6)
    private static let epochMs: Int64 = 1_735_689_600_000 // 2025-01-01
    private static let segments = 256

    private static func onOrbit(_ angle: Double, radius: Double, turn: Double) -> Vec3 {
        let x = radius * cos(angle), z = radius * sin(angle)
        let p = Vec3(x * cos(tilt), x * sin(tilt), z)
        return Vec3(p.x * cos(turn) + p.z * sin(turn), p.y, -p.x * sin(turn) + p.z * cos(turn))
    }

    private static func days(_ timeMs: Int64) -> Double { Double(timeMs - epochMs) / 86_400_000 }

    /// The orbit slowly swings around Earth's axis, in radians.
    public static func turn(_ timeMs: Int64) -> Double {
        radians((120 - 5 * days(timeMs)).truncatingRemainder(dividingBy: 360))
    }

    public static func position(_ timeMs: Int64) -> SIMD3<Float> {
        let angle = radians((15.49 * 360 * days(timeMs)).truncatingRemainder(dividingBy: 360))
        return SIMD3<Float>(onOrbit(angle, radius: radius, turn: turn(timeMs)))
    }

    /// Whether a tap means the station, in a view measured in points.
    public static func isHit(_ tap: SIMD2<Float>, in view: SceneView, timeMs: Int64) -> Bool {
        let p = position(timeMs)
        guard !view.isHidden(p), let at = view.project(p) else { return false }
        return hypot(at.x - tap.x, at.y - tap.y) <= 42
    }

    /// A thin ribbon along the orbit before its swing, as a triangle strip (x, y, z).
    public static func ribbon() -> [Float] {
        (0...segments).flatMap { i in
            [-0.003, 0.003].flatMap { side -> [Float] in
                let p = onOrbit(2 * .pi * Double(i % segments) / Double(segments), radius: radius + side, turn: 0)
                return [Float(p.x), Float(p.y), Float(p.z)]
            }
        }
    }
}

public extension SceneView {
    /// Whether Earth is between the eye and a point.
    func isHidden(_ p: SIMD3<Float>) -> Bool {
        let origin = Vec3(eye), way = Vec3(p) - origin, distance = length(way)
        guard distance > 1e-6 else { return false }
        let ray = way * (1 / distance), b = dot(origin, ray)
        let disc = b * b - (dot(origin, origin) - 1)
        guard disc >= 0 else { return false }
        let t = -b - disc.squareRoot()
        return t > 0 && t < distance
    }

    /// Which way an arrow at a screen position must turn to point at a body in the sky, in radians
    /// clockwise from up. Port of `IndicatorRenderer.directionAngle`.
    func arrow(from anchor: SIMD2<Float>, to direction: SIMD3<Float>) -> Double {
        let clip = viewProjection * SIMD4(direction, w: 1)
        // Behind the camera, the way round is the opposite one.
        let ndc = clip.w > 0 ? SIMD2(clip.x, clip.y) / clip.w : SIMD2(-clip.x, -clip.y)
        let at = SIMD2((ndc.x + 1) * 0.5 * width, (1 - ndc.y) * 0.5 * height)
        return atan2(Double(at.x - anchor.x), Double(anchor.y - at.y))
    }
}
