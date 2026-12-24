import AppKit
import EdgehopCore
import EdgehopNet
import EdgehopProtocol
import Foundation
import Synchronization

/// This Mac as a secondary computer: it connects to the computer running Deskflow as the server, and posts
/// that computer's keyboard and mouse here while its pointer is on this Mac.
final class SecondaryEngine: @unchecked Sendable {
    struct Config: Sendable {
        var host: String
        var port: UInt16
        var screenName: String
        var keyboard: KeyboardOptions
        var shareClipboard: Bool
        /// Builds the connection's security. Called for every attempt, so trust changes apply at once.
        var security: @Sendable () -> Security
    }

    private struct State {
        var session: ClientSession
        var connection: FramedConnection?
        var keys: IncomingKeyMapper
        var reconnect = ReconnectPolicy()
        var stopped = false
        /// Bumped to cancel a scheduled retry.
        var retryGeneration = 0
        var screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        var keyboard: KeyboardOptions
    }

    private let state: Mutex<State>
    private let config: Config
    private let queue = DispatchQueue(label: "com.macloving.edgehop.secondary", qos: .userInteractive)
    private let injector: InputPoster
    private let emit: @Sendable (EngineEvent) -> Void
    private var ticker: DispatchSourceTimer?
    private let clipboardProvider: @MainActor @Sendable () -> String?

    init(config: Config, keyboard: KeyboardLayoutTable, screen: CGRect, poster: InputPoster = Injector(),
         clipboard: @escaping @MainActor @Sendable () -> String?, emit: @escaping @Sendable (EngineEvent) -> Void) {
        self.config = config
        self.injector = poster
        self.emit = emit
        self.clipboardProvider = clipboard
        state = Mutex(State(session: ClientSession(screenName: config.screenName, now: .now),
                            keys: IncomingKeyMapper(options: config.keyboard, layout: keyboard), screen: screen, keyboard: config.keyboard))
    }

    func start() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(250))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        ticker = t
        queue.async { self.connect() }
    }

    func stop() {
        let c = state.withLock { s -> FramedConnection? in
            s.stopped = true
            s.retryGeneration += 1
            return s.connection
        }
        ticker?.cancel()
        // On the queue that posts input: a key press being handled right now is finished first and then released,
        // and nothing is posted after this.
        queue.sync {
            releaseEverything()
            c?.send(.close)
            c?.close()
        }
    }

    /// Try again now (after waking, a network change, or approving the server's certificate).
    func reconnectNow() {
        queue.async {
            let (c, stopped) = self.state.withLock { s -> (FramedConnection?, Bool) in
                s.retryGeneration += 1
                s.reconnect.succeeded()
                return (s.connection, s.stopped)
            }
            guard !stopped else { return }
            if let c, !c.isClosed { return }
            self.connect()
        }
    }

    func update(keyboard: KeyboardLayoutTable) { state.withLock { $0.keys.layout = keyboard } }
    func update(options: KeyboardOptions) { state.withLock { $0.keys.options = options; $0.keyboard = options } }
    func update(screen: CGRect) { state.withLock { $0.screen = screen } }

    private func connect() {
        guard !state.withLock({ $0.stopped }) else { return }
        let c = FramedConnection(host: config.host, port: config.port, security: config.security(), queue: queue)
        state.withLock { s in
            s.connection = c
            s.session = ClientSession(screenName: config.screenName, now: .now)
        }
        c.start { [weak self] e in self?.connectionEvent(c, e) }
    }

    private func connectionEvent(_ c: FramedConnection, _ e: FramedConnection.Event) {
        switch e {
        case .ready:
            break   // the other computer still has to accept this Mac
        case .frame(let f):
            guard !state.withLock({ $0.stopped }) else { return }
            let actions = state.withLock { s -> [ClientAction] in
                let screen = s.screen
                return s.session.receive(f, now: .now) {
                    let p = CGEvent(source: nil)?.location ?? .zero
                    return ScreenInfo(x: Int16(clamping: Int(screen.minX)), y: Int16(clamping: Int(screen.minY)),
                                      width: Int16(clamping: Int(screen.width)), height: Int16(clamping: Int(screen.height)),
                                      mouseX: Int16(clamping: Int(p.x)), mouseY: Int16(clamping: Int(p.y)))
                }
            }
            perform(actions, c)
        case .closed(let reason):
            closed(c, reason: reason)
        }
    }

    private func perform(_ actions: [ClientAction], _ c: FramedConnection) {
        for a in actions {
            switch a {
            case .send(let m): c.send(m)
            case .sendRaw(let b): c.sendRaw(b)
            case .ready(let hello):
                state.withLock { $0.reconnect.succeeded() }
                emit(.serverConnected(address: config.host, dialect: hello.dialect.rawValue))
            case let .enter(x, y, _):
                // Nothing carries over from an earlier visit that wasn't ended properly.
                releaseEverything()
                injector.enter(at: CGPoint(x: Int(x), y: Int(y)))
                emit(.controlled(true))
            case .leave:
                releaseEverything()
                emit(.controlled(false))
                if config.shareClipboard { handBackClipboard(c) }
            case let .mouseMove(x, y):
                injector.move(to: CGPoint(x: Int(x), y: Int(y)))
            case let .mouseRelativeMove(dx, dy):
                injector.moveBy(dx: Double(dx), dy: Double(dy))
            case let .mouseButton(b, down):
                injector.button(b.rawValue, down: down)
            case let .wheel(dx, dy):
                injector.scroll(dx: dx, dy: dy, reversed: state.withLock { $0.keyboard.reverseScrolling })
            case let .keyDown(id, mask, button):
                for k in state.withLock({ $0.keys.keyDown(id, mask: mask, button: button) }) { injector.post(k) }
            case let .keyRepeat(id, mask, count, button):
                for k in state.withLock({ $0.keys.keyRepeat(id, mask: mask, count: count, button: button) }) { injector.post(k) }
            case let .keyUp(id, mask, button):
                for k in state.withLock({ $0.keys.keyUp(id, mask: mask, button: button) }) { injector.post(k) }
            case .clipboard(let content):
                if config.shareClipboard, let text = content.text { emit(.clipboardReceived(text)) }
            case .screensaver:
                break
            case .end(let reason):
                // Before closing, which picks the time of the next try.
                if !reason.isRetryable { state.withLock { $0.reconnect.refused() } }
                c.close()
            }
        }
    }

    private func handBackClipboard(_ c: FramedConnection) {
        let provider = clipboardProvider
        Task { @MainActor [weak self] in
            guard let self, let text = provider() else { return }
            let messages = self.state.withLock { $0.session.clipboardMessages(ClipboardContent(text: text)) }
            c.send(messages)
        }
    }

    /// No stuck keys: lets go of every key and button the other computer was holding.
    private func releaseEverything() {
        let ups = state.withLock { $0.keys.releaseAll() }
        for k in ups { injector.post(k) }
        injector.releaseButtons()
    }

    private func closed(_ c: FramedConnection, reason: String?) {
        let retry = state.withLock { s -> Duration? in
            guard s.connection === c else { return nil }
            s.connection = nil
            guard !s.stopped else { return nil }
            return s.reconnect.nextDelay()
        }
        releaseEverything()
        emit(.controlled(false))
        emit(.serverDisconnected(reason: reason, retryIn: retry))
        guard let retry else { return }
        let generation = state.withLock { s -> Int in s.retryGeneration += 1; return s.retryGeneration }
        let ms = Int(retry.components.seconds * 1000 + retry.components.attoseconds / 1_000_000_000_000_000)
        queue.asyncAfter(deadline: .now() + .milliseconds(ms)) { [weak self] in
            guard let self, self.state.withLock({ $0.retryGeneration == generation && !$0.stopped }) else { return }
            self.connect()
        }
    }

    private func tick() {
        let (actions, c) = state.withLock { s -> ([ClientAction], FramedConnection?) in
            guard let c = s.connection else { return ([], nil) }
            return (s.session.tick(now: .now), c)
        }
        if let c, !actions.isEmpty { perform(actions, c) }
    }
}
