import AVFoundation
import Observation

/// Talia's recordings, the device's own voice, and music. Each is off until someone turns it on.
/// Port of `kids/TaliaNarrator.kt` and the sound parts of `MainActivity.kt`.
@MainActor @Observable
final class Sound: NSObject {
    /// Reads the lessons, which are recorded in all of the app's languages.
    private(set) var talia: Bool
    /// Reads what no recording can know: live event facts and scores.
    var deviceVoice: Bool {
        didSet {
            store.set(deviceVoice, forKey: "device_narrate_enabled")
            if !deviceVoice { synthesizer.stopSpeaking(at: .immediate) }
        }
    }
    var music: Bool {
        didSet {
            store.set(music, forKey: "music_enabled")
            updateMusic()
        }
    }
    var musicVolume: Float {
        didSet {
            store.set(musicVolume, forKey: "music_volume")
            musicPlayer?.volume = loudness
        }
    }

    @ObservationIgnored private let store: UserDefaults
    @ObservationIgnored private var musicPlayer: AVAudioPlayer?
    @ObservationIgnored private var clip: AVAudioPlayer?
    @ObservationIgnored private var waiting: [URL] = []
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var foreground = false

    init(store: UserDefaults) {
        self.store = store
        talia = store.bool(forKey: "narrate_enabled")
        deviceVoice = store.bool(forKey: "device_narrate_enabled")
        music = store.bool(forKey: "music_enabled")
        musicVolume = store.object(forKey: "music_volume") as? Float ?? 0.4
        super.init()
        synthesizer.delegate = self
    }

    func setTalia(_ on: Bool) {
        talia = on
        store.set(on, forKey: "narrate_enabled")
        if on { play(["enabled"]) } else { stop() }
    }

    /// Music and voices only play while the app is on the screen.
    func setForeground(_ value: Bool) {
        foreground = value
        if !value { stop() }
        updateMusic()
    }

    // MARK: - Voices

    /// Plays recordings one after another, if Talia is on. Their names are the keys of the Android
    /// app's narration/catalog.json.
    func play(_ clips: [String]) {
        stop()
        guard talia else { return }
        waiting = clips.compactMap { name in
            let url = Bundle.main.url(forResource: name, withExtension: "mp3", subdirectory: "narration/\(Self.folder)")
            assert(url != nil, "No recording of \(name)")
            return url
        }
        if !waiting.isEmpty { beginSpeech() }
        playNext()
    }

    /// Reads any text with the device's voice, if that is on.
    func speak(_ text: String) {
        stop()
        guard deviceVoice else { return }
        let words = AVSpeechUtterance(string: text)
        words.voice = AVSpeechSynthesisVoice(language: Self.folder)
        beginSpeech()
        synthesizer.speak(words)
    }

    func stop() {
        let speaking = clip != nil || synthesizer.isSpeaking
        waiting = []
        clip?.stop()
        clip = nil
        synthesizer.stopSpeaking(at: .immediate)
        if speaking { endSpeech() }
    }

    private static let folder = [
        "en": "en-US", "de": "de-DE", "es": "es-ES", "fr": "fr-FR", "hi": "hi-IN", "ja": "ja-JP", "ko": "ko-KR", "zh-Hans": "zh-CN",
    ][AppLanguage.tag] ?? AppLanguage.tag

    private func playNext() {
        clip = nil
        guard !waiting.isEmpty else { return }
        clip = try? AVAudioPlayer(contentsOf: waiting.removeFirst())
        clip?.delegate = self
        if clip?.play() != true { stop() }
    }

    fileprivate func finished(_ player: AVAudioPlayer) {
        guard player === clip else { return } // stopped or replaced meanwhile
        playNext()
        if clip == nil { endSpeech() }
    }

    fileprivate func finishedSpeaking() {
        if clip == nil, !synthesizer.isSpeaking { endSpeech() }
    }

    // MARK: - Music and other apps' sound

    private var loudness: Float { clip != nil || synthesizer.isSpeaking ? musicVolume * 0.25 : musicVolume }

    /// A voice someone asked for is heard with the ringer off, over quieter sound from other apps.
    private func beginSpeech() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: .duckOthers)
        try? session.setActive(true)
        musicPlayer?.setVolume(musicVolume * 0.25, fadeDuration: 0.3)
    }

    private func endSpeech() {
        musicPlayer?.setVolume(musicVolume, fadeDuration: 0.6)
        let session = AVAudioSession.sharedInstance()
        if music, foreground {
            try? session.setCategory(.ambient)
        } else {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    /// Music mixes with other apps' sound and is quiet when the ringer is off.
    private func updateMusic() {
        guard music, foreground else {
            musicPlayer?.pause()
            return
        }
        if musicPlayer == nil, let url = Bundle.main.url(forResource: "ambient_space", withExtension: "mp3") {
            musicPlayer = try? AVAudioPlayer(contentsOf: url)
            musicPlayer?.numberOfLoops = -1
        }
        if clip == nil, !synthesizer.isSpeaking {
            try? AVAudioSession.sharedInstance().setCategory(.ambient)
            try? AVAudioSession.sharedInstance().setActive(true)
        }
        musicPlayer?.volume = loudness
        musicPlayer?.play()
    }
}

extension Sound: AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let ended = ObjectIdentifier(player)
        Task { @MainActor in if let clip, ObjectIdentifier(clip) == ended { finished(clip) } }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in finishedSpeaking() }
    }
}
