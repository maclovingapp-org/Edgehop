import AppKit
import EdgehopCore
import Foundation

/// The text clipboard Edgehop reads and writes.
@MainActor
protocol ClipboardStore: AnyObject {
    func takeChangedText() -> String?
    func write(_ text: String)
}

extension Pasteboard: ClipboardStore {}

#if DEBUG
/// Debug only: runs Edgehop's real engines (network, TLS, trust, sessions, key mapping, crossing,
/// reconnection) against a real Deskflow while recording, instead of performing, everything that touches
/// this Mac's input, cursor or clipboard. Used to test without Accessibility and without the screen.
///
///   Edgehop -EdgehopDryRun secondary -EdgehopServer 192.168.64.4 [-EdgehopAutoApprove] [-EdgehopClipboard TEXT]
///   Edgehop -EdgehopDryRun main -EdgehopScript FILE [-EdgehopAutoApprove] [-EdgehopClipboard TEXT]
enum DryRun {
    struct Config {
        var role: Role
        var server: String?
        var script: String?
        var autoApprove: Bool
        var clipboard: String?
        var name: String?
    }

    static let config: Config? = {
        let args = ProcessInfo.processInfo.arguments
        func value(_ flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        guard let role = value("-EdgehopDryRun").flatMap(Role.init(rawValue:)) else { return nil }
        return Config(role: role, server: value("-EdgehopServer"), script: value("-EdgehopScript"),
                      autoApprove: args.contains("-EdgehopAutoApprove"), clipboard: value("-EdgehopClipboard"), name: value("-EdgehopName"))
    }()

    static func record(_ s: String) {
        let t = String(format: "%.3f", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000))
        print("[\(t)] DRY \(s)")
        fflush(stdout)
    }
}

final class RecordingPoster: InputPoster, @unchecked Sendable {
    func enter(at p: CGPoint) { DryRun.record("enter \(Int(p.x)) \(Int(p.y))") }
    func move(to p: CGPoint) { DryRun.record("move \(Int(p.x)) \(Int(p.y))") }
    func moveBy(dx: Double, dy: Double) { DryRun.record("moveBy \(dx) \(dy)") }
    func button(_ b: UInt8, down: Bool) { DryRun.record("button \(b) \(down ? "down" : "up")") }
    func scroll(dx: Int16, dy: Int16, reversed: Bool) { DryRun.record("scroll \(dx) \(dy)") }
    func post(_ stroke: MacKeystroke) {
        switch stroke {
        case let .key(code, down, m, text): DryRun.record("key \(code) \(down ? "down" : "up") mods=\(m.rawValue)\(text.map { " text=\($0)" } ?? "")")
        case let .modifier(code, down, m): DryRun.record("modifier \(code) \(down ? "down" : "up") mods=\(m.rawValue)")
        case let .media(type, down): DryRun.record("media \(type) \(down ? "down" : "up")")
        }
    }
    func releaseButtons() { DryRun.record("releaseButtons") }
}

final class RecordingParker: PointerParker, @unchecked Sendable {
    private let parked = Locked(false)
    func park(at point: CGPoint) { parked.withLock { $0 = true }; DryRun.record("park \(Int(point.x)) \(Int(point.y))") }
    func release(at point: CGPoint?) {
        parked.withLock { $0 = false }
        DryRun.record("unpark \(point.map { "\(Int($0.x)) \(Int($0.y))" } ?? "in place")")
    }
    var isParked: Bool { parked.value }
}

/// Stands in for the clipboard: `copied` is offered once, as if the person copied it on this Mac.
@MainActor
final class MemoryClipboard: ClipboardStore {
    private var copied: String?
    init(text: String?) { copied = text }
    func takeChangedText() -> String? {
        defer { copied = nil }
        if let copied { DryRun.record("clipboard read: \(copied.debugDescription)") }
        return copied
    }
    func write(_ text: String) {
        DryRun.record("clipboard written: \(text.debugDescription)")
    }
}

/// Feeds synthetic Mac input to the main engine, as its event tap would, from a script:
///   wait S · at X Y · move DX DY N (N moves at 120 Hz) · key CODE [FLAGS] · flags CODE FLAGS · click · scroll DY · quit
@MainActor
enum DryRunDriver {
    static func run(script path: String, engine: MainEngine, macFrame: CGRect) {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { DryRun.record("no script"); return }
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("#") }
        Thread.detachNewThread {
            var location = CGPoint(x: macFrame.midX, y: macFrame.midY)
            var moveTimes: [Double] = []
            var flags = CGEventFlags()
            for line in lines {
                let parts = line.split(separator: " ").map(String.init)
                let n = parts.dropFirst().compactMap { Double($0) }
                func feed(_ type: CGEventType, _ e: CGEvent?) {
                    guard let e else { return }
                    // Time from the event reaching Edgehop to its message being handed to the network.
                    let t0 = DispatchTime.now().uptimeNanoseconds
                    let held = engine.feed(type, e)
                    if type == .mouseMoved && held { moveTimes.append(Double(DispatchTime.now().uptimeNanoseconds - t0) / 1000) }
                    if type != .mouseMoved { DryRun.record("fed \(line) held=\(held)") }
                }
                switch parts[0] {
                case "wait": Thread.sleep(forTimeInterval: n.first ?? 0.5)
                case "at": location = CGPoint(x: n[0], y: n[1])
                case "move":
                    let count = Int(n.count > 2 ? n[2] : 1)
                    for _ in 0..<count {
                        // macOS clamps the cursor to the screen; once parked, it doesn't move at all.
                        location.x = min(max(location.x + n[0], macFrame.minX), macFrame.maxX - 1)
                        location.y = min(max(location.y + n[1], macFrame.minY), macFrame.maxY - 1)
                        let e = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: location, mouseButton: .left)
                        e?.setIntegerValueField(.mouseEventDeltaX, value: Int64(n[0]))
                        e?.setIntegerValueField(.mouseEventDeltaY, value: Int64(n[1]))
                        feed(.mouseMoved, e)
                        Thread.sleep(forTimeInterval: 1.0 / 120)
                    }
                    DryRun.record("moved to \(Int(location.x)) \(Int(location.y))")
                case "key":
                    let code = CGKeyCode(n[0])
                    let f = n.count > 1 ? CGEventFlags(rawValue: UInt64(n[1])) : flags
                    for down in [true, false] {
                        let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
                        e?.flags = f
                        feed(down ? .keyDown : .keyUp, e)
                    }
                case "keydown", "keyup":
                    let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(n[0]), keyDown: parts[0] == "keydown")
                    e?.flags = flags
                    feed(parts[0] == "keydown" ? .keyDown : .keyUp, e)
                case "flags":
                    flags = CGEventFlags(rawValue: UInt64(n[1]))
                    let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(n[0]), keyDown: true)
                    e?.type = .flagsChanged
                    e?.flags = flags
                    feed(.flagsChanged, e)
                case "click":
                    for t in [CGEventType.leftMouseDown, .leftMouseUp] {
                        feed(t, CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: location, mouseButton: .left))
                    }
                case "scroll":
                    let e = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: Int32(n[0]), wheel2: 0, wheel3: 0)
                    feed(.scrollWheel, e)
                case "quit":
                    let sorted = moveTimes.sorted()
                    if !sorted.isEmpty {
                        DryRun.record(String(format: "handling time for %d remote moves: median %.0f µs, p99 %.0f µs, max %.0f µs",
                                             sorted.count, sorted[sorted.count / 2], sorted[min(sorted.count - 1, sorted.count * 99 / 100)], sorted.last!))
                    }
                    DryRun.record("script done")
                    DispatchQueue.main.async { NSApp.terminate(nil) }
                default:
                    DryRun.record("unknown line \(line)")
                }
            }
        }
    }
}
#endif
