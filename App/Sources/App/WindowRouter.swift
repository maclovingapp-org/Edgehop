import AppKit
import MaclovingKit
import SwiftUI

/// Opens Edgehop's windows: the desk plan, the setup guide and Settings. Edgehop lives in the menu bar; while
/// one of its windows is open it shows in the Dock and the app switcher too.
@MainActor
final class WindowRouter: NSObject, NSWindowDelegate {
    static let shared = WindowRouter()
    var model: AppModel!
    var macloving: Macloving?
    private var windows: [String: NSWindow] = [:]

    static func openDesk() { shared.open("desk") }
    static func openGuide() { shared.open("guide") }
    static func openSettings() { shared.open("settings") }

    private func open(_ id: String) {
        if let w = windows[id] {
            show(w)
            return
        }
        let w = makeWindow(id)
        windows[id] = w
        show(w)
    }

    func makeWindow(_ id: String) -> NSWindow {
        let (title, size, minSize, root): (String, NSSize, NSSize, AnyView) = switch id {
        case "guide": ("Edgehop Setup Guide", NSSize(width: 720, height: 760), NSSize(width: 560, height: 480), AnyView(SetupGuideView(model: model)))
        case "settings": ("Edgehop Settings", NSSize(width: 580, height: 680), NSSize(width: 520, height: 480), AnyView(SettingsView(model: model)))
        default: ("Edgehop", NSSize(width: 1180, height: 720), NSSize(width: 820, height: 520), AnyView(DeskWindowView(model: model)))
        }
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = title
        w.titlebarAppearsTransparent = true
        w.backgroundColor = NSColor.edgehop(light: 0xE3E8E3, dark: 0x1B272B)
        w.isReleasedWhenClosed = false
        w.contentMinSize = minSize
        w.collectionBehavior = id == "desk" ? [.fullScreenPrimary] : [.fullScreenAuxiliary]
        let host = NSHostingView(rootView: root.padding(.top, 28).ignoresSafeArea())
        w.contentView = host
        w.setFrameAutosaveName("Edgehop.\(id)")
        if !w.setFrameUsingName("Edgehop.\(id)") { w.center() }
        w.delegate = self
        w.identifier = NSUserInterfaceItemIdentifier(id)
        return w
    }

    private func show(_ w: NSWindow) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        Task { @MainActor in
            let anyOpen = self.windows.values.contains { $0.isVisible }
            if !anyOpen { NSApp.setActivationPolicy(.accessory) }
        }
    }

    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { model.undoManager }
}
