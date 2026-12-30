import GlobeCore
import MetalKit
import SwiftUI

/// Everything about the scene that outlives a view update.
@MainActor
final class GlobeModel {
    let camera = OrbitCamera()
    let clock = SceneClock()
    private static let savedView = "camera"

    init() {
        if let saved = UserDefaults.standard.array(forKey: Self.savedView) as? [Float], saved.count == 3 {
            camera.restore(azimuth: saved[0], elevation: saved[1], distance: saved[2])
        }
        #if DEBUG
        LaunchScene.apply(to: self)
        #endif
    }

    func saveView() {
        UserDefaults.standard.set([camera.azimuth, camera.elevation, camera.distance], forKey: Self.savedView)
    }
}

/// The interactive globe.
struct GlobeView: UIViewRepresentable {
    let model: GlobeModel
    let layers: SceneLayers

    func makeCoordinator() -> GlobeTouches { GlobeTouches(camera: model.camera) }

    func makeUIView(context: Context) -> MTKView {
        let view = GlobeMetalView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.camera = model.camera
        view.colorPixelFormat = GlobeRenderer.colorFormat
        view.depthStencilPixelFormat = GlobeRenderer.depthFormat
        view.sampleCount = GlobeRenderer.sampleCount
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        view.preferredFramesPerSecond = 60
        view.isMultipleTouchEnabled = true
        view.isAccessibilityElement = true
        view.accessibilityIdentifier = "globe"
        view.accessibilityTraits = .allowsDirectInteraction
        do {
            guard let device = view.device else { throw GlobeRenderer.Failure.metal }
            let renderer = try GlobeRenderer(device: device, camera: model.camera, clock: model.clock)
            renderer.onReady = { [weak view] in view?.isReady = true }
            context.coordinator.renderer = renderer
            view.delegate = renderer
        } catch {
            // Every device that runs iOS 17 has Metal, so this is a programming error.
            assertionFailure("No renderer: \(error)")
        }
        context.coordinator.attach(to: view)
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) { context.coordinator.renderer?.layers = layers }
}

final class GlobeMetalView: MTKView {
    var camera: OrbitCamera?
    var isReady = false
    /// Where the only finger landed, until a gesture or its release accounts for the distance since.
    private var landing: CGPoint?

    #if DEBUG
    /// What touch delivered, for finding out why a UI test's gesture had no effect.
    static var trace: [String] = []
    #endif

    // A finger that lands on a turning globe stops it, whatever it does next. When a gesture takes
    // the touch over, the view sees it cancelled, and the gesture releases the globe instead.

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        note("down")
        landing = event?.touches(for: self)?.count == 1 ? touches.first?.location(in: self) : nil
        camera?.startDrag()
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        note("up")
        // When the system is busy, a whole drag can arrive as its landing and its release.
        if let touch = touches.first, let moved = takeMovement(to: touch.location(in: self)), hypot(moved.x, moved.y) > 10 {
            camera?.drag(by: SIMD2(Float(moved.x), Float(moved.y)))
        }
        release(event)
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        note("cancel")
        landing = nil
        release(event)
    }

    /// How far the finger has come since it landed, once.
    func takeMovement(to point: CGPoint) -> CGPoint? {
        defer { landing = nil }
        return landing.map { CGPoint(x: point.x - $0.x, y: point.y - $0.y) }
    }

    func note(_ event: String) {
        #if DEBUG
        Self.trace.append("\(event)@\(Int(CACurrentMediaTime() * 1000) % 1_000_000)")
        #endif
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
            let trace = ProcessInfo.processInfo.environment["touchTrace"] == nil ? "" : " | " + Self.trace.joined(separator: " ")
            return "\(camera.azimuth) \(camera.elevation) \(camera.distance)" + trace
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

    init(camera: OrbitCamera) { self.camera = camera }

    func attach(to view: UIView) {
        let drag = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
        drag.maximumNumberOfTouches = 1
        drag.allowedScrollTypesMask = .continuous
        let wheel = UIPanGestureRecognizer(target: self, action: #selector(wheel(_:)))
        wheel.allowedScrollTypesMask = .discrete
        wheel.allowedTouchTypes = []
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:)))
        for recognizer in [drag, wheel, pinch] { view.addGestureRecognizer(recognizer) }
    }

    @objc private func drag(_ gesture: UIPanGestureRecognizer) {
        func vector(_ p: CGPoint) -> SIMD2<Float> { SIMD2(Float(p.x), Float(p.y)) }
        (gesture.view as? GlobeMetalView)?.note("pan\(gesture.state.rawValue):\(Int(gesture.translation(in: gesture.view).x))")
        var movement = gesture.translation(in: gesture.view)
        if gesture.state == .began {
            camera.startDrag()
            // A pan starts counting from where it was recognised. Count from where the finger landed,
            // so that the globe stays under it. Scrolling on a trackpad has no landing.
            movement = (gesture.view as? GlobeMetalView)?.takeMovement(to: gesture.location(in: gesture.view)) ?? movement
        }
        camera.drag(by: vector(movement))
        gesture.setTranslation(.zero, in: gesture.view)
        switch gesture.state {
        case .ended: camera.endDrag(velocity: vector(gesture.velocity(in: gesture.view)))
        case .cancelled, .failed: camera.endDrag(velocity: .zero)
        default: break
        }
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
