import XCTest

/// Opens fixed scenes for people to look at, and checks that touch moves the globe.
@MainActor
final class GlobeTests: XCTestCase {
    private var folder: URL {
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        return URL(fileURLWithPath: "/tmp/pale-blue-dot-shots").appendingPathComponent(device)
    }

    override func setUp() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ scene: [String: String], language: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment = scene.merging(["uiTest": "1"]) { $1 }
        if let language { app.launchArguments = ["-AppleLanguages", "(\(language))"] }
        app.launch()
        let globe = app.otherElements["globe"].firstMatch
        XCTAssertTrue(globe.waitForExistence(timeout: 30))
        let loaded = expectation(for: NSPredicate(format: "value != 'loading'"), evaluatedWith: globe)
        wait(for: [loaded], timeout: 60)
        return app
    }

    private func shoot(_ name: String) throws {
        Thread.sleep(forTimeInterval: 1)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appendingPathComponent(name + ".png"))
    }

    /// Azimuth, elevation, distance.
    private func camera(_ app: XCUIApplication) throws -> [Double] {
        let value = try XCTUnwrap(app.otherElements["globe"].firstMatch.value as? String)
        let numbers = value.split(separator: " ").compactMap { Double($0) }
        XCTAssertEqual(numbers.count, 3, value)
        return numbers
    }

    func testScenes() throws {
        // The Android store screenshot's view, at a time with the same evening light.
        _ = launch(["sceneTime": "1782100800000", "sceneCamera": "-65 20 8.5"])
        try shoot("earth")
        XCUIDevice.shared.orientation = .landscapeLeft
        try shoot("earth-landscape")
        XCUIDevice.shared.orientation = .portrait
        _ = launch(["sceneTime": "1766275200000", "sceneCamera": "10 35 5", "sceneLayers": "clouds guides"])
        try shoot("night-clouds-guides")
        // 2026-08-12, total, near its greatest.
        _ = launch(["sceneTime": "1786556751000", "sceneCamera": "-115 55 3"])
        try shoot("solar-eclipse")
        // 2025-09-07, total, then 2025-09-20, a day before new Moon, which shows the outline.
        _ = launch(["sceneTime": "1757268700000", "sceneFace": "moon", "sceneCamera": "0 0 12"])
        Thread.sleep(forTimeInterval: 4)
        try shoot("lunar-eclipse")
        _ = launch(["sceneTime": "1758326400000", "sceneFace": "moon", "sceneCamera": "0 0 12"])
        Thread.sleep(forTimeInterval: 4)
        try shoot("moon")
        _ = launch(["sceneTime": "1782100800000", "sceneFace": "sun", "sceneCamera": "0 0 12"])
        Thread.sleep(forTimeInterval: 4)
        try shoot("sun")
    }

    func testPanels() throws {
        let app = launch(["sceneTime": "1782100800000", "sceneCamera": "-65 20 8.5"])
        app.buttons["layers"].tap()
        let plates = app.switches["layer-plates"].firstMatch
        XCTAssertTrue(plates.waitForExistence(timeout: 10))
        app.segmentedControls["clouds"].buttons.element(boundBy: 1).tap()
        try shoot("panel-layers")
        XCTAssertGreaterThan(app.otherElements["globe"].firstMatch.frame.width, 0, "the globe stays there")
        app.buttons["close-panel"].tap()
        XCTAssertTrue(plates.waitForNonExistence(timeout: 10))
        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["language"].waitForExistence(timeout: 10))
        try shoot("panel-settings")
        app.buttons["guide"].tap()
        XCTAssertTrue(app.buttons["back"].waitForExistence(timeout: 10))
        try shoot("panel-guide")
    }

    func testEvents() throws {
        let app = launch(["sceneTime": "1782100800000", "sceneCamera": "-65 20 5", "sceneEvents": "1"])
        let globe = app.otherElements["globe"].firstMatch
        try shoot("events")
        globe.tap() // the quake is in the middle
        XCTAssertTrue(app.staticTexts["M 6.5 - Test quake"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.links["source"].exists || app.buttons["source"].exists)
        try shoot("event-card")
        app.buttons["close-panel"].tap()
        app.buttons["events"].tap()
        let volcano = app.buttons["event-Test volcano"]
        XCTAssertTrue(volcano.waitForExistence(timeout: 10))
        try shoot("event-list")
        volcano.tap()
        XCTAssertTrue(app.staticTexts["Test volcano"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 3)
        try shoot("event-from-list")
        app.buttons["close-panel"].tap()
        app.buttons["find-moon"].tap()
        Thread.sleep(forTimeInterval: 4)
        XCTAssertEqual(try camera(app)[2], 12, accuracy: 0.5, "the arrow turns the view to the Moon")
        try shoot("find-moon")
        _ = launch(["sceneTime": "1782100800000", "sceneCamera": "-65 20 5", "scenePanel": "station"])
        try shoot("station")
    }

    func testLanguages() throws {
        for (language, layers) in [("ar", "الطبقات"), ("de", "Ebenen"), ("ja", "レイヤー")] {
            let app = launch(["sceneTime": "1782100800000", "sceneCamera": "-65 20 8.5", "sceneLayers": "plates",
                              "scenePanel": "layers"], language: language)
            XCTAssertTrue(app.switches["layer-plates"].firstMatch.waitForExistence(timeout: 10))
            try shoot("language-\(language)")
            XCTAssertTrue(app.staticTexts[layers].exists, "the title is in \(language)")
        }
    }

    func testTouch() throws {
        let app = launch(["sceneCamera": "0 0 8"])
        let globe = app.otherElements["globe"].firstMatch
        let start = try camera(app)
        XCTAssertEqual(start, [0, 0, 8])

        globe.swipeLeft()
        Thread.sleep(forTimeInterval: 1)
        let swiped = try camera(app)
        try shoot("after-swipe")
        XCTAssertGreaterThan(swiped[0], start[0] + 2, "swiping left turns toward the east")
        XCTAssertEqual(swiped[2], 8, accuracy: 0.01)
        let coasting = try camera(app)
        XCTAssertGreaterThan(coasting[0], swiped[0], "it keeps turning after the finger lifts")

        globe.tap()
        Thread.sleep(forTimeInterval: 0.5)
        let stopped = try camera(app)
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(try camera(app), stopped, "a touch stops it")

        globe.pinch(withScale: 2, velocity: 2)
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertLessThan(try camera(app)[2], 6, "pinching out comes closer")
        globe.pinch(withScale: 0.4, velocity: -2)
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertGreaterThan(try camera(app)[2], 6)
    }
}
