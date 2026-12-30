import GlobeCore
import MetalKit
import SwiftUI

/// Everything about the scene that outlives a view update.
@MainActor
final class GlobeModel {
    let camera = OrbitCamera()
    let clock = SceneClock()
    private static let savedView = "camera"

    private let store: UserDefaults
    fileprivate weak var renderer: GlobeRenderer?

    init(store: UserDefaults) {
        self.store = store
        if let saved = store.array(forKey: Self.savedView) as? [Float], saved.count == 3 {
            camera.restore(azimuth: saved[0], elevation: saved[1], distance: saved[2])
        }
        #if DEBUG
        LaunchScene.apply(to: self)
        #endif
    }

    /// The view as it is on the screen now, measured in points.
    func scene() -> SceneView? { renderer?.scene() }

    /// `before` is the view to return to, while something has borrowed the camera.
    func saveView(_ before: JourneyProgress.Scene?) {
        let view = before.map { [$0.azimuth, $0.elevation, $0.distance] } ?? [camera.azimuth, camera.elevation, camera.distance]
        store.set(view, forKey: Self.savedView)
    }
}

/// The interactive globe.
struct GlobeView: UIViewRepresentable {
    let model: GlobeModel
    let layers: SceneLayers
    let framing: SIMD2<Float>
    let events: [EarthEvent]
    let clouds: EarthStore.Clouds?
    let pins: [Float]
    let marked: LatLon?
    let tour: EclipseTour?
    /// A tap or a hold, in points, with the view it was made in.
    let onTap, onHold: (SIMD2<Float>, SceneView) -> Void

    func makeCoordinator() -> GlobeTouches { GlobeTouches(camera: model.camera) }

    func makeUIView(context: Context) -> MTKView {
        let view = GlobeMetalView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.camera = model.camera
        view.colorPixelFormat = GlobeRenderer.colorFormat
        view.depthStencilPixelFormat = GlobeRenderer.depthFormat
        view.sampleCount = GlobeRenderer.sampleCount
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        #if targetEnvironment(simulator)
        view.preferredFramesPerSecond = 30 // CI's virtual Macs draw slowly enough to starve the tests
        #else
        view.preferredFramesPerSecond = 60
        #endif
        view.isMultipleTouchEnabled = true
        view.isAccessibilityElement = true
        view.accessibilityIdentifier = "globe"
        view.accessibilityTraits = .allowsDirectInteraction
        do {
            guard let device = view.device else { throw GlobeRenderer.Failure.metal }
            let renderer = try GlobeRenderer(device: device, camera: model.camera, clock: model.clock)
            renderer.onReady = { [weak view] in view?.isReady = true }
            context.coordinator.renderer = renderer
            model.renderer = renderer
            view.delegate = renderer
        } catch {
            // Every device that runs iOS 17 has Metal, so this is a programming error.
            assertionFailure("No renderer: \(error)")
        }
        context.coordinator.attach(to: view)
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.onTap = onTap
        context.coordinator.onHold = onHold
        guard let renderer = context.coordinator.renderer else { return }
        renderer.layers = layers
        renderer.framing = framing
        renderer.show(events)
        renderer.show(pins: pins)
        renderer.marked = marked
        context.coordinator.tour = tour
        renderer.viewpoint = tour.map { $0.followsMoon ? nil : $0.pin } ?? nil
        renderer.show(tour)
        if let clouds { renderer.show(clouds) }
    }
}

final class GlobeMetalView: MTKView {
    var camera: OrbitCamera?
    var isReady = false
    /// Where the only finger landed, until a gesture or its release accounts for the distance since.
    private var landing: (point: CGPoint, time: TimeInterval)?

    // A finger that lands on a turning globe stops it, whatever it does next. When a gesture takes
    // the touch over, the view sees it cancelled, and the gesture releases the globe instead.

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let only = event?.touches(for: self)?.count == 1 ? touches.first : nil
        landing = only.map { ($0.location(in: self), $0.timestamp) }
        camera?.startDrag()
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        // When the system is busy, a whole drag can arrive as its landing and its release. The touch
        // still carries the real times, so a flick keeps its speed.
        if let touch = touches.first, let start = landing?.time, let moved = takeMovement(to: touch.location(in: self)),
           hypot(moved.x, moved.y) > 10, let camera {
            let movement = SIMD2(Float(moved.x), Float(moved.y)), duration = touch.timestamp - start
            camera.drag(by: movement)
            camera.endDrag(velocity: duration < 0.3 ? movement / Float(max(duration, 0.05)) : .zero)
            return
        }
        release(event)
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        landing = nil
        release(event)
    }

    /// How far the finger has come since it landed, once.
    func takeMovement(to point: CGPoint) -> CGPoint? {
        defer { landing = nil }
        return landing.map { CGPoint(x: point.x - $0.point.x, y: point.y - $0.point.y) }
    }

    private func release(_ event: UIEvent?) {
        let inGesture = gestureRecognizers?.contains { $0.state == .began || $0.state == .changed } ?? false
        let stillDown = event?.touches(for: self)?.contains { $0.phase != .ended && $0.phase != .cancelled } ?? false
        if let camera, camera.dragging, !inGesture, !stillDown { camera.endDrag(velocity: .zero) }
    }

    #if DEBUG
    /// Lets the UI tests read the view: azimuth, elevation, distance.
    override var accessibilityValue: String? {
        get {
            guard isReady, let camera else { return "loading" }
            return "\(camera.azimuth) \(camera.elevation) \(camera.distance)"
        }
        set {}
    }
    #endif
}

/// Drag to turn, pinch to zoom, and momentum. On iPad a trackpad does both, and a mouse wheel zooms.
@MainActor
final class GlobeTouches: NSObject {
    private let camera: OrbitCamera
    var renderer: GlobeRenderer? // the view holds its delegate weakly
    var onTap, onHold: ((SIMD2<Float>, SceneView) -> Void)?
    /// While an eclipse is explored, its pin can be dragged.
    weak var tour: EclipseTour?
    private var draggingPin = false

    init(camera: OrbitCamera) { self.camera = camera }

    func attach(to view: UIView) {
        let drag = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
        drag.maximumNumberOfTouches = 1
        drag.allowedScrollTypesMask = .continuous
        let wheel = UIPanGestureRecognizer(target: self, action: #selector(wheel(_:)))
        wheel.allowedScrollTypesMask = .discrete
        wheel.allowedTouchTypes = []
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:)))
        let tap = UITapGestureRecognizer(target: self, action: #selector(tap(_:)))
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(hold(_:)))
        for recognizer in [drag, wheel, pinch, tap, hold] { view.addGestureRecognizer(recognizer) }
    }

    @objc private func drag(_ gesture: UIPanGestureRecognizer) {
        func vector(_ p: CGPoint) -> SIMD2<Float> { SIMD2(Float(p.x), Float(p.y)) }
        var movement = gesture.translation(in: gesture.view)
        if gesture.state == .began {
            camera.startDrag()
            // A pan starts counting from where it was recognised. Count from where the finger landed,
            // so that the globe stays under it. Scrolling on a trackpad has no landing.
            movement = (gesture.view as? GlobeMetalView)?.takeMovement(to: gesture.location(in: gesture.view)) ?? movement
            draggingPin = isPin(vector(gesture.location(in: gesture.view)) - vector(movement))
            if draggingPin { camera.endDrag(velocity: .zero) }
        }
        if draggingPin { return dragPin(gesture) }
        camera.drag(by: vector(movement))
        gesture.setTranslation(.zero, in: gesture.view)
        switch gesture.state {
        case .ended: camera.endDrag(velocity: vector(gesture.velocity(in: gesture.view)))
        case .cancelled, .failed: camera.endDrag(velocity: .zero)
        default: break
        }
    }

    private func isPin(_ point: SIMD2<Float>) -> Bool {
        guard let at = renderer?.viewpointOnScreen else { return false }
        return hypot(at.x - point.x, at.y - point.y) < 32
    }

    private func dragPin(_ gesture: UIPanGestureRecognizer) {
        let point = gesture.location(in: gesture.view)
        if let place = renderer?.scene().pick(SIMD2(Float(point.x), Float(point.y))) { tour?.drag(to: place) }
        if [.ended, .cancelled, .failed].contains(gesture.state) {
            draggingPin = false
            tour?.look()
        }
    }

    @objc private func tap(_ gesture: UITapGestureRecognizer) { tell(onTap, gesture) }

    @objc private func hold(_ gesture: UILongPressGestureRecognizer) {
        if gesture.state == .began { tell(onHold, gesture) }
    }

    private func tell(_ action: ((SIMD2<Float>, SceneView) -> Void)?, _ gesture: UIGestureRecognizer) {
        guard let renderer else { return }
        let point = gesture.location(in: gesture.view)
        action?(SIMD2(Float(point.x), Float(point.y)), renderer.scene())
    }

    @objc private func pinch(_ gesture: UIPinchGestureRecognizer) {
        switch gesture.state {
        case .began, .changed:
            guard gesture.scale > 0 else { return }
            camera.zoom(by: 1 / Float(gesture.scale))
            gesture.scale = 1
        case .ended, .cancelled, .failed: camera.endDrag(velocity: .zero)
        default: break
        }
    }

    @objc private func wheel(_ gesture: UIPanGestureRecognizer) {
        guard [.began, .changed, .ended].contains(gesture.state) else { return }
        camera.zoom(by: exp(-Float(gesture.translation(in: gesture.view).y) / 400))
        gesture.setTranslation(.zero, in: gesture.view)
    }
}
