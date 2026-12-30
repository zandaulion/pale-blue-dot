import Foundation

/// Plate edges from the PB2002 model, as pairs of points (x, y, z) just above the surface.
/// Port of `PlateBoundariesRenderer.kt`.
public enum PlateBoundaries {
    private struct File: Decodable { let lines: [[[Double]]] }

    /// `json` holds lines of [longitude, latitude]. Long segments are split so they follow the globe.
    public static func lines(json: Data) throws -> [Float] {
        var out: [Float] = []
        func append(_ p: Vec3) { out += [Float(p.x * 1.012), Float(p.y * 1.012), Float(p.z * 1.012)] }
        for line in try JSONDecoder().decode(File.self, from: json).lines where line.count >= 2 {
            let points = line.map { EclipseGeometry.zenith(LatLon($0[1], $0[0])) }
            for (from, to) in zip(points, points.dropFirst()) {
                let angle = degrees(acos(dot(from, to).clamped(-1, 1)))
                let steps = Int(angle.rounded(.up)).clamped(1, 180)
                var start = from
                for step in 1...steps {
                    let t = Double(step) / Double(steps)
                    let end = unit(from * (1 - t) + to * t)
                    append(start)
                    append(end)
                    start = end
                }
            }
        }
        return out
    }
}

public extension [EclipseGeometry.PathSample] {
    /// The path of totality or annularity as pairs of points (x, y, z) just above the surface: its
    /// centre line, and its two limits. Port of `EclipsePathRenderer.kt`.
    var lines: (center: [Float], limits: [Float]) {
        func pairs(_ point: (EclipseGeometry.PathSample) -> LatLon) -> [Float] {
            let points = map { sample -> [Float] in
                let p = EclipseGeometry.zenith(point(sample)) * 1.006
                return [Float(p.x), Float(p.y), Float(p.z)]
            }
            return zip(points, points.dropFirst()).flatMap { $0 + $1 }
        }
        return (pairs(\.center), pairs(\.limitA) + pairs(\.limitB))
    }
}
