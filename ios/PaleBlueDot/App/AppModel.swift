import Observation
import SwiftUI

enum Panel: String { case layers, settings, guide }

/// The app's state outside the 3D scene.
@MainActor @Observable
final class AppModel {
    @ObservationIgnored let store: UserDefaults
    @ObservationIgnored let globe: GlobeModel
    var panel: Panel?
    var layers: LayerSettings { didSet { if layers != oldValue { layers.save(store) } } }

    init() {
        store = Self.makeStore()
        globe = GlobeModel(store: store)
        layers = LayerSettings(store)
        #if DEBUG
        LaunchScene.apply(to: self)
        #endif
    }

    private static func makeStore() -> UserDefaults {
        #if DEBUG
        // UI tests start from a clean slate and leave none of their choices behind.
        if LaunchScene.isTest, let store = UserDefaults(suiteName: "tests") {
            store.removePersistentDomain(forName: "tests")
            return store
        }
        #endif
        return .standard
    }
}
