import GlobeCore
import SwiftUI

/// Where the explorer's two cards go in a window. The globe sits in what they leave.
struct TourPlace {
    static let margin: CGFloat = 8
    /// The time and Settings buttons along the top.
    private static let top: CGFloat = 56
    /// The controls are at the trailing side instead of the bottom.
    let wide: Bool
    /// A phone on its side is too low for both cards in one column, so the sky goes to the leading side.
    let low: Bool
    let cardWidth, skyWidth, skyTop, skyHeight, controlsLimit: CGFloat
    private let full: CGSize, inset: EdgeInsets

    init(_ window: GeometryProxy, controls: CGFloat) {
        let safe = window.size, gap = Self.margin
        inset = window.safeAreaInsets
        full = CGSize(width: max(safe.width + inset.leading + inset.trailing, 1), height: max(safe.height + inset.top + inset.bottom, 1))
        wide = safe.width >= 600 && safe.width > safe.height
        low = wide && safe.height < 560
        cardWidth = max(wide ? min(400, safe.width / 2) : min(safe.width - 2 * gap, 560), 0)
        skyWidth = low ? min(safe.width - cardWidth - 3 * gap, 260) * 0.8 : cardWidth
        skyTop = Self.top + gap
        let room = wide && !low ? safe.height - skyTop - controls - 2 * gap : low ? safe.height - skyTop - gap : safe.height * 0.33
        skyHeight = max(room, 120)
        controlsLimit = max(wide ? safe.height - 2 * gap - (low ? Self.top : Self.top + 160) : safe.height * 0.55, 0)
    }

    func framing(controls: CGFloat, sky: Bool, rightToLeft: Bool) -> SIMD2<Float> {
        if wide {
            let trailing = cardWidth + Self.margin + inset.trailing
            let leading = low && sky ? skyWidth + Self.margin + inset.leading : 0
            let shift = Float((trailing - leading) / full.width)
            return SIMD2(rightToLeft ? -shift : shift, 0)
        }
        let top = inset.top + (sky ? skyTop + skyHeight : Self.top), bottom = full.height - inset.bottom - Self.margin - controls
        return SIMD2(0, Float((top + bottom) / full.height) - 1)
    }
}

/// The explorer's cards: what the pin sees, and the controls.
struct EclipseView: View {
    let tour: EclipseTour
    let place: TourPlace
    @Binding var controlsHeight: CGFloat
    @Environment(AppModel.self) private var app

    #if targetEnvironment(simulator)
    private static let interval = 0.25 // see GlobeView's frame rate
    #else
    private static let interval = 1.0 / 30
    #endif

    var body: some View {
        ZStack {
            if tour.sky {
                EclipseSky(tour: tour)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(Palette.panelEdge))
                    .frame(width: place.skyWidth, height: place.skyHeight)
                    .padding(.top, place.skyTop)
                    .padding(.horizontal, TourPlace.margin)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: place.low ? .topLeading : place.wide ? .topTrailing : .top)
                    .transition(.opacity)
            }
            ViewThatFits(in: .vertical) {
                controls
                ScrollView { controls }
            }
            .background(Palette.panel.opacity(0.92), in: shape)
            .overlay(shape.strokeBorder(Palette.panelEdge))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { controlsHeight = $0 }
            .frame(width: place.cardWidth)
            .frame(maxHeight: place.controlsLimit, alignment: .bottom)
            .padding(TourPlace.margin)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: place.wide ? .bottomTrailing : .bottom)
        }
        .foregroundStyle(.white)
        .task {
            while !Task.isCancelled {
                app.tickTour()
                try? await Task.sleep(for: .seconds(Self.interval))
            }
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 18, style: .continuous) }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 0) {
                Text("\(tour.eclipse.name) · \(tour.eclipse.day)")
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("eclipse-title")
                Spacer(minLength: 4)
                if tour.list.count > 1 {
                    icon("chevron.backward", L("eclipse_prev"), id: "previous-eclipse") { app.stepTour(-1) }.disabled(tour.index == 0)
                    icon("chevron.forward", L("eclipse_next"), id: "next-eclipse") { app.stepTour(1) }
                        .disabled(tour.index == tour.list.count - 1)
                }
                icon("xmark", L("eclipse_close"), id: "leave-eclipse") { app.leaveTour() }.keyboardShortcut(.cancelAction)
            }
            // Equal digits, so that the running time does not shift the line.
            Text("\(tour.phase)\n\(tour.fromGreatest)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Palette.amber)
                .accessibilityIdentifier("eclipse-phase")
            EclipseTimeline(tour: tour).padding(.trailing, 8)
            HStack(spacing: 6) {
                button(L("eclipse_jump_start"), id: "to-start", icon: "backward.end.fill") { app.seekTour(tour.contacts.first?.timeMs ?? tour.start) }
                button(L(tour.playing ? "eclipse_pause" : "eclipse_play"), id: "play-eclipse", icon: tour.playing ? "pause.fill" : "play.fill") {
                    app.playTour(!tour.playing)
                }
                button(L(tour.speed == nil ? "eclipse_speed_auto_description" : "eclipse_speed_description", max(Int(tour.minutesPerSecond.rounded()), 1)),
                       id: "speed", text: tour.speed == nil ? L("eclipse_speed_auto_short") : tour.speedText) { app.changeTourSpeed() }
                button(L("eclipse_jump_greatest"), id: "to-greatest", text: L("eclipse_mark_greatest")) { app.seekTour(tour.greatest) }
                button(L(tour.sky ? "eclipse_view_space_description" : "eclipse_view_sky_description"), id: "sky",
                       text: L(tour.sky ? "eclipse_view_space" : "eclipse_view_sky"), icon: tour.sky ? "globe" : "binoculars.fill", strong: true) {
                    withAnimation(.easeOut(duration: 0.25)) { app.showSky(!tour.sky) }
                }
            }
            .padding(.trailing, 8) // the card's own margin is narrower there, for the round buttons at the top
            // Touching where you stand brings the pin back to the middle.
            Button { app.centerTourPin(distance: app.globe.camera.distance) } label: {
                Text("\(tour.whereText)\n\(tour.hereText)")
                    .font(.subheadline.monospacedDigit())
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(L("eclipse_observer_hint"))
            .accessibilityIdentifier("eclipse-here")
            PanelText(tour.hint).font(.footnote)
            if tour.eclipse.kind == .lunar, tour.sky { legend }
        }
        .padding(EdgeInsets(top: 6, leading: 16, bottom: 12, trailing: 8))
    }

    /// The colours on the globe that show where a lunar eclipse is seen.
    private var legend: some View {
        HStack(spacing: 12) {
            item(Circle().fill(Color(red: 0.96, green: 0.65, blue: 0.36)), "eclipse_lunar_legend_all")
            item(Circle().fill(Color(red: 0.51, green: 0.73, blue: 0.96)), "eclipse_lunar_legend_edge")
            item(Circle().strokeBorder(Color(red: 1, green: 0.96, blue: 0.83), lineWidth: 1.5), "eclipse_lunar_legend_now")
        }
        .font(.caption)
        .foregroundStyle(Palette.quiet)
    }

    private func item(_ mark: some View, _ name: String) -> some View {
        HStack(spacing: 5) {
            mark.frame(width: 9, height: 9)
            Text(L(name))
        }
        .accessibilityElement(children: .combine)
    }

    private func icon(_ image: String, _ name: String, id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: image).font(.headline).frame(width: 44, height: 44).contentShape(.rect) }
            .foregroundStyle(Palette.quiet)
            .accessibilityLabel(name)
            .accessibilityIdentifier(id)
    }

    private func button(_ name: String, id: String, text: String? = nil, icon: String? = nil, strong: Bool = false,
                        _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon) }
                if let text { Text(text).lineLimit(1).minimumScaleFactor(0.6) }
            }
            .font(.footnote.weight(strong ? .bold : .medium))
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(strong ? Palette.link : Palette.row, in: .rect(cornerRadius: strong ? 22 : 10))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(strong ? Palette.panel : Palette.link)
        .accessibilityLabel(name)
        .accessibilityIdentifier(id)
    }
}

/// One eclipse from before its start until after its end: bands for the phases, marks at the
/// contacts, and a thumb. Port of `EclipseTimelineView.kt`.
struct EclipseTimeline: View {
    let tour: EclipseTour
    @Environment(AppModel.self) private var app
    @State private var held = false
    private static let pad: CGFloat = 14

    var body: some View {
        // Read here: the drawing closure's local functions are outside the main actor.
        let time = tour.time, start = tour.start, end = tour.end, contacts = tour.contacts, isLunar = tour.eclipse.kind == .lunar
        let pad = Self.pad
        GeometryReader { area in
            Canvas { context, size in
                let y: CGFloat = 16, h: CGFloat = 8, width = size.width
                func x(_ time: Int64) -> CGFloat {
                    let share = Double(min(max(time, start), end) - start) / Double(max(end - start, 1))
                    return pad + (width - 2 * pad) * share
                }
                func band(_ from: CGFloat, _ to: CGFloat, _ color: Color) {
                    context.fill(Path(roundedRect: CGRect(x: from, y: y - h / 2, width: max(to - from, 0), height: h), cornerRadius: h / 2), with: .color(color))
                }
                func band(_ from: EclipseGeometry.ContactKind, _ to: EclipseGeometry.ContactKind, _ color: Color) {
                    guard let a = contacts.time(from), let b = contacts.time(to) else { return }
                    band(x(a), x(b), color)
                }
                band(pad, width - pad, Color(red: 0.63, green: 0.7, blue: 0.8).opacity(0.27))
                if isLunar {
                    band(.p1, .p4, Color(red: 0.38, green: 0.44, blue: 0.54))
                    band(.u1, .u4, Color(red: 0.65, green: 0.36, blue: 0.24))
                    band(.u2, .u3, Color(red: 0.84, green: 0.29, blue: 0.15))
                } else {
                    band(.p1, .p4, Color(red: 0.42, green: 0.5, blue: 0.62))
                    band(.u1, .u4, Color(red: 1, green: 0.75, blue: 0.31))
                }
                for contact in contacts {
                    let at = x(contact.timeMs)
                    context.stroke(Path { $0.move(to: CGPoint(x: at, y: y - h)); $0.addLine(to: CGPoint(x: at, y: y + h)) },
                                   with: .color(.white.opacity(0.75)), lineWidth: 1.5)
                    let key: String? = switch contact.kind {
                    case .p1: "eclipse_mark_start"
                    case .greatest: "eclipse_mark_greatest"
                    case .p4: "eclipse_mark_end"
                    default: nil
                    }
                    guard let key else { continue }
                    let label = context.resolve(Text(L(key)).font(.caption2).foregroundStyle(Palette.quiet))
                    let half = label.measure(in: size).width / 2
                    context.draw(label, at: CGPoint(x: min(max(at, half), width - half), y: y + h + 3), anchor: .top)
                }
                func dot(_ r: CGFloat, _ color: Color) {
                    let at = x(time)
                    context.fill(Path(ellipseIn: CGRect(x: at - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(color))
                }
                dot(9, .white)
                dot(4, Palette.panel)
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                if !held {
                    held = true
                    app.playTour(false)
                }
                let share = (drag.location.x - Self.pad) / max(area.size.width - 2 * Self.pad, 1)
                app.seekTour(tour.start + Int64(Double(tour.end - tour.start) * min(max(share, 0), 1)))
            }.onEnded { _ in held = false })
        }
        .frame(height: 48)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement()
        .accessibilityLabel(L("eclipse_timeline_description"))
        .accessibilityValue(tour.fromGreatest)
        .accessibilityAdjustableAction { direction in
            let step = (tour.end - tour.start) / 60
            app.seekTour(tour.time + (direction == .increment ? step : -step))
        }
        .accessibilityIdentifier("eclipse-timeline")
    }
}

/// Solar: the Sun and Moon at their true sizes as seen from the pin, zenith up, in a sky that darkens.
/// Lunar: the Moon's way through Earth's shadow, north up. Port of `EclipseSkyView.kt`.
struct EclipseSky: View {
    let tour: EclipseTour

    var body: some View {
        let bodies = Ephemeris.at(tour.time), pin = tour.pin, isSolar = tour.eclipse.kind == .solar
        let slow = tour.speed == nil && tour.minutesPerSecond < 4.95
        Canvas { context, size in
            if isSolar {
                solar(EclipseGeometry.solarView(bodies, pin), &context, size)
            } else {
                lunar(EclipseGeometry.lunarShadow(bodies), isUp: EclipseGeometry.moonAltitudeDeg(bodies, pin) >= -0.5, &context, size)
            }
        }
        .overlay(alignment: .bottom) {
            Text(tour.speedText)
                .font(.caption.monospacedDigit())
                .foregroundStyle(slow ? Palette.amber : Palette.quiet)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color(red: 0.05, green: 0.08, blue: 0.13).opacity(0.6), in: .capsule)
                .overlay(Capsule().strokeBorder((slow ? Palette.amber : Palette.link).opacity(0.4)))
                .padding(.bottom, 10)
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement()
        .accessibilityLabel(L(tour.eclipse.kind == .solar ? "eclipse_sky_description" : "eclipse_sky_lunar_description"))
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("eclipse-sky")
    }

    private static func circle(_ c: CGPoint, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    }

    private static func glow(_ colors: [(CGFloat, Color)], _ c: CGPoint, _ r: CGFloat) -> GraphicsContext.Shading {
        .radialGradient(Gradient(stops: colors.map { .init(color: $0.1, location: $0.0) }), center: c, startRadius: 0, endRadius: r)
    }

    private static func mix(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ t: Double) -> Color {
        let c = a + (b - a) * min(max(t, 0), 1)
        return Color(red: c.x, green: c.y, blue: c.z)
    }

    private static let dash = StrokeStyle(lineWidth: 1.5, dash: [6, 5])
    private static let faint = Color(red: 0.82, green: 0.86, blue: 0.92).opacity(0.6)
    private static let night = SIMD3(0.027, 0.043, 0.10)

    private func solar(_ view: EclipseGeometry.SolarView, _ context: inout GraphicsContext, _ size: CGSize) {
        let area = Path(CGRect(origin: .zero, size: size))
        let c = CGPoint(x: size.width / 2, y: size.height / 2), scale = min(size.width, size.height) * 0.2 / view.sunRadius
        let isUp = view.sunAltitudeDeg > -0.5
        // The sky dims steadily as the Sun is covered, and turns to night at totality.
        let dark = !isUp || view.isTotal ? 1 : 0.85 * pow(view.obscuration, 1.5)
        context.fill(area, with: .color(Self.mix(SIMD3(0.25, 0.46, 0.71), Self.night, dark)))
        let horizon = c.y + view.sunAltitudeDeg * .pi / 180 * scale
        if horizon < size.height {
            context.fill(Path(CGRect(x: 0, y: max(horizon, 0), width: size.width, height: size.height)), with: .color(Color(red: 0.10, green: 0.13, blue: 0.12)))
        }
        let sun = view.sunRadius * scale, moonRadius = view.moonRadius * scale
        let moon = Self.circle(CGPoint(x: c.x + view.moonX * scale, y: c.y - view.moonY * scale), moonRadius)
        let shade = GraphicsContext.Shading.color(Self.mix(SIMD3(0.086, 0.10, 0.14), Self.night, dark))
        if view.isTotal {
            // The Moon stands black before the corona.
            context.fill(Self.circle(c, sun * 3.2), with: Self.glow([(0.3, Color(red: 0.96, green: 0.97, blue: 1).opacity(0.92)),
                                                                    (0.5, Color(red: 0.75, green: 0.82, blue: 1).opacity(0.35)),
                                                                    (1, Color(red: 0.75, green: 0.82, blue: 1).opacity(0))], c, sun * 3.2))
            context.fill(moon, with: shade)
        } else {
            let warm = Color(red: 1, green: 0.94, blue: 0.78)
            context.fill(Self.circle(c, sun * 1.7), with: Self.glow([(1 / 1.7, warm.opacity(0.35 * (1 - dark))), (1, warm.opacity(0))], c, sun * 1.7))
            context.fill(Self.circle(c, sun), with: Self.glow([(0, Color(red: 1, green: 0.99, blue: 0.92)), (0.75, Color(red: 1, green: 0.90, blue: 0.63)),
                                                              (1, Color(red: 0.95, green: 0.67, blue: 0.31))], c, sun))
            // By day the Moon is lost in the sky: only the part before the Sun shows, and a faint
            // outline tells where the rest is.
            var clipped = context
            clipped.clip(to: Self.circle(c, sun))
            clipped.fill(moon, with: shade)
            context.stroke(moon, with: .color(Self.faint), style: Self.dash)
        }
        if !isUp { context.fill(area, with: .color(Color(red: 0.02, green: 0.03, blue: 0.07).opacity(0.6))) }
    }

    private func lunar(_ shadow: EclipseGeometry.LunarShadow, isUp: Bool, _ context: inout GraphicsContext, _ size: CGSize) {
        let area = Path(CGRect(origin: .zero, size: size)), c = CGPoint(x: size.width / 2, y: size.height / 2)
        context.fill(area, with: .color(Self.mix(Self.night, Self.night, 0)))
        let scale = min(size.width, size.height) * 0.44 / shadow.penumbraRadius
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: c.x + x * scale, y: c.y - y * scale) }
        let outer = shadow.penumbraRadius * scale, inner = max(shadow.umbraRadius * scale, 1)
        context.fill(Self.circle(c, outer), with: .color(Color(red: 0.59, green: 0.63, blue: 0.73).opacity(0.18)))
        context.fill(Self.circle(c, inner), with: .color(Color(red: 0.37, green: 0.13, blue: 0.07).opacity(0.47)))
        context.stroke(Self.circle(c, outer), with: .color(Color(red: 0.67, green: 0.71, blue: 0.80).opacity(0.47)), lineWidth: 1.5)
        context.stroke(Self.circle(c, inner), with: .color(Color(red: 0.86, green: 0.47, blue: 0.31).opacity(0.67)), lineWidth: 1.5)
        context.stroke(Path { $0.addLines(tour.track.map { at($0.x, $0.y) }) }, with: .color(Self.faint), style: Self.dash)

        let moon = Self.circle(at(shadow.moonX, shadow.moonY), shadow.moonRadius * scale)
        var clipped = context
        clipped.clip(to: moon)
        clipped.fill(moon, with: .color(Color(red: 0.83, green: 0.82, blue: 0.78)))
        // Darker toward the umbra, and copper red inside it.
        let black = Color(red: 0.04, green: 0.05, blue: 0.08)
        clipped.fill(Self.circle(c, outer), with: Self.glow([(min(inner / outer, 1), black.opacity(0.73)), (1, black.opacity(0))], c, outer))
        clipped.fill(Self.circle(c, inner), with: Self.glow([(0, Color(red: 0.36, green: 0.11, blue: 0.05)), (1, Color(red: 0.66, green: 0.26, blue: 0.13))], c, inner))
        context.stroke(moon, with: .color(Color(red: 0.92, green: 0.92, blue: 0.88).opacity(0.78)), lineWidth: 1.5)

        func label(_ text: String, _ at: CGPoint, _ anchor: UnitPoint) {
            context.draw(Text(text).font(.caption).foregroundStyle(Palette.quiet), at: at, anchor: anchor)
        }
        label(L("eclipse_sky_umbra"), CGPoint(x: c.x, y: c.y - inner + 5), .top)
        label(L("eclipse_sky_penumbra"), CGPoint(x: c.x, y: c.y - outer + 5), .top)
        label(L("eclipse_sky_north") + " ↑", CGPoint(x: 10, y: 8), .topLeading)
        if !isUp { context.fill(area, with: .color(Color(red: 0.02, green: 0.03, blue: 0.07).opacity(0.55))) }
    }
}
