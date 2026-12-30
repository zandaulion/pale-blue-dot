import AppIntents
import GlobeCore
import SwiftUI
import WidgetKit

/// The Moon, daylight at a place, the Earth as it is now, and in the large one a recent event.
/// Port of `EarthTodayWidget.kt`. It works on its own: it shares no data with the app.
@main
struct EarthTodayWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "earth-today", intent: EarthTodayIntent.self, provider: Provider()) { entry in
            let view = EarthTodayView(today: entry.today, shape: entry.shape)
            view
                .widgetURL(entry.today.placeLink)
                .containerBackground(for: .widget) { view.background }
        }
        .configurationDisplayName(LocalizedStringResource("widget_name"))
        .description(LocalizedStringResource("widget_description"))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .containerBackgroundRemovable(false)
    }
}

struct EarthEntry: TimelineEntry {
    let today: EarthToday
    let shape: EarthToday.Shape
    var date: Date { today.date }
}

struct Provider: AppIntentTimelineProvider {
    private static let hours = 4

    func placeholder(in context: Context) -> EarthEntry { entry(Self.home, .now, context, nil) }

    func snapshot(for intent: EarthTodayIntent, in context: Context) async -> EarthEntry { entry(place(intent), .now, context, nil) }

    /// A picture for each of the next hours, then everything anew.
    func timeline(for intent: EarthTodayIntent, in context: Context) async -> Timeline<EarthEntry> {
        let event = context.family == .systemLarge ? await Self.event() : nil
        let place = place(intent)
        return Timeline(entries: (0..<Self.hours).map { entry(place, .now + Double($0) * 3600, context, event) },
                        policy: .after(.now + Double(Self.hours) * 3600))
    }

    private func entry(_ place: Place?, _ date: Date, _ context: Context, _ event: EarthEvent?) -> EarthEntry {
        let shape: EarthToday.Shape = switch context.family {
        case .systemSmall: .small
        case .systemMedium: .medium
        default: .large
        }
        let picture = EarthToday.picture(context.displaySize, shape, above: place, at: date)
        return EarthEntry(today: EarthToday(date: date, place: place, picture: picture, event: event), shape: shape)
    }

    private func place(_ intent: EarthTodayIntent) -> Place? {
        intent.place.flatMap { chosen in CityCatalog.all.first { $0.id == chosen.id } } ?? Self.home
    }

    /// Until someone chooses, a city in the device's time zone. That needs no location access.
    private static let home = CityCatalog.all.first { $0.zone == TimeZone.current.identifier }

    /// The newest report of the day's kind, as on Today.
    private static func event() async -> EarthEvent? {
        let now = Int64(Date.now.timeIntervalSince1970 * 1000)
        for kind in Today.kinds(nowMs: now) {
            guard let answer = try? await session.data(from: EventFeed.url(kind)), answer.0.count <= EventFeed.maxBytes,
                  (answer.1 as? HTTPURLResponse)?.statusCode == 200, let events = try? EventFeed.parse(kind, answer.0) else { continue }
            if let newest = events.newest(now) { return newest }
        }
        return nil
    }

    private static let session: URLSession = {
        let setup = URLSessionConfiguration.ephemeral
        setup.timeoutIntervalForResource = 10
        return URLSession(configuration: setup)
    }()
}
