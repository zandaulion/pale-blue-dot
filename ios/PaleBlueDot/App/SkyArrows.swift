import GlobeCore
import SwiftUI

/// Two arrows that always point toward the Sun and the Moon. A tap turns the view there.
/// Port of `IndicatorRenderer.kt`.
struct SkyArrows: View {
    let globe: GlobeModel

    #if targetEnvironment(simulator)
    private static let interval = 0.25 // see GlobeView's frame rate
    #else
    private static let interval = 1.0 / 30
    #endif

    var body: some View {
        TimelineView(.periodic(from: .now, by: Self.interval)) { _ in
            let time = globe.clock.nowMs()
            HStack(spacing: 4) {
                arrow(L("text_sun"), id: "find-sun", Color(red: 1, green: 0.76, blue: 0.16), Ephemeris.sunDirection(time))
                arrow(L("text_moon"), id: "find-moon", Color(red: 0.72, green: 0.80, blue: 0.92), Ephemeris.moonDirection(time),
                      aboveGlobe: true)
            }
            // An angle on the screen means the same in every language.
            .environment(\.layoutDirection, .leftToRight)
        }
    }

    private func arrow(_ name: String, id: String, _ color: Color, _ direction: SIMD3<Float>, aboveGlobe: Bool = false) -> some View {
        Button { globe.camera.face(direction, aboveGlobe: aboveGlobe) } label: {
            GeometryReader { place in
                let frame = place.frame(in: .global)
                let anchor = SIMD2(Float(frame.midX), Float(frame.midY))
                Arrow()
                    .fill(color.opacity(0.85))
                    .shadow(color: color.opacity(0.6), radius: 5)
                    .frame(width: 13, height: 25)
                    .rotationEffect(.radians(globe.scene()?.arrow(from: anchor, to: direction) ?? 0))
                    .position(x: frame.width / 2, y: frame.height / 2)
            }
            .frame(width: 48, height: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityIdentifier(id)
    }

    private struct Arrow: Shape {
        func path(in r: CGRect) -> Path {
            Path {
                $0.move(to: CGPoint(x: r.midX, y: r.minY))
                $0.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
                $0.addLine(to: CGPoint(x: r.midX, y: r.maxY - r.height * 0.3))
                $0.addLine(to: CGPoint(x: r.minX, y: r.maxY))
                $0.closeSubpath()
            }
        }
    }
}
