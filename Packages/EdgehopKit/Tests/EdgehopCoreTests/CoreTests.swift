@testable import EdgehopCore
import EdgehopProtocol
import Foundation
import Testing

// MARK: - Layout fixtures

/// The ANSI US layout, as macOS reports it for these keys (from Apple's "U.S." keyboard layout).
enum Layouts {
    static let usBase: [UInt16: (String, String)] = [
        0: ("a", "A"), 1: ("s", "S"), 2: ("d", "D"), 3: ("f", "F"), 4: ("h", "H"), 5: ("g", "G"), 6: ("z", "Z"),
        7: ("x", "X"), 8: ("c", "C"), 9: ("v", "V"), 11: ("b", "B"), 12: ("q", "Q"), 13: ("w", "W"), 14: ("e", "E"),
        15: ("r", "R"), 16: ("y", "Y"), 17: ("t", "T"), 18: ("1", "!"), 19: ("2", "@"), 20: ("3", "#"), 21: ("4", "$"),
        22: ("6", "^"), 23: ("5", "%"), 24: ("=", "+"), 25: ("9", "("), 26: ("7", "&"), 27: ("-", "_"), 28: ("8", "*"),
        29: ("0", ")"), 30: ("]", "}"), 31: ("o", "O"), 32: ("u", "U"), 33: ("[", "{"), 34: ("i", "I"), 35: ("p", "P"),
        37: ("l", "L"), 38: ("j", "J"), 39: ("'", "\""), 40: ("k", "K"), 41: (";", ":"), 42: ("\\", "|"), 43: (",", "<"),
        44: ("/", "?"), 45: ("n", "N"), 46: ("m", "M"), 47: (".", ">"), 50: ("`", "~"),
    ]

    static func table(_ id: String, base: [UInt16: (String, String)], option: [UInt16: KeyTranslation] = [:]) -> KeyboardLayoutTable {
        var t: [KeyboardLayoutTable.Combo: KeyTranslation] = [:]
        for (k, (lower, upper)) in base {
            t[.init(keyCode: k, shift: false, option: false, capsLock: false)] = .character(Character(lower))
            t[.init(keyCode: k, shift: true, option: false, capsLock: false)] = .character(Character(upper))
            t[.init(keyCode: k, shift: false, option: false, capsLock: true)] = .character(Character(lower.uppercased()))
        }
        for (k, v) in option { t[.init(keyCode: k, shift: false, option: true, capsLock: false)] = v }
        t[.init(keyCode: MacKey.space, shift: false, option: false, capsLock: false)] = .character(" ")
        return KeyboardLayoutTable(identifier: id, translations: t)
    }

    static let us = table("com.apple.keylayout.US", base: usBase,
                          option: [14: .deadKey(spacing: "´"), 5: .character("©"), 19: .character("™")])

    /// German: Z and Y swapped, "@" on Option-L, "[" on Option-5, "^" a dead key on the key left of 1.
    static let german: KeyboardLayoutTable = {
        var base = usBase
        base[6] = ("y", "Y"); base[16] = ("z", "Z"); base[19] = ("2", "\""); base[10] = ("^", "°")
        return table("com.apple.keylayout.German", base: base,
                     option: [37: .character("@"), 23: .character("["), 26: .character("|")])
    }()
}

// MARK: - Layout and crossing

@Suite("Desk layout")
struct LayoutTests {
    static let mac = MacDisplay(id: 1, frame: DeskRect(x: 0, y: 0, width: 1440, height: 900))

    @Test func doorwayOnSharedEdgeWithPartialOverlap() {
        let pc = PeerScreen(name: "pc", origin: DeskPoint(x: 1440, y: 300), pixelWidth: 1920, pixelHeight: 1080)
        let layout = DeskLayout(macDisplays: [Self.mac], peers: [pc])
        let out = layout.doorways.filter { $0.from == .mac(displayID: 1) }
        #expect(out.count == 1)
        #expect(out.first?.side == .right)
        #expect(out.first?.span == Span(300, 900))
        let back = layout.doorways.filter { $0.from == .peer(pc.id) }
        #expect(back.first?.side == .left && back.first?.span == Span(300, 900))
    }

    @Test func noDoorwayBetweenTheMacsOwnDisplaysOrAcrossAGap() {
        let ext = MacDisplay(id: 2, frame: DeskRect(x: 1440, y: 0, width: 1920, height: 1080))
        let pc = PeerScreen(name: "pc", origin: DeskPoint(x: 3360, y: 0), pixelWidth: 1920, pixelHeight: 1080)
        let far = PeerScreen(name: "far", origin: DeskPoint(x: 0, y: 2000), pixelWidth: 800, pixelHeight: 600)
        let layout = DeskLayout(macDisplays: [Self.mac, ext], peers: [pc, far])
        #expect(!layout.doorways.contains { $0.from.isMac && $0.to.isMac })
        #expect(layout.doorways.filter { $0.from == .mac(displayID: 2) }.map(\.side) == [.right])
        #expect(layout.doorways.filter { $0.from == .mac(displayID: 1) }.isEmpty)
        #expect(layout.unreachablePeers == [far.id])
    }

    @Test func scaleChangesDeskSize() {
        let pc = PeerScreen(name: "4k", origin: .zero, pixelWidth: 3840, pixelHeight: 2160, scale: 2)
        #expect(pc.deskFrame.width == 1920 && pc.deskFrame.height == 1080)
    }

    @Test func layoutSurvivesJSON() throws {
        let layout = DeskLayout(macDisplays: [Self.mac], peers: [PeerScreen(name: "pc", origin: DeskPoint(x: 1440, y: 0))])
        let back = try JSONDecoder().decode(DeskLayout.self, from: JSONEncoder().encode(layout))
        #expect(back == layout)
    }
}

@Suite("Edge crossing")
struct NavigatorTests {
    let pc = PeerScreen(id: PeerID("pc"), name: "pc", origin: DeskPoint(x: 1440, y: 0), pixelWidth: 1920, pixelHeight: 1080, scale: 1)
    var layout: DeskLayout { DeskLayout(macDisplays: [LayoutTests.mac], peers: [pc]) }

    @Test func crossesAtTheEdge() throws {
        let nav = EdgeNavigator(layout: layout)
        let c = try #require(nav.crossingFromMac(location: DeskPoint(x: 1439, y: 450), delta: DeskPoint(x: 6, y: 0)))
        #expect(c.to == .peer(pc.id))
        #expect(c.localPoint.y == 450)
        #expect(c.localPoint.x >= 1 && c.localPoint.x <= 6)
    }

    @Test func doesNotCrossBeforeTheEdgeOrInTheCornerGuard() {
        let nav = EdgeNavigator(layout: layout)
        #expect(nav.crossingFromMac(location: DeskPoint(x: 1300, y: 450), delta: DeskPoint(x: 6, y: 0)) == nil)
        #expect(nav.crossingFromMac(location: DeskPoint(x: 1439, y: 4), delta: DeskPoint(x: 6, y: 0)) == nil)
        #expect(nav.crossingFromMac(location: DeskPoint(x: 1439, y: 896), delta: DeskPoint(x: 6, y: 0)) == nil)
        // Moving away from the edge never crosses.
        #expect(nav.crossingFromMac(location: DeskPoint(x: 1439, y: 450), delta: DeskPoint(x: -6, y: 0)) == nil)
    }

    @Test func lockKeepsThePointerHome() {
        let nav = EdgeNavigator(layout: layout, locked: true)
        #expect(nav.crossingFromMac(location: DeskPoint(x: 1439, y: 450), delta: DeskPoint(x: 6, y: 0)) == nil)
        if case .cross = nav.move(onPeer: pc.id, from: DeskPoint(x: 2, y: 450), delta: DeskPoint(x: -10, y: 0)) {
            Issue.record("crossed while locked")
        }
    }

    @Test func movesOnThePeerAndComesBack() throws {
        let nav = EdgeNavigator(layout: layout)
        #expect(nav.move(onPeer: pc.id, from: DeskPoint(x: 100, y: 100), delta: DeskPoint(x: 10, y: -500)) == .stay(DeskPoint(x: 110, y: 0)))
        guard case .cross(let c) = nav.move(onPeer: pc.id, from: DeskPoint(x: 3, y: 600), delta: DeskPoint(x: -8, y: 0)) else {
            Issue.record("expected to cross back"); return
        }
        #expect(c.to == .mac(displayID: 1))
        #expect(c.localPoint.y == 600 && c.localPoint.x < 1440 && c.localPoint.x >= 1430)
    }

    @Test func peerScaleAppliesToMovement() {
        var hiDPI = pc
        hiDPI.pixelWidth = 3840; hiDPI.pixelHeight = 2160; hiDPI.scale = 2
        let nav = EdgeNavigator(layout: DeskLayout(macDisplays: [LayoutTests.mac], peers: [hiDPI]))
        #expect(nav.move(onPeer: pc.id, from: DeskPoint(x: 100, y: 100), delta: DeskPoint(x: 10, y: 5)) == .stay(DeskPoint(x: 120, y: 110)))
    }

    @Test func peerToPeer() throws {
        let second = PeerScreen(id: PeerID("linux"), name: "linux", origin: DeskPoint(x: 3360, y: 0), pixelWidth: 1280, pixelHeight: 1024)
        let nav = EdgeNavigator(layout: DeskLayout(macDisplays: [LayoutTests.mac], peers: [pc, second]))
        guard case .cross(let c) = nav.move(onPeer: pc.id, from: DeskPoint(x: 1918, y: 500), delta: DeskPoint(x: 5, y: 0)) else {
            Issue.record("expected to cross"); return
        }
        #expect(c.to == .peer(second.id))
    }
}

// MARK: - Keyboard

@Suite("Mac keys to the other computer")
struct OutgoingKeyTests {
    @Test func lettersShiftAndCapsLock() {
        var m = OutgoingKeyMapper(options: KeyboardOptions(), layout: Layouts.us)
        #expect(m.keyEvent(keyCode: 0, down: true, modifiers: []) == [.keyDown(id: KeyID(0x61), modifiers: [], button: 1)])
        #expect(m.keyEvent(keyCode: 0, down: false, modifiers: []) == [.keyUp(id: KeyID(0x61), modifiers: [], button: 1)])
        #expect(m.keyEvent(keyCode: 19, down: true, modifiers: .leftShift).first == .keyDown(id: KeyID(0x40), modifiers: .shift, button: 20))
        #expect(m.keyEvent(keyCode: 4, down: true, modifiers: .capsLock).first == .keyDown(id: KeyID(0x48), modifiers: .capsLock, button: 5))
    }

    @Test func commandBecomesControlWhenSwapped() {
        var swapped = OutgoingKeyMapper(options: KeyboardOptions(commandControl: .swapped), layout: Layouts.us)
        #expect(swapped.keyEvent(keyCode: 8, down: true, modifiers: .leftCommand) == [.keyDown(id: KeyID(0x63), modifiers: .control, button: 9)])
        #expect(swapped.modifierChanged(keyCode: MacKey.command, after: .leftCommand) == [.keyDown(id: .controlL, modifiers: .control, button: 56)])
        #expect(swapped.modifierChanged(keyCode: MacKey.control, after: .leftControl) == [.keyDown(id: .superL, modifiers: .super, button: 60)])

        var labelled = OutgoingKeyMapper(options: KeyboardOptions(commandControl: .asLabelled), layout: Layouts.us)
        #expect(labelled.keyEvent(keyCode: 8, down: true, modifiers: .leftCommand) == [.keyDown(id: KeyID(0x63), modifiers: .super, button: 9)])
    }

    @Test func optionIsAltOrTypesCharacters() {
        var alt = OutgoingKeyMapper(options: KeyboardOptions(optionKeys: .alt), layout: Layouts.us)
        #expect(alt.keyEvent(keyCode: 5, down: true, modifiers: .rightOption) == [.keyDown(id: KeyID(0x67), modifiers: .alt, button: 6)])

        var right = OutgoingKeyMapper(options: KeyboardOptions(optionKeys: .rightTypesCharacters), layout: Layouts.us)
        // Right Option + G types the copyright sign; left Option + G stays Alt+G.
        #expect(right.keyEvent(keyCode: 5, down: true, modifiers: .rightOption) == [.keyDown(id: KeyID(0xA9), modifiers: .altGr, button: 6)])
        _ = right.keyEvent(keyCode: 5, down: false, modifiers: [])
        #expect(right.keyEvent(keyCode: 5, down: true, modifiers: .leftOption) == [.keyDown(id: KeyID(0x67), modifiers: .alt, button: 6)])
        // Option + E is a dead key on the Mac: it goes over as the dead acute.
        #expect(right.keyEvent(keyCode: 14, down: true, modifiers: .rightOption) == [.keyDown(id: .deadAcute, modifiers: .altGr, button: 15)])
        // With Command held it is a shortcut, never a character.
        var all = OutgoingKeyMapper(options: KeyboardOptions(optionKeys: .typesCharacters), layout: Layouts.us)
        #expect(all.keyEvent(keyCode: 5, down: true, modifiers: [.leftOption, .leftCommand]).first == .keyDown(id: KeyID(0x67), modifiers: [.control, .alt], button: 6))
    }

    @Test func internationalLayoutSendsWhatTheKeyTypes() {
        var m = OutgoingKeyMapper(options: KeyboardOptions(optionKeys: .typesCharacters), layout: Layouts.german)
        #expect(m.keyEvent(keyCode: 6, down: true, modifiers: []) == [.keyDown(id: KeyID(0x79), modifiers: [], button: 7)])
        #expect(m.keyEvent(keyCode: 37, down: true, modifiers: .leftOption) == [.keyDown(id: KeyID(0x40), modifiers: .altGr, button: 38)])
    }

    @Test func specialAndMediaKeys() {
        var m = OutgoingKeyMapper(options: KeyboardOptions(), layout: Layouts.us)
        #expect(m.keyEvent(keyCode: MacKey.returnKey, down: true, modifiers: []).first == .keyDown(id: .returnKey, modifiers: [], button: 37))
        #expect(m.keyEvent(keyCode: MacKey.leftArrow, down: true, modifiers: .leftShift).first == .keyDown(id: .left, modifiers: .shift, button: 124))
        #expect(m.keyEvent(keyCode: 96, down: true, modifiers: []).first == .keyDown(id: .f(5), modifiers: [], button: 97))
        #expect(m.keyEvent(keyCode: MacKey.help, down: true, modifiers: []).first == .keyDown(id: .insert, modifiers: [], button: 115))
        #expect(m.mediaKey(16, down: true, modifiers: []) == [.keyDown(id: .mediaPlayPause, modifiers: [], button: 0x210)])
        #expect(m.mediaKey(0, down: false, modifiers: []) == [.keyUp(id: .volumeUp, modifiers: [], button: 0x200)])
        #expect(m.keyEvent(keyCode: MacKey.function, down: true, modifiers: .function).isEmpty)
    }

    @Test func releaseAllLetsGoOfEverything() {
        var m = OutgoingKeyMapper(options: KeyboardOptions(), layout: Layouts.us)
        _ = m.modifierChanged(keyCode: MacKey.shift, after: .leftShift)
        _ = m.keyEvent(keyCode: 0, down: true, modifiers: .leftShift)
        #expect(m.heldKeyCount == 2)
        let ups = m.releaseAll()
        #expect(ups.count == 2 && ups.allSatisfy { if case .keyUp = $0 { true } else { false } })
        #expect(m.heldKeyCount == 0)
    }

    @Test func repeatAndReleaseUseThePressedKey() {
        var m = OutgoingKeyMapper(options: KeyboardOptions(), layout: Layouts.us)
        _ = m.keyEvent(keyCode: 4, down: true, modifiers: .leftShift)
        #expect(m.keyEvent(keyCode: 4, down: true, isRepeat: true, modifiers: .leftShift) == [.keyRepeat(id: KeyID(0x48), modifiers: .shift, count: 1, button: 5)])
        // Shift came up before the key: the release still names "H".
        #expect(m.keyEvent(keyCode: 4, down: false, modifiers: []) == [.keyUp(id: KeyID(0x48), modifiers: [], button: 5)])
    }
}

@Suite("Keys from the other computer")
struct IncomingKeyTests {
    @Test func typingUsesTheMacLayout() {
        var m = IncomingKeyMapper(options: KeyboardOptions(), layout: Layouts.us)
        #expect(m.keyDown(KeyID(0x48), mask: .shift, button: 43) == [.key(keyCode: 4, down: true, modifiers: .leftShift, text: nil)])
        // Released as "h": matched by button.
        #expect(m.keyUp(KeyID(0x68), mask: [], button: 43) == [.key(keyCode: 4, down: false, modifiers: .leftShift, text: nil)])
        #expect(m.keyDown(KeyID(0x40), mask: .shift, button: 11) == [.key(keyCode: 19, down: true, modifiers: .leftShift, text: nil)])
    }

    @Test func controlBecomesCommandWhenSwapped() {
        var m = IncomingKeyMapper(options: KeyboardOptions(commandControl: .swapped), layout: Layouts.us)
        #expect(m.keyDown(.controlL, mask: [], button: 37) == [.modifier(keyCode: MacKey.command, down: true, modifiers: .leftCommand)])
        #expect(m.keyDown(KeyID(0x63), mask: .control, button: 54) == [.key(keyCode: 8, down: true, modifiers: .leftCommand, text: nil)])
        // Upper-case letter with Control and Shift: the base key with Shift.
        #expect(m.keyDown(KeyID(0x54), mask: [.control, .shift], button: 28) == [.key(keyCode: 17, down: true, modifiers: [.leftCommand, .leftShift], text: nil)])
        var labelled = IncomingKeyMapper(options: KeyboardOptions(commandControl: .asLabelled), layout: Layouts.us)
        #expect(labelled.keyDown(KeyID(0x63), mask: .control, button: 54) == [.key(keyCode: 8, down: true, modifiers: .leftControl, text: nil)])
        #expect(labelled.keyDown(.superL, mask: [], button: 133) == [.modifier(keyCode: MacKey.command, down: true, modifiers: .leftCommand)])
    }

    @Test func altGrCharactersUseTheMacKeyThatTypesThem() {
        var m = IncomingKeyMapper(options: KeyboardOptions(), layout: Layouts.german)
        // A German PC types "@" with AltGr (Windows reports Control+Alt); a German Mac types it with Option-L.
        #expect(m.keyDown(KeyID(0x40), mask: [.control, .alt], button: 24) == [.key(keyCode: 37, down: true, modifiers: .leftOption, text: nil)])
        #expect(m.keyDown(KeyID(0x7A), mask: [], button: 29) == [.key(keyCode: 16, down: true, modifiers: [], text: nil)])
    }

    @Test func charactersNotOnTheLayoutAreTypedDirectly() {
        var m = IncomingKeyMapper(options: KeyboardOptions(), layout: Layouts.us)
        #expect(m.keyDown(KeyID(0x00E9), mask: [], button: 26) == [.key(keyCode: 0, down: true, modifiers: [], text: "é")])
    }

    @Test func specialMediaAndDeadKeys() {
        var m = IncomingKeyMapper(options: KeyboardOptions(), layout: Layouts.us)
        #expect(m.keyDown(.left, mask: .shift, button: 113) == [.key(keyCode: MacKey.leftArrow, down: true, modifiers: .leftShift, text: nil)])
        #expect(m.keyDown(.volumeUp, mask: [], button: 123) == [.media(nxKeyType: 0, down: true)])
        #expect(m.keyUp(.volumeUp, mask: [], button: 123) == [.media(nxKeyType: 0, down: false)])
        #expect(m.keyDown(.deadAcute, mask: [], button: 34) == [.key(keyCode: 14, down: true, modifiers: .leftOption, text: nil)])
        #expect(m.keyDown(.insert, mask: [], button: 118) == [.key(keyCode: MacKey.help, down: true, modifiers: [], text: nil)])
    }

    @Test func releaseAllAfterADroppedConnection() {
        var m = IncomingKeyMapper(options: KeyboardOptions(), layout: Layouts.us)
        _ = m.keyDown(.shiftL, mask: [], button: 50)
        _ = m.keyDown(KeyID(0x41), mask: .shift, button: 38)
        _ = m.keyDown(.altL, mask: .shift, button: 64)
        let ups = m.releaseAll()
        // Ordinary keys first, then modifiers, and nothing is left held.
        #expect(ups.count == 3)
        #expect(ups.first == .key(keyCode: 0, down: false, modifiers: .leftShift, text: nil))
        #expect(m.heldKeyCount == 0)
        #expect(m.heldModifiers.isEmpty)
    }
}

// MARK: - Sessions

@Suite("Sessions")
struct SessionTests {
    static let info = ScreenInfo(x: 0, y: 0, width: 1440, height: 900, mouseX: 0, mouseY: 0)

    @Test func clientHandshakeAndInput() {
        let t0 = ContinuousClock.now
        var s = ClientSession(screenName: "mac", now: t0)
        let hello = Hello(dialect: .barrier, version: ProtocolVersion(1, 8)).encode()
        #expect(s.receive(hello, now: t0, info: { Self.info }) == [.sendRaw(Hello(dialect: .barrier, version: .edgehop, name: "mac").encode())])
        #expect(s.receive(Message.queryInfo.encode(), now: t0, info: { Self.info }) == [.send(.info(Self.info))])
        #expect(s.receive(Message.infoAcknowledged.encode(), now: t0, info: { Self.info }).first.map { if case .ready = $0 { true } else { false } } == true)
        // Input before entering is ignored, except releases.
        #expect(s.receive(Message.mouseMove(x: 1, y: 1).encode(), now: t0, info: { Self.info }).isEmpty)
        #expect(s.receive(Message.enter(x: 0, y: 10, sequence: 3, modifiers: []).encode(), now: t0, info: { Self.info }) == [.enter(x: 0, y: 10, modifiers: [])])
        #expect(s.receive(Message.mouseMove(x: 5, y: 6).encode(), now: t0, info: { Self.info }) == [.mouseMove(x: 5, y: 6)])
        #expect(s.receive(Message.keepAlive.encode(), now: t0, info: { Self.info }) == [.send(.keepAlive)])
        #expect(s.clipboardMessages(ClipboardContent(text: "x")).first == .grabClipboard(id: 0, sequence: 3))
    }

    @Test func clientRefusesOldServersAndTimesOut() {
        let t0 = ContinuousClock.now
        var old = ClientSession(screenName: "mac", now: t0)
        #expect(old.receive(Hello(dialect: .synergy, version: ProtocolVersion(1, 3)).encode(), now: t0, info: { Self.info })
            == [.end(.incompatibleVersion(ProtocolVersion(1, 3)))])

        var s = ClientSession(screenName: "mac", now: t0)
        _ = s.receive(Hello(dialect: .synergy, version: ProtocolVersion(1, 6)).encode(), now: t0, info: { Self.info })
        _ = s.receive(Message.enter(x: 0, y: 0, sequence: 1, modifiers: []).encode(), now: t0, info: { Self.info })
        #expect(s.tick(now: t0 + .seconds(5)).isEmpty)
        // Silent for longer than three keep-alives: leave (release everything) and end.
        #expect(s.tick(now: t0 + .seconds(10)) == [.leave, .end(.timedOut)])
    }

    @Test func clientReplaysARealDeskflowSession() throws {
        let frames = try fixtureFrames()
        var s = ClientSession(screenName: "macprobe", now: .now)
        var actions: [ClientAction] = []
        for f in frames { actions += s.receive(f, now: .now, info: { Self.info }) }
        #expect(actions.contains { if case .enter = $0 { true } else { false } })
        #expect(actions.contains(.clipboard(ClipboardContent(text: "Linux clipboard text\n"))))
        #expect(actions.contains(.wheel(dx: 0, dy: 120)))
        #expect(actions.last.map { if case .leave = $0 { true } else { false } } == true || actions.contains(.leave))
    }

    @Test func serverHandshakeKeepAliveAndTimeout() {
        let t0 = ContinuousClock.now
        var s = ServerSession(dialect: .barrier, now: t0)
        #expect(s.greeting() == Hello(dialect: .barrier, version: .edgehop).encode())
        let back = Hello(dialect: .barrier, version: ProtocolVersion(1, 6), name: "pc").encode()
        guard case .identified("pc", _)? = s.receive(back, now: t0).first else { Issue.record(); return }
        #expect(s.accept() == [.send(.queryInfo)])
        let events = s.receive(Message.info(Self.info).encode(), now: t0)
        #expect(events.first == .send(.infoAcknowledged))
        #expect(events.last == .screen(Self.info))
        #expect(s.tick(now: t0 + .seconds(3)) == [.send(.keepAlive)])
        #expect(s.tick(now: t0 + .seconds(10)) == [.end(.timedOut)])
    }

    @Test func serverRejectsUnknownNames() {
        var s = ServerSession(now: .now)
        _ = s.receive(Hello(dialect: .synergy, version: ProtocolVersion(1, 6), name: "stranger").encode(), now: .now)
        #expect(s.reject(.unknownName("stranger")) == [.send(.unknownClient), .end(.unknownName("stranger"))])
    }

    @Test func enterCarriesClipboard() {
        var s = ServerSession(now: .now)
        let m = s.enter(x: 1, y: 2, modifiers: .shift, clipboard: ClipboardContent(text: "hi"))
        #expect(m.first == .enter(x: 1, y: 2, sequence: 1, modifiers: .shift))
        #expect(m.contains(.grabClipboard(id: 0, sequence: 1)))
        #expect(m.last == .clipboard(id: 0, sequence: 1, mark: .end, data: []))
    }

    func fixtureFrames() throws -> [[UInt8]] {
        // The same recording the protocol tests use, read from the source tree.
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("EdgehopProtocolTests/Fixtures/deskflow-1.27-server-session.hex")
        return try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map { line in
            stride(from: 0, to: line.count, by: 2).map { i in
                let start = line.index(line.startIndex, offsetBy: i)
                return UInt8(line[start..<line.index(start, offsetBy: 2)], radix: 16)!
            }
        }
    }
}

@Suite("Reconnection")
struct ReconnectTests {
    @Test func backsOffAndResets() {
        var r = ReconnectPolicy()
        let delays = (0..<8).map { _ in r.nextDelay() }
        #expect(delays.first == .milliseconds(500))
        #expect(delays == delays.sorted())
        #expect(delays.last! <= .seconds(15))
        r.succeeded()
        #expect(r.nextDelay() == .milliseconds(500))
    }
}
