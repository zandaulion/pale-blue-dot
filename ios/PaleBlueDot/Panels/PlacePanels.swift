import GlobeCore
import SwiftUI

/// The app's own cities, named in its language.
enum CityCatalog {
    private static let english: [Place] = {
        guard let url = Bundle.main.url(forResource: "cities", withExtension: "json"),
              let cities = try? JSONDecoder().decode([Place].self, from: Data(contentsOf: url)) else {
            assertionFailure("No cities")
            return []
        }
        return cities
    }()

    static let all: [Place] = english.map { city in
        var city = city
        city.name = L(city.id.replacing(":", with: "_").replacing("-", with: "_"))
        return city
    }

    /// One in each hemisphere, to compare the seasons.
    static let seasonPair = all.filter { ["city:london", "city:sydney"].contains($0.id) }

    /// Finds cities by their names in the app's language and in English.
    static func search(_ text: String) -> [Place] {
        all.search(text, locale: AppLanguage.locale, otherNames: englishNames)
    }

    private static let englishNames = Dictionary(uniqueKeysWithValues: english.map { ($0.id, $0.name) })
}

/// Reads the towns once, when someone first saves a point on the globe.
enum ZoneSuggester {
    private static let points = Bundle.main.url(forResource: "timezone_points_v1", withExtension: "bin")
        .flatMap { try? TimeZonePoints(Data(contentsOf: $0)) }

    static func suggest(_ place: LatLon) -> String? { points?.suggest(place) }
}

extension Place {
    /// "about 16 h 38 min daylight" on a date.
    func dayLength(at date: Date) -> String {
        let day = Daylight(at: at, zoneId: zone, nowMs: Int64(date.timeIntervalSince1970 * 1000))
        switch day.state {
        case .polarDay: return L("text_polar_day")
        case .polarNight: return L("text_polar_night")
        default: return day.daylightMinutes.map { L("text_about_1_sh_2_sm_daylight_2", $0 / 60, $0 % 60) } ?? L("text_daylight_changing")
        }
    }

    /// The place's clock and today's sunrise and sunset there.
    func daylight(at date: Date) -> String {
        guard let zone, let timeZone = TimeZone(identifier: zone) else {
            return L("text_time_zone_unset_choose_a_zone_for_local_clock_and_sunrise")
        }
        func text(_ date: Date, _ style: Date.FormatStyle) -> String {
            var style = style.locale(AppLanguage.locale)
            style.timeZone = timeZone
            return date.formatted(style)
        }
        func hour(_ ms: Int64?) -> String {
            ms.map { text(Date(timeIntervalSince1970: Double($0) / 1000), .dateTime.hour().minute()) } ?? L("text_not_available")
        }
        let day = Daylight(at: at, zoneId: zone, nowMs: Int64(date.timeIntervalSince1970 * 1000))
        let sun: String = switch day.state {
        case .polarDay: L("text_polar_day_sun_stays_above_the_horizon")
        case .polarNight: L("text_polar_night_sun_stays_below_the_horizon")
        case .zoneUnset: L("text_time_zone_unset")
        case .ordinary:
            L("text_approx_sunrise_1_s_sunset_2_s_3_s", hour(day.sunriseMs), hour(day.sunsetMs),
              day.daylightMinutes.map { L("text_about_1_sh_2_sm_daylight", $0 / 60, $0 % 60) } ?? "")
        }
        let clock = text(date, .dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute().timeZone())
        return "\(clock) · \(day.isDay ? L("text_day") : L("text_night"))\n\(sun)"
    }
}

struct PlacesPanel: View {
    @Environment(AppModel.self) private var app
    @State private var showsHint = false

    var body: some View {
        PanelText(L("text_saved_places_stay_on_this_device_cyan_rings_mark_them_on_the_glob"))
            .onDisappear { app.removed = nil }
        if let removed = app.removed {
            HStack {
                PanelText(L("text_1_s_removed", removed.place.name))
                Spacer()
                Button(L("text_undo")) {
                    app.book.save(removed.place)
                    if removed.wasPrimary { app.book.setPrimary(removed.place.id) }
                    app.removed = nil
                }
                .frame(minHeight: 44)
                .foregroundStyle(Palette.link)
                .accessibilityIdentifier("undo")
            }
        }
        PanelAction(title: L("text_find_a_city"), icon: "magnifyingglass", id: "find-city") { app.push(.cities) }
        PanelAction(title: L("text_add_a_place_from_the_globe"), icon: "hand.tap", id: "add-from-globe", chevron: false) { showsHint = true }
            .alert(L("text_add_a_place_from_the_globe"), isPresented: $showsHint) {
                Button(L("text_ok")) { app.close() }
            } message: {
                Text(L("text_tap_a_point_on_the_globe_then_tap_save_this_place_under_its_card"))
            }
        ForEach(app.book.places) { place in
            PanelAction(title: place.name, icon: place.id == app.book.primaryId ? "star.fill" : "mappin", id: "place-\(place.id)",
                        detail: place.zone ?? L("text_time_zone_unset")) { app.show(place, fromList: true) }
        }
    }
}

struct CitiesPanel: View {
    @Environment(AppModel.self) private var app
    @State private var text = ""

    var body: some View {
        let found = CityCatalog.search(text)
        SearchField(prompt: L("text_city_or_country"), id: "city-search", text: $text)
        if found.isEmpty { PanelText(L("text_no_bundled_city_matches_that_name")) }
        LazyVStack(spacing: 8) {
            ForEach(found) { city in
                PanelAction(title: city.name, id: city.id, chevron: false) {
                    if !app.book.places.contains(where: { $0.id == city.id }) { app.book.save(city) } // keep its own name
                    app.globe.camera.fly(to: city.at)
                    app.back()
                    app.show(city, fromList: true)
                }
            }
        }
    }
}

struct PlacePanel: View {
    @Environment(AppModel.self) private var app
    @State private var name: String?

    var body: some View {
        if let place = app.place {
            TimelineView(.everyMinute) { PanelText(place.daylight(at: $0.date)) }
            PanelText([place.at.lat, place.at.lon].map {
                $0.formatted(.number.precision(.fractionLength(3)).locale(AppLanguage.locale)) + "°"
            }.joined(separator: ", "))
            action(L("text_fly_to"), "location", "fly") { app.globe.camera.fly(to: place.at) }
            if place.id != app.book.primaryId {
                action(L("text_set_as_primary"), "star", "set-primary") { app.book.setPrimary(place.id) }
            }
            action(L("text_rename"), "pencil", "rename") { name = place.name }
                .naming(L("text_name_this_place"), $name) { new in
                    var renamed = place
                    renamed.name = new
                    app.book.save(renamed)
                }
            PanelAction(title: L("text_set_time_zone"), icon: "clock", id: "set-zone", detail: place.zone) { app.push(.zone) }
            action(L("text_delete"), "trash", "delete") {
                app.removed = (place, place.id == app.book.primaryId)
                app.book.remove(place.id)
                app.open(.explore)
                app.push(.places)
            }
        }
    }

    private func action(_ title: String, _ icon: String, _ id: String, _ action: @escaping () -> Void) -> some View {
        PanelAction(title: title, icon: icon, id: id, chevron: false, action: action)
    }
}

struct ZonePanel: View {
    @Environment(AppModel.self) private var app
    @State private var text = ""

    var body: some View {
        if let place = app.place {
            PanelText(L("text_time_zone_for_1_s", place.name))
            SearchField(prompt: L("text_search"), id: "zone-search", text: $text)
            let wanted = text.trimmingCharacters(in: .whitespaces).replacing(" ", with: "_")
            LazyVStack(spacing: 8) {
                ForEach(TimeZone.knownTimeZoneIdentifiers.filter { wanted.isEmpty || $0.localizedCaseInsensitiveContains(wanted) }, id: \.self) { zone in
                    PanelAction(title: zone.replacing("_", with: " "), icon: zone == place.zone ? "checkmark" : "clock", id: zone, chevron: false) {
                        var changed = place
                        changed.zone = zone
                        app.book.save(changed)
                        app.back()
                    }
                }
            }
        }
    }
}

/// Daytime, night-time or the sky where someone touched. A place on Earth can be kept.
struct LessonPanel: View {
    @Environment(AppModel.self) private var app
    @State private var name: String?

    var body: some View {
        if let lesson = app.lesson {
            PanelText(lesson.text.body)
            if lesson.isNew {
                Label(L("text_added_to_field_notebook_1_s", "").trimmingCharacters(in: .whitespacesAndNewlines), systemImage: "book.closed.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Palette.amber)
            }
            ReadAloud(lesson.clip)
            if let point = lesson.place {
                PanelAction(title: L("text_save_this_place").trimmingCharacters(in: ["+", " "]), icon: "plus", id: "save-place",
                            chevron: false) { name = "" }
                    .naming(L("text_name_this_place"), $name) { new in
                        let place = Place(name: new, at: point, zone: ZoneSuggester.suggest(point))
                        app.book.save(place)
                        app.show(place)
                    }
            }
        }
    }
}

extension Lesson {
    /// The first line is the title.
    var text: (title: String, body: String) {
        let text = switch kind {
        case .day: L("text_it_s_daytime_here_this_side_of_earth_is_facing_the_sun_right_now")
        case .night: L("text_it_s_night_time_here_this_side_is_turned_away_from_the_sun_those")
        case .sky: L("text_the_night_sky_beyond_earth_are_thousands_of_stars_planets_and_who")
        case .time: "\(L("text_time_traveler"))\n\(L("text_you_moved_time_to_turn_day_into_night"))"
        }
        let parts = text.split(separator: "\n", maxSplits: 1).map(String.init)
        return (parts[0], parts.dropFirst().joined())
    }
}

private struct SearchField: View {
    let prompt, id: String
    @Binding var text: String

    var body: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(Palette.quiet)
            TextField(prompt, text: $text)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityIdentifier(id)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(Palette.row, in: .rect(cornerRadius: 10))
    }
}

private extension View {
    /// Asks for a name while `name` is not nil.
    func naming(_ title: String, _ name: Binding<String?>, save: @escaping (String) -> Void) -> some View {
        alert(title, isPresented: Binding { name.wrappedValue != nil } set: { if !$0 { name.wrappedValue = nil } }) {
            TextField(L("text_place_name"), text: Binding { name.wrappedValue ?? "" } set: { name.wrappedValue = $0 })
                .accessibilityIdentifier("name")
            Button(L("text_save")) {
                let text = name.wrappedValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !text.isEmpty { save(text) }
            }
            Button(L("text_cancel"), role: .cancel) {}
        }
    }
}
