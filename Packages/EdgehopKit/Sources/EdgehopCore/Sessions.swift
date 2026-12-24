import EdgehopProtocol
import Foundation

/// Why a session ended, in words the menu can show.
public enum SessionEnd: Equatable, Sendable, CustomStringConvertible {
    case closedByPeer
    case incompatibleVersion(ProtocolVersion)
    case nameInUse
    case unknownName(String)
    case protocolError(String)
    case timedOut
    case localStop

    public var description: String {
        switch self {
        case .closedByPeer: "The other computer closed the connection."
        case .incompatibleVersion(let v): "The other computer speaks protocol \(v), which Edgehop can't use."
        case .nameInUse: "Another computer is already connected with this Mac's name."
        case .unknownName(let n): "The other computer doesn't know a screen named “\(n)”."
        case .protocolError(let s): "The other computer sent something Edgehop didn't understand (\(s))."
        case .timedOut: "The other computer stopped answering."
        case .localStop: "Stopped."
        }
    }

    /// Whether trying again later can help.
    public var isRetryable: Bool {
        switch self {
        case .closedByPeer, .timedOut, .nameInUse: true
        case .incompatibleVersion, .unknownName, .protocolError, .localStop: false
        }
    }
}

/// Keep-alive timing. The server sends a keep-alive every interval and each side drops the other after
/// hearing nothing for three intervals.
public struct Heartbeat: Sendable, Equatable {
    public var interval: Duration
    public static let `default` = Heartbeat(interval: .seconds(3))
    public var deadline: Duration { interval * 3 }
}

// MARK: - This Mac as the secondary computer

/// What a client session asks the app to do.
public enum ClientAction: Equatable, Sendable {
    case send(Message)
    case sendRaw([UInt8])
    /// The server accepted this Mac.
    case ready(server: Hello)
    case enter(x: Int16, y: Int16, modifiers: ModifierMask)
    case leave
    case mouseMove(x: Int16, y: Int16)
    case mouseRelativeMove(dx: Int16, dy: Int16)
    case mouseButton(MouseButton, down: Bool)
    case wheel(dx: Int16, dy: Int16)
    case keyDown(KeyID, ModifierMask, button: UInt16)
    case keyRepeat(KeyID, ModifierMask, count: UInt16, button: UInt16)
    case keyUp(KeyID, ModifierMask, button: UInt16)
    case clipboard(ClipboardContent)
    case screensaver(Bool)
    case end(SessionEnd)
}

/// The protocol for this Mac as a secondary computer (a Deskflow client), as a state machine with no I/O.
public struct ClientSession: Sendable {
    public enum Phase: Equatable, Sendable { case awaitingHello, connected, ended(SessionEnd) }

    public let screenName: String
    public private(set) var phase: Phase = .awaitingHello
    public private(set) var server: Hello?
    public private(set) var active = false
    public private(set) var heartbeat = Heartbeat.default
    public private(set) var options: [UInt32: UInt32] = [:]
    /// The server's sequence number from the last enter, used when sending the clipboard back.
    public private(set) var sequence: UInt32 = 0
    private var lastHeard: ContinuousClock.Instant
    private var assembler = ClipboardTransfer.Assembler()

    public init(screenName: String, now: ContinuousClock.Instant) {
        self.screenName = screenName
        lastHeard = now
    }

    /// Handles one framed message from the server. `info` is this Mac's screen, asked for when the server
    /// queries it.
    public mutating func receive(_ frame: [UInt8], now: ContinuousClock.Instant, info: () -> ScreenInfo) -> [ClientAction] {
        lastHeard = now
        if case .ended = phase { return [] }
        if phase == .awaitingHello {
            guard let hello = try? Hello.decode(frame) else {
                return end(.protocolError("no greeting"))
            }
            guard hello.version >= ProtocolVersion.minimumSupported, hello.version.major == 1 else {
                return end(.incompatibleVersion(hello.version))
            }
            server = hello
            phase = .connected
            let reply = Hello(dialect: hello.dialect, version: .edgehop, name: screenName)
            return [.sendRaw(reply.encode())]
        }
        let message: Message
        do { message = try Message.decode(frame) } catch { return end(.protocolError("bad message")) }
        switch message {
        case .queryInfo:
            return [.send(.info(info()))]
        case .infoAcknowledged:
            return server.map { [.ready(server: $0)] } ?? []
        case .resetOptions:
            options = [:]
            heartbeat = .default
            return []
        case .setOptions(let values):
            for (k, v) in ProtocolOption.pairs(values) { options[k] = v }
            if let ms = options[ProtocolOption.heartbeat], ms >= 500 { heartbeat = Heartbeat(interval: .milliseconds(Int(ms))) }
            return []
        case .keepAlive:
            return [.send(.keepAlive)]
        case .noOp:
            return []
        case let .enter(x, y, seq, mods):
            active = true
            sequence = seq
            return [.enter(x: x, y: y, modifiers: mods)]
        case .leave:
            // Only a real leave counts: it's what hands this Mac's clipboard over.
            guard active else { return [] }
            active = false
            return [.leave]
        case let .mouseMove(x, y): return active ? [.mouseMove(x: x, y: y)] : []
        case let .mouseRelativeMove(dx, dy): return active ? [.mouseRelativeMove(dx: dx, dy: dy)] : []
        case let .mouseDown(b): return active ? [.mouseButton(b, down: true)] : []
        case let .mouseUp(b): return [.mouseButton(b, down: false)]
        case let .mouseWheel(dx, dy): return active ? [.wheel(dx: dx, dy: dy)] : []
        case let .keyDown(id, m, b), let .keyDownWithLanguage(id, m, b, _):
            return active ? [.keyDown(id, m, button: b)] : []
        case let .keyRepeat(id, m, c, b): return active ? [.keyRepeat(id, m, count: c, button: b)] : []
        case let .keyUp(id, m, b): return [.keyUp(id, m, button: b)]
        case let .clipboard(id, _, mark, data):
            guard id == 0 else { return [] } // Only the clipboard; X11's selection is not shared.
            if case let .complete(_, content) = assembler.add(id: id, mark: mark, data: data) {
                return [.clipboard(content)]
            }
            return []
        case .grabClipboard:
            return []
        case .screensaver(let on):
            return [.screensaver(on)]
        case .close:
            return end(.closedByPeer)
        case let .incompatible(major, minor):
            return end(.incompatibleVersion(ProtocolVersion(major, minor)))
        case .busy:
            return end(.nameInUse)
        case .unknownClient:
            return end(.unknownName(screenName))
        case .protocolError:
            return end(.protocolError("the server reported an error"))
        case .info, .unknown:
            return []
        }
    }

    /// Checks the server is still there. Call about once a second while connected.
    public mutating func tick(now: ContinuousClock.Instant) -> [ClientAction] {
        if case .ended = phase { return [] }
        if now - lastHeard > heartbeat.deadline { return end(.timedOut) }
        return []
    }

    /// The messages that hand the clipboard to the server, sent when the pointer leaves this Mac.
    public func clipboardMessages(_ content: ClipboardContent) -> [Message] {
        [.grabClipboard(id: 0, sequence: sequence)] + ClipboardTransfer.messages(for: content, sequence: sequence)
    }

    private mutating func end(_ reason: SessionEnd) -> [ClientAction] {
        let wasActive = active
        active = false
        phase = .ended(reason)
        return (wasActive ? [.leave] : []) + [.end(reason)]
    }
}

// MARK: - This Mac as the main computer

/// What a server session (one connected computer) asks the app to do.
public enum ServerEvent: Equatable, Sendable {
    case send(Message)
    /// The computer said who it is. The app checks the name and calls `accept()` or `reject(…)`.
    case identified(name: String, hello: Hello)
    /// The computer reported its screen (first time or after a change).
    case screen(ScreenInfo)
    case clipboard(ClipboardContent)
    case end(SessionEnd)
}

/// The protocol for one computer connected to this Mac (a Deskflow client), with no I/O.
public struct ServerSession: Sendable {
    public enum Phase: Equatable, Sendable { case awaitingHelloBack, awaitingInfo, ready, ended(SessionEnd) }

    public private(set) var phase: Phase = .awaitingHelloBack
    public private(set) var hello: Hello?
    public private(set) var screen: ScreenInfo?
    public let dialect: ProtocolDialect
    public let heartbeat: Heartbeat
    private var lastHeard: ContinuousClock.Instant
    private var lastKeepAlive: ContinuousClock.Instant
    private var assembler = ClipboardTransfer.Assembler()
    /// Counts enters; the client echoes it with its clipboard.
    public private(set) var sequence: UInt32 = 0

    public init(dialect: ProtocolDialect = .synergy, heartbeat: Heartbeat = .default, now: ContinuousClock.Instant) {
        self.dialect = dialect
        self.heartbeat = heartbeat
        lastHeard = now
        lastKeepAlive = now
    }

    /// The greeting to send as soon as the connection opens.
    public func greeting() -> [UInt8] { Hello(dialect: dialect, version: .edgehop).encode() }

    public mutating func receive(_ frame: [UInt8], now: ContinuousClock.Instant) -> [ServerEvent] {
        lastHeard = now
        switch phase {
        case .ended:
            return []
        case .awaitingHelloBack:
            guard let h = try? Hello.decode(frame), let name = h.name, !name.isEmpty else {
                return end(.protocolError("no greeting"), send: .protocolError)
            }
            guard h.version >= ProtocolVersion.minimumSupported, h.version.major == 1 else {
                return end(.incompatibleVersion(h.version), send: .incompatible(major: ProtocolVersion.edgehop.major, minor: ProtocolVersion.edgehop.minor))
            }
            hello = h
            return [.identified(name: name, hello: h)]
        case .awaitingInfo, .ready:
            let message: Message
            do { message = try Message.decode(frame) } catch { return end(.protocolError("bad message"), send: .protocolError) }
            switch message {
            case .info(let info):
                // The pointer is placed inside this size, so it has to be one.
                guard info.width > 0, info.height > 0 else { return end(.protocolError("bad screen size"), send: .protocolError) }
                screen = info
                let first = phase == .awaitingInfo
                phase = .ready
                var out: [ServerEvent] = [.send(.infoAcknowledged)]
                if first {
                    out.append(.send(.resetOptions))
                    out.append(.send(.setOptions([ProtocolOption.heartbeat, UInt32(heartbeat.interval.components.seconds * 1000)])))
                }
                out.append(.screen(info))
                return out
            case .keepAlive, .noOp:
                return []
            case let .clipboard(id, _, mark, data):
                guard id == 0 else { return [] }
                if case let .complete(_, content) = assembler.add(id: id, mark: mark, data: data) {
                    return [.clipboard(content)]
                }
                return []
            case .grabClipboard:
                return []
            case .close:
                return end(.closedByPeer, send: nil)
            default:
                return []
            }
        }
    }

    /// Accepts the computer after `identified`: asks for its screen.
    public mutating func accept() -> [ServerEvent] {
        guard phase == .awaitingHelloBack, hello != nil else { return [] }
        phase = .awaitingInfo
        return [.send(.queryInfo)]
    }

    /// Turns the computer away after `identified`.
    public mutating func reject(_ reason: SessionEnd) -> [ServerEvent] {
        let reply: Message? = switch reason {
        case .nameInUse: .busy
        case .unknownName: .unknownClient
        default: .close
        }
        return end(reason, send: reply)
    }

    /// Sends keep-alives and notices a silent computer. Call about once a second.
    public mutating func tick(now: ContinuousClock.Instant) -> [ServerEvent] {
        if case .ended = phase { return [] }
        if now - lastHeard > heartbeat.deadline { return end(.timedOut, send: nil) }
        guard phase == .ready, now - lastKeepAlive >= heartbeat.interval else { return [] }
        lastKeepAlive = now
        return [.send(.keepAlive)]
    }

    /// The messages that move the pointer onto this computer.
    public mutating func enter(x: Int16, y: Int16, modifiers: ModifierMask, clipboard: ClipboardContent?) -> [Message] {
        sequence &+= 1
        var out: [Message] = [.enter(x: x, y: y, sequence: sequence, modifiers: modifiers)]
        if let clipboard {
            out.append(.grabClipboard(id: 0, sequence: sequence))
            out += ClipboardTransfer.messages(for: clipboard, sequence: sequence)
        }
        return out
    }

    public mutating func stop() -> [ServerEvent] { end(.localStop, send: .close) }

    private mutating func end(_ reason: SessionEnd, send message: Message?) -> [ServerEvent] {
        phase = .ended(reason)
        return (message.map { [.send($0)] } ?? []) + [.end(reason)]
    }
}
