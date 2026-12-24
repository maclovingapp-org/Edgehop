import EdgehopCore
import EdgehopProtocol
import Foundation
import Testing

/// What a computer on the network can send, approved or not. No sockets: frames go straight into the sessions.
@Suite("Hostile and broken peers")
struct HostileInputTests {
    let now = ContinuousClock.now
    let info = ScreenInfo(x: 0, y: 0, width: 1440, height: 900, mouseX: 0, mouseY: 0)

    func server(name: String = "PC") -> ServerSession {
        var s = ServerSession(now: now)
        _ = s.receive(Hello(dialect: .barrier, version: .edgehop, name: name).encode(), now: now)
        return s
    }

    func ended(_ events: [ServerEvent]) -> Bool { events.contains { if case .end = $0 { true } else { false } } }

    @Test func nothingIsHandledBeforeTheComputerIsAccepted() {
        for message: Message in [.info(info), .clipboard(id: 0, sequence: 0, mark: .start, data: Array("4".utf8)), .keepAlive, .grabClipboard(id: 0, sequence: 1)] {
            var s = ServerSession(now: now)
            #expect(ended(s.receive(message.encode(), now: now)))
            #expect(s.receive(Hello(dialect: .barrier, version: .edgehop, name: "PC").encode(), now: now).isEmpty)
        }
    }

    @Test func namesAreShortAndPrintable() {
        for name in [String(repeating: "a", count: 256), String(repeating: "x", count: 3_000_000), "PC\nApproved", "PC\u{202E}exe", "\u{0}", ""] {
            var s = ServerSession(now: now)
            #expect(ended(s.receive(Hello(dialect: .barrier, version: .edgehop, name: name).encode(), now: now)), "\(name.prefix(20))")
        }
        for name in ["PC", "Büro-PC", String(repeating: "a", count: 255)] {
            var s = ServerSession(now: now)
            #expect(s.receive(Hello(dialect: .barrier, version: .edgehop, name: name).encode(), now: now) == [.identified(name: name, hello: s.hello!)])
        }
    }

    @Test(arguments: [(0, 900), (1440, 0), (-32768, 900), (1440, -1)])
    func aScreenNeedsASize(_ width: Int, _ height: Int) {
        var s = server()
        _ = s.accept()
        let bad = ScreenInfo(x: 0, y: 0, width: Int16(width), height: Int16(height), mouseX: 0, mouseY: 0)
        let events = s.receive(Message.info(bad).encode(), now: now)
        #expect(ended(events) && !events.contains(.screen(bad)))
    }

    @Test func onlyARealLeaveHandsOverTheClipboard() {
        var c = ClientSession(screenName: "Mac", now: now)
        _ = c.receive(Hello(dialect: .barrier, version: .edgehop).encode(), now: now) { info }
        #expect(c.receive(Message.leave.encode(), now: now) { info }.isEmpty)
        _ = c.receive(Message.enter(x: 1, y: 1, sequence: 1, modifiers: []).encode(), now: now) { info }
        #expect(c.receive(Message.leave.encode(), now: now) { info } == [.leave])
        #expect(c.receive(Message.leave.encode(), now: now) { info }.isEmpty)
    }

    @Test func randomFramesNeverCrashASession() {
        var random = SystemRandomNumberGenerator()
        let codes = ["CINN", "COUT", "DKDN", "DKUP", "DKRP", "DKDL", "DMDN", "DMUP", "DMMV", "DMRM", "DMWM", "DCLP", "DINF", "DSOP", "CROP", "QINF", "CCLP", "EICV", "XXXX"]
        for _ in 0..<300 {
            var s = server(), c = ClientSession(screenName: "Mac", now: now)
            _ = s.accept()
            _ = c.receive(Hello(dialect: .synergy, version: .edgehop).encode(), now: now) { info }
            var keys = IncomingKeyMapper(options: KeyboardOptions(), layout: Layouts.us)
            for _ in 0..<60 {
                let body = (0..<Int.random(in: 0...40, using: &random)).map { _ in UInt8.random(in: 0...255, using: &random) }
                let frame = Array(codes.randomElement(using: &random)!.utf8) + body
                _ = s.receive(frame, now: now)
                for action in c.receive(frame, now: now, info: { info }) {
                    switch action {
                    case let .keyDown(id, mask, button): _ = keys.keyDown(id, mask: mask, button: button)
                    case let .keyRepeat(id, mask, count, button): #expect(keys.keyRepeat(id, mask: mask, count: count, button: button).count <= 32)
                    case let .keyUp(id, mask, button): _ = keys.keyUp(id, mask: mask, button: button)
                    default: break
                    }
                }
            }
            // Whatever was pressed can always be let go of.
            _ = keys.releaseAll()
            #expect(keys.heldKeyCount == 0)
        }
    }

    @Test func framesSurviveAnySplitAndSizesAreBounded() throws {
        var random = SystemRandomNumberGenerator()
        let bodies = (0..<3000).map { _ in (0..<Int.random(in: 0...300, using: &random)).map { _ in UInt8.random(in: 0...255, using: &random) } }
        let stream = bodies.flatMap(Framer.frame)
        var framer = Framer(), got: [[UInt8]] = [], i = 0
        while i < stream.count {
            let n = min(stream.count - i, Int.random(in: 1...2000, using: &random))
            framer.append(stream[i..<i + n])
            i += n
            while let f = try framer.next() { got.append(f) }
        }
        #expect(got == bodies)
        for length: UInt32 in [UInt32(Framer.maximumFrame) + 1, 0x7FFF_FFFF, 0xFFFF_FFFF] {
            var bad = Framer(), w = WireWriter()
            w.u32(length)
            bad.append(w.bytes)
            #expect(throws: WireError.self) { try bad.next() }
        }
    }

    @Test func clipboardTransfersStayWithinTheirDeclaredSize() {
        var a = ClipboardTransfer.Assembler()
        #expect(a.add(id: 0, mark: .start, data: Array("99999999999999999999".utf8)) == .discarded)
        #expect(a.add(id: 0, mark: .start, data: Array("-5".utf8)) == .discarded)
        #expect(a.add(id: 0, mark: .start, data: Array("10".utf8)) == .needMore)
        #expect(a.add(id: 0, mark: .chunk, data: [UInt8](repeating: 0, count: 11)) == .discarded)
        // A count of four billion formats with nothing behind it.
        #expect(a.add(id: 0, mark: .start, data: Array("4".utf8)) == .needMore)
        #expect(a.add(id: 0, mark: .chunk, data: [0xFF, 0xFF, 0xFF, 0xFF]) == .needMore)
        #expect(a.add(id: 0, mark: .end, data: []) == .discarded)
    }
}

@Suite("Keys held while crossing, and reconnecting")
struct HoldsAndReconnectTests {
    @Test func aKeyPressedHereIsReleasedHere() {
        var h = LocalHolds()
        h.changedHere(0, down: true)
        h.changedHere(56, down: true)
        h.changedHere(1, down: true); h.changedHere(1, down: false)
        // Away now. Repeats of the held key and new keys aren't this Mac's business; its release is, once.
        let seenHere = [(0, true), (1, true), (1, false), (0, false), (0, false), (56, false)].map { h.changedAway(UInt16($0.0), down: $0.1) }
        #expect(seenHere == [false, false, false, true, false, true])
        #expect(h == LocalHolds())
    }

    @Test func aRefusalIsRetriedSlowly() {
        var r = ReconnectPolicy()
        var delays = [r.nextDelay()]
        r.refused()
        delays += [r.nextDelay(), r.nextDelay()]
        r.succeeded()
        delays.append(r.nextDelay())
        #expect(delays == [ReconnectPolicy.first, ReconnectPolicy.ceiling, ReconnectPolicy.ceiling, ReconnectPolicy.first])
    }
}
