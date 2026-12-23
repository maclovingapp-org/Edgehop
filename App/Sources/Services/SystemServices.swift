import AppKit
import ApplicationServices
import Carbon
import EdgehopCore
import Foundation
import Network

// MARK: - Permissions

/// The two macOS privacy permissions Edgehop uses, and when.
///
/// - Accessibility: needed in both roles. As the main computer, to hold back the Mac's input while the pointer
///   is on another computer (an event tap that can swallow events); as the secondary, to post the other
///   computer's keystrokes and clicks.
/// - Input Monitoring: needed as the main computer, to read the keyboard while the pointer is elsewhere.
enum Permission: String, CaseIterable, Sendable {
    case accessibility, inputMonitoring

    var title: String {
        switch self {
        case .accessibility: "Accessibility"
        case .inputMonitoring: "Input Monitoring"
        }
    }

    var reason: String {
        switch self {
        case .accessibility: "Edgehop needs Accessibility to hold this Mac’s input back while you work on another computer, and to type and click for another computer."
        case .inputMonitoring: "Edgehop needs Input Monitoring to send what you type on this Mac to the other computer."
        }
    }

    var settingsURL: URL {
        switch self {
        case .accessibility: URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility")!
        case .inputMonitoring: URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ListenEvent")!
        }
    }

    var isGranted: Bool {
        switch self {
        case .accessibility: AXIsProcessTrusted()
        case .inputMonitoring: CGPreflightListenEventAccess()
        }
    }

    /// Asks macOS to show its prompt (once) and opens the right Settings pane.
    func request() {
        switch self {
        case .accessibility:
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        case .inputMonitoring:
            _ = CGRequestListenEventAccess()
        }
        NSWorkspace.shared.open(settingsURL)
    }

    /// The permissions a role needs.
    static func needed(for role: Role) -> [Permission] {
        switch role {
        case .off: []
        case .main: [.accessibility, .inputMonitoring]
        case .secondary: [.accessibility]
        }
    }
}

// MARK: - Keyboard layout

enum KeyboardLayoutReader {
    /// A snapshot of the current keyboard layout: what every key types with Shift, Option and Caps Lock.
    static func current() -> KeyboardLayoutTable {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue()
            ?? TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue() else {
            return KeyboardLayoutTable(identifier: "none", translations: [:])
        }
        return table(for: source)
    }

    /// The table for an installed layout by its ID, such as "com.apple.keylayout.German".
    static func table(forSourceID id: String) -> KeyboardLayoutTable? {
        let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource], let source = list.first else { return nil }
        return table(for: source)
    }

    static func table(for source: TISInputSource) -> KeyboardLayoutTable {
        guard let ptr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return KeyboardLayoutTable(identifier: "none", translations: [:])
        }
        let identifier: String = {
            guard let p = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return "unknown" }
            return Unmanaged<CFString>.fromOpaque(p).takeUnretainedValue() as String
        }()
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        var table: [KeyboardLayoutTable.Combo: KeyTranslation] = [:]
        data.withUnsafeBytes { raw in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return }
            for keyCode in UInt16(0)...127 where !MacKey.modifierKeys.contains(keyCode) {
                for (shift, option, caps) in [(false, false, false), (true, false, false), (false, true, false), (true, true, false), (false, false, true)] {
                    var mods: UInt32 = 0
                    if shift { mods |= UInt32(shiftKey >> 8) }
                    if option { mods |= UInt32(optionKey >> 8) }
                    if caps { mods |= UInt32(alphaLock >> 8) }
                    table[.init(keyCode: keyCode, shift: shift, option: option, capsLock: caps)] = translate(layout, keyCode, mods)
                }
            }
        }
        return KeyboardLayoutTable(identifier: identifier, translations: table)
    }

    private static func translate(_ layout: UnsafePointer<UCKeyboardLayout>, _ keyCode: UInt16, _ mods: UInt32) -> KeyTranslation {
        var dead: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 8)
        var count = 0
        let kbType = UInt32(LMGetKbdType())
        var status = UCKeyTranslate(layout, keyCode, UInt16(kUCKeyActionDown), mods, kbType, 0, &dead, chars.count, &count, &chars)
        guard status == noErr else { return .nothing }
        if count == 0 && dead != 0 {
            // A dead key: what it types followed by Space is its accent.
            status = UCKeyTranslate(layout, 49, UInt16(kUCKeyActionDown), 0, kbType, 0, &dead, chars.count, &count, &chars)
            guard status == noErr, count > 0, let s = String(utf16CodeUnits: chars, count: count).first else { return .nothing }
            return .deadKey(spacing: s)
        }
        guard count > 0 else { return .nothing }
        let s = String(utf16CodeUnits: chars, count: count)
        guard s.count == 1, let c = s.first, let scalar = c.unicodeScalars.first, scalar.value >= 0x20, scalar.value != 0x7F else {
            return .nothing
        }
        return .character(c)
    }

    /// Calls `change` whenever the person switches keyboard layout.
    static func observe(_ change: @escaping @Sendable () -> Void) -> NSObjectProtocol {
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil, queue: .main) { _ in change() }
    }
}

// MARK: - Displays

enum Displays {
    /// This Mac's displays in macOS global coordinates (points, y down, the main display's top-left at 0,0).
    @MainActor static func current() -> [MacDisplay] {
        NSScreen.screens.compactMap { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return nil }
            let b = CGDisplayBounds(id)
            return MacDisplay(id: id, frame: DeskRect(x: b.minX, y: b.minY, width: b.width, height: b.height), name: screen.localizedName)
        }
    }

    /// The bounding box of all displays, as the protocol reports a screen.
    @MainActor static func bounds() -> CGRect {
        NSScreen.screens.reduce(CGRect.null) { r, s in
            guard let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return r }
            return r.union(CGDisplayBounds(id))
        }
    }
}

// MARK: - Clipboard

/// The text clipboard. Edgehop reads it only when the pointer leaves this Mac, and writes it only when the
/// other computer hands its clipboard over. It never watches it on a timer.
@MainActor
final class Pasteboard {
    private var lastSeenChange = NSPasteboard.general.changeCount
    private var lastWrittenChange = -1

    /// The text, if the clipboard changed since Edgehop last looked (and Edgehop didn't write it).
    func takeChangedText() -> String? {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastSeenChange else { return nil }
        lastSeenChange = pb.changeCount
        guard pb.changeCount != lastWrittenChange else { return nil }
        return pb.string(forType: .string)
    }

    /// The text now, whether or not it changed.
    func currentText() -> String? { NSPasteboard.general.string(forType: .string) }

    func write(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        lastWrittenChange = pb.changeCount
        lastSeenChange = pb.changeCount
    }

    /// Marks the current clipboard as seen (sent), so it isn't sent again.
    func markSeen() { lastSeenChange = NSPasteboard.general.changeCount }
}

// MARK: - Secure input

enum SecureInput {
    /// True while a password field (or an app that asked for it) has macOS secure input on. Event taps can't
    /// see the keyboard then.
    static var isOn: Bool {
        #if DEBUG
        if ignoredForDryRun { return false }
        #endif
        return IsSecureEventInputEnabled()
    }

    #if DEBUG
    /// Dry runs on a Mac where another app holds secure input can't cross otherwise.
    static let ignoredForDryRun = ProcessInfo.processInfo.arguments.contains("-EdgehopIgnoreSecureInput")
    #endif
}

// MARK: - Sleep, wake and network changes

/// Tells Edgehop when to reconnect right away instead of waiting out a back-off: after waking from sleep,
/// after the screens unlock, and when the network changes.
@MainActor
final class SystemWatch {
    enum Event { case willSleep, didWake, networkChanged, sessionResigned, sessionBecameActive, displaysChanged }

    private var observers: [NSObjectProtocol] = []
    private let monitor = NWPathMonitor()
    private var lastPath: String?

    init(_ handler: @escaping @MainActor (Event) -> Void) {
        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { handler(.willSleep) }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { handler(.didWake) }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { handler(.sessionResigned) }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { handler(.sessionBecameActive) }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { handler(.displaysChanged) }
        })
        monitor.pathUpdateHandler = { [weak self] path in
            let summary = "\(path.status) \(path.availableInterfaces.map(\.name).sorted())"
            Task { @MainActor in
                guard let self else { return }
                if self.lastPath != nil && self.lastPath != summary { handler(.networkChanged) }
                self.lastPath = summary
            }
        }
        monitor.start(queue: DispatchQueue(label: "edgehop.path"))
    }

    func stop() {
        monitor.cancel()
        for o in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(o)
            NotificationCenter.default.removeObserver(o)
        }
        observers.removeAll()
    }
}

// MARK: - Addresses

enum LocalAddresses {
    /// This Mac's IPv4 addresses on active interfaces (Wi-Fi, Ethernet), for the setup guide.
    static func ipv4() -> [(interface: String, address: String)] {
        var out: [(String, String)] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let i = p {
            defer { p = i.pointee.ifa_next }
            let flags = Int32(i.pointee.ifa_flags)
            guard let sa = i.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET),
                  flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            let name = String(cString: i.pointee.ifa_name)
            guard name.hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                let bytes = host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
                out.append((name, String(decoding: bytes, as: UTF8.self)))
            }
        }
        return out.sorted { $0.0 < $1.0 }
    }
}
