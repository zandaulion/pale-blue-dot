import GlobeCore
import ImageIO
import Observation
import UIKit

/// Fetches and keeps the live data: event reports and the clouds. Port of `data/EarthRepository.kt`.
/// Everything is saved, so the last copy still shows without a connection.
@MainActor @Observable
final class EarthStore {
    enum State { case notLoaded, loading, ready, stale, unavailable }

    struct Feed {
        var state = State.notLoaded
        var events: [EarthEvent] = []
        var fetchedAt: Date?
    }

    struct Clouds: Sendable {
        /// The day of the picture, UTC, as 2026-12-29.
        let date: String
        let fetchedAt: Date
        let cover: [UInt8]
    }

    private(set) var feeds = Dictionary(uniqueKeysWithValues: EarthEvent.Kind.allCases.map { ($0, Feed()) })
    private(set) var clouds: Clouds?
    private(set) var cloudState = State.notLoaded
    /// UI tests do not use the network.
    @ObservationIgnored var online = true
    @ObservationIgnored private var fetching: Set<EarthEvent.Kind> = []
    @ObservationIgnored private var fetchingClouds = false

    private static let eventsAge: TimeInterval = 30 * 60, cloudsAge: TimeInterval = 6 * 60 * 60

    /// Fetches what is missing or old. `force` is for a person who asks again.
    func refresh(clouds wanted: Bool, force: Bool = false) {
        guard online else { return }
        for kind in EarthEvent.Kind.allCases { Task { await refresh(kind, force) } }
        if wanted { Task { await refreshClouds() } }
    }

    private func refresh(_ kind: EarthEvent.Kind, _ force: Bool) async {
        guard fetching.insert(kind).inserted else { return }
        defer { fetching.remove(kind) }
        if feeds[kind]!.state == .notLoaded, let saved = await Self.savedEvents(kind) {
            feeds[kind] = Feed(state: .ready, events: saved.events, fetchedAt: saved.fetchedAt)
        }
        if !force, let fetchedAt = feeds[kind]!.fetchedAt, Self.isFresh(fetchedAt, Self.eventsAge) { return }
        feeds[kind]!.state = .loading
        do {
            feeds[kind] = Feed(state: .ready, events: try await Self.fetchEvents(kind), fetchedAt: .now)
        } catch {
            feeds[kind]!.state = feeds[kind]!.fetchedAt == nil ? .unavailable : .stale
        }
    }

    private func refreshClouds() async {
        guard !fetchingClouds else { return }
        fetchingClouds = true
        defer { fetchingClouds = false }
        if clouds == nil, let saved = await Self.savedClouds() { clouds = saved }
        if let clouds, Self.isFresh(clouds.fetchedAt, Self.cloudsAge) {
            cloudState = .ready
            return
        }
        cloudState = .loading
        if let fetched = await Self.fetchClouds() {
            clouds = fetched
            cloudState = .ready
        } else {
            cloudState = clouds == nil ? .unavailable : .stale
        }
    }

    /// A clock that was set back must not keep old data fresh.
    private static func isFresh(_ date: Date, _ age: TimeInterval) -> Bool { (0..<age).contains(Date.now.timeIntervalSince(date)) }

    #if DEBUG
    func show(_ events: [EarthEvent]) {
        for kind in EarthEvent.Kind.allCases {
            feeds[kind] = Feed(state: .ready, events: events.filter { $0.kind == kind }, fetchedAt: .now)
        }
    }
    #endif

    // MARK: - Files and network, off the main thread

    private enum Failure: Error { case response }

    private nonisolated static let session: URLSession = {
        let setup = URLSessionConfiguration.ephemeral // the files below are the only copy
        setup.timeoutIntervalForRequest = 30
        setup.timeoutIntervalForResource = 120
        return URLSession(configuration: setup)
    }()

    private nonisolated static func file(_ name: String) -> URL { URL.cachesDirectory.appending(path: name) }

    /// When the file was written, which is when its contents were fetched.
    private nonisolated static func written(_ file: URL) -> Date? {
        (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    private nonisolated static func download(_ url: URL, limit: Int) async throws -> Data {
        let (file, response) = try await session.download(from: url)
        defer { try? FileManager.default.removeItem(at: file) }
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= limit
        else { throw Failure.response }
        return try Data(contentsOf: file)
    }

    private nonisolated static func eventsFile(_ kind: EarthEvent.Kind) -> URL { file("events-v1-\(kind.rawValue).json") }

    private nonisolated static func savedEvents(_ kind: EarthEvent.Kind) async -> (events: [EarthEvent], fetchedAt: Date)? {
        let file = eventsFile(kind)
        guard let date = written(file), let data = try? Data(contentsOf: file),
              let events = try? EventFeed.parse(kind, data) else { return nil }
        return (events, date)
    }

    private nonisolated static func fetchEvents(_ kind: EarthEvent.Kind) async throws -> [EarthEvent] {
        let data = try await download(EventFeed.url(kind), limit: EventFeed.maxBytes)
        let events = try EventFeed.parse(kind, data)
        try? data.write(to: eventsFile(kind), options: .atomic)
        return events
    }

    private nonisolated static let cloudsFile = file("clouds-v1.jpg"), cloudsDateFile = file("clouds-v1.txt")

    private nonisolated static func savedClouds() async -> Clouds? {
        guard let fetchedAt = written(cloudsFile), let data = try? Data(contentsOf: cloudsFile),
              let date = try? String(contentsOf: cloudsDateFile, encoding: .utf8), let cover = cover(data) else { return nil }
        return Clouds(date: date, fetchedAt: fetchedAt, cover: cover)
    }

    private nonisolated static func fetchClouds() async -> Clouds? {
        let date = SatelliteClouds.date(nowMs: Int64(Date.now.timeIntervalSince1970 * 1000))
        for url in SatelliteClouds.urls(date: date) {
            guard let data = try? await download(url, limit: SatelliteClouds.maxBytes), let cover = cover(data) else { continue }
            try? data.write(to: cloudsFile, options: .atomic)
            try? Data(date.utf8).write(to: cloudsDateFile, options: .atomic)
            return Clouds(date: date, fetchedAt: .now, cover: cover)
        }
        return nil
    }

    /// Nil when the picture cannot be read or has no Earth in it.
    private nonisolated static func cover(_ jpeg: Data) -> [UInt8]? {
        let width = SatelliteClouds.width, height = SatelliteClouds.height
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let pixels = context.data else { return nil }
        let rgba = UnsafeBufferPointer(start: pixels.assumingMemoryBound(to: UInt8.self), count: width * height * 4)
        return SatelliteClouds.isBlank(rgba: rgba) ? nil : SatelliteClouds.cover(rgba: rgba)
    }
}
