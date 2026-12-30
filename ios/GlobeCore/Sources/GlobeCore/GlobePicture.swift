import Foundation

/// A map of the whole Earth, Greenwich in the middle, four bytes a pixel.
public struct GlobeMap: Sendable {
    let width, height: Int
    let rgba: [UInt8]

    public init(width: Int, height: Int, rgba: [UInt8]) {
        precondition(width > 0 && height > 0 && rgba.count == width * height * 4)
        (self.width, self.height, self.rgba) = (width, height, rgba)
    }

    /// Blends the four nearest pixels. `x` and `y` are shares of the width and height.
    func color(_ x: Double, _ y: Double) -> Vec3 {
        let px = x * Double(width) - 0.5, py = (y * Double(height) - 0.5).clamped(0, Double(height - 1))
        let x0 = px.rounded(.down), y0 = Int(py), fx = px - x0, fy = py - Double(y0)
        func at(_ x: Int, _ y: Int) -> Vec3 {
            let i = (min(y, height - 1) * width + (x % width + width) % width) * 4
            return Vec3(Double(rgba[i]), Double(rgba[i + 1]), Double(rgba[i + 2])) * (1 / 255)
        }
        let left = Int(x0)
        let top = at(left, y0) * (1 - fx) + at(left + 1, y0) * fx
        let bottom = at(left, y0 + 1) * (1 - fx) + at(left + 1, y0 + 1) * fx
        return top * (1 - fy) + bottom * fy
    }
}

/// A still picture of Earth for the widget, which may not use the GPU. It is lit as in the Earth
/// shader. Port of `WidgetSnapshotRenderer.kt`.
public enum GlobePicture {
    /// Android's panel colour, behind the globe.
    private static let background = Vec3(8, 24, 39) * (1 / 255)

    /// Four bytes a pixel, seen from above `place`. `framing` moves the globe, see `SceneView`.
    public static func render(width: Int, height: Int, above place: LatLon?, framing: SIMD2<Float>, timeMs: Int64,
                              day: GlobeMap, night: GlobeMap) -> [UInt8] {
        let camera = OrbitCamera(timeZone: TimeZone(secondsFromGMT: 0)!)
        let lon = radians(place?.lon ?? 0)
        camera.restore(azimuth: place == nil ? 150 : Float(degrees(atan2(-cos(lon), sin(lon)))), elevation: Float(place?.lat ?? 15),
                       distance: height > width ? 4.8 : 3.9)
        let scene = camera.scene(width: Float(width), height: Float(height), framing: framing)
        let eye = Vec3(scene.eye), sun = Vec3(Ephemeris.sunDirection(timeMs))
        var out = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let ray = scene.ray(SIMD2(Float(x) + 0.5, Float(y) + 0.5))
                let b = dot(eye, ray), miss = max(dot(eye, eye) - b * b, 0).squareRoot()
                // How much of this pixel the globe covers, for a smooth edge.
                let cover = ((1 - miss) / (-b * scene.pixelAngle) + 0.5).clamped(0, 1)
                var color = background
                if b < 0, cover > 0 {
                    let normal = unit(eye + ray * (-b - max(1 - miss * miss, 0).squareRoot()))
                    color = background * (1 - cover) + earth(normal, ray, sun, day, night) * cover
                }
                let i = (y * width + x) * 4
                out[i] = UInt8((color.x * 255).rounded().clamped(0, 255))
                out[i + 1] = UInt8((color.y * 255).rounded().clamped(0, 255))
                out[i + 2] = UInt8((color.z * 255).rounded().clamped(0, 255))
            }
        }
        return out
    }

    private static func earth(_ normal: Vec3, _ ray: Vec3, _ sun: Vec3, _ day: GlobeMap, _ night: GlobeMap) -> Vec3 {
        let light = dot(normal, sun), t = ((light + 0.15) / 0.3).clamped(0, 1), dayFactor = t * t * (3 - 2 * t)
        let u = atan2(normal.z, -normal.x) / (2 * .pi) + 0.5, v = 0.5 - asin(normal.y.clamped(-1, 1)) / .pi
        let rim = pow(1 - max(-dot(normal, ray), 0), 3)
        let surface = night.color(u, v) * (1 - dayFactor) + day.color(u, v) * ((0.1 + 0.9 * max(light, 0)) * dayFactor)
        return surface + Vec3(0.3, 0.6, 1) * (0.45 * rim * (0.4 + 0.6 * dayFactor))
    }
}
