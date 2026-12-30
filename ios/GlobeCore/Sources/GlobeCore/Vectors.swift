import Foundation

/// Double-precision vector in the Earth model frame used everywhere in the app
/// (+Y = North Pole, -X = 0° (Greenwich), +Z = 90°E).
public typealias Vec3 = SIMD3<Double>

func dot(_ a: Vec3, _ b: Vec3) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }
func length(_ a: Vec3) -> Double { dot(a, a).squareRoot() }
func unit(_ a: Vec3) -> Vec3 { a * (1.0 / length(a)) }
func cross(_ a: Vec3, _ b: Vec3) -> Vec3 {
    Vec3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
}
func radians(_ degrees: Double) -> Double { degrees / 180.0 * .pi }
func degrees(_ radians: Double) -> Double { radians * 180.0 / .pi }

extension Comparable {
    func clamped(_ low: Self, _ high: Self) -> Self { min(max(self, low), high) }
}

/// Latitude and east longitude in degrees.
public struct LatLon: Hashable, Codable, Sendable {
    public var lat: Double
    public var lon: Double
    public init(_ lat: Double, _ lon: Double) {
        self.lat = lat
        self.lon = lon
    }
}
