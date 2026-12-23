import MaclovingOnboarding
import SwiftUI

/// First-run onboarding, built on the shared Macloving template and styled in Edgehop's chalk look.
@MainActor
enum Onboarding {
    static var style: OnboardingStyle {
        var s = OnboardingStyle()
        s.titleFont = Typeface.font(28, .semibold, relativeTo: .largeTitle)
        s.messageFont = Typeface.font(15, .regular, relativeTo: .title3)
        s.itemTitleFont = Typeface.font(13, .medium, relativeTo: .headline)
        s.bodyFont = TextRole.body
        s.noteFont = TextRole.caption
        s.keyFont = Typeface.font(17, .medium, relativeTo: .title2)
        s.primaryText = Palette.chalk
        s.secondaryText = Palette.chalk2
        s.accent = Palette.yellow
        s.groupBackground = Palette.panel
        s.separator = Palette.hairline
        s.cornerRadius = Radius.panel
        s.background = AnyView(Palette.window)
        s.primaryButton = OnboardingButtonStyle(ChalkButtonStyle(kind: .primary))
        s.secondaryButton = OnboardingButtonStyle(ChalkButtonStyle(kind: .quiet))
        return s
    }

    @OnboardingBuilder
    static func pages() -> [OnboardingPage] {
        OnboardingPage.welcome(
            title: "Welcome to Edgehop",
            message: "One keyboard and mouse for every computer on your desk. Push the pointer off this Mac’s screen and it carries on on the computer beside it.",
            illustration: { HopIllustration() }
        )
        OnboardingPage.permission(.accessibility(
            reason: "Edgehop needs Accessibility to hold this Mac’s input back while you work on another computer, and to type and click for another computer."))
        OnboardingPage.permission(.inputMonitoring(
            reason: "When this Mac is the main computer, Edgehop needs Input Monitoring to send what you type to the other computer."))
        OnboardingPage.done(
            title: "Set up the other computer",
            message: "Install Deskflow on it, then open the setup guide. It shows the address and name to enter there.",
            finishTitle: "Open Desk Plan"
        )
    }

    static func showIfNeeded(model: AppModel) {
        MaclovingOnboarding.showIfNeeded(style: style, pages: pages) { _ in WindowRouter.openDesk() }
    }

    static func show(model: AppModel) {
        MaclovingOnboarding.show(style: style, pages: pages) { _ in WindowRouter.openDesk() }
    }
}

/// A small working desk plan: two screens in chalk, the doorway between them, and the pointer hopping across.
struct HopIllustration: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var across = false

    var body: some View {
        ZStack {
            Palette.slate
            HStack(alignment: .bottom, spacing: 0) {
                screen(width: 132, height: 92, active: !across)
                screen(width: 150, height: 112, active: across)
            }
            .overlay {
                // The doorway: where the two screens meet.
                Path { p in p.move(to: CGPoint(x: 132, y: 22)); p.addLine(to: CGPoint(x: 132, y: 112)) }
                    .stroke(Palette.yellow, style: StrokeStyle(lineWidth: Stroke.doorway, lineCap: .round, dash: Stroke.doorwayDash))
                    .frame(width: 282, height: 112, alignment: .topLeading)
            }
            GlyphView(glyph: .pointer, size: 22, color: Palette.yellow)
                .offset(x: across ? 64 : -64, y: across ? 4 : 14)
        }
        .frame(width: 340, height: 160)
        .clipShape(RoundedRectangle(cornerRadius: Radius.panel))
        .accessibilityElement()
        .accessibilityLabel("A pointer moving from this Mac’s screen to the computer beside it")
        .task {
            guard !reduceMotion else { across = true; return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.4))
                withAnimation(.spring(duration: 0.6, bounce: 0.2)) { across.toggle() }
            }
        }
    }

    private func screen(width: CGFloat, height: CGFloat, active: Bool) -> some View {
        Rectangle()
            .fill(active ? Palette.activeWash : .clear)
            .overlay(Rectangle().strokeBorder(Palette.chalk, lineWidth: Stroke.chalk))
            .frame(width: width, height: height)
    }
}
