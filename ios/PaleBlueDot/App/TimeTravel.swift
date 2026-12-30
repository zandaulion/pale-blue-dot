import GlobeCore
import SwiftUI

/// Another moment than now: a slider that moves up to a day and springs back, and "Explore time",
/// which holds the scene at a chosen date.
extension AppModel {
    private static let activeKey = "explore_time_active", timeKey = "explore_time_ms"

    var sceneDate: Date {
        _ = timeChanges
        return Date(timeIntervalSince1970: Double(globe.clock.nowMs()) / 1000)
    }

    func enterTime(_ date: Date = .now) {
        showsTimeSlider = false
        observationsInSimulation = false
        globe.clock.enter(Int64(date.timeIntervalSince1970 * 1000))
        timeChanged()
    }

    func exitTime() {
        globe.clock.exit()
        timeChanged()
    }

    func seek(_ date: Date) {
        globe.clock.seek(Int64(date.timeIntervalSince1970 * 1000))
        timeChanged()
    }

    func setPlaying(_ value: Bool) {
        globe.clock.setPlaying(value)
        timeChanged()
    }

    /// Hours from now, while the slider is held.
    func scrub(_ hours: Double) {
        globe.clock.offsetMs = Int64(hours * 3_600_000)
        timeChanges += 1
    }

    private func timeChanged() {
        exploring = globe.clock.isExploring
        playing = globe.clock.isPlaying
        timeChanges += 1
        saveTime()
    }

    func saveTime() {
        // An eclipse only borrows the clock.
        let held = sceneBefore.map(\.timeMs) ?? (globe.clock.isExploring ? globe.clock.nowMs() : nil)
        store.set(held != nil, forKey: Self.activeKey)
        if let held { store.set(held, forKey: Self.timeKey) }
    }

    func restoreTime() {
        if store.bool(forKey: Self.activeKey), let ms = store.object(forKey: Self.timeKey) as? Int64 { globe.clock.enter(ms) }
        exploring = globe.clock.isExploring
    }
}

/// Shows the scene's time and opens the way to change it. Below it, any eclipse at that time.
struct TimeButton: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        TimelineView(.periodic(from: .now, by: app.tour == nil ? 1 : 0.25)) { _ in
            let date = app.sceneDate
            VStack(alignment: .leading, spacing: 6) {
                PillButton(label(date), icon: "clock", id: "time") {
                    if app.tour != nil { return }
                    if app.exploring { app.open(.time) } else { app.showsTimeSlider.toggle() }
                }
                .accessibilityHint(L("text_time_controls"))
                if app.tour == nil, let eclipse = eclipse(date) {
                    Text(eclipse.text)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(eclipse.color)
                        .shadow(color: .black, radius: 3)
                        .padding(.leading, 12)
                        .accessibilityIdentifier("eclipse")
                }
            }
        }
    }

    private func label(_ date: Date) -> String {
        let format = Date.FormatStyle(locale: AppLanguage.locale).month(.abbreviated).day().hour().minute()
        if app.exploring { return L("text_simulated_1_s", date.formatted(format.year())) }
        let hours = Double(app.globe.clock.offsetMs) / 3_600_000
        if hours == 0 { return L("text_time_now") }
        let offset = hours.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always()).locale(AppLanguage.locale))
        return "\(date.formatted(format)) (\(offset) h)"
    }

    private func eclipse(_ date: Date) -> (text: String, color: Color)? {
        switch EclipseState.detect(Int64(date.timeIntervalSince1970 * 1000)) {
        case .none: nil
        case .solar: (L("text_solar_eclipse"), Color(red: 1, green: 0.75, blue: 0))
        case .lunar: (L("text_lunar_eclipse"), Color(red: 0.68, green: 0.85, blue: 0.9))
        case .nearSolar: (L("text_near_solar_eclipse"), Color(red: 0.75, green: 0.63, blue: 0.35))
        case .nearLunar: (L("text_near_lunar_eclipse"), Color(red: 0.5, green: 0.62, blue: 0.7))
        }
    }
}

/// Moves time while it is held, and lets it run back to now.
struct TimeSlider: View {
    let reduceMotion: Bool
    @Environment(AppModel.self) private var app
    @State private var hours = 0.0
    @State private var release: Task<Void, Never>?

    var body: some View {
        Slider(value: Binding { hours } set: { move($0) }, in: -24...24) { held in
            app.globe.camera.noteInteraction()
            release?.cancel()
            if !held { release = Task { await springBack() } }
        }
        .tint(Palette.amber)
        .frame(maxWidth: 420)
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
        .background(Palette.panel.opacity(0.85), in: .capsule)
        .environment(\.layoutDirection, .leftToRight) // time runs the same way in every language here
        .accessibilityLabel(L("text_move_time_up_to_24_hours_before_or_after_now"))
        .accessibilityIdentifier("time-slider")
        .onDisappear {
            release?.cancel()
            if !app.exploring { app.scrub(0) }
        }
    }

    private func move(_ value: Double) {
        hours = value
        app.scrub(value)
    }

    private func springBack() async {
        let isNew = app.discover(.timeTraveler)
        let from = hours, start = Date.now
        while !reduceMotion {
            let t = Date.now.timeIntervalSince(start)
            guard t < 1, !Task.isCancelled else { break }
            move(from * pow(1 - t, 4))
            try? await Task.sleep(for: .milliseconds(16))
        }
        guard !Task.isCancelled else { return }
        move(0)
        if isNew { app.show(Lesson(kind: .time, place: nil, isNew: true)) }
        try? await Task.sleep(for: .seconds(4))
        if !Task.isCancelled { app.showsTimeSlider = false }
    }
}
