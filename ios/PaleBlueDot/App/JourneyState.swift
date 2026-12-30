import GlobeCore
import SwiftUI
import UIKit

extension Journey {
    static let all: [Journey] = {
        guard let url = Bundle.main.url(forResource: "journeys", withExtension: "json"),
              let journeys = try? JSONDecoder().decode([Journey].self, from: Data(contentsOf: url)) else {
            assertionFailure("No journeys")
            return []
        }
        return journeys
    }()
}

/// What a journey says after an answer or an action, before it goes on.
struct JourneyFeedback {
    let title: String?
    let text, clip: String
    /// Set at the end, when only the list of journeys is left to go to.
    var finished = false
}

/// Guided journeys: each step may set the time, turn the globe and show lines. The scene from
/// before comes back at the end.
extension AppModel {
    var activeJourney: (journey: Journey, step: Journey.Step)? {
        guard let active = journeys.active, let journey = Journey.all.first(where: { $0.id == active.journeyId }) else { return nil }
        return (journey, journey.step(active.stepId))
    }

    /// Starts a journey from its beginning. One already under way first gives its scene back.
    func start(_ journey: Journey) {
        if let previous = journeys.active?.previous { restore(previous) }
        journeys.active = .init(journeyId: journey.id, stepId: journey.steps[0].id, previous: capture())
        showStep(openPanel: true)
    }

    func resumeJourney() { showStep(openPanel: true) }

    func answer(_ option: Int) {
        guard let (journey, step) = activeJourney else { return }
        let right = option == step.correct
        say(JourneyFeedback(title: right ? L("text_that_s_the_pattern") : L("text_look_again"),
                            text: L((right ? step.right : step.wrong) ?? "text_continue"),
                            clip: "journey_\(journey.id)_\(step.id)_\(right ? "right" : "wrong")"))
    }

    /// The step's own action: moving time, showing lines, or just going on.
    func act() {
        guard let (_, step) = activeJourney else { return }
        switch step.kind {
        case .advance:
            let hours = step.hours ?? 0
            seek(sceneDate + Double(hours) * 3600)
            say(JourneyFeedback(title: nil, text: L("text_the_scene_moved_1_s_hours_ahead_watch_the_changing_sunlight_on_th", hours),
                                clip: "journey_advance"))
        case .reveal:
            journeyPlates = true
            say(JourneyFeedback(title: nil, text: L("text_the_gold_pb2002_lines_show_a_broad_plate_edge_pattern_some_report"),
                                clip: "journey_reveal"))
        case .ack, .choice: continueJourney()
        }
    }

    func continueJourney() {
        guard let (journey, step) = activeJourney, let previous = journeys.active?.previous else {
            journeyFeedback = nil
            replace(with: .journeys)
            return
        }
        journeyFeedback = nil
        if let next = journey.next(after: step.id) {
            journeys.active?.stepId = next.id
            showStep(openPanel: false)
        } else {
            journeys.completed.insert(journey.id)
            journeys.active = nil
            restore(previous)
            say(JourneyFeedback(title: L(journey.title), text: L("text_1_s_is_in_your_field_notebook", L(journey.title)),
                                clip: "journey_\(journey.id)_complete", finished: true))
        }
    }

    func leaveJourney() {
        journeyFeedback = nil
        if let previous = journeys.active?.previous {
            journeys.active = nil
            restore(previous)
        }
        replace(with: .journeys)
    }

    private func say(_ feedback: JourneyFeedback) {
        journeyFeedback = feedback
        sound.play([feedback.clip])
    }

    private func showStep(openPanel: Bool) {
        guard let (journey, step) = activeJourney else { return }
        journeyFeedback = nil
        if openPanel { open(.journey) }
        if let date = step.date(now: .now) {
            enterTime(date)
        } else if journey.id == "ring_of_fire" {
            exitTime() // recent reports belong to the present
        }
        journeyPlates = journey.id == "ring_of_fire" ? step.showsPlates : nil
        journeyGuides = step.showsGuides
        if let place = recentEvent(step)?.place ?? step.place { globe.camera.fly(to: place) }
        sound.play(["journey_\(journey.id)_\(step.id)"])
    }

    func recentEvent(_ step: Journey.Step) -> EarthEvent? {
        step.recentEvent(earth.feeds.values.flatMap(\.events), nowMs: Int64(Date.now.timeIntervalSince1970 * 1000))
    }

    func capture() -> JourneyProgress.Scene {
        let camera = globe.camera
        return .init(azimuth: camera.azimuth, elevation: camera.elevation, distance: camera.distance,
                     timeMs: exploring ? globe.clock.nowMs() : nil, playing: playing, comparing: observationsInSimulation)
    }

    private func restore(_ scene: JourneyProgress.Scene) {
        journeyPlates = nil
        journeyGuides = false
        returnTo(scene)
    }

    func returnTo(_ scene: JourneyProgress.Scene) {
        globe.camera.restore(azimuth: scene.azimuth, elevation: scene.elevation, distance: scene.distance)
        if let time = scene.timeMs {
            enterTime(Date(timeIntervalSince1970: Double(time) / 1000))
            setPlaying(scene.playing)
        } else {
            exitTime()
        }
        observationsInSimulation = scene.comparing
    }
}

extension Challenge {
    var prompt: String {
        switch self {
        case .daytime: L("text_tap_a_place_where_it_s_daytime")
        case .night: L("text_tap_a_place_where_it_s_night_time")
        case .find(.earthquake): L("text_find_an_earthquake")
        case .find(.volcano): L("text_find_a_volcano")
        case .find(.wildfire): L("text_find_a_wildfire")
        case .find(.storm): L("text_find_a_storm")
        }
    }

    var clip: String {
        switch self {
        case .daytime: "challenge_daytime"
        case .night: "challenge_night"
        case .find(let kind): "challenge_find_\(kind.rawValue)"
        }
    }
}

/// "Find it on the globe": questions until someone stops.
extension AppModel {
    func startChallenge() {
        close()
        score = 0
        challengeNote = nil
        nextChallenge()
    }

    private func nextChallenge(after feedback: [String] = []) {
        var random = SystemRandomNumberGenerator()
        let next = Challenge.next(after: challenge, events: visibleEvents, using: &random)
        challenge = next
        sound.play(feedback + [next.clip])
    }

    func answerChallenge(_ place: LatLon?) {
        guard let challenge else { return }
        guard let place else {
            challengeNote = L("text_tap_on_the_earth_to_answer")
            sound.play(["tap_earth"])
            return
        }
        let right = challenge.isSolved(by: place, sun: Ephemeris.sunDirection(globe.clock.nowMs()), events: visibleEvents,
                                       cameraDistance: globe.camera.distance)
        UINotificationFeedbackGenerator().notificationOccurred(right ? .success : .warning)
        challengeNote = right ? L("text_yes_that_s_right") : L("text_not_quite_take_another_look_and_try_again")
        AccessibilityNotification.Announcement(challengeNote!).post()
        if right {
            score += 1
            nextChallenge(after: ["correct"])
        } else {
            sound.play(["try_again"])
        }
    }

    func stopChallenge() {
        challenge = nil
        let note = score > 0 ? L("text_great_job_challenges_solved_1_s", score) : L("text_challenge_stopped_play_again_anytime")
        challengeNote = note
        if score > 0, !sound.talia { sound.speak(note) } else { sound.play([score > 0 ? "challenge_complete" : "challenge_stopped"]) }
    }
}

/// The question, the score and how the last answer went. Touching it stops the game.
struct ChallengeBanner: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if app.challenge != nil || app.challengeNote != nil {
            Button { if app.challenge == nil { app.challengeNote = nil } else { app.stopChallenge() } } label: {
                VStack(spacing: 6) {
                    if let note = app.challengeNote { Text(note).font(.callout.weight(.semibold)).foregroundStyle(Palette.amber) }
                    if let challenge = app.challenge {
                        Text(L("text_1_s_2_s_tap_to_stop", challenge.prompt, app.score)).font(.callout)
                    }
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(Palette.panel.opacity(0.94), in: .rect(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.panelEdge))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .frame(maxWidth: 420)
            .accessibilityIdentifier("challenge")
            .task(id: app.challenge == nil) {
                // The result of a finished game leaves by itself.
                guard app.challenge == nil else { return }
                try? await Task.sleep(for: .seconds(6))
                if !Task.isCancelled { app.challengeNote = nil }
            }
        }
    }
}
