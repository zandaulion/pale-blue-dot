import GlobeCore
import Observation
import SwiftUI

enum Panel: String {
    case today, layers, explore, settings, guide, events, event, station, lesson, places, cities, place, zone, time

    /// Cards leave more of the globe in view.
    var isCard: Bool { [.event, .station, .lesson].contains(self) }
}

/// What a touch on the globe can teach, apart from events and the space station.
struct Lesson: Equatable {
    enum Kind { case day, night, sky }
    let kind: Kind
    /// Nil for the sky.
    let place: LatLon?
}

/// The app's state outside the 3D scene.
@MainActor @Observable
final class AppModel {
    @ObservationIgnored let store: UserDefaults
    @ObservationIgnored let globe: GlobeModel
    let earth = EarthStore()

    /// The open panel is the last one; those before it are the way back.
    private(set) var panels: [Panel] = []
    var panel: Panel? { panels.last }
    /// What the event, lesson and place panels are about.
    private(set) var event: EarthEvent?
    private(set) var lesson: Lesson?
    private(set) var placeId: String?

    var layers: LayerSettings { didSet { if layers != oldValue { layers.save(store) } } }
    var book: PlaceBook { didSet { if book != oldValue { save(book, "places_v1") } } }
    /// A place that was just deleted, so that it can come back.
    var removed: (place: Place, wasPrimary: Bool)?
    private(set) var discoveries: Set<Discovery>

    /// The scene is held at a date someone chose, see TimeTravel.swift.
    var exploring = false
    var playing = false
    /// Today's events and clouds stay hidden at another date, unless they are asked for.
    var observationsInSimulation = false
    /// The clock is not observable, so whatever shows its time reads this too.
    var timeChanges = 0
    var showsTimeSlider = false

    init() {
        store = Self.makeStore()
        globe = GlobeModel(store: store)
        layers = LayerSettings(store)
        book = store.data(forKey: "places_v1").flatMap { try? JSONDecoder().decode(PlaceBook.self, from: $0) } ?? PlaceBook()
        discoveries = Set((store.stringArray(forKey: "discoveries") ?? []).compactMap(Discovery.init))
        restoreTime()
        #if DEBUG
        LaunchScene.apply(to: self)
        #endif
    }

    private func save(_ value: some Encodable, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { store.set(data, forKey: key) }
    }

    // MARK: - Panels

    func open(_ panel: Panel) { panels = [panel] }
    /// Opens a panel that leads back to the one it was opened from.
    func push(_ panel: Panel) { panels.append(panel) }
    func back() { _ = panels.popLast() }
    func close() { panels = [] }

    /// From a list, the globe also turns to the event.
    func show(_ event: EarthEvent, fromList: Bool = false) {
        self.event = event
        discover(Discovery(event.kind))
        if fromList {
            push(.event)
            globe.camera.fly(to: event.place)
        } else {
            open(.event)
        }
    }

    func show(_ place: Place, fromList: Bool = false) {
        placeId = place.id
        if fromList { push(.place) } else { open(.place) }
    }

    /// The place on the place panel.
    var place: Place? { book.places.first { $0.id == placeId } }

    // MARK: - The globe

    /// The events on the globe.
    var visibleEvents: [EarthEvent] {
        exploring && !observationsInSimulation ? [] : chosenEvents
    }

    /// The events of the kinds that are switched on in Layers.
    var chosenEvents: [EarthEvent] {
        EarthEvent.Kind.allCases.filter(layers.events.contains).flatMap { earth.feeds[$0]!.events }
    }

    func scene(systemReduceMotion: Bool) -> SceneLayers {
        var scene = layers.scene(systemReduceMotion: systemReduceMotion)
        if exploring, !observationsInSimulation { scene.clouds = .off }
        return scene
    }

    /// A tap on the globe, in points of the view it was made in.
    func tapped(_ point: SIMD2<Float>, in scene: SceneView) {
        if layers.iss, SpaceStation.isHit(point, in: scene, timeMs: globe.clock.nowMs()) {
            open(.station)
        } else if let place = scene.pick(point) {
            if let saved = book.nearest(to: place) {
                show(saved)
            } else if let event = EventMarkers.nearest(to: place, in: visibleEvents, cameraDistance: globe.camera.distance) {
                show(event)
            } else if !teach(place, onlyNew: true) {
                return
            }
        } else if !teach(nil, onlyNew: true) {
            return
        }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// Ordinary taps introduce each lesson once. Holding always brings it back.
    func held(_ point: SIMD2<Float>, in scene: SceneView) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        teach(scene.pick(point), onlyNew: false)
    }

    @discardableResult
    private func teach(_ place: LatLon?, onlyNew: Bool) -> Bool {
        let sun = Ephemeris.sunDirection(globe.clock.nowMs())
        let kind: Lesson.Kind = place.map { place in
            (EclipseGeometry.zenith(place) * SIMD3<Double>(sun)).sum() > 0 ? .day : .night
        } ?? .sky
        let isNew = discover(kind == .day ? .daytime : kind == .night ? .night : .stargazer)
        guard isNew || !onlyNew else { return false }
        lesson = Lesson(kind: kind, place: place)
        open(.lesson)
        return true
    }

    /// Whether this is the first time.
    @discardableResult
    func discover(_ discovery: Discovery) -> Bool {
        guard discoveries.insert(discovery).inserted else { return false }
        store.set(discoveries.map(\.rawValue).sorted(), forKey: "discoveries")
        return true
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

/// What someone has found by exploring. Raw values match the Android app's `Discovery.kt`.
enum Discovery: String, CaseIterable {
    case earthquake, volcano, wildfire, storm, daytime, night, stargazer
    case timeTraveler = "time_traveler"

    init(_ kind: EarthEvent.Kind) {
        self = switch kind {
        case .earthquake: .earthquake
        case .volcano: .volcano
        case .wildfire: .wildfire
        case .storm: .storm
        }
    }
}
