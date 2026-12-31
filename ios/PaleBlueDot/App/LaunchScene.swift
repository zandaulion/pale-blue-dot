#if DEBUG
import Foundation
import GlobeCore
import SwiftUI

/// Lets the UI tests open a chosen scene, with environment variables such as
/// `sceneTime=1786556751000`, `sceneCamera="-65 20 5.4"`, `sceneFace=moon` `sceneLayers="clouds guides"`
/// `sceneEvents=1`, `sceneLearned=1` (no lesson is new), `sceneWelcome=1`, `sceneWidget=1`,
/// `sceneEclipse="1817201194000 25.69 32.64 sky"` (the eclipse nearest a time, at its greatest, seen from a
/// place in the `sky` or `space` view), `sceneBare=1` (no buttons over the globe) and `scenePanel=layers`.
/// Not in release builds.
@MainActor
enum LaunchScene {
    private static func setting(_ name: String) -> String? { ProcessInfo.processInfo.environment[name] }

    static func apply(to model: GlobeModel) {
        if let time = setting("sceneTime").flatMap(Int64.init) { model.clock.enter(time) }
        if let pose = setting("sceneCamera")?.split(separator: " ").compactMap({ Float($0) }), pose.count == 3 {
            model.camera.restore(azimuth: pose[0], elevation: pose[1], distance: pose[2])
            model.camera.idleSpin = false
        }
        switch setting("sceneFace") {
        case "moon": model.camera.face(Ephemeris.moonDirection(model.clock.nowMs()), aboveGlobe: true)
        case "sun": model.camera.face(Ephemeris.sunDirection(model.clock.nowMs()))
        default: break
        }
    }

    /// The quake is in the middle of the view from "-65 20".
    private static let samples: [EarthEvent] = {
        func event(_ kind: EarthEvent.Kind, _ lat: Double, _ lon: Double, _ title: String, magnitude: Double? = nil) -> EarthEvent {
            let hourAgo = Int64(Date.now.timeIntervalSince1970 * 1000) - 3_700_000
            return EarthEvent(id: title, place: LatLon(lat, lon), title: title, kind: kind, observedAtMs: hourAgo,
                              updatedAtMs: magnitude == nil ? nil : hourAgo, source: magnitude == nil ? "NASA EONET" : "USGS",
                              link: URL(string: "https://earthquake.usgs.gov/"), magnitude: magnitude,
                              depthKm: magnitude.map { _ in 10 }, markerSize: magnitude == nil ? 16 : 28)
        }
        return [event(.earthquake, 20, 25, "M 6.5 - Test quake", magnitude: 6.5), event(.volcano, -2, 29, "Test volcano"),
                event(.wildfire, 41, 0, "Test wildfire"), event(.storm, 5, 60, "Test storm")]
    }()

    static var isTest: Bool { setting("uiTest") != nil }
    static let isBare = setting("sceneBare") != nil

    static func apply(to app: AppModel) {
        let names = setting("sceneLayers")?.split(separator: " ") ?? []
        if names.contains("clouds") { app.layers.clouds = .generated }
        if names.contains("guides") { app.layers.latitudeGuides = true }
        if names.contains("plates") { app.layers.plateBoundaries = true }
        app.earth.online = !isTest
        if isTest, setting("sceneWelcome") == nil { app.finishWelcome(talia: false) }
        if setting("sceneEvents") != nil {
            app.earth.show(samples)
            app.observationsInSimulation = true
        }
        if setting("sceneLearned") != nil { Discovery.allCases.forEach { app.discover($0) } }
        if let words = setting("sceneEclipse")?.split(separator: " "), words.count == 4,
           let time = Int64(words[0]), let lat = Double(words[1]), let lon = Double(words[2]),
           let eclipse = EclipseCatalog.all.min(by: { abs($0.greatestMs - time) < abs($1.greatestMs - time) }) {
            app.explore(eclipse, in: [eclipse], from: [LatLon(lat, lon)], sky: words[3] == "sky")
            app.playTour(false)
            app.seekTour(app.tour?.greatest ?? time)
        }
        if let panel = setting("scenePanel").flatMap(Panel.init) { app.open(panel) }
    }
}

/// The widget in its three sizes on a large iPhone, for a screenshot (`sceneWidget=1`).
struct WidgetPreview: View {
    static let isWanted = ProcessInfo.processInfo.environment["sceneWidget"] != nil

    var body: some View {
        VStack(spacing: 16) {
            widget(.small, 170, 170)
            widget(.medium, 364, 170)
            widget(.large, 364, 382)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.gray)
    }

    private func widget(_ shape: EarthToday.Shape, _ width: CGFloat, _ height: CGFloat) -> some View {
        let place = CityCatalog.all.first { $0.id == "city:bucharest" }, noon = Date(timeIntervalSince1970: 1_782_129_600)
        let picture = EarthToday.picture(CGSize(width: width, height: height), shape, above: place, at: noon)
        let view = EarthTodayView(today: EarthToday(date: noon, place: place, picture: picture), shape: shape)
        return view.padding(16).frame(width: width, height: height).background { view.background }.clipShape(.rect(cornerRadius: 24))
    }
}
#endif
