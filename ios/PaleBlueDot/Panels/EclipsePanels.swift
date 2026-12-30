import GlobeCore
import SwiftUI

/// Which eclipses the list shows.
struct EclipseFilter {
    struct Spot {
        let key, name: String
        let points: [LatLon]
    }

    var kind: EclipseCatalog.Kind?
    var spot: Spot?
    /// Nil for the one with the next eclipse.
    var decade: Int?
    /// The eclipses seen from places asked about before, by their keys.
    var seen: [String: [EclipseCatalog.Eclipse]] = [:]

    /// Nil while the ones seen from a place are being looked for.
    var eclipses: [EclipseCatalog.Eclipse]? {
        guard let from = spot.map({ seen[$0.key] }) ?? EclipseCatalog.all else { return nil }
        return kind == nil ? from : from.filter { $0.kind == kind }
    }
}

struct EclipsesPanel: View {
    @Environment(AppModel.self) private var app

    private static func decade(_ date: Date) -> Int { Calendar(identifier: .gregorian).component(.year, from: date) / 10 * 10 }

    var body: some View {
        @Bindable var app = app
        PanelText(L("eclipse_list_intro"))
        Picker("", selection: $app.eclipses.kind) {
            Text(L("eclipse_filter_all")).tag(EclipseCatalog.Kind?.none)
            Text(L("eclipse_filter_solar")).tag(EclipseCatalog.Kind?.some(.solar))
            Text(L("eclipse_filter_lunar")).tag(EclipseCatalog.Kind?.some(.lunar))
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("eclipse-kind")
        HStack {
            PanelAction(title: app.eclipses.spot?.name ?? L("eclipse_filter_place"), icon: "mappin.and.ellipse", id: "eclipse-place") {
                app.push(.eclipsePlace)
            }
            if app.eclipses.spot != nil {
                Button { app.choose(nil) } label: { Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44) }
                    .foregroundStyle(Palette.quiet)
                    .accessibilityLabel(L("eclipse_filter_place_clear"))
            }
        }
        if let eclipses = app.eclipses.eclipses {
            if eclipses.isEmpty { PanelText(L("eclipse_filter_none")) } else { list(eclipses) }
        } else {
            HStack(spacing: 12) {
                ProgressView()
                PanelText(L("eclipse_filter_working"))
            }
        }
        Text(verbatim: "Eclipse Predictions by Fred Espenak (NASA's GSFC)").font(.caption).foregroundStyle(Palette.quiet)
    }

    @ViewBuilder private func list(_ eclipses: [EclipseCatalog.Eclipse]) -> some View {
        let next = eclipses[EclipseCatalog.nextIndex(eclipses, Int64(Date.now.timeIntervalSince1970 * 1000))]
        let decade = app.eclipses.decade ?? Self.decade(next.date)
        row(next, in: eclipses, isNext: true)
        HStack {
            step("chevron.backward", L("eclipse_earlier"), to: decade - 10, id: "earlier")
            Spacer()
            Text(L("eclipse_decade", String(decade))).font(.headline)
            Spacer()
            step("chevron.forward", L("eclipse_later"), to: decade + 10, id: "later")
        }
        let shown = eclipses.filter { Self.decade($0.date) == decade }
        if shown.isEmpty { PanelText(L("eclipse_filter_none_decade", String(decade))) }
        LazyVStack(spacing: 8) {
            ForEach(shown, id: \.greatestMs) { row($0, in: eclipses, isNext: false) }
        }
    }

    private func step(_ icon: String, _ name: String, to decade: Int, id: String) -> some View {
        Button { app.eclipses.decade = decade } label: { Image(systemName: icon).frame(width: 48, height: 44).contentShape(.rect) }
            .foregroundStyle(Palette.link)
            .disabled(!(1900...2100).contains(decade))
            .accessibilityLabel(name)
            .accessibilityIdentifier(id)
    }

    private func row(_ eclipse: EclipseCatalog.Eclipse, in list: [EclipseCatalog.Eclipse], isNext: Bool) -> some View {
        PanelAction(title: "\(eclipse.day) · \(eclipse.name)" + (isNext ? " · \(L("eclipse_next_badge"))" : ""),
                    icon: eclipse.kind == .solar ? "sun.max.fill" : "moon.fill",
                    id: isNext ? "eclipse-next" : "eclipse-\(eclipse.greatestMs)", detail: eclipse.summary) {
            app.explore(eclipse, in: list, from: app.eclipses.spot?.points ?? [])
        }
        .overlay { if isNext { RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.amber.opacity(0.6)) } }
    }
}

/// Saved places, whole countries, and cities.
struct EclipsePlacePanel: View {
    @Environment(AppModel.self) private var app
    @State private var text = ""

    var body: some View {
        SearchField(prompt: L("eclipse_filter_place_hint"), id: "eclipse-place-search", text: $text)
        let saved = app.book.places.search(text, locale: AppLanguage.locale), countries = CityCatalog.countries(text)
        let cities = CityCatalog.search(text)
        LazyVStack(spacing: 8) {
            if app.eclipses.spot != nil, text.isEmpty {
                PanelAction(title: L("eclipse_filter_place_any"), icon: "xmark", id: "any-place", chevron: false) { pick(nil) }
            }
            ForEach(saved) { place in option(place, icon: "star") }
            ForEach(countries, id: \.key) { country in
                PanelAction(title: country.name, icon: "flag", id: country.key, chevron: false) { pick(country) }
            }
            ForEach(cities) { place in option(place, icon: "building.2") }
        }
        if saved.isEmpty, countries.isEmpty, cities.isEmpty { PanelText(L("text_no_bundled_city_matches_that_name")) }
    }

    private func option(_ place: Place, icon: String) -> some View {
        PanelAction(title: place.name, icon: icon, id: "\(icon)-\(place.id)", chevron: false) {
            pick(.init(key: "\(place.at.lat) \(place.at.lon)", name: place.name, points: [place.at]))
        }
    }

    private func pick(_ spot: EclipseFilter.Spot?) {
        app.choose(spot)
        app.back()
    }
}

extension AppModel {
    /// Lists only the eclipses that can be seen from one of the spot's points.
    func choose(_ spot: EclipseFilter.Spot?) {
        eclipses.spot = spot
        eclipses.decade = nil
        guard let spot, eclipses.seen[spot.key] == nil else { return }
        Task {
            let all = EclipseCatalog.all
            eclipses.seen[spot.key] = await Task.detached(priority: .userInitiated) {
                EclipseGeometry.filter(all, visibleFrom: spot.points)
            }.value
        }
    }
}

extension CityCatalog {
    /// Translations separate the city from its country in their own ways.
    private static func split(_ name: String) -> (city: String, country: String)? {
        for mark in [", ", "، ", "、"] {
            if let at = name.range(of: mark, options: .backwards) { return (String(name[..<at.lowerBound]), String(name[at.upperBound...])) }
        }
        return nil
    }

    private static let allCountries: [(spot: EclipseFilter.Spot, english: String)] = {
        let translated = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
        return Dictionary(grouping: english) { split($0.name)?.country ?? "" }.filter { !$0.key.isEmpty }.map { country, cities -> (spot: EclipseFilter.Spot, english: String) in
            let name = cities.lazy.compactMap { translated[$0.id].flatMap { split($0.name)?.country } }.first ?? country
            return (.init(key: "country:\(country)", name: name, points: cities.map(\.at)), country)
        }
        .sorted { $0.0.name.compare($1.0.name, locale: AppLanguage.locale) == .orderedAscending }
    }()

    static func countries(_ text: String) -> [EclipseFilter.Spot] {
        func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: AppLanguage.locale) }
        let wanted = fold(text.trimmingCharacters(in: .whitespaces))
        return allCountries.filter { wanted.isEmpty || fold($0.spot.name).contains(wanted) || fold($0.english).contains(wanted) }.map(\.spot)
    }

    /// The city that a point on the globe is close to.
    static func nearest(to point: LatLon) -> Place? {
        all.map { ($0, $0.at.angle(to: point)) }.filter { $0.1 <= 3 }.min { $0.1 < $1.1 }?.0
    }
}

extension Place {
    var shortName: String {
        for mark in [", ", "، ", "、"] { if let at = name.range(of: mark) { return String(name[..<at.lowerBound]) } }
        return name
    }
}
