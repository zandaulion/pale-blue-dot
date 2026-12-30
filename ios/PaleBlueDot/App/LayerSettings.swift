import Foundation
import GlobeCore

/// What the person chose to see. Keys and defaults match the Android app's `LayerSettings.kt`.
struct LayerSettings: Equatable {
    var clouds: CloudMode
    /// The kinds of events on the globe.
    var events: Set<EarthEvent.Kind>
    var constellations: Bool
    var iss: Bool
    var aurora: Bool
    var terminator: Bool
    var latitudeGuides: Bool
    var plateBoundaries: Bool
    var reduceMotion: Bool

    init(_ store: UserDefaults) {
        func on(_ key: String, _ standard: Bool) -> Bool { store.object(forKey: key) as? Bool ?? standard }
        clouds = store.string(forKey: "cloud_mode").flatMap(CloudMode.init) ?? .off
        events = Set(EarthEvent.Kind.allCases.filter { on("layer_\($0.rawValue)", true) })
        iss = on("layer_iss", true)
        constellations = on("layer_constellations", true)
        aurora = on("layer_aurora", true)
        terminator = on("layer_terminator", true)
        latitudeGuides = on("layer_latitude_guides", false)
        plateBoundaries = on("layer_plate_boundaries", false)
        reduceMotion = on("reduce_motion", false)
    }

    func save(_ store: UserDefaults) {
        store.set(clouds.rawValue, forKey: "cloud_mode")
        for kind in EarthEvent.Kind.allCases { store.set(events.contains(kind), forKey: "layer_\(kind.rawValue)") }
        store.set(iss, forKey: "layer_iss")
        store.set(constellations, forKey: "layer_constellations")
        store.set(aurora, forKey: "layer_aurora")
        store.set(terminator, forKey: "layer_terminator")
        store.set(latitudeGuides, forKey: "layer_latitude_guides")
        store.set(plateBoundaries, forKey: "layer_plate_boundaries")
        store.set(reduceMotion, forKey: "reduce_motion")
    }

    /// `systemReduceMotion` is the person's choice for the whole device; either one is enough.
    func scene(systemReduceMotion: Bool) -> SceneLayers {
        SceneLayers(clouds: clouds, constellations: constellations, terminator: terminator, aurora: aurora,
                    latitudeGuides: latitudeGuides, plateBoundaries: plateBoundaries, iss: iss,
                    reduceMotion: reduceMotion || systemReduceMotion)
    }
}
