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
final class GlobeTouches: NSObject, UIGestureRecognizerDelegate {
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
        let touch = TouchDownRecognizer(target: self, action: #selector(touchDown(_:)))
        for recognizer in [drag, wheel, pinch, touch] {
            recognizer.delegate = self
            view.addGestureRecognizer(recognizer)
        }
    }

    func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool {
        // A finger that lands on a spinning globe stops it, whatever it does next.
        a is TouchDownRecognizer || b is TouchDownRecognizer
    }

    @objc private func touchDown(_ gesture: UIGestureRecognizer) {
        switch gesture.state {
        case .began: camera.startDrag()
        case .ended, .cancelled, .failed: 
            // After a drag, the pan gesture has already released the globe with its speed.
            if !panning && camera.dragging { camera.endDrag(velocity: .zero) }
        default: break
        }
    }

    private var panning = false

    @objc private func drag(_ gesture: UIPanGestureRecognizer) {
        func vector(_ p: CGPoint) -> SIMD2<Float> { SIMD2(Float(p.x), Float(p.y)) }
        switch gesture.state {
        case .began:
            panning = true
            camera.startDrag()
        case .changed:
            camera.drag(by: vector(gesture.translation(in: gesture.view)))
            gesture.setTranslation(.zero, in: gesture.view)
        case .ended:
            panning = false
            camera.endDrag(velocity: vector(gesture.velocity(in: gesture.view)))
        case .cancelled, .failed:
            panning = false
            camera.endDrag(velocity: .zero)
        default: break
        }
    }

    @objc private func pinch(_ gesture: UIPinchGestureRecognizer) {
        guard gesture.state == .changed, gesture.scale > 0 else { return }
        camera.zoom(by: 1 / Float(gesture.scale))
        gesture.scale = 1
    }

    @objc private func wheel(_ gesture: UIPanGestureRecognizer) {
        guard gesture.state == .changed else { return }
        camera.zoom(by: exp(-Float(gesture.translation(in: gesture.view).y) / 400))
        gesture.setTranslation(.zero, in: gesture.view)
    }
}

/// Reports the first finger down and the last one up, without getting in other gestures' way.
private final class TouchDownRecognizer: UIGestureRecognizer {
    private var count = 0

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        count += touches.count
        if state == .possible { state = .began }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches, .ended) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches, .cancelled) }
    override func reset() { count = 0 }

    private func lift(_ touches: Set<UITouch>, _ final: State) {
        count -= touches.count
        if count <= 0 { state = final }
    }
}
