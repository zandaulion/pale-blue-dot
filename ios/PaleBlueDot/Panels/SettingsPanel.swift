import SwiftUI

struct SettingsPanel: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL

    var body: some View {
        @Bindable var app = app
        // iOS keeps each app's language in its own Settings.
        PanelAction(title: L("text_language"), icon: "globe", id: "language", detail: AppLanguage.name) {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
        PanelSwitch(title: L("companion_reduce_motion"), detail: L("text_stops_idle_spin_and_decorative_marker_movement"),
                    id: "reduce-motion", isOn: $app.layers.reduceMotion)
        PanelAction(title: L("text_scene_guide_and_legend"), icon: "book", id: "guide") { app.panel = .guide }
    }
}

struct GuidePanel: View {
    @Environment(AppModel.self) private var app

    private var entries: [(title: String, body: String)] {
        [(L("text_sunlight_and_city_lights"), L("text_calculated_sunlight_shows_the_current_day_and_night_sides")),
         (L("companion_clouds"), L("text_generated_clouds_are_illustrative_satellite_mode_derives_opacity")),
         (L("text_earthquakes"), L("text_usgs_reports_magnitude_4_5_earthquakes_from_the_last_seven_days")),
         (L("text_volcanoes_wildfires_and_storms"), L("text_nasa_eonet_open_reports_may_have_older_observation_dates")),
         (L("text_iss"), L("text_illustrated_orbit_not_live_tracking")),
         (L("text_aurora"), L("text_decorative_illustration_not_a_forecast")),
         (L("text_day_night_boundary"), L("text_calculated_terminator_line_2")),
         (L("text_constellations"), L("text_catalog_stars_joined_into_familiar_patterns")),
         (L("text_plate_boundaries"), L("text_a_simplified_offline_pb2002_model_many_earthquakes_occur_near_bou"))]
    }

    var body: some View {
        PanelAction(title: L("companion_settings"), icon: "chevron.backward", id: "back", chevron: false) { app.panel = .settings }
        ForEach(entries, id: \.title) { entry in
            VStack(alignment: .leading, spacing: 4) {
                PanelHeading(entry.title)
                PanelText(entry.body)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
