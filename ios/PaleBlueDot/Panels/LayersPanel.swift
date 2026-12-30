import GlobeCore
import SwiftUI

struct LayersPanel: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        PanelHeading(L("companion_clouds"))
        Picker(L("companion_clouds"), selection: $app.layers.clouds) {
            Text(L("companion_off")).tag(CloudMode.off)
            Text(L("companion_generated")).tag(CloudMode.generated)
            Text(L("companion_satellite")).tag(CloudMode.live)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("clouds")
        PanelText(cloudStatus)
        ForEach(EarthEvent.Kind.allCases, id: \.self) { kind in
            PanelSwitch(title: kind.label,
                        detail: kind == .earthquake ? L("text_reported_by_usgs") : L("text_reported_by_nasa_eonet"),
                        id: "layer-\(kind.rawValue)", dot: kind.color, isOn: shows(kind))
        }
        PanelSwitch(title: L("text_constellations"), detail: L("text_catalog_lines_in_the_star_background"),
                    id: "layer-constellations", isOn: $app.layers.constellations)
        PanelSwitch(title: L("text_iss_illustration"), detail: L("text_approximate_orbit_not_live_tracking"),
                    id: "layer-iss", isOn: $app.layers.iss)
        PanelSwitch(title: L("text_aurora_illustration"), detail: L("text_decorative_glow_not_a_forecast"),
                    id: "layer-aurora", isOn: $app.layers.aurora)
        PanelSwitch(title: L("text_day_night_boundary"), detail: L("text_calculated_terminator_line"),
                    id: "layer-terminator", isOn: $app.layers.terminator)
        PanelSwitch(title: L("layer_latitude_guides"), detail: L("layer_latitude_guides_detail"),
                    id: "layer-guides", isOn: $app.layers.latitudeGuides)
        PanelSwitch(title: L("text_plate_boundaries"), detail: L("text_offline_pb2002_model_gold_lines"),
                    id: "layer-plates", isOn: $app.layers.plateBoundaries)
        PanelText(L("text_plate_boundaries_gold_lines_mark_modelled_plate_edges_earthquakes"))
        ReadAloud("plate_boundaries")
    }

    private func shows(_ kind: EarthEvent.Kind) -> Binding<Bool> {
        Binding { app.layers.events.contains(kind) } set: { on in
            if on { app.layers.events.insert(kind) } else { app.layers.events.remove(kind) }
        }
    }

    private var cloudStatus: String {
        let earth = app.earth
        guard app.layers.clouds == .live else { return L("text_satellite_imagery_may_be_unavailable_offline_generated_clouds_sti") }
        if let clouds = earth.clouds {
            return L("text_satellite_imagery_1_s", clouds.date) + (earth.cloudState == .stale ? L("text_saved_copy") : "")
        }
        return earth.cloudState == .unavailable ? L("text_satellite_imagery_unavailable_or_still_loading") : L("text_checking")
    }
}
