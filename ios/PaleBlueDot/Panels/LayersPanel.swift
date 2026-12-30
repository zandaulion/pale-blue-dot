import SwiftUI

struct LayersPanel: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        PanelHeading(L("companion_clouds"))
        Picker(L("companion_clouds"), selection: $app.layers.clouds) {
            Text(L("companion_off")).tag(CloudMode.off)
            Text(L("companion_generated")).tag(CloudMode.generated)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("clouds")
        PanelSwitch(title: L("text_constellations"), detail: L("text_catalog_lines_in_the_star_background"),
                    id: "layer-constellations", isOn: $app.layers.constellations)
        PanelSwitch(title: L("text_aurora_illustration"), detail: L("text_decorative_glow_not_a_forecast"),
                    id: "layer-aurora", isOn: $app.layers.aurora)
        PanelSwitch(title: L("text_day_night_boundary"), detail: L("text_calculated_terminator_line"),
                    id: "layer-terminator", isOn: $app.layers.terminator)
        PanelSwitch(title: L("layer_latitude_guides"), detail: L("layer_latitude_guides_detail"),
                    id: "layer-guides", isOn: $app.layers.latitudeGuides)
        PanelSwitch(title: L("text_plate_boundaries"), detail: L("text_offline_pb2002_model_gold_lines"),
                    id: "layer-plates", isOn: $app.layers.plateBoundaries)
        PanelText(L("text_plate_boundaries_gold_lines_mark_modelled_plate_edges_earthquakes"))
    }
}
