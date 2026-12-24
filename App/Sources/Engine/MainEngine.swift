import AppKit
import EdgehopCore
import EdgehopNet
import EdgehopProtocol
import Foundation
import Synchronization

/// A value shared across threads behind a lock.
final class Locked<Value: Sendable>: Sendable {
    private let mutex: Mutex<Value>
    init(_ value: Value) { mutex = Mutex(value) }
    func withLock<R>(_ body: (inout Value) throws -> R) rethrows -> R { try mutex.withLock { try body(&$0) } }
    var value: Value { withLock { $0 } }
}

/// What the engines tell the app. Delivered on the main actor.
enum EngineEvent: Sendable {
    case listening(port: UInt16)
    case failed(String)
    /// A computer connected and identified itself.
    case peerConnected(name: String, address: String, fingerprint: Fingerprint?)
    case peerScreen(name: String, width: Int, height: Int)
    case peerDisconnected(name: String, reason: String?)
    /// An unknown computer tried to connect; the person decides. `name` is what it called itself, if it got
    /// that far.
    case approvalNeeded(name: String?, fingerprint: Fingerprint, address: String)
    /// A known computer came back with a different certificate; refused.
    case fingerprintChanged(name: String, expected: Fingerprint, got: Fingerprint)
    /// Where the pointer is now (nil: on this Mac).
    case pointerOn(PeerID?)
    case clipboardReceived(String)
    case lockChanged(Bool)
    case secureInputBlocked
    case tapUnavailable
    // Secondary role
    case serverConnected(address: String, dialect: String)
    case serverDisconnected(reason: String?, retryIn: Duration?)
    case controlled(Bool)
}

/// The keyboard shortcuts Edgehop watches for in every app.
enum Shortcuts {
    /// ⌃⌥⌘L: keep the pointer on the screen it is on.
    static let lockKey: UInt16 = 37
    /// ⌃⌥⌘M: bring the pointer back to this Mac.
    static let homeKey: UInt16 = 46
    static func isChord(_ m: MacModifiers) -> Bool { m.hasControl && m.hasOption && m.hasCommand && !m.hasShift }
}

/// This Mac as the main computer: it listens for Deskflow clients, watches the Mac's input with an event tap,
/// and while the pointer is on another computer, holds the input back and sends it there.
final class MainEngine: @unchecked Sendable {
    struct Config: Sendable {
        var port: UInt16
        var security: Security
        var shareClipboard: Bool
        var mediaKeysFollowPointer: Bool
    }

    private struct Link {
        let connection: FramedConnection
        var session: ServerSession
        var peerID: PeerID?
        var name: String?
        var ready: Bool { if case .ready = session.phase { peerID != nil } else { false } }
    }

    private struct State {
        var layout: DeskLayout
        var navigator: EdgeNavigator
        var keyboard: KeyboardLayoutTable
        var links: [ObjectIdentifier: Link] = [:]
        /// The computer the pointer is on, and where on it, in its pixels.
        var remote: (peer: PeerID, link: ObjectIdentifier, pixel: DeskPoint)?
        var mappers: [PeerID: OutgoingKeyMapper] = [:]
        var macModifiers: MacModifiers = []
        var localButtons: Set<Int64> = []
        var remoteButtons: Set<UInt8> = []
        var scrollRemainder = (x: 0.0, y: 0.0)
        var locked = false
        var lastSecureCheck: TimeInterval = 0
        var lastSecureNotice: TimeInterval = -100
        var secureInput = false
        var stopped = false
        var localHolds = LocalHolds()
    }

    private let state: Mutex<State>
    private let config: Config
    private let trust: Locked<TrustStore>
    private let queue = DispatchQueue(label: "com.macloving.edgehop.main", qos: .userInteractive)
    private let emit: @Sendable (EngineEvent) -> Void
    private let parking: PointerParker
    private var listener: ConnectionListener?
    private var tap: EventTap?
    private var ticker: DispatchSourceTimer?
    /// Reads the clipboard on the main thread when the pointer leaves for another computer.
    private let clipboardProvider: @MainActor @Sendable () -> String?

    init(config: Config, layout: DeskLayout, keyboard: KeyboardLayoutTable, trust: Locked<TrustStore>,
         parker: PointerParker = PointerParking(),
         clipboard: @escaping @MainActor @Sendable () -> String?, emit: @escaping @Sendable (EngineEvent) -> Void) {
        self.config = config
        self.parking = parker
        self.trust = trust
        self.emit = emit
        self.clipboardProvider = clipboard
        state = Mutex(State(layout: layout, navigator: EdgeNavigator(layout: DeskLayout(macOrigin: layout.macOrigin, macDisplays: layout.macDisplays, peers: [], cornerGuard: layout.cornerGuard)), keyboard: keyboard))
    }

    // MARK: Start and stop

    /// Starts listening and, unless `useTap` is false (Debug dry runs feed events through `feed`), the tap.
    func start(useTap: Bool = true) {
        if useTap {
            let tap = EventTap(handler: { [weak self] type, event in self?.handle(type, event) ?? false },
                               onDisabled: { [weak self] byTimeout in self?.tapWasDisabled(byTimeout) })
            guard tap.start() else {
                emit(.tapUnavailable)
                return
            }
            self.tap = tap
        }
        do {
            let listener = try ConnectionListener(port: config.port, security: config.security, queue: queue)
            listener.start { [weak self] e in self?.listenerEvent(e) }
            self.listener = listener
        } catch {
            emit(.failed("Edgehop couldn't listen on port \(config.port): \(error.localizedDescription)"))
        }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(200))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        ticker = t
    }

    func stop() {
        // First, so the pointer can't leave again behind this function's back.
        let links = state.withLock { s -> [Link] in s.stopped = true; return Array(s.links.values) }
        goHome(reason: nil)
        for l in links {
            var session = l.session
            for case .send(let m) in session.stop() { l.connection.send(m) }
            l.connection.close()
        }
        ticker?.cancel()
        listener?.stop()
        tap?.stop()
        tap = nil
        listener = nil
    }

    func update(layout: DeskLayout) {
        state.withLock { s in
            s.layout = layout
            for (id, _) in s.mappers {
                if let peer = layout.peer(id) { s.mappers[id]?.options = peer.keyboard }
            }
            s.navigator.update(layout: Self.reachable(layout, links: s.links))
        }
    }

    func update(keyboard: KeyboardLayoutTable) {
        state.withLock { s in
            s.keyboard = keyboard
            for k in s.mappers.keys { s.mappers[k]?.layout = keyboard }
        }
    }

    func setLocked(_ locked: Bool) {
        state.withLock { s in s.locked = locked; s.navigator.locked = locked }
        emit(.lockChanged(locked))
    }

    var isLocked: Bool { state.withLock { $0.locked } }

    /// Only computers that are connected and ready can be crossed to.
    private static func reachable(_ layout: DeskLayout, links: [ObjectIdentifier: Link]) -> DeskLayout {
        var l = layout
        let ready = Set(links.values.filter(\.ready).compactMap(\.peerID))
        l.peers = layout.peers.filter { ready.contains($0.id) }
        return l
    }

    // MARK: Network

    private func listenerEvent(_ e: ConnectionListener.Event) {
        switch e {
        case .ready(let port): emit(.listening(port: port))
        case .failed(let s): emit(.failed(s))
        case .connection(let c): accept(c)
        }
    }

    private static let maximumUnidentified = 32

    private func accept(_ c: FramedConnection) {
        let id = ObjectIdentifier(c)
        let accepted = state.withLock { s -> Bool in
            // Anyone on the network can open a connection. Those that haven't said who they are are limited, so
            // they can't use up this Mac's memory; computers already known aren't affected.
            guard !s.stopped, s.links.values.count(where: { $0.name == nil }) < Self.maximumUnidentified else { return false }
            s.links[id] = Link(connection: c, session: ServerSession(dialect: .barrier, now: .now))
            return true
        }
        guard accepted else { c.close(); return }
        c.start { [weak self] e in self?.connectionEvent(id, c, e) }
    }

    private func connectionEvent(_ id: ObjectIdentifier, _ c: FramedConnection, _ e: FramedConnection.Event) {
        switch e {
        case .ready:
            let greeting = state.withLock { $0.links[id]?.session.greeting() }
            if let greeting { c.sendRaw(greeting) }
        case .frame(let f):
            let events = state.withLock { s -> [ServerEvent] in s.links[id]?.session.receive(f, now: .now) ?? [] }
            handle(events, id, c)
        case .closed(let reason):
            disconnected(id, reason: reason)
        }
    }

    private func handle(_ events: [ServerEvent], _ id: ObjectIdentifier, _ c: FramedConnection) {
        for ev in events {
            switch ev {
            case .send(let m):
                c.send(m)
            case let .identified(name, _):
                identify(name: name, id, c)
            case .screen(let info):
                let name = state.withLock { s -> String? in
                    s.navigator.update(layout: Self.reachable(s.layout, links: s.links))
                    return s.links[id]?.name
                }
                if let name { emit(.peerScreen(name: name, width: Int(info.width), height: Int(info.height))) }
                // Now crossable.
                state.withLock { s in s.navigator.update(layout: Self.reachable(s.layout, links: s.links)) }
            case .clipboard(let content):
                if config.shareClipboard, let text = content.text { emit(.clipboardReceived(text)) }
            case .end(let reason):
                c.close()
                _ = reason
            }
        }
    }

    private func identify(name: String, _ id: ObjectIdentifier, _ c: FramedConnection) {
        let fingerprint = c.peerFingerprint
        if fingerprint == nil, case .tls = config.security {
            // An encrypted connection always has a certificate; without one there's nothing to approve.
            reject(id, c, .closedByPeer)
            return
        }
        if let fingerprint {
            let decision = trust.withLock { $0.admit(name: name, fingerprint: fingerprint) }
            switch decision {
            case .trusted: break
            case .unknown:
                emit(.approvalNeeded(name: name, fingerprint: fingerprint, address: c.remoteDescription))
                reject(id, c, .closedByPeer)
                return
            case .changed(let expected):
                emit(.fingerprintChanged(name: name, expected: expected, got: fingerprint))
                reject(id, c, .closedByPeer)
                return
            }
        }
        let outcome = state.withLock { s -> (accept: [ServerEvent], peer: PeerID?)? in
            if s.links.values.contains(where: { $0.name?.caseInsensitiveCompare(name) == .orderedSame && $0.connection !== c }) {
                return nil
            }
            guard var link = s.links[id] else { return ([], nil) }
            link.name = name
            link.peerID = s.layout.peer(named: name)?.id
            let events = link.session.accept()
            s.links[id] = link
            if let pid = link.peerID, let peer = s.layout.peer(pid) {
                s.mappers[pid] = OutgoingKeyMapper(options: peer.keyboard, layout: s.keyboard)
            }
            return (events, link.peerID)
        }
        guard let outcome else { reject(id, c, .nameInUse); return }
        for case .send(let m) in outcome.accept { c.send(m) }
        emit(.peerConnected(name: name, address: c.remoteDescription, fingerprint: fingerprint))
    }

    /// Called by the app once it has added a newly arrived computer to the desk.
    func bind(name: String, to peer: PeerID) {
        state.withLock { s in
            for (k, var link) in s.links where link.name?.caseInsensitiveCompare(name) == .orderedSame {
                link.peerID = peer
                s.links[k] = link
                if let p = s.layout.peer(peer) { s.mappers[peer] = OutgoingKeyMapper(options: p.keyboard, layout: s.keyboard) }
            }
            s.navigator.update(layout: Self.reachable(s.layout, links: s.links))
        }
    }

    private func reject(_ id: ObjectIdentifier, _ c: FramedConnection, _ reason: SessionEnd) {
        let events = state.withLock { s -> [ServerEvent] in s.links[id]?.session.reject(reason) ?? [] }
        for case .send(let m) in events { c.send(m) }
        queue.asyncAfter(deadline: .now() + 0.2) { c.close() }
    }

    private func disconnected(_ id: ObjectIdentifier, reason: String?) {
        let (name, wasRemote) = state.withLock { s -> (String?, Bool) in
            let link = s.links.removeValue(forKey: id)
            let wasRemote = s.remote?.link == id
            s.navigator.update(layout: Self.reachable(s.layout, links: s.links))
            return (link?.name, wasRemote)
        }
        if wasRemote { goHome(reason: nil, sendLeave: false) }
        if let name { emit(.peerDisconnected(name: name, reason: reason)) }
    }

    private func tick() {
        let work = state.withLock { s -> [(FramedConnection, [ServerEvent], ObjectIdentifier)] in
            s.links.map { k, v in
                var link = v
                let events = link.session.tick(now: .now)
                s.links[k] = link
                return (v.connection, events, k)
            }
        }
        for (c, events, id) in work { handle(events, id, c) }
        // Secure input can turn on without any input event reaching the tap: check while away.
        if state.withLock({ $0.remote != nil }), SecureInput.isOn {
            goHome(reason: .secureInputBlocked)
        }
    }

    // MARK: The tap

    /// Decides one event as the tap would (Debug dry runs). Returns whether it was held back.
    func feed(_ type: CGEventType, _ event: CGEvent) -> Bool { handle(type, event) }

    /// Decides one event. Runs on the tap thread.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .flagsChanged:
            return modifiersChanged(event)
        case .keyDown, .keyUp:
            return key(event, down: type == .keyDown)
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            return mouseMoved(event)
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseUp, .rightMouseUp, .otherMouseUp:
            return mouseButton(type, event)
        case .scrollWheel:
            return scroll(event)
        case EventTap.systemDefinedType:
            return mediaKey(event)
        default:
            return false
        }
    }

    private func remoteLink(_ s: State) -> (FramedConnection, PeerID)? {
        guard let r = s.remote, let link = s.links[r.link] else { return nil }
        return (link.connection, r.peer)
    }

    private func modifiersChanged(_ event: CGEvent) -> Bool {
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let mods = MacModifiers(cgFlags: event.flags)
        var wentDownHere = false
        let send = state.withLock { s -> (FramedConnection, [Message])? in
            s.macModifiers = mods
            let down = MacModifiers.forKey(keyCode).map(mods.contains) ?? false
            guard let (c, peer) = remoteLink(s) else {
                // Caps Lock reports a state, not a held key.
                if keyCode != MacKey.capsLock { s.localHolds.changedHere(keyCode, down: down) }
                return nil
            }
            wentDownHere = s.localHolds.changedAway(keyCode, down: down)
            let messages = s.mappers[peer]?.modifierChanged(keyCode: keyCode, after: mods) ?? []
            return (c, messages)
        }
        guard let (c, messages) = send else { return false }
        c.send(messages)
        return !wentDownHere
    }

    private func key(_ event: CGEvent, down: Bool) -> Bool {
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        let mods = MacModifiers(cgFlags: event.flags)
        if Shortcuts.isChord(mods) && (keyCode == Shortcuts.lockKey || keyCode == Shortcuts.homeKey) {
            if down && !isRepeat {
                if keyCode == Shortcuts.lockKey {
                    let locked = state.withLock { s -> Bool in s.locked.toggle(); s.navigator.locked = s.locked; return s.locked }
                    emit(.lockChanged(locked))
                } else {
                    goHome(reason: nil)
                }
            }
            return true
        }
        var wentDownHere = false
        let send = state.withLock { s -> (FramedConnection, [Message])? in
            s.macModifiers = mods
            guard let (c, peer) = remoteLink(s) else {
                s.localHolds.changedHere(keyCode, down: down)
                return nil
            }
            wentDownHere = s.localHolds.changedAway(keyCode, down: down)
            let messages = s.mappers[peer]?.keyEvent(keyCode: keyCode, down: down, isRepeat: isRepeat, modifiers: mods) ?? []
            return (c, messages)
        }
        guard let (c, messages) = send else { return false }
        c.send(messages)
        return !wentDownHere
    }

    private func mediaKey(_ event: CGEvent) -> Bool {
        guard config.mediaKeysFollowPointer, state.withLock({ $0.remote != nil }),
              let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else { return false }
        let keyType = (ns.data1 & 0xFFFF_0000) >> 16
        let keyState = (ns.data1 & 0xFF00) >> 8
        let send = state.withLock { s -> (FramedConnection, [Message])? in
            guard let (c, peer) = remoteLink(s) else { return nil }
            return (c, s.mappers[peer]?.mediaKey(keyType, down: keyState == 0xA, modifiers: s.macModifiers) ?? [])
        }
        guard let (c, messages) = send, !messages.isEmpty else { return false }
        c.send(messages)
        return true
    }

    private func mouseButton(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let number = event.getIntegerValueField(.mouseEventButtonNumber)
        let down = type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown
        let wire: UInt8 = switch number {
        case 0: 1
        case 1: 3
        case 2: 2
        default: UInt8(clamping: number + 1)
        }
        let send = state.withLock { s -> (FramedConnection, Message)? in
            guard let (c, _) = remoteLink(s) else {
                if down { s.localButtons.insert(number) } else { s.localButtons.remove(number) }
                return nil
            }
            if down { s.remoteButtons.insert(wire) } else { s.remoteButtons.remove(wire) }
            return (c, down ? .mouseDown(button: MouseButton(rawValue: wire)) : .mouseUp(button: MouseButton(rawValue: wire)))
        }
        guard let (c, m) = send else { return false }
        c.send(m)
        return true
    }

    private func scroll(_ event: CGEvent) -> Bool {
        let continuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        let send = state.withLock { s -> (FramedConnection, Message)? in
            guard let (c, peer) = remoteLink(s) else { return nil }
            let reverse = s.layout.peer(peer)?.keyboard.reverseScrolling == true ? -1.0 : 1.0
            var dy: Double, dx: Double
            if continuous {
                // Trackpads and Magic Mouse: points of movement. About 40 points is one notch.
                dy = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1) * 3
                dx = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2) * 3
            } else {
                dy = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1) * 120
                dx = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2) * 120
            }
            dy = dy * reverse + s.scrollRemainder.y
            dx = -dx * reverse + s.scrollRemainder.x
            let iy = dy.rounded(.towardZero), ix = dx.rounded(.towardZero)
            s.scrollRemainder = (dx - ix, dy - iy)
            guard iy != 0 || ix != 0 else { return (c, .noOp) }
            return (c, .mouseWheel(dx: Int16(clamping: Int(ix)), dy: Int16(clamping: Int(iy))))
        }
        guard let (c, m) = send else { return false }
        if m != .noOp { c.send(m) }
        return true
    }

    private func mouseMoved(_ event: CGEvent) -> Bool {
        let location = event.location
        let delta = DeskPoint(x: Double(event.getIntegerValueField(.mouseEventDeltaX)), y: Double(event.getIntegerValueField(.mouseEventDeltaY)))
        let now = ProcessInfo.processInfo.systemUptime

        enum Outcome { case pass, swallow, send(FramedConnection, Message), enter(Crossing), leave(Crossing, from: FramedConnection), blocked }
        let outcome = state.withLock { s -> Outcome in
            guard let r = s.remote else {
                // On this Mac: only a push past an edge with a doorway does anything.
                guard s.localButtons.isEmpty, !s.locked, !s.stopped,
                      let crossing = s.navigator.crossingFromMac(location: DeskPoint(x: location.x, y: location.y), delta: delta) else { return .pass }
                if now - s.lastSecureCheck > 0.25 { s.secureInput = SecureInput.isOn; s.lastSecureCheck = now }
                if s.secureInput {
                    guard now - s.lastSecureNotice > 5 else { return .pass }
                    s.lastSecureNotice = now
                    return .blocked
                }
                return .enter(crossing)
            }
            guard let link = s.links[r.link] else { return .swallow }
            switch s.navigator.move(onPeer: r.peer, from: r.pixel, delta: delta) {
            case .stay(let p):
                let old = (Int16(clamping: Int(r.pixel.x)), Int16(clamping: Int(r.pixel.y)))
                s.remote?.pixel = p
                let new = (Int16(clamping: Int(p.x)), Int16(clamping: Int(p.y)))
                return old == new ? .swallow : .send(link.connection, .mouseMove(x: new.0, y: new.1))
            case .cross(let crossing):
                if !s.remoteButtons.isEmpty { return .swallow }
                return .leave(crossing, from: link.connection)
            }
        }
        switch outcome {
        case .pass: return false
        case .swallow: return true
        case .blocked:
            emit(.secureInputBlocked)
            return false
        case let .send(c, m):
            c.send(m)
            return true
        case .enter(let crossing):
            enter(crossing, exitPoint: location)
            return true
        case let .leave(crossing, from):
            leave(from)
            if case .peer = crossing.to {
                enter(crossing, exitPoint: nil)
            } else {
                arriveHome(at: CGPoint(x: crossing.localPoint.x, y: crossing.localPoint.y))
            }
            return true
        }
    }

    /// Moves the pointer onto another computer.
    private func enter(_ crossing: Crossing, exitPoint: CGPoint?) {
        guard case .peer(let peer) = crossing.to else { return }
        let entered = state.withLock { s -> (FramedConnection, [Message])? in
            guard !s.stopped, let (key, link) = s.links.first(where: { $0.value.peerID == peer && $0.value.ready }) else { return nil }
            var l = link
            let mask = s.mappers[peer]?.mask(for: s.macModifiers) ?? []
            let messages = l.session.enter(x: Int16(clamping: Int(crossing.localPoint.x)), y: Int16(clamping: Int(crossing.localPoint.y)), modifiers: mask, clipboard: nil)
            s.links[key] = l
            s.remote = (peer, key, crossing.localPoint)
            s.remoteButtons = []
            return (link.connection, messages)
        }
        guard let (c, messages) = entered else { return }
        c.send(messages)
        if let exitPoint { parking.park(at: Self.parkPoint(exitPoint, side: crossing.doorway.side)) }
        emit(.pointerOn(peer))
        if config.shareClipboard {
            let provider = clipboardProvider
            Task { @MainActor [weak self] in
                guard let text = provider() else { return }
                self?.sendClipboard(text, to: peer)
            }
        }
    }

    private func sendClipboard(_ text: String, to peer: PeerID) {
        let out = state.withLock { s -> (FramedConnection, [Message])? in
            guard let r = s.remote, r.peer == peer, let link = s.links[r.link] else { return nil }
            return (link.connection, [.grabClipboard(id: 0, sequence: link.session.sequence)]
                    + ClipboardTransfer.messages(for: ClipboardContent(text: text), sequence: link.session.sequence))
        }
        if let (c, messages) = out { c.send(messages) }
    }

    /// Takes the pointer off the current computer: releases everything held there.
    private func leave(_ c: FramedConnection) {
        let releases = state.withLock { s -> [Message] in
            guard let r = s.remote else { return [] }
            var out = s.mappers[r.peer]?.releaseAll() ?? []
            out += s.remoteButtons.sorted().map { .mouseUp(button: MouseButton(rawValue: $0)) }
            s.remoteButtons = []
            s.remote = nil
            return out
        }
        c.send(releases + [.leave])
    }

    private func arriveHome(at point: CGPoint?) {
        parking.release(at: point)
        emit(.pointerOn(nil))
    }

    /// Brings the pointer back to this Mac from wherever it is, releasing everything held on the other computer.
    func goHome(reason: EngineEvent?, sendLeave: Bool = true) {
        let link = state.withLock { s -> FramedConnection? in
            guard let r = s.remote else { return nil }
            return s.links[r.link]?.connection
        }
        if let link, sendLeave { leave(link) } else { state.withLock { $0.remote = nil } }
        if parking.isParked || link != nil {
            parking.release(at: nil)
            emit(.pointerOn(nil))
        }
        if let reason { emit(reason) }
    }

    private func tapWasDisabled(_ byTimeout: Bool) {
        // macOS turned the tap off (it was too slow, or secure input started). It has been turned back on;
        // never leave the pointer stranded on another computer.
        goHome(reason: byTimeout ? nil : .secureInputBlocked)
    }

    /// Where to keep the Mac's cursor while it is away: inside the display, clear of the edge it left by, so
    /// it doesn't reveal the Dock or trigger a hot corner.
    static func parkPoint(_ p: CGPoint, side: Side) -> CGPoint {
        let inset: CGFloat = 40
        return switch side {
        case .right: CGPoint(x: p.x - inset, y: p.y)
        case .left: CGPoint(x: p.x + inset, y: p.y)
        case .bottom: CGPoint(x: p.x, y: p.y - inset)
        case .top: CGPoint(x: p.x, y: p.y + inset)
        }
    }
}
