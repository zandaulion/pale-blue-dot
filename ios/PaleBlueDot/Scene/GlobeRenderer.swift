import GlobeCore
import ImageIO
import MetalKit

extension Matrix4 {
    var simd: simd_float4x4 { simd_float4x4(c0, c1, c2, c3) }
}

/// How clouds are drawn. `live` shows the generated ones until NASA's picture is there.
enum CloudMode: String { case off, generated, live }

/// What to draw. Defaults match the Android app's.
struct SceneLayers {
    var clouds = CloudMode.off
    var constellations = true
    var terminator = true
    var aurora = true
    var latitudeGuides = false
    var plateBoundaries = false
    var iss = true
    var reduceMotion = false
}

/// Draws the sky, Moon and Earth each frame. Port of `GlobeRenderer.kt` and the renderers it owns.
@MainActor
final class GlobeRenderer: NSObject, MTKViewDelegate {
    static let colorFormat = MTLPixelFormat.bgra8Unorm
    static let depthFormat = MTLPixelFormat.depth32Float
    static let sampleCount = 4
    /// Star and line sizes come from Android, in pixels of a phone with 2.6 pixels per dp.
    private static let androidDensity: Float = 2.6

    let camera: OrbitCamera
    let clock: SceneClock
    var layers = SceneLayers() { didSet { camera.reduceMotion = layers.reduceMotion } }
    private var lunarVisibility: EclipseShading.LunarVisibility?
    /// Where someone stands to watch an eclipse.
    var viewpoint: LatLon?
    /// The event that is being read about.
    var marked: LatLon?
    private var pathCenter, pathLimits: Points?
    private var shownTour: ObjectIdentifier?
    private var shownPath = false
    /// Where Earth sits, see `SceneView.framing`. It glides there when a panel opens or closes.
    var framing = SIMD2<Float>.zero
    /// The size of the view in points, as last drawn.
    private var viewSize = CGSize.zero
    private var shownFraming: SIMD2<Float>?
    private var framedAt = 0.0
    /// Called once the maps are loaded and the first full frame is on its way.
    var onReady: (() -> Void)?

    private struct Mesh {
        let vertices: MTLBuffer
        let indices: MTLBuffer
        let count: Int
    }

    private struct Points {
        let buffer: MTLBuffer
        let count: Int
    }

    private struct Maps {
        let day: MTLTexture
        let night: MTLTexture
        let moon: MTLTexture
    }

    private var events: [EarthEvent] = []
    private var eventMarkers, placePins: Points?
    private var pins: [Float] = []
    private var liveClouds: MTLTexture?
    private var liveCloudsDate: String?

    private enum Blend { case opaque, over, add }

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let earthPipeline, moonPipeline, moonOutlinePipeline, sunPipeline: MTLRenderPipelineState
    private let starPipeline, constellationPipeline, skyLinePipeline, linePipeline: MTLRenderPipelineState
    private let eventPipeline, pinPipeline, stationPipeline, orbitPipeline, viewpointPipeline, markPipeline: MTLRenderPipelineState
    private let noDepth, testDepth, writeDepth: MTLDepthStencilState
    private let earth, moon: Mesh
    private let stars, constellationStars, constellationLines, latitudeGuides, plateBoundaries, orbit: Points
    private let clouds: MTLTexture
    private var maps: Maps?
    private let started = CACurrentMediaTime()

    init(device: MTLDevice, camera: OrbitCamera, clock: SceneClock) throws {
        self.device = device
        self.camera = camera
        self.clock = clock
        guard let queue = device.makeCommandQueue(), let library = device.makeDefaultLibrary() else { throw Failure.metal }
        self.queue = queue

        func pipeline(_ vertex: String, _ fragment: String, _ blend: Blend) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: vertex)
            d.fragmentFunction = library.makeFunction(name: fragment)
            d.rasterSampleCount = Self.sampleCount
            d.depthAttachmentPixelFormat = Self.depthFormat
            let color = d.colorAttachments[0]!
            color.pixelFormat = Self.colorFormat
            if blend != .opaque {
                color.isBlendingEnabled = true
                color.sourceRGBBlendFactor = .sourceAlpha
                color.sourceAlphaBlendFactor = .sourceAlpha
                color.destinationRGBBlendFactor = blend == .add ? .one : .oneMinusSourceAlpha
                color.destinationAlphaBlendFactor = blend == .add ? .one : .oneMinusSourceAlpha
            }
            return try device.makeRenderPipelineState(descriptor: d)
        }
        earthPipeline = try pipeline("earthVertex", "earthFragment", .opaque)
        moonPipeline = try pipeline("moonVertex", "moonFragment", .opaque)
        moonOutlinePipeline = try pipeline("moonOutlineVertex", "moonOutlineFragment", .over)
        sunPipeline = try pipeline("sunVertex", "sunFragment", .add)
        starPipeline = try pipeline("starVertex", "starFragment", .add)
        constellationPipeline = try pipeline("constellationVertex", "constellationFragment", .add)
        skyLinePipeline = try pipeline("lineVertex", "lineFragment", .add)
        linePipeline = try pipeline("lineVertex", "lineFragment", .over)

        eventPipeline = try pipeline("eventVertex", "markerFragment", .over)
        pinPipeline = try pipeline("pinVertex", "pinFragment", .over)
        viewpointPipeline = try pipeline("markVertex", "viewpointFragment", .over)
        markPipeline = try pipeline("markVertex", "markFragment", .over)
        stationPipeline = try pipeline("stationVertex", "markerFragment", .over)
        orbitPipeline = try pipeline("orbitVertex", "orbitFragment", .over)

        func depth(_ compare: MTLCompareFunction, write: Bool) throws -> MTLDepthStencilState {
            let d = MTLDepthStencilDescriptor()
            d.depthCompareFunction = compare
            d.isDepthWriteEnabled = write
            guard let state = device.makeDepthStencilState(descriptor: d) else { throw Failure.metal }
            return state
        }
        noDepth = try depth(.always, write: false)
        testDepth = try depth(.less, write: false)
        writeDepth = try depth(.less, write: true)

        func buffer<T: BitwiseCopyable>(_ values: [T]) throws -> MTLBuffer {
            let made = values.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }
            guard let made else { throw Failure.metal }
            return made
        }
        func mesh(_ lat: Int, _ lon: Int) throws -> Mesh {
            let m = SphereMesh(latSegments: lat, lonSegments: lon)
            return Mesh(vertices: try buffer(m.vertices), indices: try buffer(m.indices), count: m.indices.count)
        }
        func points(_ values: [Float], floatsEach: Int) throws -> Points {
            Points(buffer: try buffer(values), count: values.count / floatsEach)
        }
        earth = try mesh(64, 128)
        moon = try mesh(24, 48)
        stars = try points(StarField.vertices(), floatsEach: StarField.floatsPerStar)
        constellationStars = try points(Constellation.starPositions(), floatsEach: 3)
        constellationLines = try points(Constellation.linePositions(), floatsEach: 6)
        latitudeGuides = try points(LatitudeGuides.lines(), floatsEach: 6)
        guard let plates = Bundle.main.url(forResource: "plate_boundaries_v1", withExtension: "json")
        else { throw Failure.map("plate_boundaries_v1") }
        plateBoundaries = try points(PlateBoundaries.lines(json: Data(contentsOf: plates)), floatsEach: 6)
        orbit = try points(SpaceStation.ribbon(), floatsEach: 3)
        clouds = try Self.cloudTexture(device, queue)
        super.init()
        loadMaps()
    }

    enum Failure: Error { case metal, map(String) }

    // MARK: - Maps

    /// The maps are the Android app's own files. Decoding them takes a moment, so the sky shows first.
    private func loadMaps() {
        let device = device, queue = queue
        Task {
            do {
                maps = try await Task.detached(priority: .userInitiated) {
                    // The Moon is never seen close enough to need its full 8192 pixels.
                    Maps(day: try Self.loadMap("earth_day", maxWidth: 8192, device, queue),
                         night: try Self.loadMap("earth_night", maxWidth: 8192, device, queue),
                         moon: try Self.loadMap("moon", maxWidth: 4096, device, queue))
                }.value
            } catch {
                assertionFailure("Maps did not load: \(error)")
            }
        }
    }

    /// Decoded into a known byte order, without colour matching, as Android does.
    private nonisolated static func loadMap(_ name: String, maxWidth: Int, _ device: MTLDevice,
                                            _ queue: MTLCommandQueue) throws -> MTLTexture {
        guard let url = Bundle.main.url(forResource: name, withExtension: "jpg"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil), let space = image.colorSpace
        else { throw Failure.map(name) }
        let width = min(image.width, maxWidth)
        let height = image.height * width / image.width
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw Failure.map(name) }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let pixels = context.data else { throw Failure.map(name) }
        return try texture(.rgba8Unorm, width, height, pixels, bytesPerRow: width * 4, device, queue)
    }

    private nonisolated static func texture(_ format: MTLPixelFormat, _ width: Int, _ height: Int, _ pixels: UnsafeRawPointer,
                                            bytesPerRow: Int, _ device: MTLDevice, _ queue: MTLCommandQueue) throws -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: true)
        guard let texture = device.makeTexture(descriptor: d), let commands = queue.makeCommandBuffer(),
              let blit = commands.makeBlitCommandEncoder() else { throw Failure.metal }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: pixels, bytesPerRow: bytesPerRow)
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        commands.commit()
        return texture
    }

    private static func cloudTexture(_ device: MTLDevice, _ queue: MTLCommandQueue) throws -> MTLTexture {
        try GeneratedClouds.texels().withUnsafeBytes {
            try texture(.r8Unorm, GeneratedClouds.width, GeneratedClouds.height, $0.baseAddress!,
                        bytesPerRow: GeneratedClouds.width, device, queue)
        }
    }

    // MARK: - Live data

    func show(_ events: [EarthEvent]) {
        guard events != self.events else { return }
        self.events = events
        eventMarkers = points(EventMarkers.vertices(events), floatsEach: EventMarkers.floatsEach)
    }

    func show(pins: [Float]) {
        guard pins != self.pins else { return }
        self.pins = pins
        placePins = points(pins, floatsEach: 3)
    }

    private func points(_ values: [Float], floatsEach: Int) -> Points? {
        guard !values.isEmpty else { return nil }
        return values.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }
            .map { Points(buffer: $0, count: values.count / floatsEach) }
    }

    /// The path is worked out a moment after the eclipse opens.
    func show(_ tour: EclipseTour?) {
        let id = tour.map(ObjectIdentifier.init)
        guard id != shownTour || shownPath != (tour?.path != nil) else { return }
        shownTour = id
        shownPath = tour?.path != nil
        lunarVisibility = tour.flatMap { $0.eclipse.kind == .lunar ? .init($0.contacts) : nil }
        pathCenter = points(tour?.path?.center ?? [], floatsEach: 6)
        pathLimits = points(tour?.path?.limits ?? [], floatsEach: 6)
    }

    private static func position(_ viewpoint: LatLon) -> SIMD3<Float> { SIMD3<Float>(EclipseGeometry.surfacePoint(viewpoint) * 1.01) }

    /// In points, or nil when there is none in view.
    var viewpointOnScreen: SIMD2<Float>? {
        guard let p = viewpoint.map(Self.position) else { return nil }
        let scene = scene()
        return scene.isHidden(p) ? nil : scene.project(p)
    }

    func show(_ picture: EarthStore.Clouds) {
        guard picture.date != liveCloudsDate else { return }
        liveCloudsDate = picture.date
        let device = device, queue = queue
        Task {
            let made = await Task.detached {
                picture.cover.withUnsafeBytes {
                    try? Self.texture(.r8Unorm, SatelliteClouds.width, SatelliteClouds.height, $0.baseAddress!,
                                      bytesPerRow: SatelliteClouds.width, device, queue)
                }
            }.value
            if let made { liveClouds = made }
        }
    }

    // MARK: - Drawing

    /// The view as it is on the screen now, measured in points.
    func scene() -> SceneView {
        camera.scene(width: Float(viewSize.width), height: Float(viewSize.height), framing: shownFraming ?? framing)
    }

    /// Frames the GPU may still be working on. Asking for a drawable when none is free would block
    /// the main thread, and touches with it, so a frame that would have to wait is skipped.
    private let freeFrames = DispatchSemaphore(value: 2)

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        camera.update(at: now)
        if camera.lock != nil { camera.lock = MoonScene.lock(clock.nowMs()) }
        guard freeFrames.wait(timeout: .now()) == .success else { return }
        var submitted = false
        defer { if !submitted { freeFrames.signal() } }
        guard view.drawableSize.width > 0, view.drawableSize.height > 0,
              let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let commands = queue.makeCommandBuffer(),
              let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        viewSize = view.bounds.size
        let scale = Float(view.drawableSize.width / max(view.bounds.width, 1))
        var frame = uniforms(size: view.drawableSize, pixelScale: max(scale / Self.androidDensity, 1), now: now)

        encoder.setFrontFacing(.counterClockwise)
        encoder.setVertexBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 1)
        encoder.setFragmentBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 1)

        // The sky, always behind everything.
        encoder.setDepthStencilState(noDepth)
        draw(stars, starPipeline, encoder)
        if layers.constellations {
            drawLines(constellationLines, skyLinePipeline, [0.6, 0.8, 1, 0.5], width: 2.5 * frame.pixelsPerDp, encoder)
            draw(constellationStars, constellationPipeline, encoder)
        }
        encoder.setRenderPipelineState(sunPipeline)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)

        if let maps {
            encoder.setCullMode(.back)
            encoder.setFragmentTexture(maps.moon, index: 0)
            if frame.moonOutline > 0 {
                // The surface overwrites the interior; Earth still hides the outline.
                encoder.setDepthStencilState(testDepth)
                draw(moon, moonOutlinePipeline, encoder)
            }
            encoder.setDepthStencilState(writeDepth)
            draw(moon, moonPipeline, encoder)
            encoder.setFragmentTexture(maps.day, index: 0)
            encoder.setFragmentTexture(maps.night, index: 1)
            encoder.setFragmentTexture(layers.clouds == .live ? liveClouds ?? clouds : clouds, index: 2)
            draw(earth, earthPipeline, encoder)
            encoder.setCullMode(.none)

            encoder.setDepthStencilState(testDepth)
            if layers.plateBoundaries {
                drawLines(plateBoundaries, linePipeline, [1, 0.79, 0.36, 0.86], width: 2 * frame.pixelsPerDp, encoder)
            }
            if layers.latitudeGuides {
                drawLines(latitudeGuides, linePipeline, [0.40, 0.92, 1, 0.60], width: 1.5 * frame.pixelsPerDp, encoder)
            }
            let amber = SIMD4<Float>(1, 0.78, 0.35, 0.95)
            if let pathCenter { drawLines(pathCenter, linePipeline, amber, width: 2 * frame.pixelsPerDp, encoder) }
            if let pathLimits { drawLines(pathLimits, linePipeline, amber * [1, 1, 1, 0.53], width: 1.5 * frame.pixelsPerDp, encoder) }
            if let eventMarkers { draw(eventMarkers, eventPipeline, encoder) }
            if let placePins { draw(placePins, pinPipeline, encoder) }
            for (place, pipeline) in [(marked, markPipeline), (viewpoint, viewpointPipeline)] {
                guard let p = place.map(Self.position) else { continue }
                encoder.setRenderPipelineState(pipeline)
                encoder.setVertexBytes([p.x, p.y, p.z], length: 12, index: 0)
                encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: 1)
            }
            if layers.iss {
                encoder.setRenderPipelineState(orbitPipeline)
                encoder.setVertexBuffer(orbit.buffer, offset: 0, index: 0)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: orbit.count)
                encoder.setRenderPipelineState(stationPipeline)
                encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: 1)
            }
        }
        encoder.endEncoding()
        commands.present(drawable)
        commands.addCompletedHandler { @Sendable [freeFrames] _ in freeFrames.signal() }
        commands.commit()
        submitted = true
        if maps != nil, let ready = onReady {
            onReady = nil
            ready()
        }
    }

    private func draw(_ mesh: Mesh, _ pipeline: MTLRenderPipelineState, _ encoder: MTLRenderCommandEncoder) {
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(mesh.vertices, offset: 0, index: 0)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: mesh.count, indexType: .uint32,
                                      indexBuffer: mesh.indices, indexBufferOffset: 0)
    }

    private func draw(_ points: Points, _ pipeline: MTLRenderPipelineState, _ encoder: MTLRenderCommandEncoder) {
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(points.buffer, offset: 0, index: 0)
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: points.count)
    }

    private func drawLines(_ lines: Points, _ pipeline: MTLRenderPipelineState, _ color: SIMD4<Float>, width: Float,
                           _ encoder: MTLRenderCommandEncoder) {
        var style = LineStyle(color: color, width: max(width, 1))
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(lines.buffer, offset: 0, index: 0)
        encoder.setVertexBytes(&style, length: MemoryLayout<LineStyle>.stride, index: 2)
        encoder.setFragmentBytes(&style, length: MemoryLayout<LineStyle>.stride, index: 2)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: lines.count)
    }

    private func glide(_ now: Double) -> SIMD2<Float> {
        let elapsed = Float(min(now - framedAt, 0.1))
        framedAt = now
        guard let shown = shownFraming, !layers.reduceMotion, simd_length(framing - shown) > 0.001 else {
            shownFraming = framing
            return framing
        }
        let next = shown + (framing - shown) * (1 - exp(-elapsed * 10))
        shownFraming = next
        return next
    }

    /// Every renderer in a frame receives the same instant.
    private func uniforms(size: CGSize, pixelScale: Float, now: Double) -> FrameUniforms {
        let timeMs = clock.nowMs()
        let scene = camera.scene(width: Float(size.width), height: Float(size.height), framing: glide(now))
        let sun = Ephemeris.sunDirection(timeMs)
        let moon = Ephemeris.moonDirection(timeMs)
        // Eclipse shadows use the true Sun and Moon distances, not the scene's.
        let eclipse = EclipseShading.at(timeMs)
        let animation = layers.reduceMotion ? 0 : Float(now - started)

        var f = FrameUniforms()
        f.viewProjection = scene.viewProjection.simd
        f.moonModel = MoonScene.modelMatrix(moon).simd
        f.eye = scene.eye
        f.cameraRight = scene.right
        f.cameraUp = scene.up
        f.viewport = SIMD2(Float(size.width), Float(size.height))
        f.pixelsPerDp = pixelScale
        f.time = animation
        f.sunDirection = sun
        f.trueSun = eclipse.sun
        f.trueMoon = eclipse.moon
        f.solarEclipse = eclipse.solar ? 1 : 0
        f.lunarEclipse = eclipse.lunar ? 1 : 0
        if let visibility = lunarVisibility {
            f.lunarVisibility = 1
            f.trueMoon = SIMD3<Float>(Ephemeris.at(timeMs).moon)
            f.lunarMoonStart = visibility.startMoon
            f.lunarMoonMid = visibility.midMoon
            f.lunarMoonEnd = visibility.endMoon
        }
        let live = layers.clouds == .live && liveClouds != nil
        f.liveClouds = live ? 1 : 0
        f.cloudRotation = live ? 0 : animation * 0.0017
        f.cloudOpacity = layers.clouds == .off ? 0 : live ? 0.5 : 1
        f.station = SpaceStation.position(timeMs)
        f.orbitTurn = Float(SpaceStation.turn(timeMs))
        f.showTerminator = layers.terminator ? 1 : 0
        f.showAurora = layers.aurora ? 1 : 0
        f.moonOutline = MoonScene.outlineStrength(illumination: MoonScene.illumination(moon: moon, sun: sun))
        f.sunRadius = Float(Ephemeris.sunRadius)
        f.moonRadius = Float(Ephemeris.moonRadius)
        f.earthShadowRadius = Float(EclipseGeometry.earthShadowRadius)
        f.sunSceneDistance = SunScene.distance
        f.sunSceneSize = SunScene.size
        return f
    }
}
