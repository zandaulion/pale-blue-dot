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
        @Bindable var sound = app.sound
        PanelSwitch(title: L("narration_talia_label"), detail: L("narration_settings_detail"),
                    id: "talia", isOn: Binding { sound.talia } set: { sound.setTalia($0) })
        PanelSwitch(title: L("narration_android_label"), detail: L("narration_android_detail"),
                    id: "device-voice", isOn: $sound.deviceVoice)
        PanelSwitch(title: L("text_ambient_music"), detail: L("text_only_while_the_app_is_open"), id: "music", isOn: $sound.music)
        if sound.music {
            Slider(value: $sound.musicVolume, in: 0...1) { Text(L("text_music_volume")) } minimumValueLabel: {
                Image(systemName: "speaker.fill")
            } maximumValueLabel: {
                Image(systemName: "speaker.wave.3.fill")
            }
            .foregroundStyle(Palette.quiet)
            .accessibilityIdentifier("music-volume")
        }
        PanelSwitch(title: L("companion_reduce_motion"), detail: L("text_stops_idle_spin_and_decorative_marker_movement"),
                    id: "reduce-motion", isOn: $app.layers.reduceMotion)
        PanelAction(title: L("text_scene_guide_and_legend"), icon: "book", id: "guide") { app.push(.guide) }
    }
}

struct GuidePanel: View {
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
        PanelText(L("text_tap_the_globe_to_discover_more"))
        ReadAloud("guide_intro")
        ForEach(Array(entries.enumerated()), id: \.offset) { i, entry in
            VStack(alignment: .leading, spacing: 4) {
                PanelHeading(entry.title)
                PanelText(entry.body)
            }
            .accessibilityElement(children: .combine)
            ReadAloud(String(format: "guide_%02d", i + 1))
        }
        // Names and licences are the same in every language.
        Text(verbatim: "NASA · USGS · GeoNames (CC BY 4.0) · Bird (2003), PB2002 (ODbL 1.0) · Astronomy Engine (MIT)")
            .font(.caption)
            .foregroundStyle(Palette.quiet)
            .fixedSize(horizontal: false, vertical: true)
    }
}
