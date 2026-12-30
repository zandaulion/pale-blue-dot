import GlobeCore
import SwiftUI

/// The day's briefing. It always uses the real time, whatever the scene shows.
struct TodayPanel: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let now = Int64(Date.now.timeIntervalSince1970 * 1000)
        let moon = MoonPhase(nowMs: now)
        PanelText(L("text_planetary_briefing_real_time"))
        Text(L("text_1_s_2_s_3_s_estimated_illumination", moon.emoji, L(moon.name.rawValue), moon.illuminationPercent)).font(.headline)
        if let place = app.book.primary {
            VStack(alignment: .leading, spacing: 4) {
                PanelHeading(place.name)
                PanelText(place.daylight(at: .now))
            }
            .accessibilityElement(children: .combine)
            PanelAction(title: L("text_fly_to_1_s", place.name), icon: "location", id: "fly-home", chevron: false) {
                app.globe.camera.fly(to: place.at)
            }
        } else {
            PanelAction(title: L("text_choose_a_primary_place"), icon: "mappin.and.ellipse", id: "choose-place") { app.push(.places) }
        }
        let prompt = Today.promptIndex(nowMs: now, count: Self.prompts.count), fact = Today.factIndex(nowMs: now, count: Self.facts.count)
        PanelText(Self.prompts[prompt])
        PanelHeading(L("text_did_you_know"))
        PanelText(Self.facts[fact])
        ReadAloud("today_prompt_\(prompt + 1)", String(format: "daily_fact_%02d", fact + 1))

        let feeds = app.earth.feeds, event = Today.event(feeds.values.flatMap(\.events), nowMs: now)
        PanelHeading(L("text_one_observation_1_s", message(event, feeds)))
        if let event {
            PanelAction(title: "\(event.kind.label) · \(event.title)", id: "event-of-the-day",
                        detail: "\(event.age) · \(event.source)") { app.show(event, fromList: true) }
        }
        PanelAction(title: L("companion_refresh"), icon: "arrow.clockwise", id: "refresh", chevron: false) {
            app.earth.refresh(clouds: app.layers.clouds == .live, force: true)
        }
    }

    private func message(_ event: EarthEvent?, _ feeds: [EarthEvent.Kind: EarthStore.Feed]) -> String {
        if let event {
            return feeds[event.kind]!.state == .ready ? L("text_recent_reported_observation")
                : L("text_saved_observation_feed_update_unavailable")
        }
        return feeds.values.allSatisfy { [.notLoaded, .loading].contains($0.state) } ? L("text_observations_are_loading")
            : L("text_no_recent_observations_available_the_moon_and_daylight_are_still")
    }

    private static let prompts = [
        L("text_watch_where_sunrise_reaches_next"), L("text_compare_daylight_in_the_north_and_south"),
        L("text_trace_a_curve_of_earth_s_plate_boundaries"),
    ]

    /// In the Android app's order, so both show the same one each day and the
    /// recordings match.
    private static let facts = [
        L("text_the_sun_is_so_huge_that_about_1_3_million_earths_could_fit_inside"),
        L("text_a_day_on_venus_is_longer_than_a_whole_year_on_venus"),
        L("text_footprints_on_the_moon_can_last_millions_of_years_because_there_s"),
        L("text_jupiter_is_so_big_that_all_the_other_planets_could_fit_inside_it"),
        L("text_sunlight_takes_about_8_minutes_to_travel_all_the_way_to_earth"),
        L("text_space_is_completely_silent_because_there_s_no_air_to_carry_sound"),
        L("text_earth_takes_365_and_a_quarter_days_to_orbit_the_sun_that_s_why_we"),
        L("text_the_tallest_volcano_we_know_of_olympus_mons_on_mars_is_about_thre"),
        L("text_earth_is_the_only_planet_not_named_after_a_greek_or_roman_god"),
        L("text_there_are_more_stars_in_the_universe_than_grains_of_sand_on_all_o"),
        L("text_the_moon_drifts_about_3_8_cm_farther_from_earth_every_year"),
        L("text_saturn_is_so_light_for_its_size_that_it_would_float_in_a_giant_ba"),
        L("text_lightning_strikes_somewhere_on_earth_about_100_times_every_second"),
        L("text_the_space_station_zooms_around_the_whole_earth_about_once_every_9"),
        L("text_auroras_glow_near_the_poles_when_tiny_particles_from_the_sun_cras"),
        L("text_about_70_of_earth_s_surface_is_covered_by_ocean"),
        L("text_venus_is_the_hottest_planet_even_though_mercury_is_closer_to_the"),
        L("text_the_great_red_spot_on_jupiter_is_a_storm_bigger_than_the_whole_ea"),
        L("text_earthquakes_happen_when_giant_pieces_of_earth_s_crust_slip_past_e"),
        L("text_the_sun_is_actually_white_our_air_is_what_makes_it_look_yellow"),
        L("text_comets_are_giant_balls_of_ice_and_dust_that_grow_glowing_tails_ne"),
        L("text_if_you_could_drive_a_car_straight_up_you_d_reach_space_in_about_a"),
        L("text_the_moon_has_no_air_so_its_sky_is_always_black_even_in_the_daytim"),
        L("text_earth_spins_at_about_1_600_km_h_at_the_equator_but_we_don_t_feel"),
    ]
}
