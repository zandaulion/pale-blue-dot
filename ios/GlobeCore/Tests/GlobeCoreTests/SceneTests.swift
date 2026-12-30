import Foundation
@testable import GlobeCore
import XCTest

final class SceneTests: XCTestCase {
    private let places = [LatLon(44.43, 26.10), LatLon(-33.87, 151.21), LatLon(40.71, -74.01), LatLon(0, 179.9), LatLon(-80, -100)]
    private let framings: [SIMD2<Float>] = [.zero, SIMD2(0.3, -0.2)]

    private func camera() -> OrbitCamera { OrbitCamera(timeZone: TimeZone(secondsFromGMT: 0)!) }

    /// Runs the camera for a number of seconds at a frame rate, from `start`.
    @discardableResult
    private func run(_ camera: OrbitCamera, seconds: Double, rate: Double = 60, from start: Double = 0) -> Double {
        let frames = Int(seconds * rate)
        for i in 0...frames { camera.update(at: start + Double(i) / rate) }
        return start + seconds
    }

    func testStartsAboveTheTimeZone() {
        for hours in [-5, 0, 2, 9] {
            let camera = OrbitCamera(timeZone: TimeZone(secondsFromGMT: hours * 3600)!)
            let center = camera.scene(width: 400, height: 800).pick(SIMD2(200, 400))!
            XCTAssertEqual(center.lon, Double(hours) * 15, accuracy: 0.01)
            XCTAssertEqual(center.lat, 20, accuracy: 0.01)
        }
    }

    func testFlyingCentresAPlace() {
        for place in places {
            let camera = camera()
            camera.fly(to: place)
            run(camera, seconds: 5)
            XCTAssertEqual(camera.distance, 2.8)
            let center = camera.scene(width: 1000, height: 700).pick(SIMD2(500, 350))!
            XCTAssertEqual(center.lat, place.lat, accuracy: 0.01)
            XCTAssertEqual((center.lon - place.lon).remainder(dividingBy: 360), 0, accuracy: 0.02)
        }
    }

    func testPickingUndoesDrawing() {
        for place in places {
            for framing in framings {
                let camera = camera()
                camera.fly(to: LatLon(place.lat * 0.7, place.lon + 20))
                run(camera, seconds: 5)
                let scene = camera.scene(width: 834, height: 1194, framing: framing)
                let screen = scene.project(SIMD3<Float>(EclipseGeometry.zenith(place) * 1.006))!
                let picked = scene.pick(screen)!
                XCTAssertEqual(picked.lat, place.lat, accuracy: 0.05)
                XCTAssertEqual((picked.lon - place.lon).remainder(dividingBy: 360), 0, accuracy: 0.3)
            }
        }
        XCTAssertNil(camera().scene(width: 400, height: 800).pick(SIMD2(5, 5)), "the sky")
    }

    func testEastIsRightAndNorthIsUp() {
        let camera = camera()
        camera.fly(to: LatLon(0, 0))
        run(camera, seconds: 5)
        let scene = camera.scene(width: 800, height: 600)
        let east = scene.project(SIMD3<Float>(EclipseGeometry.zenith(LatLon(0, 10))))!
        let north = scene.project(SIMD3<Float>(EclipseGeometry.zenith(LatLon(10, 0))))!
        XCTAssertGreaterThan(east.x, 401)
        XCTAssertEqual(east.y, 300, accuracy: 0.5)
        XCTAssertLessThan(north.y, 299)
        XCTAssertEqual(north.x, 400, accuracy: 0.5)
    }

    func testDepthRange() {
        let scene = camera().scene(width: 400, height: 800)
        func depth(_ distance: Float) -> Float {
            let p = scene.viewProjection * SIMD4(scene.eye + scene.forward * distance, w: 1)
            return p.z / p.w
        }
        XCTAssertEqual(depth(0.1), 0, accuracy: 1e-3)
        XCTAssertEqual(depth(1000), 1, accuracy: 1e-3)
        XCTAssertLessThan(depth(7), depth(30))
    }

    func testDragCoastsTheSameAtAnyFrameRate() {
        func coast(_ rate: Double) -> OrbitCamera {
            let camera = camera()
            camera.startDrag()
            camera.drag(by: SIMD2(-50, 30))
            camera.endDrag(velocity: SIMD2(-600, 200))
            run(camera, seconds: 3, rate: rate)
            return camera
        }
        let slow = coast(60), fast = coast(120)
        XCTAssertGreaterThan(slow.azimuth, -80, "dragging left shows what lies east")
        XCTAssertGreaterThan(slow.elevation, 20)
        XCTAssertEqual(slow.azimuth, fast.azimuth, accuracy: 0.5)
        XCTAssertEqual(slow.elevation, fast.elevation, accuracy: 0.1)
    }

    func testLimitsAndHolding() {
        let camera = camera()
        camera.zoom(by: 0.001)
        XCTAssertEqual(camera.distance, 1.15)
        camera.zoom(by: 1000)
        XCTAssertEqual(camera.distance, 20)
        camera.startDrag()
        for _ in 0..<100 { camera.drag(by: SIMD2(0, 500)) }
        XCTAssertEqual(camera.elevation, 89)
        let held = camera.azimuth
        run(camera, seconds: 20)
        XCTAssertEqual(camera.azimuth, held, "a finger on the globe holds it")
    }

    func testIdleSpin() {
        let camera = camera()
        var now = run(camera, seconds: 11)
        XCTAssertEqual(camera.azimuth, -90)
        now = run(camera, seconds: 6, from: now)
        XCTAssertGreaterThan(camera.azimuth, -89)
        camera.reduceMotion = true
        let still = camera.azimuth
        run(camera, seconds: 20, from: now)
        XCTAssertEqual(camera.azimuth, still)
    }

    func testFacingTheMoonAndSun() {
        for direction in [SIMD3<Float>(1, 0, 0), SIMD3(0.5, 0.4, -0.7), SIMD3(-0.3, -0.45, 0.8)] {
            for above in [true, false] {
                let camera = camera()
                camera.face(direction, aboveGlobe: above)
                run(camera, seconds: 6)
                let scene = camera.scene(width: 1000, height: 1000)
                let body = scene.project(unit(direction) * (above ? MoonScene.distance : SunScene.distance))!
                XCTAssertTrue((0...1000).contains(body.x) && (0...1000).contains(body.y))
                XCTAssertNil(scene.pick(body), "not hidden by Earth")
                if above { XCTAssertLessThan(body.y, 450) }
            }
        }
    }

    func testLockedViewCentresItsTarget() {
        let camera = camera()
        camera.restore(azimuth: 0, elevation: 0, distance: 4)
        camera.lock = .init(target: SIMD3(3, 1, -2), forward: SIMD3(1, 0.2, 0.3))
        let scene = camera.scene(width: 600, height: 400)
        let p = scene.project(SIMD3(3, 1, -2))!
        XCTAssertEqual(p.x, 300, accuracy: 0.1)
        XCTAssertEqual(p.y, 200, accuracy: 0.1)
        XCTAssertEqual(dot(scene.forward, unit(SIMD3(1, 0.2, 0.3))), 1, accuracy: 1e-4)
    }

    func testMeshFacesOutward() {
        let mesh = SphereMesh(latSegments: 8, lonSegments: 16)
        func vertex(_ i: UInt32) -> SIMD3<Float> {
            let o = Int(i) * SphereMesh.floatsPerVertex
            return SIMD3(mesh.vertices[o], mesh.vertices[o + 1], mesh.vertices[o + 2])
        }
        for t in stride(from: 0, to: mesh.indices.count, by: 3) {
            let a = vertex(mesh.indices[t]), b = vertex(mesh.indices[t + 1]), c = vertex(mesh.indices[t + 2])
            XCTAssertGreaterThanOrEqual(dot(cross(b - a, c - a), a + b + c), -1e-6)
        }
    }

    func testMoonShowsItsNearSide() {
        let direction = Ephemeris.moonDirection(1_786_556_751_000)
        let model = MoonScene.modelMatrix(direction)
        let near = model * SIMD4(-1, 0, 0, 1)
        XCTAssertEqual(length(SIMD3(near.x, near.y, near.z)), MoonScene.distance - MoonScene.radius, accuracy: 1e-4)
        XCTAssertGreaterThan((model * SIMD4(0, 1, 0, 0)).y, 0, "north is up")
        XCTAssertEqual(MoonScene.outlineStrength(illumination: 0.02), 1)
        XCTAssertEqual(MoonScene.outlineStrength(illumination: 0.12), 0)
    }

    func testCloudsAndLines() {
        let clouds = GeneratedClouds.texels()
        XCTAssertEqual(clouds.count, 512 * 256)
        XCTAssertGreaterThan(clouds.max()!, 100)
        // The seam at the date line is no rougher than the rest.
        let seam = (0..<256).map { abs(Int(clouds[$0 * 512]) - Int(clouds[$0 * 512 + 511])) }.max()!
        XCTAssertLessThan(seam, 40)
        XCTAssertEqual(Constellation.all.count, 15)
        XCTAssertEqual(Constellation.starPositions().count, Constellation.all.map(\.stars.count).reduce(0, +) * 3)
        XCTAssertEqual(Constellation.linePositions().count % 6, 0)
        XCTAssertEqual(LatitudeGuides.lines().count, 5 * 360 * 6)
    }

    func testPlateBoundariesFollowTheGlobe() throws {
        let lines = try PlateBoundaries.lines(json: asset("plate_boundaries_v1.json"))
        XCTAssertEqual(lines.count, 21726, "counted from the file by a separate script")
        for i in stride(from: 0, to: lines.count, by: 6) {
            let a = SIMD3(lines[i], lines[i + 1], lines[i + 2]), b = SIMD3(lines[i + 3], lines[i + 4], lines[i + 5])
            XCTAssertEqual(length(a), 1.012, accuracy: 1e-4)
            XCTAssertLessThan(length(a - b), 0.0182, "no step is longer than a degree")
        }
    }
}

final class EclipsePathTests: XCTestCase {
    func testPathLinesLieOnTheGlobe() throws {
        let contacts = EclipseGeometry.solarContacts(near: 1_817_201_194_000)
        let lines = EclipseGeometry.centralPath(try XCTUnwrap(contacts.time(.u1)), try XCTUnwrap(contacts.time(.u4))).lines
        XCTAssertGreaterThan(lines.center.count, 6 * 100)
        XCTAssertEqual(lines.limits.count, 2 * lines.center.count)
        for i in stride(from: 0, to: lines.center.count, by: 3) {
            let p = lines.center[i..<i + 3]
            XCTAssertEqual(p.map { $0 * $0 }.reduce(0, +).squareRoot(), 1.006, accuracy: 0.001)
        }
        XCTAssertEqual(Array(lines.center[3..<6]), Array(lines.center[6..<9]), "the pieces join")
    }

    func testTheMoonStaysInTheMiddle() throws {
        let camera = OrbitCamera(timeZone: .gmt), time: Int64 = 1_817_201_194_000
        camera.lock = MoonScene.lock(time)
        camera.restore(azimuth: 0, elevation: 0, distance: 8)
        let at = try XCTUnwrap(camera.scene(width: 400, height: 800).project(Ephemeris.moonDirection(time) * MoonScene.distance))
        XCTAssertEqual(at.x, 200, accuracy: 0.5)
        XCTAssertEqual(at.y, 400, accuracy: 0.5)
    }
}
