import Foundation

/// Solar and lunar eclipses from 1900 to 2100, from NASA's catalogs
/// ("Eclipse Predictions by Fred Espenak (NASA's GSFC)"). The file is Android's
/// `app/src/main/assets/eclipses_v1.tsv`; both apps bundle the same one.
public enum EclipseCatalog {
    public enum Kind: Sendable { case solar, lunar }
    public enum EclipseType: Sendable { case total, annular, hybrid, partial, penumbral }

    public struct Eclipse: Sendable {
        public let kind: Kind
        public let type: EclipseType
        /// Instant of greatest eclipse, UTC.
        public let greatestMs: Int64
        public let saros: Int
        public let gamma: Double
        /// Solar: eclipse magnitude. Lunar: umbral magnitude.
        public let magnitude: Double
        /// Lunar penumbral magnitude; nil for solar eclipses.
        public let penumbralMagnitude: Double?
        /// Solar: point of greatest eclipse. Lunar: where the Moon is overhead.
        public let point: LatLon
        /// Solar: central duration at greatest eclipse. Lunar: totality. Nil if none.
        public let durationS: Int?
        /// Lunar umbral (partial-phase) duration.
        public let partialS: Int?
        /// Lunar penumbral duration.
        public let penumbralS: Int?
        /// Width of the path of totality or annularity.
        public let widthKm: Int?

        public var isCentral: Bool { kind == .solar && type != .partial }
    }

    public struct BadLine: Error { public let line: String }

    public static func parse(_ text: String) throws -> [Eclipse] {
        try text.split(whereSeparator: \.isNewline)
            .filter { !$0.hasPrefix("#") && !$0.hasPrefix("kind\t") && !$0.allSatisfy(\.isWhitespace) }
            .map { line in
                let c = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                guard c.count >= 14, let seconds = Int64(c[1]), let saros = Int(c[4]),
                      let gamma = Double(c[5]), let magnitude = Double(c[6]),
                      let lat = Double(c[8]), let lon = Double(c[9]) else { throw BadLine(line: String(line)) }
                let type: EclipseType = switch c[3].first {
                case "T": .total
                case "A": .annular
                case "H": .hybrid
                case "N": .penumbral
                default: .partial
                }
                return Eclipse(
                    kind: c[0] == "S" ? .solar : .lunar, type: type, greatestMs: seconds * 1000,
                    saros: saros, gamma: gamma, magnitude: magnitude, penumbralMagnitude: Double(c[7]),
                    point: LatLon(lat, lon), durationS: Int(c[10]), partialS: Int(c[11]),
                    penumbralS: Int(c[12]), widthKm: Int(c[13])
                )
            }
    }

    /// The eclipse in progress at `timeMs`, or the next one after it.
    public static func nextIndex(_ eclipses: [Eclipse], _ timeMs: Int64) -> Int {
        eclipses.firstIndex { $0.greatestMs + 3 * 3_600_000 >= timeMs } ?? eclipses.count - 1
    }
}
