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

    private var title: String {
        switch panel {
        case .layers: L("companion_layers")
        case .settings: L("companion_settings")
        case .guide: L("text_guide")
        case .events: L("text_current_events")
        case .event: app.event?.kind.label ?? ""
        case .station: L("text_iss")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch panel {
                    case .layers: LayersPanel()
                    case .settings: SettingsPanel()
                    case .guide: GuidePanel()
                    case .events: EventsPanel()
                    case .event: EventPanel()
                    case .station: StationPanel()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(EdgeInsets(top: 4, leading: 20, bottom: 24, trailing: 20))
            }
            .id("\(panel)\(panel == .event ? app.event?.id ?? "" : "")") // a new panel starts at its top
            .accessibilityIdentifier("panel-\(panel.rawValue)")
        }
        .foregroundStyle(.white)
        .background(Palette.panel, in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Palette.panelEdge))
        .accessibilityAction(.escape) { app.panel = nil }
        .onAppear { titleFocused = true }
        .onChange(of: panel) { titleFocused = true }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 18, style: .continuous) }

    private var header: some View {
        HStack {
            Text(title)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)
            Spacer()
            Button { app.panel = nil } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .foregroundStyle(Palette.quiet)
            .accessibilityLabel(L("companion_close"))
            .accessibilityIdentifier("close-panel")
            .keyboardShortcut(.cancelAction)
        }
        .padding(EdgeInsets(top: 10, leading: 20, bottom: 2, trailing: 8))
        .contentShape(.rect)
        .gesture(DragGesture().onEnded { drag in
            if !wide, drag.translation.height > 60 { app.panel = nil }
        })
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
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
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
    let action: () -> Void

    init(_ title: String, icon: String, id: String, action: @escaping () -> Void) {
        (self.title, self.icon, self.id, self.action) = (title, icon, id, action)
    }

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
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
        .hoverEffect(.lift)
        .accessibilityIdentifier(id)
    }
}
