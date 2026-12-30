import CAstronomy
import Foundation

/// Equinoxes and solstices.
public struct SeasonMarker: Equatable, Sendable {
    /// Raw values are the Android string names.
    public enum Name: String, CaseIterable, Sendable {
        case marchEquinox = "explore_march_equinox"
        case juneSolstice = "explore_june_solstice"
        case septemberEquinox = "explore_september_equinox"
        case decemberSolstice = "explore_december_solstice"
    }

    public let name: Name
    public let date: Date

    /// The next one, or today's, even when its moment has passed.
    public static func next(now: Date, calendar: Calendar) -> SeasonMarker {
        let today = calendar.startOfDay(for: now)
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = TimeZone(secondsFromGMT: 0)!
        let year = gregorian.component(.year, from: now)
        return (year - 1...year + 1).lazy.flatMap(all).first { $0.date >= today }!
    }

    private static func all(year: Int) -> [SeasonMarker] {
        let s = Astronomy_Seasons(Int32(year))
        let j2000 = Date(timeIntervalSince1970: 946_728_000)
        return zip(Name.allCases, [s.mar_equinox, s.jun_solstice, s.sep_equinox, s.dec_solstice]).map {
            SeasonMarker(name: $0, date: j2000 + $1.ut * 86_400)
        }
    }
}

/// One small daily briefing, the same all day. Port of `data/TodayBriefing.kt` and `kids/DailyFacts.kt`.
public enum Today {
    /// A different kind of event leads each day; the newest of that kind is shown.
    public static func event(_ events: [EarthEvent], nowMs: Int64) -> EarthEvent? {
        kinds(nowMs: nowMs).lazy.compactMap { kind in events.filter { $0.kind == kind }.newest(nowMs) }.first
    }

    /// The day's kind first, then the ones that stand in for it.
    public static func kinds(nowMs: Int64) -> [EarthEvent.Kind] {
        let kinds = EarthEvent.Kind.allCases, day = dayOfYear(nowMs)
        return kinds.indices.map { kinds[(day + $0) % kinds.count] }
    }

    /// Which of `count` prompts belongs to today.
    public static func promptIndex(nowMs: Int64, count: Int) -> Int { dayOfYear(nowMs) % count }

    public static func factIndex(nowMs: Int64, count: Int) -> Int { Int(nowMs / 86_400_000) % count }

    private static func dayOfYear(_ ms: Int64) -> Int {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        return utc.ordinality(of: .day, in: .year, for: Date(timeIntervalSince1970: Double(ms) / 1000))!
    }
}

public extension [EarthEvent] {
    /// The newest one observed in the last 30 days.
    func newest(_ nowMs: Int64) -> EarthEvent? {
        filter { (0...30 * 86_400_000).contains(nowMs - ($0.observedAtMs ?? .min / 2)) }
            .min { ($1.observedAtMs!, $0.id) < ($0.observedAtMs!, $1.id) }
    }
}
