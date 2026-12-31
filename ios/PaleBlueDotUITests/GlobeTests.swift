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

    /// Opens Explore and one of its rows. A tap on a panel that is still sliding in would miss.
    private func explore(_ app: XCUIApplication, _ row: String) {
        app.buttons["explore"].tap()
        XCTAssertTrue(app.buttons[row].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1)
        app.buttons[row].tap()
        Thread.sleep(forTimeInterval: 1)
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
        explore(app, "see-all")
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

    func testTodayAndPlaces() throws {
        let app = launch(["sceneCamera": "-65 20 5", "sceneEvents": "1"])
        app.buttons["today"].tap()
        XCTAssertTrue(app.buttons["choose-place"].waitForExistence(timeout: 10))
        try shoot("today")
        app.buttons["choose-place"].tap()
        app.buttons["find-city"].tap()
        let search = app.textFields["city-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("sao pa")
        try shoot("city-search")
        app.buttons["city:sao-paulo"].tap()
        XCTAssertTrue(app.buttons["set-zone"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 3)
        try shoot("place")
        app.buttons["set-zone"].tap()
        XCTAssertTrue(app.textFields["zone-search"].waitForExistence(timeout: 10))
        try shoot("time-zones")
        app.buttons["back"].tap()
        app.buttons["back"].tap()
        XCTAssertTrue(app.buttons["place-city:sao-paulo"].waitForExistence(timeout: 10))
        app.buttons["close-panel"].tap()

        // Holding a point always explains it, and it can be kept.
        app.otherElements["globe"].firstMatch.press(forDuration: 1)
        XCTAssertTrue(app.buttons["save-place"].waitForExistence(timeout: 10))
        try shoot("lesson")
        app.buttons["save-place"].tap()
        let name = app.alerts.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Test point")
        app.alerts.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Test point"].waitForExistence(timeout: 10))
        app.buttons["close-panel"].tap()
        app.buttons["today"].tap()
        XCTAssertTrue(app.buttons["fly-home"].waitForExistence(timeout: 10), "the first place is the primary one")
        try shoot("today-place")
    }

    func testWelcomeAndSound() throws {
        let app = launch(["sceneCamera": "-65 20 8.5", "sceneWelcome": "1"])
        let talia = app.buttons["welcome-talia"]
        XCTAssertTrue(talia.waitForExistence(timeout: 10))
        try shoot("welcome")
        talia.tap()
        XCTAssertTrue(talia.waitForNonExistence(timeout: 10))
        app.buttons["settings"].tap()
        let voice = app.switches["talia"].firstMatch
        XCTAssertTrue(voice.waitForExistence(timeout: 10))
        XCTAssertEqual(voice.value as? String, "1")
        app.switches["music"].switches.firstMatch.tap()
        XCTAssertTrue(app.sliders["music-volume"].waitForExistence(timeout: 10))
        try shoot("panel-sound")
        app.buttons["close-panel"].tap()
        app.buttons["today"].tap()
        // A missing recording stops a debug build.
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'read-today_prompt'")).firstMatch.tap()
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(app.buttons["close-panel"].exists)
    }

    func testTime() throws {
        let app = launch(["sceneCamera": "-65 20 8.5", "sceneLearned": "1"])
        app.buttons["time"].tap()
        let slider = app.sliders["time-slider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 10))
        try shoot("time-slider")
        let now = app.buttons["time"].label
        slider.adjust(toNormalizedSliderPosition: 0.8)
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(app.buttons["time"].label, now, "it springs back to now")

        app.buttons["explore"].tap()
        XCTAssertTrue(app.buttons["explore-time"].waitForExistence(timeout: 10))
        try shoot("explore")
        app.buttons["explore-time"].tap()
        app.buttons["begin-time"].tap()
        XCTAssertTrue(app.buttons["day"].waitForExistence(timeout: 10))
        let held = app.buttons["time"].label
        app.buttons["day"].tap()
        try shoot("explore-time")
        XCTAssertNotEqual(app.buttons["time"].label, held)
        app.buttons["leave-time"].tap()
        XCTAssertTrue(app.buttons["begin-time"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["time"].label, now)
    }

    func testJourneyAndNotebook() throws {
        let app = launch(["sceneCamera": "-65 20 5"])
        explore(app, "journeys")
        app.buttons["journey-understand_seasons"].tap()
        let go = app.buttons["journey-continue"]
        XCTAssertTrue(go.waitForExistence(timeout: 10))
        go.tap() // to London in June
        Thread.sleep(forTimeInterval: 3)
        try shoot("journey")
        go.tap()
        go.tap()
        app.buttons["option-0"].tap()
        try shoot("journey-answer")
        go.tap() // December
        go.tap()
        go.tap() // finish
        try shoot("journey-finished")
        go.tap()
        XCTAssertTrue(app.buttons["journey-ring_of_fire"].waitForExistence(timeout: 10), "back to the list")
        XCTAssertEqual(try camera(app)[2], 5, accuracy: 0.05, "the view from before comes back")
        app.buttons["close-panel"].tap()
        explore(app, "notebook")
        XCTAssertTrue(app.staticTexts["Understand the seasons"].waitForExistence(timeout: 10)
            || app.images["Understand the seasons"].exists)
        try shoot("notebook")
    }

    func testChallenge() throws {
        let app = launch(["sceneTime": "1782100800000", "sceneCamera": "-65 20 5", "sceneLearned": "1"])
        explore(app, "start-challenge")
        let banner = app.buttons["challenge"]
        XCTAssertTrue(banner.waitForExistence(timeout: 10))
        // Only day and night can be asked without events: the middle answers one, so two touches at most.
        let before = banner.label
        app.otherElements["globe"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        try shoot("challenge")
        XCTAssertNotEqual(banner.label, before, "it answers")
        banner.tap()
        Thread.sleep(forTimeInterval: 8)
        XCTAssertFalse(banner.exists, "the result leaves by itself")
    }

    func testEclipse() throws {
        let app = launch(["sceneCamera": "-65 20 5", "sceneLearned": "1"])
        let now = app.buttons["time"].label
        explore(app, "eclipses")
        XCTAssertTrue(app.buttons["eclipse-next"].waitForExistence(timeout: 10))
        try shoot("eclipse-list")
        app.buttons["eclipse-place"].tap()
        let search = app.textFields["eclipse-place-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("spain")
        app.buttons["country:Spain"].tap()
        // 2027-08-02, total in the south of Spain.
        let eclipse = app.buttons["eclipse-1817201194000"]
        for _ in 0..<6 where !eclipse.exists { app.scrollViews["panel-eclipses"].swipeUp() }
        XCTAssertTrue(eclipse.waitForExistence(timeout: 30))
        eclipse.tap()
        XCTAssertTrue(app.buttons["play-eclipse"].waitForExistence(timeout: 10))
        app.buttons["to-greatest"].tap()
        Thread.sleep(forTimeInterval: 4)
        try shoot("eclipse-solar")
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 2)
        try shoot("eclipse-solar-landscape")
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 1)
        app.buttons["sky"].tap()
        let phase = app.staticTexts["eclipse-phase"], held = phase.label
        app.buttons["play-eclipse"].tap()
        Thread.sleep(forTimeInterval: 2)
        app.buttons["play-eclipse"].tap()
        XCTAssertNotEqual(phase.label, held, "time moves")
        try shoot("eclipse-solar-space")
        app.buttons["leave-eclipse"].tap()
        XCTAssertTrue(app.buttons["today"].waitForExistence(timeout: 10))
        XCTAssertEqual(try camera(app)[2], 5, accuracy: 0.05, "the view from before comes back")
        XCTAssertEqual(app.buttons["time"].label, now)

        explore(app, "eclipses")
        app.segmentedControls["eclipse-kind"].buttons.element(boundBy: 2).tap()
        app.buttons["eclipse-next"].tap()
        XCTAssertTrue(app.buttons["to-greatest"].waitForExistence(timeout: 10))
        app.buttons["to-greatest"].tap()
        Thread.sleep(forTimeInterval: 2)
        try shoot("eclipse-lunar-space")
        app.buttons["sky"].tap()
        Thread.sleep(forTimeInterval: 2)
        try shoot("eclipse-lunar-sky")
    }

    /// The App Store's pictures, see ios/store/README.md. The iPad's are wide.
    func testStorePictures() throws {
        func picture(_ name: String, _ scene: [String: String], _ prepare: (XCUIApplication) -> Void = { _ in }) throws {
            let app = launch(scene.merging(["sceneLearned": "1"]) { $1 })
            if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
            Thread.sleep(forTimeInterval: 2)
            prepare(app)
            Thread.sleep(forTimeInterval: 4)
            try shoot("store-" + name)
        }
        // Luxor on 2027-08-02, under six minutes of totality.
        try picture("01-eclipse-sky", ["sceneEclipse": "1817201194000 25.69 32.64 sky"])
        try picture("02-earth", ["sceneTime": "1782100800000", "sceneCamera": "-65 20 7"])
        try picture("03-eclipse-path", ["sceneEclipse": "1817201194000 25.69 32.64 space"])
        try picture("04-events", ["sceneTime": "1782100800000", "sceneCamera": "-65 20 6", "sceneEvents": "1",
                                  "sceneLayers": "plates", "scenePanel": "layers"])
        try picture("05-journey", ["sceneCamera": "-65 20 5"]) { app in
            explore(app, "journeys")
            app.buttons["journey-understand_seasons"].tap()
            let go = app.buttons["journey-continue"]
            XCTAssertTrue(go.waitForExistence(timeout: 10))
            go.tap() // to London in June
        }
        // 2028-12-31, total.
        try picture("06-red-moon", ["sceneEclipse": "1861894320000 20 100 space"])
        try picture("07-night", ["sceneTime": "1766260800000", "sceneCamera": "-100 35 5", "sceneLayers": "clouds"])
    }

    func testWidget() throws {
        _ = launch(["sceneWidget": "1"])
        Thread.sleep(forTimeInterval: 2)
        try shoot("widget")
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
        let app = launch(["sceneCamera": "0 0 8", "sceneLearned": "1"])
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
    }

    /// Pinching in starts with the fingers far apart, where the buttons are: without them here.
    func testPinchIn() throws {
        let app = launch(["sceneCamera": "0 0 5", "sceneLearned": "1", "sceneBare": "1"])
        XCTAssertEqual(try camera(app)[2], 5)
        app.otherElements["globe"].firstMatch.pinch(withScale: 0.6, velocity: -2)
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertGreaterThan(try camera(app)[2], 6, "pinching in goes farther away")
    }
}
