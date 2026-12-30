#if DEBUG
import Foundation
import GlobeCore

/// Lets the UI tests open a chosen scene, with environment variables such as
/// `sceneTime=1786556751000`, `sceneCamera="-65 20 5.4"`, `sceneFace=moon` `sceneLayers="clouds guides"`
/// and `scenePanel=layers`.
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

    static var isTest: Bool { setting("uiTest") != nil }

    static func apply(to app: AppModel) {
        let names = setting("sceneLayers")?.split(separator: " ") ?? []
        if names.contains("clouds") { app.layers.clouds = .generated }
        if names.contains("guides") { app.layers.latitudeGuides = true }
        if names.contains("plates") { app.layers.plateBoundaries = true }
        app.panel = setting("scenePanel").flatMap(Panel.init)
    }
}
#endif
