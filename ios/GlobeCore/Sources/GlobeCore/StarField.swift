import Foundation

/// Java's `Random`, so the sky has exactly Android's stars.
struct JavaRandom {
    private static let mask: UInt64 = (1 << 48) - 1
    private var state: UInt64
    private var spareGaussian: Double?

    init(seed: UInt64) { state = (seed ^ 0x5DEECE66D) & Self.mask }

    private mutating func next(_ bits: UInt64) -> UInt64 {
        state = (state &* 0x5DEECE66D &+ 0xB) & Self.mask
        return state >> (48 - bits)
    }

    mutating func float() -> Float { Float(next(24)) / Float(1 << 24) }

    mutating func double() -> Double {
        let high = next(26) << 27
        return Double(high + next(27)) / Double(UInt64(1) << 53)
    }

    mutating func gaussian() -> Double {
        if let spare = spareGaussian {
            spareGaussian = nil
            return spare
        }
        while true {
            let a = 2 * double() - 1
            let b = 2 * double() - 1
            let s = a * a + b * b
            guard s < 1, s != 0 else { continue }
            let scale = (-2 * log(s) / s).squareRoot()
            spareGaussian = b * scale
            return a * scale
        }
    }
}

/// Procedural background stars. About 30 % gather near a band across the sky for a subtle Milky Way;
/// most are faint, and colours follow the spectral classes. Port of `stars/StarsModel.kt`.
public enum StarField {
    public static let count = 16_000
    /// x, y, z, size, r, g, b, a
    public static let floatsPerStar = 8
    static let radius = 500.0

    public static func vertices() -> [Float] {
        var rng = JavaRandom(seed: 42)
        var out: [Float] = []
        out.reserveCapacity(count * floatsPerStar)
        for _ in 0..<count {
            var theta, phi: Double
            if rng.float() < 0.30 {
                theta = rng.double() * 2 * .pi
                phi = .pi / 2 + rng.gaussian() * 0.18
            } else {
                theta = rng.double() * 2 * .pi
                phi = acos(1 - 2 * rng.double())
            }
            phi += rng.gaussian() * 0.02
            theta += rng.gaussian() * 0.02
            out += [Float(radius * sin(phi) * cos(theta)), Float(radius * cos(phi)), Float(radius * sin(phi) * sin(theta))]

            let u = Double(rng.float().clamped(0.001, 1))
            out.append(1 + Float(pow(u, 3)) * 5)

            let color: [Float] = switch rng.float() {
            case ..<0.30: [0.75, 0.85, 1.00]
            case ..<0.55: [0.95, 0.95, 1.00]
            case ..<0.80: [1.00, 0.96, 0.84]
            case ..<0.92: [1.00, 0.82, 0.55]
            default: [1.00, 0.65, 0.45]
            }
            for channel in color { out.append((channel + rng.float() * 0.06 - 0.03).clamped(0, 1)) }
            out.append(1)
        }
        return out
    }
}
