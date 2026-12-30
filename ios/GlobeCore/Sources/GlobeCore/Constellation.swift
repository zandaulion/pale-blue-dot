import Foundation

/// Constellation stick figures from catalogue star positions (J2000), on the same sphere as the
/// background stars. Data and conversion from `stars/ConstellationRenderer.kt`.
public struct Constellation: Sendable {
    public let name: String
    /// Right ascension in hours, declination in degrees.
    let stars: [(ra: Float, dec: Float)]
    /// Indices into `stars`.
    let lines: [(Int, Int)]

    private func position(_ index: Int) -> [Float] {
        let ra = Double(stars[index].ra) * .pi / 12, dec = Double(stars[index].dec) * .pi / 180
        let r = StarField.radius
        return [Float(r * cos(dec) * cos(ra)), Float(r * sin(dec)), Float(r * cos(dec) * sin(ra))]
    }

    /// Every star, as x, y, z.
    public static func starPositions() -> [Float] { all.flatMap { c in c.stars.indices.flatMap(c.position) } }

    /// Every line, as pairs of points.
    public static func linePositions() -> [Float] {
        all.flatMap { c in c.lines.flatMap { c.position($0.0) + c.position($0.1) } }
    }

    public static let all: [Constellation] = [
        Constellation(name: "Ursa Major", stars: [
            (11.06, 61.75), // 0 Dubhe (α)
            (11.03, 56.38), // 1 Merak (β)
            (11.90, 53.69), // 2 Phecda (γ)
            (12.26, 57.03), // 3 Megrez (δ)
            (12.90, 55.96), // 4 Alioth (ε)
            (13.40, 54.93), // 5 Mizar (ζ)
            (13.79, 49.31), // 6 Alkaid (η)
        ], lines: [(0, 1), (1, 2), (2, 3), (3, 0), (3, 4), (4, 5), (5, 6)]),
        Constellation(name: "Ursa Minor", stars: [
            (2.53, 89.26), // 0 Polaris (α)
            (14.85, 74.16), // 1 Kochab (β)
            (15.73, 77.79), // 2 Pherkad (γ)
            (15.35, 71.83), // 3 Yildun (δ... actually ε)
            (16.29, 75.76), // 4 ζ
            (17.54, 86.59), // 5 δ UMi
            (16.77, 82.04), // 6 ε UMi
        ], lines: [(0, 5), (5, 6), (6, 4), (4, 2), (2, 1), (1, 3), (3, 4)]),
        Constellation(name: "Orion", stars: [
            (5.92, 7.41), // 0 Betelgeuse (α)
            (5.24, -8.20), // 1 Rigel (β)
            (5.42, 6.35), // 2 Bellatrix (γ)
            (5.53, -0.30), // 3 Mintaka (δ) belt
            (5.60, -1.20), // 4 Alnilam (ε) belt
            (5.68, -1.94), // 5 Alnitak (ζ) belt
            (5.80, -9.67), // 6 Saiph (κ)
        ], lines: [(0, 2), (0, 3), (2, 3), (3, 4), (4, 5), (5, 6), (1, 5), (1, 3)]),
        Constellation(name: "Cassiopeia", stars: [
            (0.68, 56.54), // 0 Schedar (α)
            (0.15, 59.15), // 1 Caph (β)
            (0.95, 60.72), // 2 Gamma Cas (γ)
            (1.43, 60.24), // 3 Ruchbah (δ)
            (1.91, 63.67), // 4 Segin (ε)
        ], lines: [(1, 0), (0, 2), (2, 3), (3, 4)]),
        Constellation(name: "Cygnus", stars: [
            (20.69, 45.28), // 0 Deneb (α)
            (19.51, 27.96), // 1 Albireo (β)
            (20.37, 40.26), // 2 Sadr (γ)
            (19.75, 45.13), // 3 Gienah (ε)
            (20.77, 33.97), // 4 δ Cyg
        ], lines: [(0, 2), (2, 1), (3, 2), (2, 4)]),
        Constellation(name: "Leo", stars: [
            (10.14, 11.97), // 0 Regulus (α)
            (11.82, 14.57), // 1 Denebola (β)
            (10.33, 19.84), // 2 Algieba (γ)
            (11.24, 20.52), // 3 Zosma (δ)
            (9.76, 23.77), // 4 μ Leo (Rasalas)
            (9.88, 26.01), // 5 ε Leo
            (10.28, 23.42), // 6 ζ Leo
        ], lines: [(0, 2), (2, 6), (6, 3), (3, 1), (2, 5), (5, 4)]),
        Constellation(name: "Scorpius", stars: [
            (16.49, -26.43), // 0 Antares (α)
            (16.09, -19.81), // 1 Dschubba (δ)
            (16.01, -22.62), // 2 π Sco
            (15.98, -26.11), // 3 ρ Sco (actually σ)
            (16.84, -34.29), // 4 ε Sco
            (17.20, -43.24), // 5 λ Sco (Shaula)
            (17.37, -42.99), // 6 υ Sco (Lesath)
            (16.60, -28.22), // 7 τ Sco
            (17.00, -37.10), // 8 η Sco
            (16.87, -38.05), // 9 θ Sco
        ], lines: [(1, 2), (2, 3), (3, 0), (0, 7), (7, 4), (4, 9), (9, 8), (8, 5), (5, 6)]),
        Constellation(name: "Crux", stars: [
            (12.44, -63.10), // 0 Acrux (α)
            (12.80, -59.69), // 1 Mimosa (β)
            (12.52, -57.11), // 2 Gacrux (γ)
            (12.25, -58.75), // 3 δ Cru
        ], lines: [(0, 2), (1, 3)]),
        Constellation(name: "Gemini", stars: [
            (7.58, 31.89), // 0 Castor (α)
            (7.76, 28.03), // 1 Pollux (β)
            (6.63, 16.40), // 2 Alhena (γ)
            (7.07, 20.57), // 3 Mebsuta (ε)
            (6.38, 22.51), // 4 Tejat (μ)
            (6.73, 25.13), // 5 η Gem
        ], lines: [(0, 1), (0, 5), (5, 4), (1, 3), (3, 2)]),
        Constellation(name: "Taurus", stars: [
            (4.60, 16.51), // 0 Aldebaran (α)
            (5.44, 28.61), // 1 Elnath (β)
            (4.33, 15.63), // 2 γ Tau
            (4.48, 15.96), // 3 δ Tau (Secunda Hyadum)
            (4.47, 19.18), // 4 ε Tau (Ain)
            (5.63, 21.14), // 5 ζ Tau
        ], lines: [(0, 3), (3, 2), (3, 4), (4, 1), (1, 5)]),
        Constellation(name: "Canis Major", stars: [
            (6.75, -16.72), // 0 Sirius (α)
            (6.38, -17.96), // 1 Mirzam (β)
            (7.14, -26.39), // 2 Wezen (δ)
            (6.98, -28.97), // 3 Aludra (η)
            (7.06, -23.83), // 4 σ CMa
            (6.93, -17.05), // 5 ο² CMa
        ], lines: [(0, 1), (0, 5), (5, 4), (4, 2), (2, 3)]),
        Constellation(name: "Lyra", stars: [
            (18.62, 38.78), // 0 Vega (α)
            (18.83, 33.36), // 1 Sheliak (β)
            (18.98, 32.69), // 2 Sulafat (γ)
            (18.91, 36.90), // 3 δ² Lyr
            (18.75, 37.60), // 4 ζ Lyr
        ], lines: [(0, 4), (4, 1), (0, 3), (3, 2), (1, 2)]),
        Constellation(name: "Aquila", stars: [
            (19.85, 8.87), // 0 Altair (α)
            (19.77, 10.61), // 1 Tarazed (γ)
            (20.19, -0.82), // 2 θ Aql
            (19.09, 13.86), // 3 ζ Aql
            (19.42, 3.11), // 4 δ Aql
            (19.10, -4.88), // 5 λ Aql
        ], lines: [(3, 1), (1, 0), (0, 4), (4, 2)]),
        Constellation(name: "Pegasus", stars: [
            (23.08, 28.08), // 0 Markab (α)
            (23.06, 15.21), // 1 Homam (ζ)
            (0.22, 15.18), // 2 Algenib (γ)
            (21.74, 9.88), // 3 Enif (ε)
            (22.72, 30.22), // 4 Scheat (β)
            (0.14, 29.09), // 5 Alpheratz (α And — corner of square)
        ], lines: [(0, 4), (4, 5), (5, 2), (2, 0), (0, 1), (4, 3)]),
        Constellation(name: "Centaurus", stars: [
            (14.66, -60.84), // 0 Alpha Centauri
            (14.06, -60.37), // 1 Hadar (β)
            (13.66, -53.47), // 2 ε Cen (Birdun)
            (14.59, -42.16), // 3 θ Cen (Menkent)
            (12.69, -48.96), // 4 γ Cen
            (13.93, -47.29), // 5 η Cen
        ], lines: [(0, 1), (1, 2), (2, 4), (1, 5), (5, 3)])
    ]
}
