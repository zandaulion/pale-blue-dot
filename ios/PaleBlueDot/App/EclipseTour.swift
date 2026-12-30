import GlobeCore
import SwiftUI

/// One eclipse being explored: the scene's time stays inside it, and a pin marks where you stand.
/// Space view shows the shadow from space; Sky view adds a close-up of what the pin sees.
/// Port of `EclipseExplorer.kt`.
@MainActor @Observable
final class EclipseTour {
    let eclipse: EclipseCatalog.Eclipse
    /// The eclipses that the previous and next buttons go through, and the places they were chosen for.
    let list: [EclipseCatalog.Eclipse]
    let places: [LatLon]
    let contacts: [EclipseGeometry.Contact]
    /// The part of the timeline before the first contact and after the last is a margin.
    let start, end: Int64

    var pin: LatLon
    fileprivate(set) var sky: Bool
    fileprivate(set) var time: Int64
    fileprivate(set) var playing = false
    /// Minutes per second, or nil to slow down by itself around the maximum of a solar eclipse.
    fileprivate(set) var speed: Int?

    /// What the pin sees over the whole eclipse. Nil while it is being worked out.
    private(set) var summary: String?
    private(set) var placeName: String?
    private var localPeak: Int64?
    /// The path of totality or annularity on the globe.
    private(set) var path: (center: [Float], limits: [Float])?
    /// The Moon's way through Earth's shadow, in Earth radii.
    private(set) var track: [SIMD2<Double>] = []
    @ObservationIgnored private var looking: Task<Void, Never>?

    fileprivate init(_ eclipse: EclipseCatalog.Eclipse, in list: [EclipseCatalog.Eclipse], from places: [LatLon], sky: Bool?) {
        (self.eclipse, self.list, self.places) = (eclipse, list, places)
        let solar = eclipse.kind == .solar
        contacts = solar ? EclipseGeometry.solarContacts(near: eclipse.greatestMs) : EclipseGeometry.lunarContacts(near: eclipse.greatestMs)
        let first = contacts.first?.timeMs ?? eclipse.greatestMs, last = contacts.last?.timeMs ?? eclipse.greatestMs
        let margin = max(15 * 60_000, (last - first) / 12)
        start = first - margin
        end = last + margin
        time = first
        speed = solar ? nil : 5
        self.sky = sky ?? solar
        pin = EclipseGeometry.bestPoint(for: eclipse, among: places)
        look()
        compute()
    }

    var greatest: Int64 { contacts.time(.greatest) ?? eclipse.greatestMs }
    var index: Int { list.firstIndex { $0.greatestMs == eclipse.greatestMs } ?? 0 }
    var minutesPerSecond: Double { speed.map(Double.init) ?? EclipseGeometry.solarPeakSpeed(contacts, time, center: localPeak) }
    /// Views of Earth hold still, so the pin stays put while the shadow moves. Only the lunar Space
    /// view follows a moving body, the Moon seen from Earth's side.
    var followsMoon: Bool { eclipse.kind == .lunar && !sky }

    /// Solar: automatic, 1, 5, 20. Lunar eclipses are slow enough not to need the first.
    fileprivate func changeSpeed() {
        speed = switch speed {
        case nil: 1
        case 1: 5
        case 5: 20
        default: eclipse.kind == .solar ? nil : 1
        }
    }

    /// Works out what the pin sees, once it stays somewhere.
    func look() {
        looking?.cancel()
        let pin = pin
        placeName = CityCatalog.nearest(to: pin).map(\.shortName)
        localPeak = nil
        guard eclipse.kind == .solar else {
            summary = switch EclipseGeometry.localLunar(contacts, pin) {
            case .all: L("eclipse_lunar_here_all")
            case .rising: L("eclipse_lunar_here_rising")
            case .setting: L("eclipse_lunar_here_setting")
            case .partial: L("eclipse_lunar_here_partial")
            case .none: L("eclipse_here_none")
            }
            return
        }
        summary = nil
        let start = start, end = end
        looking = Task { [weak self] in
            let (seen, zone) = await Task.detached(priority: .userInitiated) {
                (EclipseGeometry.localSolar(start, end, pin), ZoneSuggester.suggest(pin))
            }.value
            guard !Task.isCancelled, let self else { return }
            summary = seen.text(zone: zone.flatMap { TimeZone(identifier: $0) } ?? .gmt)
            localPeak = seen.sunAltitudeAtMaxDeg >= -0.5 ? seen.maximum : nil
        }
    }

    /// While the pin is dragged there is no name for where it is.
    func drag(to place: LatLon) {
        looking?.cancel()
        pin = place
        placeName = nil
    }

    private func compute() {
        let start = start, end = end
        if eclipse.kind == .lunar {
            track = stride(from: start, through: end, by: 5 * 60_000).map {
                let shadow = EclipseGeometry.lunarShadow(Ephemeris.at($0))
                return SIMD2(shadow.moonX, shadow.moonY)
            }
        } else if let u1 = contacts.time(.u1), let u4 = contacts.time(.u4) {
            Task { [weak self] in
                let lines = await Task.detached(priority: .userInitiated) { EclipseGeometry.centralPath(u1, u4).lines }.value
                self?.path = lines
            }
        }
    }
}

/// The explorer borrows the clock and the camera, and gives them back when it closes.
extension AppModel {
    func explore(_ eclipse: EclipseCatalog.Eclipse, in list: [EclipseCatalog.Eclipse], from places: [LatLon] = [], sky: Bool? = nil) {
        if sceneBefore == nil { sceneBefore = capture() }
        close()
        showsTimeSlider = false
        let tour = EclipseTour(eclipse, in: list, from: places, sky: sky)
        self.tour = tour
        globe.clock.enter(tour.time)
        globe.clock.setRate(tour.minutesPerSecond * 60)
        globe.camera.idleSpin = false
        exploring = true
        playing = false
        observationsInSimulation = false
        frameTour()
    }

    func leaveTour() {
        guard let before = sceneBefore else { return }
        tour = nil
        sceneBefore = nil // from here on the clock is saved again
        globe.camera.lock = nil
        globe.camera.idleSpin = true
        returnTo(before)
    }

    func stepTour(_ by: Int) {
        guard let tour, tour.list.indices.contains(tour.index + by) else { return }
        let next = tour.list[tour.index + by]
        // The chosen view stays, unless a solar eclipse's Space view leads to a lunar one.
        let sky: Bool? = next.kind == tour.eclipse.kind || tour.sky ? tour.sky : nil
        explore(next, in: tour.list, from: tour.places, sky: sky)
    }

    func seekTour(_ time: Int64) {
        guard let tour else { return }
        globe.clock.seek(min(max(time, tour.start), tour.end))
        tickTour()
    }

    func playTour(_ playing: Bool) {
        guard let tour else { return }
        if playing, globe.clock.nowMs() >= tour.end { globe.clock.seek(tour.start) }
        globe.clock.setPlaying(playing)
        tickTour()
    }

    func changeTourSpeed() {
        tour?.changeSpeed()
        tickTour()
    }

    func showSky(_ sky: Bool) {
        guard let tour else { return }
        tour.sky = sky
        if tour.eclipse.kind == .lunar { frameTour() }
    }

    /// Many times a second while the explorer is open.
    func tickTour() {
        guard let tour else { return }
        let clock = globe.clock
        if clock.isPlaying, clock.nowMs() >= tour.end {
            clock.setPlaying(false)
            clock.seek(tour.end)
        }
        let time = clock.nowMs()
        if tour.time != time { tour.time = time }
        if tour.playing != clock.isPlaying { tour.playing = clock.isPlaying }
        let rate = tour.minutesPerSecond * 60
        if abs(clock.rate - rate) > 0.5 { clock.setRate(rate) }
    }

    func moveTourPin(to place: LatLon) {
        tour?.pin = place
        tour?.look()
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// Turns the still globe so that the pin faces the camera.
    func centerTourPin(distance: Float) {
        guard let tour, !tour.followsMoon else { return }
        let lon = tour.pin.lon * .pi / 180
        globe.camera.restore(azimuth: Float(atan2(-cos(lon), sin(lon)) * 180 / .pi), elevation: Float(tour.pin.lat), distance: distance)
    }

    /// Starting angles for a view: the whole Moon, or the globe with the pin in the middle.
    private func frameTour() {
        guard let tour else { return }
        globe.camera.lock = tour.followsMoon ? MoonScene.lock(globe.clock.nowMs()) : nil
        if tour.followsMoon {
            globe.camera.restore(azimuth: 0, elevation: 0, distance: 8)
        } else {
            centerTourPin(distance: tour.eclipse.kind == .solar ? 4.2 : 7.8)
        }
    }
}

extension EclipseCatalog {
    static let all: [Eclipse] = {
        guard let url = Bundle.main.url(forResource: "eclipses_v1", withExtension: "tsv"),
              let eclipses = try? parse(String(contentsOf: url, encoding: .utf8)) else {
            assertionFailure("No eclipses")
            return []
        }
        return eclipses
    }()
}

// MARK: - Texts

extension EclipseCatalog.Eclipse {
    var date: Date { Date(timeIntervalSince1970: Double(greatestMs) / 1000) }
    var day: String { date.formatted(.dateTime.year().month(.abbreviated).day().locale(AppLanguage.locale)) }

    var name: String {
        switch (kind, type) {
        case (.solar, .total): L("eclipse_total_solar")
        case (.solar, .annular): L("eclipse_annular_solar")
        case (.solar, .hybrid): L("eclipse_hybrid_solar")
        case (.solar, _): L("eclipse_partial_solar")
        case (.lunar, .total): L("eclipse_total_lunar")
        case (.lunar, .partial): L("eclipse_partial_lunar")
        case (.lunar, _): L("eclipse_penumbral_lunar")
        }
    }

    /// One line on how long or how deep it is.
    var summary: String? {
        func lasting(_ key: String, _ seconds: Int?) -> String? { seconds.map { L(key, duration(Int64($0) * 1000)) } }
        switch (kind, type) {
        case (.solar, .partial):
            // NASA gives the share of the Sun's diameter; show the area covered.
            return L("eclipse_summary_partial_solar", percent(EclipseGeometry.discOverlap(1, 1, 2 - 2 * magnitude)))
        case (.solar, .annular): return lasting("eclipse_summary_annularity", durationS)
        case (.solar, _): return lasting("eclipse_summary_totality", durationS)
        case (.lunar, .total): return lasting("eclipse_summary_lunar_total", durationS)
        case (.lunar, .partial): return lasting("eclipse_summary_lunar_partial", partialS)
        case (.lunar, _): return lasting("eclipse_summary_penumbral", penumbralS)
        }
    }
}

extension EclipseTour {
    var phase: String {
        func inside(_ a: EclipseGeometry.ContactKind, _ b: EclipseGeometry.ContactKind) -> Bool {
            guard let a = contacts.time(a), let b = contacts.time(b) else { return false }
            return (a...b).contains(time)
        }
        let name = if let p1 = contacts.time(.p1), time < p1 { "eclipse_phase_before" }
            else if let p4 = contacts.time(.p4), time > p4 { "eclipse_phase_after" }
            else if eclipse.kind == .solar {
                !inside(.u1, .u4) ? "eclipse_phase_partial"
                    : EclipseGeometry.shadow(Ephemeris.at(time)).umbraAtCenter > 0 ? "eclipse_phase_central_total" : "eclipse_phase_central_annular"
            }
            else if inside(.u2, .u3) { "eclipse_phase_totality" }
            else if inside(.u1, .u4) { "eclipse_phase_partial" }
            else { "eclipse_phase_penumbral" }
        return L(name)
    }

    var fromGreatest: String {
        let offset = time - greatest
        if abs(offset) < 60_000 { return L("eclipse_at_greatest") }
        return L(offset < 0 ? "eclipse_before_greatest" : "eclipse_after_greatest", duration(abs(offset)))
    }

    var speedText: String { L(speed == nil ? "eclipse_speed_auto" : "eclipse_speed", max(Int(minutesPerSecond.rounded()), 1)) }

    var whereText: String {
        if let placeName { return L("eclipse_observer_near", placeName) }
        func angle(_ value: Double, _ plus: String, _ minus: String) -> String {
            abs(value).formatted(.number.precision(.fractionLength(1)).locale(AppLanguage.locale)) + "°" + (value >= 0 ? plus : minus)
        }
        return "\(angle(pin.lat, "N", "S")) \(angle(pin.lon, "E", "W"))"
    }

    /// What the pin sees at this moment.
    var hereText: String {
        let bodies = Ephemeris.at(time)
        if eclipse.kind == .solar {
            let view = EclipseGeometry.solarView(bodies, pin)
            return view.sunAltitudeDeg < -0.5 ? L("eclipse_here_sun_below")
                : L("eclipse_here_sun_covered", percent(view.obscuration), Int(view.sunAltitudeDeg.rounded()))
        }
        let altitude = EclipseGeometry.moonAltitudeDeg(bodies, pin)
        return altitude < -0.5 ? L("eclipse_here_moon_below") : L("eclipse_here_moon_up", Int(altitude.rounded()))
    }

    var hint: String {
        if followsMoon { return L("eclipse_lunar_space_hint") }
        return summary ?? L("eclipse_here_working")
    }
}

private extension EclipseGeometry.LocalCircumstances {
    func text(zone: TimeZone) -> String {
        guard let maximum, sunAltitudeAtMaxDeg >= -0.5 else { return L("eclipse_here_none") }
        func clock(_ ms: Int64) -> String {
            var style = Date.FormatStyle(locale: AppLanguage.locale).hour().minute().timeZone()
            style.timeZone = zone
            return Date(timeIntervalSince1970: Double(ms) / 1000).formatted(style)
        }
        guard let centralDurationMs, let centralBegin else { return L("eclipse_here_partial", percent(maxObscuration), clock(maximum)) }
        return L(total ? "eclipse_here_total" : "eclipse_here_annular", duration(centralDurationMs), clock(centralBegin))
    }
}

private func percent(_ value: Double) -> String {
    value.formatted(.percent.precision(.fractionLength(0)).locale(AppLanguage.locale))
}

/// The second number keeps two digits, so that a running text keeps its width: "7 min 09 s".
private func duration(_ ms: Int64) -> String {
    let s = Int(ms / 1000)
    func two(_ n: Int) -> String { String(format: "%02d", locale: AppLanguage.locale, n) }
    if s >= 3600 { return L("eclipse_hours_minutes", s / 3600, two(s % 3600 / 60)) }
    if s >= 60 { return L("eclipse_minutes_seconds", s / 60, two(s % 60)) }
    return L("eclipse_seconds", s)
}
