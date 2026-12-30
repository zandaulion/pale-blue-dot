import GlobeCore
import SwiftUI

/// The latest reports of each kind that is switched on in Layers.
struct EventsPanel: View {
    @Environment(AppModel.self) private var app
    private static let limit = 12

    var body: some View {
        let kinds = EarthEvent.Kind.allCases.filter(app.layers.events.contains)
        ForEach(kinds, id: \.self) { kind in
            let feed = app.earth.feeds[kind]!
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Dot(color: kind.color)
                    PanelHeading(kind.label)
                }
                PanelText(status(feed)).font(.footnote)
            }
            .padding(.top, 8)
            .accessibilityElement(children: .combine)
            if feed.state == .ready, feed.events.isEmpty { PanelText(L("companion_no_events")) }
            ForEach(feed.events.prefix(Self.limit)) { event in
                PanelAction(title: event.title, id: "event-\(event.id)", detail: event.age) { app.show(event, fromList: true) }
            }
        }
        if kinds.contains(where: { [.stale, .unavailable].contains(app.earth.feeds[$0]!.state) }) {
            PanelAction(title: L("text_try_again"), icon: "arrow.clockwise", id: "retry", chevron: false) {
                app.earth.refresh(clouds: false, force: true)
            }
        }
    }

    private func status(_ feed: EarthStore.Feed) -> String {
        switch feed.state {
        case .notLoaded: L("text_not_loaded")
        case .loading: L("text_checking")
        case .ready: L("text_checked_1_s", feed.fetchedAt.map(fullDate) ?? L("text_recently"))
        case .stale: L("text_saved_observations_offline_or_update_failed")
        case .unavailable: L("text_unavailable")
        }
    }
}

struct EventPanel: View {
    /// From the notebook, when its feed may have moved on.
    var saved = false
    @Environment(AppModel.self) private var app

    var body: some View {
        if let event = app.event {
            // The sources write their titles in English.
            Text(event.title).font(.headline).environment(\.locale, Locale(identifier: "en"))
            PanelText(event.facts(saved ? nil : app.earth.feeds[event.kind]!).joined(separator: "\n"))
            if let link = event.link {
                Link(destination: link) {
                    Label(link.host() ?? event.source, systemImage: "safari").frame(minHeight: 44)
                }
                .foregroundStyle(Palette.link)
                .accessibilityIdentifier("source")
            }
            if !saved {
                let kept = app.observations.contains { $0.id == event.id }
                PanelAction(title: kept ? L("text_saved") : L("text_save"), icon: kept ? "bookmark.fill" : "bookmark", id: "save-event",
                            chevron: false) { app.keep(event) }
                    .disabled(kept)
            }
            PanelHeading(L("companion_why"))
            PanelText(event.kind.why)
            ReadAloud("why_\(event.kind.rawValue)")
        }
    }
}

/// What the space station is, with whether it is over the day or the night side.
struct StationPanel: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let sunlit = app.stationSunlit
        let text = sunlit ? L("text_iss_day") : L("text_iss_night")
        let lines = text.split(separator: "\n", maxSplits: 1).map(String.init)
        PanelHeading(lines[0])
        PanelText(lines.dropFirst().joined())
        ReadAloud(sunlit ? "iss_day" : "iss_night")
    }
}

/// A marker's colour, beside its name.
struct Dot: View {
    let color: Color
    var body: some View { Circle().fill(color).frame(width: 10, height: 10).accessibilityHidden(true) }
}
