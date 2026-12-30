import Foundation

/// A short guided lesson on the globe. Its texts are translation keys, see ios/tools/journeys.py.
/// Port of `explore/Journeys.kt`.
public struct Journey: Decodable, Identifiable, Sendable {
    public struct Step: Decodable, Identifiable, Sendable {
        public enum Kind: String, Decodable, Sendable { case ack, choice, advance, reveal }

        public let id, title, instruction: String
        public let kind: Kind
        public let action: String?
        public let options: [String]?
        /// The right option of a choice, and what to say after a right or a wrong one.
        public let correct: Int?
        public let right, wrong: String?
        private let lat, lon: Double?
        private let month, day, hourUtc: Int?
        /// How far `advance` moves the clock.
        public let hours: Int?
        private let plates, guides: Bool?
        /// The kind of recent event that may stand in for the historical example.
        private let recent: EarthEvent.Kind?
        public let source: URL?

        public var place: LatLon? { lat.flatMap { lat in lon.map { LatLon(lat, $0) } } }
        public var showsPlates: Bool { plates ?? false }
        public var showsGuides: Bool { guides ?? false }

        /// The scene's moment, in the current year, or nil to leave the time alone.
        public func date(now: Date) -> Date? {
            guard let month, let day else { return nil }
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = TimeZone(secondsFromGMT: 0)!
            return utc.date(from: DateComponents(year: utc.component(.year, from: now), month: month, day: day, hour: hourUtc ?? 12))
        }

        /// The newest event of the step's kind in the last 30 days, near its place.
        public func recentEvent(_ events: [EarthEvent], nowMs: Int64) -> EarthEvent? {
            guard let recent, let place else { return nil }
            return events.filter { $0.kind == recent && $0.place.angle(to: place) <= 15 }.newest(nowMs)
        }
    }

    public let id, title, minutes: String
    public let steps: [Step]

    /// The step with an id, or the first one if the lesson changed since it was saved.
    public func step(_ id: String) -> Step { steps.first { $0.id == id } ?? steps[0] }

    public func number(of step: Step) -> Int { (steps.firstIndex { $0.id == step.id } ?? 0) + 1 }

    public func next(after id: String) -> Step? {
        guard let i = steps.firstIndex(where: { $0.id == id }), i + 1 < steps.count else { return nil }
        return steps[i + 1]
    }
}

/// Which journey is under way, and which are done.
public struct JourneyProgress: Codable, Equatable, Sendable {
    /// The scene to return to when a journey ends.
    public struct Scene: Codable, Equatable, Sendable {
        public let azimuth, elevation, distance: Float
        /// Nil for real time.
        public let timeMs: Int64?
        public let playing, comparing: Bool

        public init(azimuth: Float, elevation: Float, distance: Float, timeMs: Int64?, playing: Bool, comparing: Bool) {
            (self.azimuth, self.elevation, self.distance) = (azimuth, elevation, distance)
            (self.timeMs, self.playing, self.comparing) = (timeMs, playing, comparing)
        }
    }

    public struct Active: Codable, Equatable, Sendable {
        public let journeyId: String
        public var stepId: String
        public let previous: Scene

        public init(journeyId: String, stepId: String, previous: Scene) {
            (self.journeyId, self.stepId, self.previous) = (journeyId, stepId, previous)
        }
    }

    public var active: Active?
    public var completed: Set<String> = []

    public init() {}
}

/// A question answered by touching the globe. Port of `kids/ChallengeKind.kt`.
public enum Challenge: Equatable, Sendable {
    case daytime, night, find(EarthEvent.Kind)

    /// Any that can be answered now, except the last one when there is a choice.
    public static func next(after last: Challenge?, events: [EarthEvent], using random: inout some RandomNumberGenerator) -> Challenge {
        let options = [.daytime, .night] + EarthEvent.Kind.allCases.filter { kind in events.contains { $0.kind == kind } }.map(find)
        return options.filter { $0 != last }.randomElement(using: &random)!
    }

    /// Whether touching `place` answers it.
    public func isSolved(by place: LatLon, sun: SIMD3<Float>, events: [EarthEvent], cameraDistance: Float) -> Bool {
        let sunlight = dot(EclipseGeometry.zenith(place), Vec3(sun))
        return switch self {
        case .daytime: sunlight > 0
        case .night: sunlight < 0
        case .find(let kind): EventMarkers.nearest(to: place, in: events.filter { $0.kind == kind }, cameraDistance: cameraDistance) != nil
        }
    }
}
