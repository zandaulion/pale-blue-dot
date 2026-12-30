import SwiftUI

/// The globe, with buttons and at most one panel over it. A panel takes the side of a wide window
/// or the lower part of a narrow one, and Earth moves into the space that is left, so it stays in
/// view and can still be turned.
struct RootView: View {
    @State private var app = AppModel()
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.layoutDirection) private var direction
    @State private var tourControls: CGFloat = 0

    var body: some View {
        let layers = app.scene(systemReduceMotion: systemReduceMotion)
        GeometryReader { window in
            let place = PanelPlace(window, card: app.panel?.isCard ?? false), tourPlace = TourPlace(window, controls: tourControls)
            ZStack {
                GlobeView(model: app.globe, layers: layers, framing: framing(place, tourPlace), events: app.visibleEvents,
                          clouds: app.earth.clouds, pins: app.book.pins, marked: app.marked, tour: app.tour, onTap: app.tapped, onHold: app.held)
                    .ignoresSafeArea()
                #if DEBUG
                if !LaunchScene.isBare { controls(place, layers) }
                #else
                controls(place, layers)
                #endif
                if let tour = app.tour, app.panel == nil {
                    EclipseView(tour: tour, place: tourPlace, controlsHeight: $tourControls).transition(.opacity)
                }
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
            .accessibilityHidden(app.welcoming)
            .overlay { if app.welcoming { WelcomeView().transition(.opacity) } }
            .animation(.easeOut(duration: 0.3), value: app.welcoming)
            #if DEBUG
            .overlay { if WidgetPreview.isWanted { WidgetPreview() } }
            #endif
        }
        .background(.black)
        .environment(app)
        .environment(\.locale, AppLanguage.locale)
        .preferredColorScheme(.dark)
        .tint(Palette.link)
        .task(id: Refresh(active: phase == .active, clouds: app.layers.clouds == .live)) {
            // The store knows what is old enough to fetch again.
            while phase == .active, !Task.isCancelled {
                app.earth.refresh(clouds: app.layers.clouds == .live)
                try? await Task.sleep(for: .seconds(300))
            }
        }
        .onOpenURL(perform: app.open)
        .onChange(of: phase, initial: true) { _, phase in
            app.sound.setForeground(phase == .active)
            if phase != .active {
                app.globe.saveView(app.sceneBefore)
                app.saveTime()
            }
        }
    }

    private struct Refresh: Equatable { let active, clouds: Bool }

    private func framing(_ place: PanelPlace, _ tourPlace: TourPlace) -> SIMD2<Float> {
        guard app.panel != nil else {
            return app.tour.map { tourPlace.framing(controls: tourControls, sky: $0.sky, rightToLeft: direction == .rightToLeft) } ?? .zero
        }
        return place.wide ? SIMD2(direction == .rightToLeft ? -place.covered : place.covered, 0) : SIMD2(0, -place.covered)
    }

    private func controls(_ place: PanelPlace, _ layers: SceneLayers) -> some View {
        VStack {
            HStack(alignment: .top) {
                TimeButton()
                Spacer()
                PillButton(L("companion_settings"), icon: "gearshape.fill", id: "settings", iconOnly: !place.wide) { app.open(.settings) }
            }
            ChallengeBanner()
            Spacer()
            // A panel at the bottom takes the buttons' place.
            if app.tour == nil, place.wide || app.panel == nil {
                if app.showsTimeSlider, !app.exploring { TimeSlider(reduceMotion: layers.reduceMotion) }
                if let journey = app.activeJourney?.journey, app.panel == nil, app.challenge == nil {
                    PillButton("\(L("text_resume")) · \(L(journey.title))", icon: "map", id: "resume-journey") { app.resumeJourney() }
                }
                SkyArrows(globe: app.globe)
                HStack {
                    PillButton(L("companion_today"), icon: "calendar", id: "today") { app.open(.today) }
                    PillButton(L("companion_layers"), icon: "square.3.layers.3d", id: "layers") { app.open(.layers) }
                    PillButton(L("companion_explore"), icon: "safari", id: "explore") { app.open(.explore) }
                }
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

    /// Cards are lower than panels, where they are at the bottom.
    init(_ window: GeometryProxy, card: Bool) {
        let safe = window.size, inset = window.safeAreaInsets
        let fullWidth = max(safe.width + inset.leading + inset.trailing, 1)
        let fullHeight = max(safe.height + inset.top + inset.bottom, 1)
        wide = safe.width >= 600
        width = max(wide ? min(420, safe.width / 2) : safe.width - 2 * Self.margin, 0)
        height = max(wide ? safe.height - 2 * Self.margin : min(fullHeight * (card ? 0.44 : 0.56), safe.height - 2 * Self.margin), 0)
        covered = Float(wide ? (width + Self.margin + inset.trailing) / fullWidth
                        : (height + Self.margin + inset.bottom) / fullHeight)
    }
}
