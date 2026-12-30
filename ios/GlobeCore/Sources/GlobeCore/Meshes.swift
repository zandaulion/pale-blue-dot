import Foundation

/// UV sphere, port of `earth/EarthModel.kt`: position and normal are the same, so each vertex is
/// x, y, z, u, v. Triangles are counter-clockwise from outside. u = 0 is at -X (Greenwich).
public struct SphereMesh: Sendable {
    public static let floatsPerVertex = 5
    public let vertices: [Float]
    public let indices: [UInt32]

    public init(latSegments: Int, lonSegments: Int) {
        var vertices: [Float] = []
        for lat in 0...latSegments {
            let theta = Double.pi * Double(lat) / Double(latSegments)
            for lon in 0...lonSegments {
                let phi = 2 * Double.pi * Double(lon) / Double(lonSegments)
                vertices += [Float(-sin(theta) * cos(phi)), Float(cos(theta)), Float(-sin(theta) * sin(phi)),
                             Float(lon) / Float(lonSegments), Float(lat) / Float(latSegments)]
            }
        }
        var indices: [UInt32] = []
        let row = UInt32(lonSegments + 1)
        for lat in 0..<UInt32(latSegments) {
            for lon in 0..<UInt32(lonSegments) {
                let top = lat * row + lon
                let bottom = top + row
                indices += [top, top + 1, bottom, top + 1, bottom + 1, bottom]
            }
        }
        self.vertices = vertices
        self.indices = indices
    }
}

/// Equator, tropics and polar circles, as pairs of points (x, y, z). Port of `LatitudeGuidesRenderer.kt`.
public enum LatitudeGuides {
    public static func lines() -> [Float] {
        [-66.56, -23.44, 0, 23.44, 66.56].flatMap { lat in
            (-180..<180).flatMap { lon in
                [lon, lon + 1].flatMap { l -> [Float] in
                    let p = EclipseGeometry.zenith(LatLon(lat, Double(l))) * 1.018
                    return [Float(p.x), Float(p.y), Float(p.z)]
                }
            }
        }
    }
}

/// Generated clouds: layered value noise that wraps around the globe. One byte of cover per texel.
/// Port of `EarthRenderer.createCloudTexture`.
public enum GeneratedClouds {
    public static let width = 512
    public static let height = 256

    public static func texels() -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(width * height)
        for y in 0..<height {
            let v = Float(y) / Float(height)
            let lat = abs(v - 0.5) * 2
            // No clouds at the poles, where the texture is squeezed together.
            let fade: Float = lat > 0.85 ? 0 : lat > 0.7 ? 1 - (lat - 0.7) / 0.15 : 1
            for x in 0..<width {
                let u = Float(x) / Float(width)
                var noise: Float = 0
                var amplitude: Float = 0.5
                var period: Int32 = 4
                for _ in 0..<5 {
                    noise += amplitude * tileable(u * Float(period), v * Float(period), period)
                    amplitude *= 0.5
                    period *= 2
                }
                let cloud = ((noise - 0.25) / 0.4).clamped(0, 1)
                out.append(UInt8(cloud * fade * 0.7 * 255))
            }
        }
        return out
    }

    private static func tileable(_ x: Float, _ y: Float, _ period: Int32) -> Float {
        let ix = Int32(x.rounded(.down)), iy = Int32(y.rounded(.down))
        let fx = x - Float(ix), fy = y - Float(iy)
        let sx = fx * fx * (3 - 2 * fx), sy = fy * fy * (3 - 2 * fy)
        let left = ix % period, right = (ix + 1) % period
        let top = hash(left, iy) + sx * (hash(right, iy) - hash(left, iy))
        let bottom = hash(left, iy + 1) + sx * (hash(right, iy + 1) - hash(left, iy + 1))
        return top + sy * (bottom - top)
    }

    private static func hash(_ x: Int32, _ y: Int32) -> Float {
        var h = x &* 374_761_393 &+ y &* 668_265_263
        h = (h ^ Int32(bitPattern: UInt32(bitPattern: h) >> 13)) &* 1_274_126_177
        return Float(h & 0x7FFF_FFFF) / Float(0x7FFF_FFFF)
    }
}
