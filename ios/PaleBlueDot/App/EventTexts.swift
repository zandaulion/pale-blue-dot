import Foundation
import GlobeCore
import SwiftUI

extension EarthEvent.Kind {
    var label: String {
        switch self {
        case .earthquake: L("text_earthquake")
        case .volcano: L("text_volcano")
        case .wildfire: L("text_wildfire")
        case .storm: L("text_storm")
        }
    }

    var why: String {
        switch self {
        case .earthquake: L("text_earthquakes_happen_when_stress_makes_rock_slip_along_a_fault_some")
        case .volcano: L("text_magma_can_rise_through_earth_s_crust_this_report_does_not_confirm")
        case .wildfire: L("text_wildfire_can_begin_naturally_or_through_human_activity_and_may_sp")
        case .storm: L("text_severe_storms_draw_energy_from_warm_moist_air_this_marker_shows_t")
        }
    }

    /// The marker's colour on the globe.
    var color: Color {
        switch self {
        case .earthquake: Color(red: 1, green: 0.6, blue: 0)
        case .volcano: Color(red: 1, green: 0.1, blue: 0.5)
        case .wildfire: Color(red: 1, green: 0.18, blue: 0.05)
        case .storm: Color(red: 0.25, green: 0.65, blue: 1)
        }
    }
}

extension EarthEvent {
    /// The facts on the event card, a line each. A kept report has no feed.
    func facts(_ feed: EarthStore.Feed?) -> [String] {
        func number(_ value: Double) -> String {
            value.formatted(.number.precision(.fractionLength(1)).locale(AppLanguage.locale))
        }
        let checked: String? = switch feed?.state {
        case nil: nil
        case .ready: L("text_checked_1_s_2", feed?.fetchedAt.map(fullDate) ?? L("text_recently"))
        case .stale: L("text_saved_copy_refresh_unavailable")
        case .loading: L("text_checking_showing_saved_copy")
        case .notLoaded, .unavailable: L("text_unavailable_2")
        }
        return [magnitude.map { L("text_magnitude_1_s", number($0)) },
                depthKm.map { L("text_depth_1_s_km", number($0)) },
                L("text_observed_1_s", observedAtMs.map { fullDate(date($0)) } ?? L("text_time_not_reported")),
                updatedAtMs.map { L("text_source_updated_1_s", fullDate(date($0))) },
                L("text_source_1_s", source),
                checked.map { L("text_feed_1_s", $0) }]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    /// "3 days ago", or that it goes on.
    var age: String {
        guard let observedAtMs else { return L("text_ongoing") }
        let format = RelativeDateTimeFormatter()
        format.locale = AppLanguage.locale
        return format.localizedString(for: min(date(observedAtMs), .now), relativeTo: .now)
    }
}

private func date(_ ms: Int64) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }

func fullDate(_ date: Date) -> String {
    date.formatted(.dateTime.year().month(.abbreviated).day().hour().minute().timeZone().locale(AppLanguage.locale))
}
