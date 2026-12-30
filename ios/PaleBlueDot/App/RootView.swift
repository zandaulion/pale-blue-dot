import SwiftUI

/// The globe, with buttons and at most one panel over it. A panel takes the side of a wide window
/// or the lower part of a narrow one, and Earth moves into the space that is left, so it stays in
/// view and can still be turned.
struct RootView: View {
    @State private var app = AppModel()
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        let layers = app.layers.scene(systemReduceMotion: systemReduceMotion)
        GeometryReader { window in
            let place = PanelPlace(window)
            ZStack {
                GlobeView(model: app.globe, layers: layers, framing: framing(place))
                    .ignoresSafeArea()
                controls(place)
                if let panel = app.panel {
                    PanelView(panel: panel, wide: place.wide)
                        .frame(width: place.width, height: place.height)
                        .padding(PanelPlace.margin)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: place.wide ? .trailing : .bottom)
                        .transition(layers.reduceMotion ? .opacity
                            : .move(edge: place.wide ? .trailing : .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.25), value: app.panel)
        }
        .background(.black)
        .environment(app)
        .environment(\.locale, AppLanguage.locale)
        .preferredColorScheme(.dark)
        .tint(Palette.link)
        .onChange(of: phase) { _, phase in
            if phase != .active { app.globe.saveView() }
        }
    }

    private func framing(_ place: PanelPlace) -> SIMD2<Float> {
        guard app.panel != nil else { return .zero }
        return place.wide ? SIMD2(direction == .rightToLeft ? -place.covered : place.covered, 0) : SIMD2(0, -place.covered)
    }

    private func controls(_ place: PanelPlace) -> some View {
        VStack {
            HStack {
                Spacer()
                PillButton(L("companion_settings"), icon: "gearshape.fill", id: "settings") { app.panel = .settings }
            }
            Spacer()
            // A panel at the bottom takes the buttons' place.
            if place.wide || app.panel == nil {
                PillButton(L("companion_layers"), icon: "square.3.layers.3d", id: "layers") { app.panel = .layers }
            }
        }
        .padding(12)
        .padding(.trailing, place.wide && app.panel != nil ? place.width + PanelPlace.margin : 0)
    }
}

/// Where a panel goes in a window, and how much of the window it covers.
struct PanelPlace {
    static let margin: CGFloat = 8
    let wide: Bool
    let width, height: CGFloat
    /// The covered share of the window's width when wide, or of its height.
    let covered: Float

    init(_ window: GeometryProxy) {
        let safe = window.size, inset = window.safeAreaInsets
        let fullWidth = max(safe.width + inset.leading + inset.trailing, 1)
        let fullHeight = max(safe.height + inset.top + inset.bottom, 1)
        wide = safe.width >= 600
        width = max(wide ? min(420, safe.width / 2) : safe.width - 2 * Self.margin, 0)
        height = max(wide ? safe.height - 2 * Self.margin : min(fullHeight * 0.56, safe.height - 2 * Self.margin), 0)
        covered = Float(wide ? (width + Self.margin + inset.trailing) / fullWidth
                        : (height + Self.margin + inset.bottom) / fullHeight)
    }
}
