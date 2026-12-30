import GlobeCore
import ImageIO
import SwiftUI

/// What the Earth Today widget shows at one moment.
struct EarthToday {
    let date: Date
    let place: Place?
    let picture: CGImage?
    /// Only the large widget has room for one.
    var event: EarthEvent?

    private var ms: Int64 { Int64(date.timeIntervalSince1970 * 1000) }

    var moon: String {
        let moon = MoonPhase(nowMs: ms)
        return L("text_1_s_2_s_3_s", moon.emoji, L(moon.name.rawValue), moon.illuminationPercent)
    }

    var daylight: String {
        guard let place else { return L("text_set_your_local_view") }
        let day = Daylight(at: place.at, zoneId: place.zone, nowMs: ms)
        return switch day.state {
        case .polarDay: L("text_polar_day_2")
        case .polarNight: L("text_polar_night_2")
        case .zoneUnset: L("text_time_zone_unset")
        case .ordinary: day.isDay ? L("widget_preview_daylight") : L("text_nighttime_now")
        }
    }

    var eventText: String {
        guard let event else {
            return [L("text_watch_where_sunrise_reaches_next"), L("text_compare_daylight_in_the_north_and_south"),
                    L("text_trace_a_curve_of_earth_s_plate_boundaries")][Today.promptIndex(nowMs: ms, count: 3)]
        }
        let kind = event.kind.label
        return event.title.lowercased().hasPrefix(kind.lowercased()) ? event.title : "\(kind) · \(event.title)"
    }

    /// The app turns the globe to the place.
    var placeLink: URL? { place.flatMap { URL(string: "palebluedot://place?\($0.at.lat)&\($0.at.lon)") } }
    static let todayLink = URL(string: "palebluedot://today")!

    // MARK: - The globe

    enum Shape { case small, medium, large }

    /// `size` is in points. A widget has little memory, so the picture stays small.
    static func picture(_ size: CGSize, _ shape: Shape, above place: Place?, at date: Date) -> CGImage? {
        guard let maps, size.width > 0, size.height > 0 else { return nil }
        let scale = min(2, 520 / max(size.width, size.height))
        let width = Int(size.width * scale), height = Int(size.height * scale)
        // Beside the text in the wide one, above it in the others.
        let side: Float = AppLanguage.isRightToLeft ? 0.45 : -0.45
        let pixels = GlobePicture.render(width: width, height: height, above: place?.at, framing: shape == .medium ? [side, 0] : [0, -0.15],
                                         timeMs: Int64(date.timeIntervalSince1970 * 1000), day: maps.day, night: maps.night)
        guard let data = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private static let maps: (day: GlobeMap, night: GlobeMap)? = {
        guard let day = map("earth_day_small"), let night = map("earth_night_small") else {
            assertionFailure("No maps")
            return nil
        }
        return (day, night)
    }()

    /// In the app itself, only its UI test shows the widget; the maps are then in the extension.
    private static let bundle: Bundle = Bundle.main.url(forResource: "earth_day_small", withExtension: "jpg") != nil ? .main
        : Bundle.main.builtInPlugInsURL.flatMap { Bundle(url: $0.appending(path: "PaleBlueDotWidget.appex")) } ?? .main

    private static func map(_ name: String) -> GlobeMap? {
        guard let url = bundle.url(forResource: name, withExtension: "jpg"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? GlobeMap(width: width, height: height, rgba: pixels) : nil
    }
}

/// The widget's words. Port of the `widget_earth_*.xml` layouts.
struct EarthTodayView: View {
    let today: EarthToday
    let shape: EarthToday.Shape

    private static let ink = Color(red: 0.96, green: 0.97, blue: 0.99), pale = Color(red: 0.67, green: 0.85, blue: 0.92)

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L("widget_title")).font(shape == .large ? .headline : .subheadline.weight(.medium))
            Spacer(minLength: 0)
            Text(today.place?.name ?? L("text_choose_a_place")).font(.subheadline.weight(.medium))
            Text(today.daylight).font(.caption).foregroundStyle(Self.pale)
            Text(today.moon).font(.caption).padding(.top, 2)
            if shape == .large {
                Link(destination: EarthToday.todayLink) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L("widget_event_label")).font(.caption2.weight(.medium)).textCase(.uppercase).foregroundStyle(Self.pale)
                        Text(today.eventText).font(.caption).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(Color(red: 0.06, green: 0.16, blue: 0.25).opacity(0.8), in: .rect(cornerRadius: 12))
                }
                .padding(.top, 6)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .foregroundStyle(Self.ink)
        .frame(maxWidth: shape == .medium ? 190 : .infinity, maxHeight: .infinity, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.locale, AppLanguage.locale)
    }

    @ViewBuilder var background: some View {
        let dark = Color(red: 8 / 255, green: 24 / 255, blue: 39 / 255)
        ZStack {
            dark
            if let picture = today.picture {
                Image(decorative: picture, scale: 1).resizable().scaledToFill().accessibilityLabel(L("widget_globe_description"))
            }
            // Keeps the words readable over a bright day.
            if shape == .medium {
                LinearGradient(colors: [dark.opacity(0.85), dark.opacity(0)], startPoint: .leading, endPoint: .center)
            } else {
                LinearGradient(stops: [.init(color: dark.opacity(0.5), location: 0), .init(color: dark.opacity(0), location: 0.25),
                                       .init(color: dark.opacity(0), location: 0.4), .init(color: dark.opacity(0.85), location: 0.8)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
    }
}
