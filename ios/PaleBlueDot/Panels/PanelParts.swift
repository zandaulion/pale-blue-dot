import SwiftUI

/// The Android app's panel colours.
enum Palette {
    static let panel = Color(red: 17 / 255, green: 27 / 255, blue: 41 / 255)
    static let panelEdge = Color(red: 64 / 255, green: 86 / 255, blue: 107 / 255)
    static let row = Color(red: 22 / 255, green: 38 / 255, blue: 57 / 255)
    static let link = Color(red: 173 / 255, green: 215 / 255, blue: 1)
    static let quiet = Color(red: 190 / 255, green: 205 / 255, blue: 219 / 255)
    static let amber = Color(red: 1, green: 210 / 255, blue: 120 / 255)
}

/// A panel's frame: its title, a close button, and content that scrolls.
struct PanelView: View {
    let panel: Panel
    let wide: Bool
    @Environment(AppModel.self) private var app
    @AccessibilityFocusState private var titleFocused: Bool

    private func title(_ panel: Panel) -> String {
        switch panel {
        case .today: L("companion_today")
        case .explore: L("companion_explore")
        case .layers: L("companion_layers")
        case .settings: L("companion_settings")
        case .guide: L("text_guide")
        case .events: L("text_current_events")
        case .event: app.event?.kind.label ?? ""
        case .station: L("text_iss")
        case .lesson: app.lesson?.text.title ?? ""
        case .places: L("text_places")
        case .cities: L("text_find_a_city")
        case .place: app.place?.name ?? ""
        case .zone: L("text_set_time_zone")
        case .time: L("text_explore_time")
        case .journeys: L("explore_journey_title")
        case .journey: app.activeJourney.map { L($0.journey.title) } ?? L("explore_journey_title")
        case .notebook: L("explore_notebook_title")
        case .saved: L("text_saved_observation")
        case .eclipses: L("eclipse_list_title")
        case .eclipsePlace: L("eclipse_filter_place")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch panel {
                    case .today: TodayPanel()
                    case .explore: ExplorePanel()
                    case .layers: LayersPanel()
                    case .settings: SettingsPanel()
                    case .guide: GuidePanel()
                    case .events: EventsPanel()
                    case .event: EventPanel()
                    case .station: StationPanel()
                    case .lesson: LessonPanel()
                    case .places: PlacesPanel()
                    case .cities: CitiesPanel()
                    case .place: PlacePanel()
                    case .zone: ZonePanel()
                    case .time: TimePanel()
                    case .journeys: JourneysPanel()
                    case .journey: JourneyPanel()
                    case .notebook: NotebookPanel()
                    case .saved: EventPanel(saved: true)
                    case .eclipses: EclipsesPanel()
                    case .eclipsePlace: EclipsePlacePanel()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(EdgeInsets(top: 4, leading: 20, bottom: 24, trailing: 20))
            }
            .id(page) // a new page starts at its top
            .accessibilityIdentifier("panel-\(panel.rawValue)")
        }
        .foregroundStyle(.white)
        .background(Palette.panel, in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Palette.panelEdge))
        .accessibilityAction(.escape) { app.close() }
        .onAppear { titleFocused = true }
        .onChange(of: page) { titleFocused = true }
    }

    private var page: String {
        let part: String? = switch panel {
        case .event, .saved: app.event?.id
        case .journey: app.journeyFeedback?.clip ?? app.activeJourney?.step.id
        default: nil
        }
        return "\(panel) \(part ?? "")"
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 18, style: .continuous) }

    private var header: some View {
        HStack(spacing: 4) {
            if app.panels.count > 1 {
                headerButton("chevron.backward", title(app.panels[app.panels.count - 2]), id: "back") { app.back() }
            }
            Text(title(panel))
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)
            Spacer()
            headerButton("xmark", L("companion_close"), id: "close-panel") { app.close() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(EdgeInsets(top: 10, leading: app.panels.count > 1 ? 8 : 20, bottom: 2, trailing: 8))
        .contentShape(.rect)
        .gesture(DragGesture().onEnded { drag in
            if !wide, drag.translation.height > 60 { app.close() }
        })
    }

    private func headerButton(_ icon: String, _ name: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.headline)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .foregroundStyle(Palette.quiet)
        .accessibilityLabel(name)
        .accessibilityIdentifier(id)
    }
}

struct PanelText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Palette.quiet)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Plays Talia's recordings of what the panel says. Only there while her voice is on.
struct ReadAloud: View {
    let clips: [String]
    @Environment(AppModel.self) private var app

    init(_ clips: String...) { self.clips = clips }

    var body: some View {
        if app.sound.talia {
            Button { app.sound.play(clips) } label: {
                Label(L("text_read_aloud"), systemImage: "speaker.wave.2.fill").font(.subheadline).frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.link)
            .accessibilityIdentifier("read-\(clips[0])")
        }
    }
}

struct PanelHeading: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.headline).accessibilityAddTraits(.isHeader) }
}

struct PanelSwitch: View {
    let title, detail, id: String
    var dot: Color?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    if let dot { Dot(color: dot) }
                    Text(title).font(.body)
                }
                Text(detail).font(.footnote).foregroundStyle(Palette.quiet)
            }
        }
        .tint(Color(red: 0.25, green: 0.55, blue: 0.95))
        .frame(minHeight: 48)
        .accessibilityIdentifier(id)
    }
}

struct PanelAction: View {
    let title: String
    var icon: String?
    let id: String
    var detail: String?
    var chevron = true
    var dot: Color?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let dot { Dot(color: dot) }
                if let icon { Image(systemName: icon).frame(width: 24) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body)
                    if let detail { Text(detail).font(.footnote).foregroundStyle(Palette.quiet) }
                }
                Spacer(minLength: 8)
                if chevron { Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(Palette.quiet) }
            }
            .multilineTextAlignment(.leading)
            .padding(12)
            .frame(minHeight: 48)
            .background(Palette.row, in: .rect(cornerRadius: 10))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Palette.link)
        .accessibilityIdentifier(id)
    }
}

/// A button that floats over the globe.
struct PillButton: View {
    let title, icon, id: String
    var iconOnly = false
    let action: () -> Void

    init(_ title: String, icon: String, id: String, iconOnly: Bool = false, action: @escaping () -> Void) {
        (self.title, self.icon, self.id, self.iconOnly, self.action) = (title, icon, id, iconOnly, action)
    }

    var body: some View {
        Button(action: action) {
            Label { if !iconOnly { Text(title) } } icon: { Image(systemName: icon) }
                .font(.callout.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(Color(red: 9 / 255, green: 17 / 255, blue: 29 / 255).opacity(0.88), in: .capsule)
                .overlay(Capsule().strokeBorder(.white.opacity(0.2)))
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .accessibilityLabel(title)
        .hoverEffect(.lift)
        .accessibilityIdentifier(id)
    }
}
