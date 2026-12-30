import XCTest
@testable import GlobeCore

final class GlobePictureTests: XCTestCase {
    /// The western half red, the eastern half green, darker in the south.
    private let day: GlobeMap = {
        let w = 64, h = 32
        return GlobeMap(width: w, height: h, rgba: (0..<w * h).flatMap { i -> [UInt8] in
            let level: UInt8 = i / w < h / 2 ? 255 : 128
            return i % w < w / 2 ? [level, 0, 0, 255] : [0, level, 0, 255]
        })
    }()
    private let night = GlobeMap(width: 2, height: 1, rgba: [0, 0, 0, 255, 0, 0, 0, 255])

    private func pixel(_ x: Int, _ y: Int, above place: LatLon, timeMs: Int64) -> [UInt8] {
        let picture = GlobePicture.render(width: 90, height: 90, above: place, framing: .zero, timeMs: timeMs, day: day, night: night)
        XCTAssertEqual(picture.count, 90 * 90 * 4)
        return Array(picture[(y * 90 + x) * 4..<(y * 90 + x) * 4 + 3])
    }

    func testEastIsRightAndNorthIsUp() {
        let noon: Int64 = 1_782_129_600_000 // 2026-06-22 12:00 UTC, the Sun high above Greenwich
        let place = LatLon(0, 0)
        let west = pixel(35, 35, above: place, timeMs: noon), east = pixel(55, 35, above: place, timeMs: noon)
        XCTAssertGreaterThan(west[0], 120)
        XCTAssertGreaterThan(east[1], 120)
        XCTAssertLessThan(pixel(35, 60, above: place, timeMs: noon)[0], west[0] - 40, "the south is below")
        XCTAssertEqual(pixel(0, 0, above: place, timeMs: noon), [8, 24, 39], "the corner is background")
    }

    func testNightIsDark() {
        let midnight: Int64 = 1_782_172_800_000
        XCTAssertLessThan(pixel(45, 45, above: LatLon(0, 0), timeMs: midnight).max()!, 30)
    }
}
