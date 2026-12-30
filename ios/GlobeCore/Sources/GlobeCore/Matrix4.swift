import Foundation

/// Column-major 4×4 matrix with the memory layout of Metal's `float4x4`. (Apple's simd module is
/// not available on Linux, where these calculations are tested.)
public struct Matrix4: Equatable, Sendable {
    public var c0, c1, c2, c3: SIMD4<Float>

    public init(_ c0: SIMD4<Float>, _ c1: SIMD4<Float>, _ c2: SIMD4<Float>, _ c3: SIMD4<Float>) {
        self.c0 = c0
        self.c1 = c1
        self.c2 = c2
        self.c3 = c3
    }

    public static let identity = Matrix4([1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1])

    public static func * (m: Matrix4, v: SIMD4<Float>) -> SIMD4<Float> {
        let xy = m.c0 * v.x + m.c1 * v.y
        return xy + m.c2 * v.z + m.c3 * v.w
    }

    public static func * (a: Matrix4, b: Matrix4) -> Matrix4 { Matrix4(a * b.c0, a * b.c1, a * b.c2, a * b.c3) }
}

func dot(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { (a * b).sum() }
func length(_ a: SIMD3<Float>) -> Float { dot(a, a).squareRoot() }
func unit(_ a: SIMD3<Float>) -> SIMD3<Float> { a / length(a) }
func cross(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
    SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
}

extension SIMD4<Float> {
    public init(_ v: SIMD3<Float>, w: Float) { self.init(v.x, v.y, v.z, w) }
}

/// What one frame sees: shared by drawing, touch picking and screen overlays, so they cannot
/// disagree. Port of `render/SceneProjection.kt` and `events/GlobePicker.kt`.
public struct SceneView: Sendable {
    public static let fieldOfViewDegrees: Float = 33
    private static let near: Float = 0.1
    private static let far: Float = 1000
    /// Radius of the shell that markers sit on.
    private static let pickRadius = 1.006

    /// Camera axes and position in the Earth frame.
    public let right: SIMD3<Float>
    public let up: SIMD3<Float>
    public let forward: SIMD3<Float>
    public let eye: SIMD3<Float>
    /// In the unit the caller uses for touches: points or pixels.
    public let width: Float
    public let height: Float
    /// Moves the globe off centre, in half-screens: positive x is left, positive y is down.
    public let framing: SIMD2<Float>
    private let scaleX: Float
    private let scaleY: Float

    public init(eye: SIMD3<Float>, target: SIMD3<Float>, up: SIMD3<Float>, width: Float, height: Float,
                framing: SIMD2<Float> = .zero) {
        self.eye = eye
        forward = unit(target - eye)
        right = unit(cross(forward, up))
        self.up = cross(right, forward)
        self.width = max(width, 1)
        self.height = max(height, 1)
        self.framing = framing
        scaleY = 1 / tan(Self.fieldOfViewDegrees * .pi / 360)
        scaleX = scaleY * self.height / self.width
    }

    public var view: Matrix4 {
        Matrix4(
            SIMD4(right.x, up.x, -forward.x, 0), SIMD4(right.y, up.y, -forward.y, 0),
            SIMD4(right.z, up.z, -forward.z, 0),
            SIMD4(-dot(right, eye), -dot(up, eye), dot(forward, eye), 1))
    }

    /// Perspective with Metal's 0...1 depth range.
    public var projection: Matrix4 {
        let depth = 1 / (Self.near - Self.far)
        return Matrix4([scaleX, 0, 0, 0], [0, scaleY, 0, 0],
                       [framing.x, framing.y, Self.far * depth, -1], [0, 0, Self.near * Self.far * depth, 0])
    }

    public var viewProjection: Matrix4 { projection * view }

    /// Where a world position lands on the screen (y down), or nil behind the camera.
    public func project(_ p: SIMD3<Float>) -> SIMD2<Float>? {
        let clip = viewProjection * SIMD4(p, w: 1)
        guard clip.w > 0 else { return nil }
        return SIMD2((clip.x / clip.w + 1) * 0.5 * width, (1 - clip.y / clip.w) * 0.5 * height)
    }

    /// The direction from the eye through a screen position (y down).
    func ray(_ point: SIMD2<Float>) -> Vec3 {
        let x = (2 * point.x / width - 1 + framing.x) / scaleX
        let y = (1 - 2 * point.y / height + framing.y) / scaleY
        return unit(Vec3(forward + right * x + up * y))
    }

    /// How large something at distance 1 is that covers one unit of the screen.
    var pixelAngle: Double { 2 / Double(scaleY * height) }

    /// The place on Earth under a screen position (y down), or nil for the sky.
    public func pick(_ point: SIMD2<Float>) -> LatLon? {
        let ray = ray(point), origin = Vec3(eye)
        let b = dot(origin, ray)
        let disc = b * b - (dot(origin, origin) - Self.pickRadius * Self.pickRadius)
        guard disc >= 0 else { return nil }
        let t = -b - disc.squareRoot()
        guard t >= 0 else { return nil }
        let p = origin + ray * t
        return LatLon(degrees(asin((p.y / Self.pickRadius).clamped(-1, 1))), degrees(atan2(p.z, -p.x)))
    }
}
