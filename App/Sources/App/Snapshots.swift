#if DEBUG
import AppKit
import MaclovingOnboarding
import SwiftUI

/// Debug only: renders Edgehop's windows and onboarding pages to PNG files for the design review, in light
/// and dark, without putting anything on screen (`-EdgehopFixtures -EdgehopSnapshots DIR`).
@MainActor
enum Snapshots {
    static func run(model: AppModel, to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let scenario = Fixtures.scenario
        let sizes: [(String, NSSize)] = [("normal", NSSize(width: 1180, height: 720)), ("smallest", NSSize(width: 820, height: 520))]
        for (appearanceName, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            for (sizeName, size) in sizes where scenario == "connected" || sizeName == "normal" {
                render(DeskWindowView(model: model), size: size, appearance: appearance,
                       to: directory.appendingPathComponent("desk-\(scenario)-\(sizeName)-\(appearanceName).png"))
            }
            if scenario == "connected" {
                render(SetupGuideView(model: model), size: NSSize(width: 720, height: 1080), appearance: appearance,
                       to: directory.appendingPathComponent("guide-\(appearanceName).png"))
                render(SettingsView(model: model), size: NSSize(width: 580, height: 1180), appearance: appearance,
                       to: directory.appendingPathComponent("settings-\(appearanceName).png"))
                render(MenuBarIconSheet(), size: NSSize(width: 260, height: 70), appearance: appearance,
                       to: directory.appendingPathComponent("menubar-icons-\(appearanceName).png"))
            }
        }
        // The template's snapshots make the app active for a moment, so they only run when asked for (and the
        // screen lock is held).
        if ProcessInfo.processInfo.arguments.contains("-EdgehopOnboardingSnapshots") {
            _ = try? MaclovingOnboarding.writeSnapshots(style: Onboarding.style, to: directory.appendingPathComponent("onboarding"),
                                                        pages: Onboarding.pages)
        }
        print("Snapshots written to \(directory.path)")
        NSApp.terminate(nil)
    }

    /// Draws a view in an offscreen window (never ordered in) at a size and appearance.
    static func render<V: View>(_ view: V, size: NSSize, appearance: NSAppearance.Name, to url: URL) {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).environment(\.colorScheme, appearance == .darkAqua ? .dark : .light))
        host.frame = NSRect(origin: .zero, size: size)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

/// The menu bar icon in its states, for the review.
private struct MenuBarIconSheet: View {
    var body: some View {
        HStack(spacing: 24) {
            ForEach([(false, false, false), (false, true, false), (true, false, false), (false, false, true)].indices, id: \.self) { i in
                let s = [(false, false, false), (false, true, false), (true, false, false), (false, false, true)][i]
                Image(nsImage: Glyph.menuBarImage(locked: s.0, remote: s.1, attention: s.2))
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: 36, height: 36)
                    .foregroundStyle(Palette.chalk)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.window)
    }
}
#endif
