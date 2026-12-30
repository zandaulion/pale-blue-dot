import GlobeCore
import Observation
import SwiftUI

enum Panel: String {
    case today, layers, explore, settings, guide, events, event, station, lesson, places, cities, place, zone, time
    case journeys, journey, notebook, saved, eclipses, eclipsePlace

    /// Cards leave more of the globe in view.
    var isCard: Bool { [.event, .station, .lesson, .journey].contains(self) }
}

/// What a touch on the globe, or on the time slider, can teach.
struct Lesson: Equatable {
    enum Kind { case day, night, sky, time }
    let kind: Kind
    let place: LatLon?
    /// The first time, it also goes into the notebook.
    let isNew: Bool

    /// Talia's recording of it.
    var clip: String {
        switch kind {
        case .day: "day"
        case .night: "night"
        case .sky: "sky"
        case .time: "time_traveler"
        }
    }
}

/// The app's state outside the 3D scene.
@MainActor @Observable
final class AppModel {
    @ObservationIgnored let store: UserDefaults
    @ObservationIgnored let globe: GlobeModel
    @ObservationIgnored let sound: Sound
    let earth = EarthStore()
    /// The first launch begins with the welcome screen.
    private(set) var welcoming: Bool

    /// The open panel is the last one; those before it are the way back.
    private(set) var panels: [Panel] = [] { didSet { sound.stop() } } // a voice does not outlast its card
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
    /// Reports kept in the notebook, oldest first.
    private(set) var observations: [EarthEvent]
    var journeys: JourneyProgress { didSet { if journeys != oldValue { save(journeys, "journeys_v1") } } }
    var journeyFeedback: JourneyFeedback?
    /// What the current step shows, whatever is chosen in Layers.
    var journeyPlates: Bool?
    var journeyGuides = false
    /// The question to answer on the globe, see JourneyState.swift.
    var challenge: Challenge?
    var challengeNote: String?
    var score = 0
    /// The eclipse being explored, and the scene to return to, see EclipseTour.swift.
    var tour: EclipseTour?
    @ObservationIgnored var sceneBefore: JourneyProgress.Scene?
    var eclipses = EclipseFilter()

    /// The scene is held at a date someone chose, see TimeTravel.swift.
    var exploring = false
    var playing = false
    /// Today's events and clouds stay hidden at another date, unless they are asked for.
    var observationsInSimulation = false
    /// The clock is not observable, so whatever shows its time reads this too.
    var timeChanges = 0
    var showsTimeSlider = false

    init() {
        let store = Self.makeStore()
        self.store = store
        globe = GlobeModel(store: store)
        sound = Sound(store: store)
        welcoming = !store.bool(forKey: "onboarded")
        layers = LayerSettings(store)
        func saved<T: Decodable>(_ key: String) -> T? { store.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
        book = saved("places_v1") ?? PlaceBook()
        observations = saved("observations_v1") ?? []
        journeys = saved("journeys_v1") ?? JourneyProgress()
        discoveries = Set((store.stringArray(forKey: "discoveries") ?? []).compactMap(Discovery.init))
        restoreTime()
        #if DEBUG
        LaunchScene.apply(to: self)
        #endif
    }

    func finishWelcome(talia: Bool) {
        store.set(true, forKey: "onboarded")
        welcoming = false
        if talia { sound.setTalia(true) }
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
    /// Puts a panel in the current one's place, with the same way back.
    func replace(with panel: Panel) { panels = panels.dropLast() + [panel] }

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
        sound.speak(([event.title] + event.facts(earth.feeds[event.kind]!)).joined(separator: "\n"))
    }

    func show(_ place: Place, fromList: Bool = false) {
        placeId = place.id
        if fromList { push(.place) } else { open(.place) }
    }

    /// Keeps a report, with its facts as they are now.
    func keep(_ event: EarthEvent) {
        observations = observations.filter { $0.id != event.id }.suffix(99) + [event]
        save(observations, "observations_v1")
    }

    func showSaved(_ event: EarthEvent) {
        self.event = event
        push(.saved)
        globe.camera.fly(to: event.place)
    }

    /// The place on the place panel.
    var place: Place? { book.places.first { $0.id == placeId } }

    /// A touch on the widget: its place, or Today.
    func open(_ link: URL) {
        guard !welcoming, link.scheme == "palebluedot" else { return }
        leaveTour()
        if link.host() == "today" { return open(.today) }
        guard let numbers = link.query()?.split(separator: "&").compactMap({ Double($0) }), numbers.count == 2,
              (-90...90).contains(numbers[0]), (-180...180).contains(numbers[1]) else { return }
        close()
        globe.camera.fly(to: LatLon(numbers[0], numbers[1]))
    }

    // MARK: - The globe

    /// Whether the space station is over Earth's day side.
    var stationSunlit: Bool {
        let time = globe.clock.nowMs()
        return (SpaceStation.position(time) * Ephemeris.sunDirection(time)).sum() > 0
    }

    /// The event whose card is open gets a ring on the globe.
    var marked: LatLon? { panel == .event || panel == .saved ? event?.place : nil }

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
        if let journeyPlates { scene.plateBoundaries = journeyPlates }
        if journeyGuides { scene.latitudeGuides = true }
        if tour != nil { scene.iss = false }
        return scene
    }

    /// A tap on the globe, in points of the view it was made in.
    func tapped(_ point: SIMD2<Float>, in scene: SceneView) {
        if panel == .journey { return }
        if tour != nil {
            if let place = scene.pick(point) { moveTourPin(to: place) }
            return
        }
        if challenge != nil { return answerChallenge(scene.pick(point)) }
        if layers.iss, SpaceStation.isHit(point, in: scene, timeMs: globe.clock.nowMs()) {
            open(.station)
            sound.play([stationSunlit ? "iss_day" : "iss_night"])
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
        if tour != nil { return tapped(point, in: scene) }
        if panel == .journey || challenge != nil { return }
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
        show(Lesson(kind: kind, place: place, isNew: isNew))
        return true
    }

    func show(_ lesson: Lesson) {
        self.lesson = lesson
        open(.lesson)
        sound.play(lesson.isNew ? ["added", lesson.clip] : [lesson.clip])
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
