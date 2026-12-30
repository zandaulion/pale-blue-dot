import GlobeCore
import SwiftUI

struct JourneysPanel: View {
    @Environment(AppModel.self) private var app
    /// The journey under way, once touched: go on, or start again?
    @State private var asking: String?

    var body: some View {
        PanelText(L("text_short_local_lessons_each_restores_your_previous_globe_view_and_la"))
        ForEach(Journey.all) { journey in
            let done = app.journeys.completed.contains(journey.id)
            PanelAction(title: L("text_1_s_2_s_min_3_s", L(journey.title), journey.minutes, done ? L("text_completed") : ""),
                        icon: done ? "checkmark.circle.fill" : "map", id: "journey-\(journey.id)") {
                if app.journeys.active?.journeyId == journey.id { asking = journey.id } else { app.start(journey) }
            }
            .confirmationDialog(L(journey.title), isPresented: Binding { asking == journey.id } set: { if !$0 { asking = nil } },
                                titleVisibility: .visible) {
                Button(L("text_resume")) { app.resumeJourney() }
                Button(L("text_restart")) { app.start(journey) }
            }
        }
    }
}

/// One step of a journey, or what it says after an answer.
struct JourneyPanel: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let feedback = app.journeyFeedback {
            if let title = feedback.title { PanelHeading(title) }
            PanelText(feedback.text)
            ReadAloud(feedback.clip)
            JourneyButton(title: feedback.finished ? L("text_done") : L("text_continue"), id: "journey-continue") { app.continueJourney() }
        } else if let (journey, step) = app.activeJourney {
            Text(L("text_1_s_step_2_s_of_3_s", L(journey.title), journey.number(of: step), journey.steps.count))
                .font(.footnote.weight(.medium))
                .foregroundStyle(Palette.link)
            PanelHeading(L(step.title))
            PanelText(L(step.instruction))
            if let event = app.recentEvent(step) {
                PanelText(L("text_recent_reported_example_1_s_2_s_3_s", event.title, event.age, event.source))
            }
            if let source = step.source {
                Link(destination: source) {
                    Label(L("text_historical_source_1_s", source.host() ?? ""), systemImage: "safari").font(.footnote).frame(minHeight: 44)
                }
                .foregroundStyle(Palette.link)
            }
            if journey.id == "understand_seasons", step.date(now: .now) != nil {
                ForEach(CityCatalog.seasonPair) { city in PanelText("\(city.name): \(city.dayLength(at: app.sceneDate))") }
            }
            if let options = step.options {
                ForEach(Array(options.enumerated()), id: \.offset) { i, option in
                    PanelAction(title: L(option), id: "option-\(i)", chevron: false) { app.answer(i) }
                }
            } else {
                JourneyButton(title: L(step.action ?? "text_continue"), id: "journey-continue") { app.act() }
            }
            HStack {
                ReadAloud("journey_\(journey.id)_\(step.id)")
                Spacer()
                Menu {
                    if journey.next(after: step.id) != nil {
                        Button(L("text_skip_this_step")) { app.continueJourney() }
                    }
                    Button(L("journey_leave"), role: .destructive) { app.leaveJourney() }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44)
                }
                .foregroundStyle(Palette.quiet)
                .accessibilityLabel(L("journey_options"))
                .accessibilityIdentifier("journey-options")
            }
        }
    }
}

private struct JourneyButton: View {
    let title, id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Color(red: 0.2, green: 0.45, blue: 0.85), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

/// Finished journeys, kept observations and discoveries. Port of `FieldNotebook.kt`.
struct NotebookPanel: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let done = Journey.all.filter { app.journeys.completed.contains($0.id) }
        PanelHeading(L("text_completed_journeys"))
        if done.isEmpty { PanelText(L("text_no_journeys_completed_yet")) }
        ForEach(done) { journey in
            Label(L(journey.title), systemImage: "checkmark.circle.fill").font(.subheadline)
        }
        PanelHeading(L("text_saved_observations")).padding(.top, 8)
        if app.observations.isEmpty { PanelText(L("text_save_an_observation_from_its_card_to_keep_its_source_and_date")) }
        ForEach(app.observations.reversed()) { event in
            PanelAction(title: "\(event.kind.label) · \(event.title)", id: "saved-\(event.id)", dot: event.kind.color) { app.showSaved(event) }
        }
        PanelHeading(L("explore_notebook_progress", app.discoveries.count, Discovery.allCases.count)).padding(.top, 8)
        ForEach(Discovery.allCases, id: \.self) { discovery in
            let found = app.discoveries.contains(discovery)
            HStack(spacing: 12) {
                Text(found ? discovery.emoji : "❓").font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(found ? discovery.title : "? ? ?").font(.body)
                    PanelText(found ? discovery.fact : L("text_not_found_yet"))
                }
            }
            .opacity(found ? 1 : 0.6)
            .accessibilityElement(children: .combine)
            if found { ReadAloud(discovery.clip) }
        }
    }
}

extension Discovery {
    var emoji: String {
        switch self {
        case .earthquake: "🔶"
        case .volcano: "🌋"
        case .wildfire: "🔥"
        case .storm: "🌀"
        case .daytime: "☀️"
        case .night: "🌙"
        case .stargazer: "🌟"
        case .timeTraveler: "⏰"
        }
    }

    var title: String {
        switch self {
        case .earthquake: L("text_earthquake")
        case .volcano: L("text_volcano")
        case .wildfire: L("text_wildfire")
        case .storm: L("text_storm")
        case .daytime: L("text_daytime_2")
        case .night: L("text_city_lights_2")
        case .stargazer: L("text_star_gazer")
        case .timeTraveler: L("text_time_traveler")
        }
    }

    var fact: String {
        switch self {
        case .earthquake: L("text_you_explored_a_reported_earthquake")
        case .volcano: L("text_you_explored_a_reported_volcanic_event")
        case .wildfire: L("text_you_explored_a_reported_wildfire")
        case .storm: L("text_you_explored_a_reported_storm")
        case .daytime: L("text_you_found_a_place_facing_the_sun")
        case .night: L("text_you_found_earth_s_night_side")
        case .stargazer: L("text_you_looked_beyond_earth")
        case .timeTraveler: L("text_you_moved_time_to_turn_day_into_night")
        }
    }

    var clip: String { self == .timeTraveler ? "time_traveler" : "discovery_\(rawValue)" }
}
