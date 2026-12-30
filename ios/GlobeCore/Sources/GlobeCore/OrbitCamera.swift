import Foundation

/// Orbit camera defined by azimuth, elevation and distance from Earth's centre. Port of
/// `camera/OrbitCamera.kt`. Times are seconds from any steady clock. Use from one thread.
public final class OrbitCamera {
    public static let distanceRange: ClosedRange<Float> = 1.15...20
    private static let maxElevation: Float = 89
    /// Degrees per point of drag at the farthest zoom. Android uses 0.15 per pixel; its reference
    /// phone has 2.6 pixels per dp.
    private static let sensitivity: Float = 0.15 * 2.6
    /// Remaining speed after 1/60 s.
    private static let friction: Float = 0.985
    private static let minVelocity: Float = 0.01
    private static let flyEase: Float = 0.12
    private static let flyDistance: Float = 2.8
    private static let idleDelay = 12.0
    /// Degrees per 1/60 s, about 150 s per turn.
    private static let idleSpeed: Float = 0.04

    /// Degrees.
    public private(set) var azimuth: Float
    public private(set) var elevation: Float = 20
    /// Earth radii from the centre of Earth, or of `lock`.
    public private(set) var distance: Float = 8

    public var reduceMotion = false
    /// Off while exploring an eclipse, so the globe holds still under the moving shadow.
    public var idleSpin = true

    /// Keeps the view on a moving point while exploring an eclipse. Azimuth and elevation become
    /// offsets around `target`, measured from the side that looks along `forward`; drag, zoom and
    /// momentum still work, idle spin does not.
    public struct Lock: Sendable {
        public var target: SIMD3<Float>
        public var forward: SIMD3<Float>
        public init(target: SIMD3<Float>, forward: SIMD3<Float>) {
            self.target = target
            self.forward = forward
        }
    }

    public var lock: Lock?

    /// Degrees per 1/60 s: azimuth, elevation.
    private var velocity = SIMD2<Float>.zero
    /// True from the first finger down until the drag ends.
    public private(set) var dragging = false
    private var flight: (azimuth: Float, elevation: Float, distance: Float)?
    private var idleSince: Double?
    private var lastUpdate: Double?

    /// Starts above the device's own time zone, which needs no location access.
    public init(timeZone: TimeZone = .current) {
        azimuth = Float(timeZone.secondsFromGMT()) / 3600 * 15 - 90
    }

    // MARK: - Touch

    public func startDrag() {
        dragging = true
        flight = nil
        velocity = .zero
        noteInteraction()
    }

    /// `delta` is in points.
    public func drag(by delta: SIMD2<Float>) {
        turn(by: degrees(delta))
        noteInteraction()
    }

    /// `velocity` is in points per second; the globe coasts on from there.
    public func endDrag(velocity: SIMD2<Float>) {
        dragging = false
        self.velocity = degrees(velocity) / 60
        noteInteraction()
    }

    public func zoom(by factor: Float) {
        distance = (distance * factor).clamped(Self.distanceRange.lowerBound, Self.distanceRange.upperBound)
        flight = nil
        noteInteraction()
    }

    /// Restarts the idle timer so auto-rotation pauses while the user is engaged.
    public func noteInteraction() { idleSince = nil }

    /// Finer when close, and gentler up and down, as on Android.
    private func degrees(_ points: SIMD2<Float>) -> SIMD2<Float> {
        SIMD2(-points.x, points.y * 0.2) * Self.sensitivity * (distance / Self.distanceRange.upperBound)
    }

    private func turn(by change: SIMD2<Float>) {
        azimuth += change.x
        elevation = (elevation + change.y).clamped(-Self.maxElevation, Self.maxElevation)
    }

    // MARK: - Motion

    /// Advances momentum, flights and the idle spin. Scaled by elapsed time, so different frame
    /// rates move alike.
    public func update(at now: Double) {
        let elapsed = lastUpdate.map { Float((now - $0).clamped(0, 0.2)) } ?? 1.0 / 60
        lastUpdate = now
        let idleStart = idleSince ?? now
        idleSince = idleStart
        let frames = elapsed * 60
        if dragging { return }

        if let to = flight {
            let ease = 1 - pow(1 - Self.flyEase, frames)
            turn(by: SIMD2(to.azimuth - azimuth, to.elevation - elevation) * ease)
            distance += (to.distance - distance) * ease
            let near = abs(to.azimuth - azimuth) < 0.05 && abs(to.elevation - elevation) < 0.05
            if near && abs(to.distance - distance) < 0.01 {
                (azimuth, elevation, distance) = to
                flight = nil
            }
        } else if abs(velocity.x) >= Self.minVelocity || abs(velocity.y) >= Self.minVelocity {
            turn(by: velocity * frames)
            velocity *= pow(Self.friction, frames)
        } else if lock == nil && idleSpin && !reduceMotion && now - idleStart > Self.idleDelay {
            azimuth += Self.idleSpeed * frames
        }
    }

    /// Smoothly turns the globe so a place faces the camera.
    public func fly(to place: LatLon) {
        let lon = radians(place.lon)
        fly(azimuth: atan2(-cos(lon), sin(lon)), elevation: radians(place.lat), distance: Self.flyDistance)
    }

    /// Turns so a sky body in direction `direction` becomes visible. The camera always looks at
    /// Earth's centre, so the eye goes nearly opposite the body. The Moon is lifted above Earth by
    /// a fixed angular offset; the Sun keeps its horizontal framing.
    public func face(_ direction: SIMD3<Float>, aboveGlobe: Bool = false) {
        guard length(direction) > 1e-6 else { return }
        // Pull back so Earth's disc is small, then offset the eye by only just enough to clear it.
        let viewDistance = 12.0
        let phi = aboveGlobe ? radians(10) : asin(1 / viewDistance) + radians(2.5)
        let a = -unit(Vec3(direction))
        var eye = Vec3(a.x * cos(phi) + a.z * sin(phi), a.y, -a.x * sin(phi) + a.z * cos(phi))
        if aboveGlobe {
            let north = max((1 - a.y * a.y).squareRoot(), 1e-6)
            eye = a * cos(phi) + Vec3(-a.y * a.x / north, north, -a.y * a.z / north) * sin(phi)
        }
        fly(azimuth: atan2(eye.x, eye.z), elevation: asin(eye.y.clamped(-1, 1)), distance: Float(viewDistance))
    }

    /// Angles in radians.
    private func fly(azimuth: Double, elevation: Double, distance: Float) {
        // The shortest way round from here.
        let turn = (GlobeCore.degrees(azimuth) - Double(self.azimuth)).remainder(dividingBy: 360)
        let el = Float(GlobeCore.degrees(elevation)).clamped(-Self.maxElevation, Self.maxElevation)
        flight = (self.azimuth + Float(turn), el, distance)
        velocity = .zero
        noteInteraction()
    }

    /// Returns to a saved view at once.
    public func restore(azimuth: Float, elevation: Float, distance: Float) {
        self.azimuth = azimuth
        self.elevation = elevation.clamped(-Self.maxElevation, Self.maxElevation)
        self.distance = distance.clamped(Self.distanceRange.lowerBound, Self.distanceRange.upperBound)
        velocity = .zero
        flight = nil
        noteInteraction()
    }

    // MARK: - View

    public func scene(width: Float, height: Float, framing: SIMD2<Float> = .zero) -> SceneView {
        let az = azimuth * .pi / 180, el = elevation * .pi / 180
        let offset = SIMD3(cos(el) * sin(az), sin(el), cos(el) * cos(az)) * distance
        guard let lock else {
            return SceneView(eye: offset, target: .zero, up: [0, 1, 0], width: width, height: height, framing: framing)
        }
        let f = unit(lock.forward)
        var right = cross(f, [0, 1, 0])
        if length(right) < 1e-4 { right = cross(f, [1, 0, 0]) }
        right = unit(right)
        let up = cross(right, f)
        let eye = lock.target - f * offset.z + right * offset.x + up * offset.y
        return SceneView(eye: eye, target: lock.target, up: up, width: width, height: height, framing: framing)
    }
}
