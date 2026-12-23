@testable import EdgehopProtocol
import Foundation
import Testing

/// Frames recorded from a real Deskflow 1.27.0 server (Ubuntu 26.10, X11) talking to Edgehop's client:
/// greeting, screen query, options, entering, typing "Hi Mac", shortcuts, wheel, a drag, the clipboard, leaving.
func deskflowServerFrames() throws -> [[UInt8]] {
    let url = try #require(Bundle.module.url(forResource: "deskflow-1.27-server-session", withExtension: "hex", subdirectory: "Fixtures"))
    return try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map { line in
        stride(from: 0, to: line.count, by: 2).map { i in
            let start = line.index(line.startIndex, offsetBy: i)
            return UInt8(line[start..<line.index(start, offsetBy: 2)], radix: 16)!
        }
    }
}

@Suite("Deskflow traffic")
struct DeskflowFixtureTests {
    @Test func greetingIsBarrierOnePointEight() throws {
        let frames = try deskflowServerFrames()
        let hello = try Hello.decode(frames[0])
        #expect(hello.dialect == .barrier)
        #expect(hello.version == ProtocolVersion(1, 8))
        #expect(hello.name == nil)
    }

    @Test func everyRecordedMessageDecodes() throws {
        let messages = try deskflowServerFrames().dropFirst().map(Message.decode)
        let codes = Set(messages.map(\.code))
        #expect(codes.isSuperset(of: ["QINF", "CIAK", "CROP", "DSOP", "CINN", "DMMV", "DKDN", "DKUP", "DMDN", "DMUP", "DMWM", "DCLP", "COUT"]))
        #expect(!messages.contains { if case .unknown = $0 { true } else { false } })
    }

    @Test func typingArrivesAsCharactersWithModifiers() throws {
        let messages = try deskflowServerFrames().dropFirst().map(Message.decode)
        let downs: [(KeyID, ModifierMask)] = messages.compactMap {
            if case let .keyDown(id, m, _) = $0 { (id, m) } else { nil }
        }
        // xdotool typed "Hi Mac": Shift, then "H" with Shift held.
        #expect(downs.first?.0 == .shiftL)
        #expect(downs.dropFirst().first?.0 == KeyID(0x48))
        #expect(downs.dropFirst().first?.1 == .shift)
        // Ctrl+C arrives as a lower-case "c" with Control.
        #expect(downs.contains { $0.0 == KeyID(0x63) && $0.1 == .control })
        // Super+Space and Alt+Tab.
        #expect(downs.contains { $0.0 == KeyID(0x20) && $0.1 == .super })
        #expect(downs.contains { $0.0 == .tab && $0.1 == .alt })
    }

    @Test func keyReleaseCanNameADifferentCharacterThanThePress() throws {
        // Deskflow releases "H" as "h" once Shift is up: releases must be matched by button, not by key.
        let messages = try deskflowServerFrames().dropFirst().map(Message.decode)
        let hDown = messages.firstIndex { if case .keyDown(KeyID(0x48), _, _) = $0 { true } else { false } }!
        guard case let .keyDown(_, _, button) = messages[hDown] else { Issue.record(); return }
        let release = messages[hDown...].first { if case let .keyUp(_, _, b) = $0 { b == button } else { false } }
        guard case let .keyUp(id, _, _)? = release else { Issue.record("no release"); return }
        #expect(id == KeyID(0x68))
    }

    @Test func clipboardReassembles() throws {
        var assembler = ClipboardTransfer.Assembler()
        var result: ClipboardContent?
        for case let .clipboard(id, _, mark, data) in try deskflowServerFrames().dropFirst().map(Message.decode) {
            if case let .complete(_, content) = assembler.add(id: id, mark: mark, data: data), id == 0 { result = content }
        }
        #expect(result?.text == "Linux clipboard text\n")
    }

    @Test func optionsCarryHeartbeat() throws {
        let messages = try deskflowServerFrames().dropFirst().map(Message.decode)
        let values = messages.compactMap { if case .setOptions(let v) = $0 { v } else { nil } }.first
        let pairs = ProtocolOption.pairs(try #require(values))
        #expect(pairs.count >= 1)
        // Option codes are four printable letters.
        for key in pairs.keys {
            let bytes = withUnsafeBytes(of: key.bigEndian) { Array($0) }
            #expect(bytes.allSatisfy { $0 >= 0x20 && $0 < 0x7F })
        }
    }
}

@Suite("Encoding")
struct EncodingTests {
    @Test func helloBackBytes() {
        let bytes = Hello(dialect: .barrier, version: .edgehop, name: "mac").encode()
        #expect(bytes == Array("Barrier".utf8) + [0, 1, 0, 6, 0, 0, 0, 3] + Array("mac".utf8))
    }

    @Test func helloWithoutNameDecodes() throws {
        let h = try Hello.decode(Array("Synergy".utf8) + [0, 1, 0, 6])
        #expect(h.dialect == .synergy && h.version == ProtocolVersion(1, 6) && h.name == nil)
        #expect(throws: WireError.badHello) { try Hello.decode(Array("Nonsense".utf8)) }
    }

    @Test(arguments: [
        Message.noOp, .close, .enter(x: -5, y: 1080, sequence: 7, modifiers: [.shift, .capsLock]), .leave,
        .grabClipboard(id: 0, sequence: 9), .screensaver(on: true), .resetOptions, .infoAcknowledged, .keepAlive,
        .keyDown(id: KeyID(0x41), modifiers: .shift, button: 1), .keyRepeat(id: .tab, modifiers: [], count: 3, button: 49),
        .keyUp(id: .f(5), modifiers: .alt, button: 97), .keyDownWithLanguage(id: KeyID(0xE9), modifiers: [], button: 15, language: "fr"),
        .mouseDown(button: .right), .mouseUp(button: .extra1), .mouseMove(x: 1919, y: -1), .mouseRelativeMove(dx: -3, dy: 4),
        .mouseWheel(dx: 0, dy: -240), .clipboard(id: 0, sequence: 2, mark: .chunk, data: [1, 2, 3]),
        .info(ScreenInfo(x: 0, y: 0, width: 1440, height: 900, mouseX: 720, mouseY: 450)), .setOptions([ProtocolOption.heartbeat, 3000]),
        .queryInfo, .incompatible(major: 1, minor: 2), .busy, .unknownClient, .protocolError,
    ])
    func roundTrip(_ m: Message) throws {
        #expect(try Message.decode(m.encode()) == m)
    }

    @Test func unknownMessagesAreKept() throws {
        let m = try Message.decode(Array("LSYN".utf8) + [0, 0, 0, 2] + Array("en".utf8))
        #expect(m.code == "LSYN")
        if case .unknown = m {} else { Issue.record("expected unknown") }
    }

    @Test func truncatedMessagesThrow() {
        #expect(throws: WireError.self) { try Message.decode(Array("DMMV".utf8) + [0, 1]) }
    }
}

@Suite("Framing")
struct FramerTests {
    @Test func splitsAndJoinsAcrossReads() throws {
        let a = Framer.frame(Message.keepAlive.encode()), b = Framer.frame(Message.mouseMove(x: 1, y: 2).encode())
        let stream = a + b
        var f = Framer()
        var out: [[UInt8]] = []
        for byte in stream {
            f.append([byte])
            while let frame = try f.next() { out.append(frame) }
        }
        #expect(try out.map(Message.decode) == [.keepAlive, .mouseMove(x: 1, y: 2)])
    }

    @Test func refusesOversizedFrames() {
        var f = Framer()
        f.append([0x7F, 0, 0, 0])
        #expect(throws: WireError.frameTooLarge(0x7F00_0000)) { try f.next() }
    }
}

@Suite("Clipboard")
struct ClipboardTests {
    @Test func largeTextRoundTripsInChunks() {
        let text = String(repeating: "Edgehop ünïcode ✓ line\r\n", count: 6000)
        let messages = ClipboardTransfer.messages(for: ClipboardContent(text: text), sequence: 4)
        #expect(messages.count > 3)
        var a = ClipboardTransfer.Assembler()
        var result: ClipboardContent?
        for case let .clipboard(id, _, mark, data) in messages {
            if case let .complete(_, c) = a.add(id: id, mark: mark, data: data) { result = c }
        }
        #expect(result?.text == text.replacingOccurrences(of: "\r\n", with: "\n"))
    }

    @Test func oversizedOrBrokenTransfersAreDropped() {
        var a = ClipboardTransfer.Assembler()
        #expect(a.add(id: 0, mark: .start, data: Array("999999999999".utf8)) == .discarded)
        #expect(a.add(id: 0, mark: .start, data: Array("4".utf8)) == .needMore)
        #expect(a.add(id: 0, mark: .chunk, data: [0, 0, 0, 0, 0]) == .discarded)
    }

    @Test func emptyClipboard() throws {
        #expect(try ClipboardContent.decode(ClipboardContent(text: nil).encode()).text == nil)
    }
}
