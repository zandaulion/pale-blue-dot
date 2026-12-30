import Foundation

/// Yesterday's picture of the whole Earth from NASA Worldview, and the clouds in it.
/// Port of `earth/CloudMapProvider.kt`.
public enum SatelliteClouds {
    public static let maxBytes = 12 * 1024 * 1024
    public static let width = 2048, height = 1024

    /// The same camera flies on three satellites, and any of them can fail for weeks. Best first.
    private static let satellites = ["NOAA20", "NOAA21", "SNPP"]

    /// Yesterday's date in UTC, as 2026-12-29. Today's picture may not be complete yet.
    public static func date(nowMs: Int64) -> String {
        let yesterday = Date(timeIntervalSince1970: Double(nowMs) / 1000 - 86_400)
        return String(ISO8601DateFormatter().string(from: yesterday).prefix(10))
    }

    /// Where to ask, in order, until a picture is not blank.
    public static func urls(date: String) -> [URL] {
        satellites.map {
            URL(string: "https://wvs.earthdata.nasa.gov/api/v1/snapshot?REQUEST=GetSnapshot"
                + "&LAYERS=VIIRS_\($0)_CorrectedReflectance_TrueColor&CRS=EPSG:4326&BBOX=-90,-180,90,180"
                + "&WIDTH=\(width)&HEIGHT=\(height)&FORMAT=image/jpeg&TIME=\(date)")!
        }
    }

    /// A satellite without data still answers, with a black picture. The polar night is black in
    /// every picture, but covers a fifth of it at most.
    public static func isBlank(rgba: UnsafeBufferPointer<UInt8>) -> Bool {
        let pixels = rgba.count / 4
        let black = (0..<pixels).count { max(rgba[$0 * 4], rgba[$0 * 4 + 1], rgba[$0 * 4 + 2]) < 8 }
        return black * 2 > pixels
    }

    /// Cloud cover from the picture's RGBA bytes: clouds are bright and nearly colourless.
    public static func cover(rgba: UnsafeBufferPointer<UInt8>) -> [UInt8] {
        (0..<rgba.count / 4).map { i in
            let r = Float(rgba[i * 4]), g = Float(rgba[i * 4 + 1]), b = Float(rgba[i * 4 + 2])
            let brightness = (0.299 * r + 0.587 * g + 0.114 * b) / 255
            let cloud = ((brightness - 0.45) / 0.3).clamped(0, 1)
            let high = max(r, g, b), low = min(r, g, b)
            let saturation = high > 0 ? (high - low) / high : 0
            return UInt8(cloud * (1 - saturation * 2).clamped(0, 1) * 255)
        }
    }
}
