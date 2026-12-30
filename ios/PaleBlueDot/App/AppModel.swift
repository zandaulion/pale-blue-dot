import GlobeCore
import Observation
import SwiftUI

enum Panel: String {
    case layers, settings, guide, events, event, station

    /// Cards leave more of the globe in view.
    var isCard: Bool { self == .event || self == .station }
}

/// The app's state outside the 3D scene.
@MainActor @Observable
final class AppModel {
    @ObservationIgnored let store: UserDefaults
    @ObservationIgnored let globe: GlobeModel
    let earth = EarthStore()
    var panel: Panel?
    /// The event on the event card.
    private(set) var event: EarthEvent?
    /// Whether that card was opened from the list, and leads back there.
    private(set) var eventFromList = false
    var layers: LayerSettings { didSet { if layers != oldValue { layers.save(store) } } }

    init() {
        store = Self.makeStore()
        globe = GlobeModel(store: store)
        layers = LayerSettings(store)
        #if DEBUG
        LaunchScene.apply(to: self)
        #endif
    }

    /// The events on the globe.
    var visibleEvents: [EarthEvent] {
        EarthEvent.Kind.allCases.filter(layers.events.contains).flatMap { earth.feeds[$0]!.events }
    }

    func show(_ event: EarthEvent, fromList: Bool = false) {
        self.event = event
        eventFromList = fromList
        panel = .event
        if fromList { globe.camera.fly(to: event.place) }
    }

    /// A tap on the globe, in points of the view it was drawn in.
    func tapped(_ point: SIMD2<Float>, in scene: SceneView) {
        if layers.iss, SpaceStation.isHit(point, in: scene, timeMs: globe.clock.nowMs()) {
            panel = .station
        } else if let place = scene.pick(point),
                  let event = EventMarkers.nearest(to: place, in: visibleEvents, cameraDistance: globe.camera.distance) {
            show(event)
        } else {
            return
        }
        UISelectionFeedbackGenerator().selectionChanged()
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
