import Foundation

/// The app's clock: real time with an optional offset, or a held instant that can be played at any
/// rate. A scene captures one value per frame and passes it to all astronomy. Port of
/// `time/SceneClock.kt`.
public final class SceneClock: @unchecked Sendable {
    private let lock = NSLock()
    private let wallMs: @Sendable () -> Int64
    private let elapsedMs: @Sendable () -> Int64

    private var offset: Int64 = 0
    private var held: Int64?
    private var playing = false
    private var playStarted: Int64 = 0
    private var speed = 1.0

    public convenience init() {
        // ContinuousClock keeps counting while the device sleeps, like Android's elapsedRealtime.
        let start = ContinuousClock.now
        self.init(
            wallMs: { Int64((Date().timeIntervalSince1970 * 1000).rounded(.down)) },
            elapsedMs: {
                let d = start.duration(to: .now).components
                return d.seconds * 1000 + d.attoseconds / 1_000_000_000_000_000
            }
        )
    }

    init(wallMs: @escaping @Sendable () -> Int64, elapsedMs: @escaping @Sendable () -> Int64) {
        self.wallMs = wallMs
        self.elapsedMs = elapsedMs
    }

    public var isExploring: Bool { lock.withLock { held != nil } }
    public var isPlaying: Bool { lock.withLock { playing } }
    /// Simulated milliseconds per real millisecond while playing.
    public var rate: Double { lock.withLock { speed } }
    public var offsetMs: Int64 {
        get { lock.withLock { offset } }
        set { lock.withLock { offset = newValue } }
    }

    public func nowMs() -> Int64 { lock.withLock { now() } }

    /// Holds an instant, paused.
    public func enter(_ timeMs: Int64) { lock.withLock { reset(timeMs) } }

    /// Back to real time.
    public func exit() { lock.withLock { reset(nil) } }

    public func seek(_ timeMs: Int64) {
        lock.withLock {
            held = timeMs
            playStarted = elapsedMs()
        }
    }

    public func setRate(_ value: Double) {
        lock.withLock {
            if playing {
                held = now()
                playStarted = elapsedMs()
            }
            speed = value
        }
    }

    public func setPlaying(_ value: Bool) {
        lock.withLock {
            if held == nil || playing == value { return }
            if value { playStarted = elapsedMs() } else { held = now() }
            playing = value
        }
    }

    // Both are called with the lock held.

    private func reset(_ timeMs: Int64?) {
        held = timeMs
        playing = false
        speed = 1
        offset = 0
    }

    private func now() -> Int64 {
        guard let held else { return wallMs() + offset }
        return playing ? held + Int64(Double(elapsedMs() - playStarted) * speed) : held
    }
}
