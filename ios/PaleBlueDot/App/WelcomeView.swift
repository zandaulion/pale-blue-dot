import SwiftUI

/// What someone sees once, before anything else: how to move the globe, and whether to hear Talia.
struct WelcomeView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack {
            Color(red: 0, green: 2 / 255, blue: 12 / 255).opacity(0.55).ignoresSafeArea()
            ViewThatFits(in: .vertical) {
                card
                ScrollView { card }
            }
            .frame(maxWidth: 560)
            .background(Palette.panel, in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Palette.panelEdge))
            .padding(28)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 20, style: .continuous) }

    private var card: some View {
        VStack(spacing: 14) {
            Text(L("text_a_living_window_onto_earth"))
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 4)
            VStack(alignment: .leading, spacing: 14) {
                tip("hand.draw", L("text_drag_to_rotate"))
                tip("arrow.up.left.and.arrow.down.right", L("text_pinch_to_zoom"))
                tip("hand.tap", L("text_tap_the_globe_to_discover_more"))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            PanelText(L("narration_onboarding_prompt"))
                .multilineTextAlignment(.center)
                .padding(.top, 8)
            Button { app.finishWelcome(talia: true) } label: { choice(L("narration_explore_with_talia"), filled: true) }
                .accessibilityIdentifier("welcome-talia")
            Button { app.finishWelcome(talia: false) } label: { choice(L("narration_explore_quietly"), filled: false) }
                .accessibilityIdentifier("welcome-quiet")
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(26)
    }

    private func tip(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).frame(width: 28).foregroundStyle(Palette.link)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func choice(_ text: String, filled: Bool) -> some View {
        Text(text)
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(filled ? Color(red: 0.2, green: 0.45, blue: 0.85) : Palette.row, in: .capsule)
            .contentShape(.capsule)
    }
}
