import AppKit
import Combine
import MaclovingKit
import MaclovingOnboarding
import SwiftUI

/// Creates Edgehop's one Macloving object.
enum MaclovingSetup {
    /// It starts Sparkle, which can't run until the app has its Sparkle key (set when releases are set up for
    /// Edgehop); until then it is not created, so no error alert appears.
    @MainActor static func makeMacloving() -> Macloving? {
        guard updatesConfigured else { return nil }
        return Macloving(appSlug: "edgehop")
    }

    static var updatesConfigured: Bool {
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        return !key.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    private(set) var model: AppModel!
    private(set) var macloving: Macloving?
    private var statusItem: NSStatusItem?
    private let statusMenu = NSMenu()

    /// True when the app is only the host for unit tests: nothing starts, nothing shows.
    static let isTestHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || NSClassFromString("XCTestCase") != nil

    func applicationDidFinishLaunching(_ notification: Notification) {
        FontLoader.register()
        guard !Self.isTestHost else { return }
        let args = ProcessInfo.processInfo.arguments
        #if DEBUG
        let fixture = args.contains("-EdgehopFixtures")
        #else
        let fixture = false
        #endif
        model = AppModel(fixture: fixture)
        if !fixture && !model.isDryRun { macloving = MaclovingSetup.makeMacloving() }
        WindowRouter.shared.model = model
        WindowRouter.shared.macloving = macloving
        NSApp.mainMenu = MainMenu.build(target: self)
        if !model.isDryRun { installStatusItem() }
        model.start()
        observeModel()

        #if DEBUG
        if let i = args.firstIndex(of: "-EdgehopSnapshots"), i + 1 < args.count {
            Snapshots.run(model: model, to: URL(fileURLWithPath: args[i + 1]))
            return
        }
        #endif
        if model.isDryRun { return }
        if args.contains("-EdgehopPrintFingerprint") {
            // For support and tests: this Mac's certificate fingerprint, as Deskflow shows it.
            print((try? IdentityStore.loadOrCreate().fingerprint.colonHex) ?? "none")
            fflush(stdout)
            NSApp.terminate(nil)
            return
        }
        if args.contains("-EdgehopLaunchTiming") {
            // Time from the process starting to the app being ready, for measuring cold launch.
            var info = kinfo_proc()
            var size = MemoryLayout<kinfo_proc>.stride
            var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
            sysctl(&mib, 4, &info, &size, nil, 0)
            let start = Double(info.kp_proc.p_starttime.tv_sec) + Double(info.kp_proc.p_starttime.tv_usec) / 1_000_000
            print(String(format: "launch-ms %.0f", (Date().timeIntervalSince1970 - start) * 1000))
            fflush(stdout)
            NSApp.terminate(nil)
            return
        }
        if fixture || args.contains("-EdgehopOpenDesk") {
            WindowRouter.openDesk()
        } else if !MaclovingOnboarding.isShowing {
            Onboarding.showIfNeeded(model: model)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        model?.shutdown()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { WindowRouter.openDesk() }
        return true
    }

    // MARK: Menu bar item

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Glyph.menuBarImage(locked: false, remote: false, attention: false)
        item.button?.setAccessibilityLabel("Edgehop")
        statusMenu.delegate = self
        item.menu = statusMenu
        statusItem = item
    }

    /// Keeps the menu bar icon in step with the model (pointer away, locked, needs attention).
    private func observeModel() {
        withObservationTracking {
            _ = model.pointerOn
            _ = model.locked
            _ = model.approvals.count
            _ = model.engineProblem
            _ = model.controlledByServer
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.statusItem?.button?.image = Glyph.menuBarImage(
                    locked: self.model.locked,
                    remote: self.model.pointerOn != nil || self.model.controlledByServer,
                    attention: !self.model.approvals.isEmpty || self.model.engineProblem != nil)
                self.observeModel()
            }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === statusMenu else { return }
        StatusMenu.fill(menu, model: model, target: self)
    }

    // MARK: Actions (menus)

    @objc func openDesk(_ sender: Any?) { WindowRouter.openDesk() }
    @objc func openGuide(_ sender: Any?) { WindowRouter.openGuide() }
    @objc func openSettings(_ sender: Any?) { WindowRouter.openSettings() }
    @objc func showAbout(_ sender: Any?) { MaclovingAbout.show() }
    @objc func checkForUpdates(_ sender: Any?) { macloving?.updates.checkForUpdates() }
    @objc func reportProblem(_ sender: Any?) { NSWorkspace.shared.open(MaclovingAbout.support) }
    @objc func showWelcome(_ sender: Any?) { Onboarding.show(model: model) }
    @objc func toggleLock(_ sender: Any?) { model.toggleLock() }
    @objc func bringHome(_ sender: Any?) { model.bringPointerHome() }
    @objc func addComputer(_ sender: Any?) { WindowRouter.openDesk(); model.addComputer() }
    @objc func setRoleOff(_ sender: Any?) { model.setRole(.off) }
    @objc func setRoleMain(_ sender: Any?) { model.setRole(.main) }
    @objc func setRoleSecondary(_ sender: Any?) { model.setRole(.secondary) }
    @objc func reviewApproval(_ sender: Any?) { WindowRouter.openDesk() }
    @objc func undo(_ sender: Any?) { model.undoManager.undo() }
    @objc func redo(_ sender: Any?) { model.undoManager.redo() }
    @objc func removeSelected(_ sender: Any?) { if let s = model.selection { model.removeComputer(s) } }

    @objc func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(toggleLock(_:)):
            item.state = model.locked ? .on : .off
            return model.settings.role == .main
        case #selector(bringHome(_:)): return model.pointerOn != nil
        case #selector(setRoleOff(_:)): item.state = model.settings.role == .off ? .on : .off
        case #selector(setRoleMain(_:)): item.state = model.settings.role == .main ? .on : .off
        case #selector(setRoleSecondary(_:)): item.state = model.settings.role == .secondary ? .on : .off
        case #selector(undo(_:)):
            item.title = model.undoManager.undoMenuItemTitle
            return model.undoManager.canUndo
        case #selector(redo(_:)):
            item.title = model.undoManager.redoMenuItemTitle
            return model.undoManager.canRedo
        case #selector(removeSelected(_:)): return model.selection != nil
        case #selector(addComputer(_:)): return model.settings.role != .secondary
        case #selector(checkForUpdates(_:)): return macloving?.updates.canCheckForUpdates ?? false
        default: break
        }
        return true
    }
}

/// The application menu bar, shown while one of Edgehop's windows is in front.
@MainActor
enum MainMenu {
    static func build(target: AppDelegate) -> NSMenu {
        let main = NSMenu()
        func item(_ title: String, _ action: Selector?, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command, to t: AnyObject? = nil) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            i.target = t ?? (action.map { _ in target })
            return i
        }
        func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let m = NSMenu(title: title)
            items.forEach(m.addItem)
            let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            i.submenu = m
            return i
        }

        let app = submenu("Edgehop", [
            item("About Edgehop", #selector(AppDelegate.showAbout(_:))),
            item("Check for Updates…", #selector(AppDelegate.checkForUpdates(_:))),
            .separator(),
            item("Settings…", #selector(AppDelegate.openSettings(_:)), ","),
            .separator(),
            item("Hide Edgehop", #selector(NSApplication.hide(_:)), "h", to: NSApp),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option], to: NSApp),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:)), to: NSApp),
            .separator(),
            item("Quit Edgehop", #selector(NSApplication.terminate(_:)), "q", to: NSApp),
        ])
        let file = submenu("File", [
            item("Desk Plan", #selector(AppDelegate.openDesk(_:)), "1"),
            item("Add Computer", #selector(AppDelegate.addComputer(_:)), "n"),
            .separator(),
            item("Close", #selector(NSWindow.performClose(_:)), "w", to: nil),
        ])
        let edit = submenu("Edit", [
            item("Undo", #selector(AppDelegate.undo(_:)), "z"),
            item("Redo", #selector(AppDelegate.redo(_:)), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x", to: nil),
            item("Copy", #selector(NSText.copy(_:)), "c", to: nil),
            item("Paste", #selector(NSText.paste(_:)), "v", to: nil),
            item("Select All", #selector(NSText.selectAll(_:)), "a", to: nil),
            .separator(),
            item("Remove Computer", #selector(AppDelegate.removeSelected(_:)), "\u{8}"),
        ])
        let pointer = submenu("Pointer", [
            item("Lock Pointer to Its Screen", #selector(AppDelegate.toggleLock(_:)), "l", [.control, .option, .command]),
            item("Bring Pointer Back to This Mac", #selector(AppDelegate.bringHome(_:)), "m", [.control, .option, .command]),
            .separator(),
            item("Off", #selector(AppDelegate.setRoleOff(_:))),
            item("Main Computer", #selector(AppDelegate.setRoleMain(_:))),
            item("Secondary Computer", #selector(AppDelegate.setRoleSecondary(_:))),
        ])
        let window = submenu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m", to: nil),
            item("Zoom", #selector(NSWindow.performZoom(_:)), to: nil),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control], to: nil),
            .separator(),
            item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)), to: NSApp),
        ])
        NSApp.windowsMenu = window.submenu
        let help = submenu("Help", [
            item("Edgehop Setup Guide", #selector(AppDelegate.openGuide(_:)), "?"),
            item(MaclovingOnboarding.welcomeTitle, #selector(AppDelegate.showWelcome(_:))),
            .separator(),
            item("Report a Problem…", #selector(AppDelegate.reportProblem(_:))),
        ])
        NSApp.helpMenu = help.submenu
        [app, file, edit, pointer, window, help].forEach(main.addItem)
        return main
    }
}

/// The menu under the menu bar icon: what's happening, and the commands used most.
@MainActor
enum StatusMenu {
    static func fill(_ menu: NSMenu, model: AppModel, target: AppDelegate) {
        menu.removeAllItems()
        let status = NSMenuItem(title: model.statusLine, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        if model.settings.role == .main && SecureInput.isOn {
            let s = NSMenuItem(title: "Secure input is on: the pointer stays on this Mac", action: nil, keyEquivalent: "")
            s.isEnabled = false
            menu.addItem(s)
        }
        for a in model.approvals {
            let i = NSMenuItem(title: a.kind == .computer ? "\(a.name) wants to connect…" : "Approve \(a.address)…",
                               action: #selector(AppDelegate.reviewApproval(_:)), keyEquivalent: "")
            i.target = target
            menu.addItem(i)
        }
        menu.addItem(.separator())
        let lock = NSMenuItem(title: "Lock Pointer to Its Screen", action: #selector(AppDelegate.toggleLock(_:)), keyEquivalent: "l")
        lock.keyEquivalentModifierMask = [.control, .option, .command]
        lock.target = target
        menu.addItem(lock)
        let home = NSMenuItem(title: "Bring Pointer Back to This Mac", action: #selector(AppDelegate.bringHome(_:)), keyEquivalent: "m")
        home.keyEquivalentModifierMask = [.control, .option, .command]
        home.target = target
        menu.addItem(home)
        let role = NSMenuItem(title: "This Mac Is", action: nil, keyEquivalent: "")
        let roles = NSMenu()
        for (title, sel) in [("Off", #selector(AppDelegate.setRoleOff(_:))), ("Main Computer", #selector(AppDelegate.setRoleMain(_:))),
                             ("Secondary Computer", #selector(AppDelegate.setRoleSecondary(_:)))] {
            let i = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            i.target = target
            roles.addItem(i)
        }
        role.submenu = roles
        menu.addItem(role)
        menu.addItem(.separator())
        for (title, sel, key) in [("Desk Plan…", #selector(AppDelegate.openDesk(_:)), "1"), ("Setup Guide…", #selector(AppDelegate.openGuide(_:)), ""),
                                  ("Settings…", #selector(AppDelegate.openSettings(_:)), ",")] {
            let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
            i.target = target
            menu.addItem(i)
        }
        menu.addItem(.separator())
        for (title, sel) in [("About Edgehop", #selector(AppDelegate.showAbout(_:))), ("Check for Updates…", #selector(AppDelegate.checkForUpdates(_:)))] {
            let i = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            i.target = target
            menu.addItem(i)
        }
        let quit = NSMenuItem(title: "Quit Edgehop", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }
}
