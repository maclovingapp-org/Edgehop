import EdgehopCore
import EdgehopNet
import EdgehopProtocol
import Foundation
import Synchronization

func log(_ s: String) {
    let t = String(format: "%.3f", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000))
    print("[\(t)] \(s)")
}

func fail(_ s: String) -> Never {
    FileHandle.standardError.write(Data("edgehop-probe: \(s)\n".utf8))
    exit(1)
}

struct Options: Sendable {
    var command = ""
    var positional: [String] = []
    var port: UInt16 = 24800
    var name = "edgehop-probe"
    var identityFile: String?
    var plain = false
    var trust: [Fingerprint] = []
    var dialect: ProtocolDialect = .barrier
    var host = "127.0.0.1"
    var clipboard: String?
    var seconds = 30.0
    var width: Int16 = 1440
    var height: Int16 = 900
    var record: String?
}


nonisolated(unsafe) var opts = Options()

func loadIdentity(_ path: String?) -> TLSIdentity {
    let path = path ?? NSTemporaryDirectory() + "edgehop-probe-identity.json"
    if let data = FileManager.default.contents(atPath: path),
       let material = try? JSONDecoder().decode(IdentityMaterial.self, from: data),
       let id = try? TLSIdentity(material: material) {
        return id
    }
    do {
        let id = try TLSIdentity.generate(commonName: "Edgehop")
        let data = try JSONEncoder().encode(id.material)
        FileManager.default.createFile(atPath: path, contents: data, attributes: [.posixPermissions: 0o600])
        return id
    } catch { fail("\(error)") }
}

func security() -> Security {
    if opts.plain { return .plain }
    let trust = opts.trust
    return .tls(identity: loadIdentity(opts.identityFile), verify: { fp in
        guard let fp else { log("peer presented no certificate"); return trust.isEmpty }
        let ok = trust.isEmpty || trust.contains(fp)
        log("peer fingerprint \(fp.colonHex) \(ok ? "accepted" : "REFUSED")")
        return ok
    })
}

let queue = DispatchQueue(label: "edgehop-probe")

/// A value shared between callbacks, behind a lock.
final class Shared<Value: Sendable>: Sendable {
    private let mutex: Mutex<Value>
    init(_ value: Value) { mutex = Mutex(value) }
    func withLock<R>(_ body: (inout Value) throws -> R) rethrows -> R { try mutex.withLock { try body(&$0) } }
}


// MARK: - Client

func runClient() {
    let conn = FramedConnection(host: opts.host, port: opts.port, security: security(), queue: queue)
    let session = Shared(ClientSession(screenName: opts.name, now: .now))
    let width = opts.width, height = opts.height
    let pointer = Shared((x: Int16(width / 2), y: Int16(height / 2)))
    let clipboardText = opts.clipboard
    conn.start { event in
        switch event {
        case .ready:
            log("connected to \(conn.remoteDescription)")
        case .frame(let f):
            if let path = opts.record, let h = FileHandle(forWritingAtPath: path) {
                h.seekToEndOfFile(); h.write(Data((f.map { String(format: "%02x", $0) }.joined() + "\n").utf8)); try? h.close()
            }
            let actions = session.withLock { s in
                s.receive(f, now: .now) {
                    let p = pointer.withLock { $0 }
                    return ScreenInfo(x: 0, y: 0, width: width, height: height, mouseX: p.x, mouseY: p.y)
                }
            }
            for a in actions {
                switch a {
                case .send(let m):
                    if m != .keepAlive { log("send \(m.code)") }
                    conn.send(m)
                case .sendRaw(let b):
                    log("send hello \(String(decoding: b.prefix(7), as: UTF8.self))")
                    conn.sendRaw(b)
                case .ready(let h):
                    log("READY server=\(h.dialect.rawValue) \(h.version)")
                case let .enter(x, y, m):
                    pointer.withLock { $0 = (x, y) }
                    log("ENTER \(x) \(y) mods=\(m)")
                case .leave:
                    log("LEAVE")
                    if let text = clipboardText {
                        let msgs = session.withLock { $0.clipboardMessages(ClipboardContent(text: text)) }
                        conn.send(msgs)
                        log("sent clipboard (\(text.count) characters)")
                    }
                case let .mouseMove(x, y):
                    pointer.withLock { $0 = (x, y) }
                    log("MOVE \(x) \(y)")
                case let .mouseRelativeMove(dx, dy): log("RELMOVE \(dx) \(dy)")
                case let .mouseButton(b, down): log("BUTTON \(b.rawValue) \(down ? "down" : "up")")
                case let .wheel(dx, dy): log("WHEEL \(dx) \(dy)")
                case let .keyDown(id, m, b): log("KEYDOWN \(id) mods=\(m) button=\(b)")
                case let .keyRepeat(id, m, c, b): log("KEYREPEAT \(id) mods=\(m) count=\(c) button=\(b)")
                case let .keyUp(id, m, b): log("KEYUP \(id) mods=\(m) button=\(b)")
                case .clipboard(let c): log("CLIPBOARD \(c.text.map { "\($0.count) characters: \($0.debugDescription)" } ?? "(no text)")")
                case .screensaver(let on): log("SCREENSAVER \(on)")
                case .end(let r): log("END \(r)"); conn.close()
                }
            }
        case .closed(let reason):
            log("CLOSED \(reason ?? "")")
            exit(0)
        }
    }
    let ticker = DispatchSource.makeTimerSource(queue: queue)
    ticker.schedule(deadline: .now() + 1, repeating: 1)
    ticker.setEventHandler {
        let actions = session.withLock { $0.tick(now: .now) }
        for case .end(let r) in actions { log("END \(r)"); conn.close() }
    }
    ticker.resume()
    queue.asyncAfter(deadline: .now() + opts.seconds) { log("done"); conn.close(); exit(0) }
    _ = ticker
}

// MARK: - Server

func runServer(script: String) {
    let listener: ConnectionListener
    do { listener = try ConnectionListener(port: opts.port, security: security(), queue: queue) } catch { fail("\(error)") }
    let dialect = opts.dialect
    listener.start { event in
        switch event {
        case .ready: log("listening on \(opts.port)")
        case .failed(let s): fail(s)
        case .connection(let conn):
            log("incoming connection from \(conn.remoteDescription)")
            let session = Shared(ServerSession(dialect: dialect, now: .now))
            let started = Shared(false)
            conn.start { e in
                switch e {
                case .ready:
                    log("secure channel ready; greeting as \(dialect.rawValue)")
                    conn.sendRaw(session.withLock { $0.greeting() })
                case .frame(let f):
                    let events = session.withLock { $0.receive(f, now: .now) }
                    for ev in events {
                        switch ev {
                        case .send(let m):
                            if m != .keepAlive { log("send \(m.code)") }
                            conn.send(m)
                        case let .identified(name, hello):
                            log("client \"\(name)\" speaks \(hello.dialect.rawValue) \(hello.version)")
                            conn.send(session.withLock { $0.accept() }.compactMap { if case .send(let m) = $0 { m } else { nil } })
                        case .screen(let info):
                            log("SCREEN \(info.width)x\(info.height) at \(info.x),\(info.y) mouse \(info.mouseX),\(info.mouseY)")
                            let first = started.withLock { s -> Bool in defer { s = true }; return !s }
                            if first { runScript(script, conn: conn, session: session) }
                        case .clipboard(let c):
                            log("CLIPBOARD \(c.text.map { "\($0.count) characters: \($0.debugDescription)" } ?? "(no text)")")
                        case .end(let r):
                            log("END \(r)")
                            conn.close()
                        }
                    }
                case .closed(let reason):
                    log("CLOSED \(reason ?? "")")
                }
            }
            let ticker = DispatchSource.makeTimerSource(queue: queue)
            ticker.schedule(deadline: .now() + 1, repeating: 1)
            ticker.setEventHandler {
                for ev in session.withLock({ $0.tick(now: .now) }) {
                    if case .send(let m) = ev { conn.send(m) }
                    if case .end(let r) = ev { log("END \(r)"); conn.close(); ticker.cancel() }
                }
            }
            ticker.resume()
        }
    }
    _ = listener
}

/// Runs a script of protocol actions, one per line, against a connected client.
func runScript(_ script: String, conn: FramedConnection, session: Shared<ServerSession>) {
    var delay = 0.0
    var heldMods: ModifierMask = []
    for raw in script.split(separator: "\n", omittingEmptySubsequences: true) {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.isEmpty || line.hasPrefix("#") { continue }
        let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
        let verb = parts[0], rest = parts.count > 1 ? parts[1] : ""
        let nums = rest.split(separator: " ").compactMap { Int($0) }
        var messages: [Message] = []
        switch verb {
        case "wait": delay += Double(rest) ?? 0.5; continue
        case "enter":
            let clip = rest.split(separator: " ", maxSplits: 2).count > 2 ? String(rest.split(separator: " ", maxSplits: 2)[2]) : nil
            let mods = heldMods
            messages = session.withLock {
                $0.enter(x: Int16(nums.first ?? 0), y: Int16(nums.dropFirst().first ?? 0), modifiers: mods,
                         clipboard: clip.map { ClipboardContent(text: $0) })
            }
        case "leave": messages = [.leave]
        case "move": messages = [.mouseMove(x: Int16(nums[0]), y: Int16(nums[1]))]
        case "glide":
            // glide x0 y0 x1 y1 steps: movement at a steady 120 Hz, from a strict timer (no coalescing).
            let (x0, y0, x1, y1, n) = (nums[0], nums[1], nums[2], nums[3], max(nums[4], 1))
            let step = Shared(0)
            let timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
            timer.schedule(deadline: .now() + delay, repeating: .nanoseconds(8_333_333), leeway: .nanoseconds(0))
            timer.setEventHandler {
                let i = step.withLock { $0 += 1; return $0 }
                if i > n { timer.cancel(); return }
                conn.send(.mouseMove(x: Int16(x0 + (x1 - x0) * i / n), y: Int16(y0 + (y1 - y0) * i / n)))
            }
            timer.resume()
            delay += Double(n) / 120
            continue
        case "down": messages = [.mouseDown(button: MouseButton(rawValue: UInt8(nums.first ?? 1)))]
        case "up": messages = [.mouseUp(button: MouseButton(rawValue: UInt8(nums.first ?? 1)))]
        case "click":
            let b = MouseButton(rawValue: UInt8(nums.first ?? 1))
            messages = [.mouseDown(button: b), .mouseUp(button: b)]
        case "wheel": messages = [.mouseWheel(dx: Int16(nums[0]), dy: Int16(nums[1]))]
        case "text":
            var button: UInt16 = 100
            for c in rest.unicodeScalars {
                button += 1
                let id: KeyID = c == "\n" ? .returnKey : KeyID(UInt16(c.value))
                let mods = heldMods
                messages += [.keyDown(id: id, modifiers: mods, button: button), .keyUp(id: id, modifiers: mods, button: button)]
            }
        case "key":
            // key 0xEF0D [mask]
            let fields = rest.split(separator: " ")
            let id = KeyID(UInt16(fields[0].dropFirst(2), radix: 16) ?? 0)
            let mask = fields.count > 1 ? ModifierMask(rawValue: UInt16(fields[1].dropFirst(2), radix: 16) ?? 0) : heldMods
            messages = [.keyDown(id: id, modifiers: mask, button: 99), .keyUp(id: id, modifiers: mask, button: 99)]
        case "press", "release":
            // press 0xEFE3 0x0002: a key held across lines (modifiers), with the mask after the change.
            let fields = rest.split(separator: " ")
            let id = KeyID(UInt16(fields[0].dropFirst(2), radix: 16) ?? 0)
            let mask = ModifierMask(rawValue: fields.count > 1 ? UInt16(fields[1].dropFirst(2), radix: 16) ?? 0 : 0)
            heldMods = mask
            let button = UInt16(truncatingIfNeeded: id.rawValue & 0xFF) + 200
            messages = [verb == "press" ? .keyDown(id: id, modifiers: mask, button: button) : .keyUp(id: id, modifiers: mask, button: button)]
        case "repeat":
            let fields = rest.split(separator: " ")
            let id = KeyID(UInt16(fields[0].dropFirst(2), radix: 16) ?? 0)
            let count = UInt16(fields.count > 1 ? Int(fields[1]) ?? 1 : 1)
            messages = [.keyDown(id: id, modifiers: heldMods, button: 98), .keyRepeat(id: id, modifiers: heldMods, count: count, button: 98),
                        .keyUp(id: id, modifiers: heldMods, button: 98)]
        case "drop":
            // Ends the connection abruptly, as a pulled network cable would (no goodbye).
            queue.asyncAfter(deadline: .now() + delay) { log("dropping connection"); conn.connection.forceCancel() }
            continue
        case "bye": messages = [.close]
        case "exit":
            queue.asyncAfter(deadline: .now() + delay) { log("script done"); exit(0) }
            continue
        default:
            log("unknown script line: \(line)")
            continue
        }
        let batch = messages
        queue.asyncAfter(deadline: .now() + delay) {
            log("script: \(line)")
            conn.send(batch)
        }
        delay += 0.05
    }
}
