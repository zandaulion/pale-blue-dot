import SwiftUI

@main
struct PaleBlueDotApp: App {
    var body: some Scene {
        WindowGroup { RootView() }
    }
}

struct RootView: View {
    @State private var model = GlobeModel()
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var layers: SceneLayers {
        var layers = SceneLayers()
        layers.reduceMotion = reduceMotion
        #if DEBUG
        LaunchScene.apply(to: &layers)
        #endif
        return layers
    }

    var body: some View {
        GlobeView(model: model, layers: layers)
            .ignoresSafeArea()
            .background(.black)
            .preferredColorScheme(.dark)
            .onChange(of: phase) { _, phase in
                if phase != .active { model.saveView() }
            }
    }
}
