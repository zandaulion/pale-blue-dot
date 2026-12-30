import GlobeCore
import SwiftUI

/// Everything there is to do, with what is happening now. Port of `ExploreHub.kt`.
struct ExplorePanel: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        PanelAction(title: L("explore_eclipse_title"), icon: "sun.max.fill", id: "eclipses", detail: eclipse) { app.push(.eclipses) }
        PanelAction(title: L("explore_time_title"), icon: "clock.arrow.circlepath", id: "explore-time", detail: season) { app.push(.time) }
        PanelAction(title: L("explore_journey_title"), icon: "map", id: "journeys", detail: journey) {
            if app.activeJourney == nil { app.push(.journeys) } else { app.resumeJourney() }
        }
        PanelAction(title: L("explore_challenge_title"), icon: "target", id: "start-challenge", detail: L("explore_challenge_sub"),
                    chevron: false) { app.startChallenge() }
        PanelAction(title: L("explore_notebook_title"), icon: "book.closed", id: "notebook",
                    detail: L("explore_notebook_progress", app.discoveries.count, Discovery.allCases.count)) { app.push(.notebook) }
        PanelHeading(L("explore_your_earth"))
        PanelAction(title: L("text_places"), icon: "mappin.and.ellipse", id: "places", detail: places) { app.push(.places) }
        HStack {
            PanelHeading(L("explore_happening_now"))
            Spacer()
            Button(L("explore_see_all")) { app.push(.events) }
                .frame(minHeight: 44)
                .foregroundStyle(Palette.link)
                .accessibilityIdentifier("see-all")
        }
        let recent = app.chosenEvents.sorted { $0.sortTime > $1.sortTime }.prefix(3)
        if recent.isEmpty { PanelText(L("companion_no_events")) }
        ForEach(recent) { event in
            PanelAction(title: event.summary, id: "event-\(event.id)", detail: event.age, dot: event.kind.color) {
                app.show(event, fromList: true)
            }
        }
        PanelAction(title: L("text_scene_guide_and_legend"), icon: "book", id: "guide") { app.push(.guide) }
    }

    private var eclipse: String {
        let next = EclipseCatalog.all[EclipseCatalog.nextIndex(EclipseCatalog.all, Int64(Date.now.timeIntervalSince1970 * 1000))]
        return L("explore_next", "\(next.name) · \(next.day)")
    }

    /// The next solstice or equinox, by its month, so that it reads the same in both hemispheres.
    private var season: String {
        var calendar = Calendar.current
        calendar.locale = AppLanguage.locale
        let next = SeasonMarker.next(now: .now, calendar: calendar), name = L(next.name.rawValue)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: .now), to: calendar.startOfDay(for: next.date)).day ?? 0
        if days == 0 { return L("explore_season_today", name) }
        let format = RelativeDateTimeFormatter()
        format.locale = AppLanguage.locale
        format.dateTimeStyle = .named
        return "\(name) · \(format.localizedString(from: DateComponents(day: days)))"
    }

    private var journey: String {
        if let active = app.activeJourney { return L("explore_journey_continue", L(active.journey.title)) }
        return L("explore_journey_progress", app.journeys.completed.count, Journey.all.count)
    }

    private var places: String {
        let names = app.book.places.map { $0.name.split(separator: ",").first.map(String.init) ?? $0.name }
        if names.isEmpty { return L("explore_places_empty") }
        return names.prefix(2).joined(separator: ", ") + (names.count > 2 ? " +\(names.count - 2)" : "")
    }
}

private extension EarthEvent {
    var sortTime: Int64 { observedAtMs ?? updatedAtMs ?? 0 }

    /// "M 5.5 · Atka, Alaska" for earthquakes; the kind and the report's place for others.
    var summary: String {
        func after(_ mark: String, _ text: String) -> String { text.range(of: mark).map { String(text[$0.upperBound...]) } ?? text }
        let place = after(" of ", after(" - ", title)).trimmingCharacters(in: .whitespaces)
        guard kind == .earthquake, let magnitude else { return "\(kind.label) · \(place)" }
        return "M \(magnitude.formatted(.number.precision(.fractionLength(1)).locale(AppLanguage.locale))) · \(place)"
    }
}

/// Holds the scene at a chosen date, and explains the seasons with it.
struct TimePanel: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        if app.exploring {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text(L("text_simulated_1_s", fullDate(app.sceneDate))).font(.headline).foregroundStyle(Palette.amber)
            }
            DatePicker(L("text_choose_date_and_time"), selection: Binding { app.sceneDate } set: { app.seek($0) })
                .accessibilityIdentifier("date")
            action(app.playing ? L("text_pause") : L("text_play_at_real_time_speed"), app.playing ? "pause.fill" : "play.fill", "play") {
                app.setPlaying(!app.playing)
            }
            action(L("text_advance_one_hour"), "goforward", "hour") { app.seek(app.sceneDate + 3600) }
            action(L("text_advance_one_day"), "goforward.plus", "day") { app.seek(app.sceneDate + 86_400) }
            action(L("text_now_leave_time_exploration"), "xmark.circle", "leave-time") { app.exitTime() }
            PanelSwitch(title: L("text_compare_latest_observations"), detail: L("text_these_reports_are_from_real_dates_not_the_simulated_date"),
                        id: "compare", isOn: $app.observationsInSimulation)
            yearSlider
        } else {
            PanelText(L("text_choose_a_date_to_hold_the_globe_in_an_explicit_lesson_time_today"))
            action(L("text_begin_at_current_time"), "play.fill", "begin-time") { app.enterTime() }
        }
        PanelText(L("text_seasons_earth_s_axis_stays_tilted_about_23_4_as_earth_orbits_the"))
        SeasonDiagram()
        ForEach(CityCatalog.seasonPair) { city in
            PanelAction(title: "\(city.name) · \(city.dayLength(at: app.sceneDate))", icon: "location", id: city.id, chevron: false) {
                app.globe.camera.fly(to: city.at)
            }
        }
        PanelText(L("text_guides_equator_tropics_23_4_and_polar_circles_66_6_compare_the_tw"))
        ReadAloud("seasons")
    }

    private func action(_ title: String, _ icon: String, _ id: String, _ action: @escaping () -> Void) -> some View {
        PanelAction(title: title, icon: icon, id: id, chevron: false, action: action)
    }

    /// Any day of the year at noon.
    @ViewBuilder private var yearSlider: some View {
        let calendar = Calendar(identifier: .gregorian), date = app.sceneDate
        let year = calendar.component(.year, from: date)
        let days = calendar.range(of: .day, in: .year, for: date)?.count ?? 365
        PanelHeading(L("text_year_timeline_1_s", String(year)))
        Slider(value: Binding { Double(calendar.ordinality(of: .day, in: .year, for: date) ?? 1) } set: { day in
            if let noon = calendar.date(from: DateComponents(year: year, day: Int(day.rounded()), hour: 12)) { app.seek(noon) }
        }, in: 1...Double(days))
        .tint(Palette.amber)
        .accessibilityLabel(L("text_choose_day_of_year"))
        .accessibilityIdentifier("year-slider")
    }
}

/// Earth's axis leans 23.4° from the upright, seen with sunlight from the side.
private struct SeasonDiagram: View {
    var body: some View {
        Canvas { context, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2), r = size.height * 0.27
            let tilt = 23.44 * Double.pi / 180, blue = Color(red: 0.65, green: 0.82, blue: 1)
            context.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(blue), lineWidth: 2)
            func line(_ a: CGPoint, _ b: CGPoint) {
                context.stroke(Path { $0.move(to: a); $0.addLine(to: b) }, with: .color(Palette.amber), lineWidth: 2)
            }
            let dx = sin(tilt) * r * 1.55, dy = cos(tilt) * r * 1.55
            line(CGPoint(x: c.x - dx, y: c.y + dy), CGPoint(x: c.x + dx, y: c.y - dy))
            for i in -1...1 {
                let y = c.y + CGFloat(i) * r * 0.65
                line(CGPoint(x: 8, y: y), CGPoint(x: c.x - r - 6, y: y))
            }
            func label(_ text: String, _ at: CGPoint) {
                context.draw(Text(text).font(.footnote).foregroundStyle(Palette.amber), at: at, anchor: .leading)
            }
            label(L("text_23_4_axis"), CGPoint(x: c.x + r * 0.9, y: c.y - r))
            label(L("text_sunlight"), CGPoint(x: 8, y: c.y + r * 1.4))
        }
        .frame(height: 170)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement()
        .accessibilityLabel(L("text_earth_s_axis_is_tilted_about_23_4_degrees_relative_to_its_orbit_a"))
        .accessibilityAddTraits(.isImage)
    }
}
