import AppKit
import CoreGraphics
import EdgehopCore
import Foundation
import Synchronization

// MARK: - Modifier flags

extension MacModifiers {
    /// Device-dependent modifier bits in CGEventFlags (IOKit's NX_DEVICE…KEYMASK), which tell left from right.
    private enum Device {
        static let lControl: UInt64 = 0x0000_0001, lShift: UInt64 = 0x0000_0002, rShift: UInt64 = 0x0000_0004
        static let lCommand: UInt64 = 0x0000_0008, rCommand: UInt64 = 0x0000_0010
        static let lOption: UInt64 = 0x0000_0020, rOption: UInt64 = 0x0000_0040, rControl: UInt64 = 0x0000_2000
    }

    /// The left/right bits are only trusted when the matching modifier is set, so a stray low bit can never
    /// invent a held modifier.
    init(cgFlags f: CGEventFlags) {
        var m: MacModifiers = []
        let raw = f.rawValue
        func side(_ generic: CGEventFlags, _ leftBit: UInt64, _ rightBit: UInt64, _ left: MacModifiers, _ right: MacModifiers) {
            guard f.contains(generic) else { return }
            if raw & leftBit != 0 { m.insert(left) }
            if raw & rightBit != 0 { m.insert(right) }
            if raw & (leftBit | rightBit) == 0 { m.insert(left) }
        }
        side(.maskShift, Device.lShift, Device.rShift, .leftShift, .rightShift)
        side(.maskControl, Device.lControl, Device.rControl, .leftControl, .rightControl)
        side(.maskAlternate, Device.lOption, Device.rOption, .leftOption, .rightOption)
        side(.maskCommand, Device.lCommand, Device.rCommand, .leftCommand, .rightCommand)
        if f.contains(.maskAlphaShift) { m.insert(.capsLock) }
        if f.contains(.maskSecondaryFn) { m.insert(.function) }
        self = m
    }

    var cgFlags: CGEventFlags {
        var raw: UInt64 = 0
        var f: CGEventFlags = []
        if contains(.leftShift) { raw |= Device.lShift; f.insert(.maskShift) }
        if contains(.rightShift) { raw |= Device.rShift; f.insert(.maskShift) }
        if contains(.leftControl) { raw |= Device.lControl; f.insert(.maskControl) }
        if contains(.rightControl) { raw |= Device.rControl; f.insert(.maskControl) }
        if contains(.leftOption) { raw |= Device.lOption; f.insert(.maskAlternate) }
        if contains(.rightOption) { raw |= Device.rOption; f.insert(.maskAlternate) }
        if contains(.leftCommand) { raw |= Device.lCommand; f.insert(.maskCommand) }
        if contains(.rightCommand) { raw |= Device.rCommand; f.insert(.maskCommand) }
        if contains(.capsLock) { f.insert(.maskAlphaShift) }
        return CGEventFlags(rawValue: f.rawValue | raw | CGEventFlags.maskNonCoalesced.rawValue)
    }
}

// MARK: - Event tap

/// A system-wide event tap on its own high-priority thread. The handler decides, per event, whether it
/// passes through to this Mac (false) or is held back (true). It runs on the tap thread and must be quick.
final class EventTap: @unchecked Sendable {
    typealias Handler = @Sendable (CGEventType, CGEvent) -> Bool

    private let handler: Handler
    private let onDisabled: @Sendable (_ byTimeout: Bool) -> Void
    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?
    private var thread: Thread?

    init(handler: @escaping Handler, onDisabled: @escaping @Sendable (Bool) -> Void) {
        self.handler = handler
        self.onDisabled = onDisabled
    }

    static let systemDefinedType = CGEventType(rawValue: 14)!

    static var mask: CGEventMask {
        let types: [CGEventType] = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                                    .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
                                    .scrollWheel, .keyDown, .keyUp, .flagsChanged, systemDefinedType]
        return types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
    }

    /// Starts the tap. Fails without Accessibility (and, for the keyboard, Input Monitoring).
    func start() -> Bool {
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: Self.mask, callback: eventTapCallback, userInfo: refcon) else {
            return false
        }
        self.tap = tap
        let ready = DispatchSemaphore(value: 0)
        // The thread keeps this object alive until its run loop ends, so an event being handled while `stop()` is
        // called never reaches a freed object.
        let thread = Thread { [self] in
            guard let tap = self.tap else { ready.signal(); return }
            let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
            self.runLoop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "Edgehop event tap"
        thread.qualityOfService = .userInteractive
        self.thread = thread
        thread.start()
        ready.wait()
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let runLoop { CFRunLoopStop(runLoop) }
        tap = nil
        runLoop = nil
        thread = nil
    }

    fileprivate func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            onDisabled(type == .tapDisabledByTimeout)
            return Unmanaged.passUnretained(event)
        }
        return handler(type, event) ? nil : Unmanaged.passUnretained(event)
    }
}

private func eventTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    return Unmanaged<EventTap>.fromOpaque(refcon).takeUnretainedValue().handle(type, event)
}

// MARK: - Seams (so Debug dry runs can record instead of acting)

/// Posts another computer's input on this Mac.
protocol InputPoster: AnyObject, Sendable {
    func enter(at p: CGPoint)
    func move(to p: CGPoint)
    func moveBy(dx: Double, dy: Double)
    func button(_ b: UInt8, down: Bool)
    func scroll(dx: Int16, dy: Int16, reversed: Bool)
    func post(_ stroke: MacKeystroke)
    func releaseButtons()
}

/// Keeps the Mac's cursor still while the pointer is on another computer.
protocol PointerParker: AnyObject, Sendable {
    func park(at point: CGPoint)
    func release(at point: CGPoint?)
    var isParked: Bool { get }
}

// MARK: - Pointer parking (main role)

/// While the pointer is on another computer, the Mac's own pointer stays still: macOS keeps reporting the
/// mouse's movement to the tap, but the cursor doesn't move, and it is hidden where macOS allows it.
final class PointerParking: PointerParker, @unchecked Sendable {
    private let parked = Mutex(false)

    func park(at point: CGPoint) {
        let already = parked.withLock { p -> Bool in defer { p = true }; return p }
        CGWarpMouseCursorPosition(point)
        CGAssociateMouseAndMouseCursorPosition(0)
        if !already { CGDisplayHideCursor(CGMainDisplayID()) }
    }

    /// Brings the cursor back at `point` (macOS global coordinates).
    func release(at point: CGPoint?) {
        let was = parked.withLock { p -> Bool in defer { p = false }; return p }
        if let point { CGWarpMouseCursorPosition(point) }
        CGAssociateMouseAndMouseCursorPosition(1)
        if was { CGDisplayShowCursor(CGMainDisplayID()) }
    }

    var isParked: Bool { parked.withLock { $0 } }
}

// MARK: - Injector (secondary role)

/// Posts another computer's mouse and keyboard on this Mac, and remembers what it pressed so everything can
/// be released at once when the pointer leaves or the connection drops.
final class Injector: InputPoster, @unchecked Sendable {
    private struct State {
        var location = CGPoint.zero
        var buttons: Set<UInt8> = []
        var lastClick: (button: UInt8, time: TimeInterval, location: CGPoint, count: Int64)?
        var scrollRemainder = CGPoint.zero
        var modifiers: MacModifiers = []
    }
    private let state = Mutex(State())
    private let source = CGEventSource(stateID: .hidSystemState)
    /// Pixels to scroll for one wheel notch (120 units on the wire).
    static let pixelsPerNotch: Double = 40

    private func bounds() -> CGRect {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        return ids.reduce(CGRect.null) { $0.union(CGDisplayBounds($1)) }
    }

    /// The point inside one of the displays nearest to `p`.
    private func clamp(_ p: CGPoint) -> CGPoint {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        var best = p
        var bestDistance = Double.infinity
        for id in ids {
            let b = CGDisplayBounds(id)
            let q = CGPoint(x: min(max(p.x, b.minX), b.maxX - 1), y: min(max(p.y, b.minY), b.maxY - 1))
            let d = (q.x - p.x) * (q.x - p.x) + (q.y - p.y) * (q.y - p.y)
            if d < bestDistance { bestDistance = d; best = q }
        }
        return best
    }

    func enter(at p: CGPoint) {
        let q = clamp(p)
        state.withLock { $0.location = q; $0.buttons = [] }
        CGWarpMouseCursorPosition(q)
        post(mouse: .mouseMoved, at: q, button: .left)
    }

    func move(to p: CGPoint) {
        let q = clamp(p)
        let buttons = state.withLock { s -> Set<UInt8> in s.location = q; return s.buttons }
        let (type, button): (CGEventType, CGMouseButton) =
            if buttons.contains(1) { (.leftMouseDragged, .left) }
            else if buttons.contains(3) { (.rightMouseDragged, .right) }
            else if let other = buttons.first { (.otherMouseDragged, CGMouseButton(rawValue: UInt32(Self.cgButton(other)))!) }
            else { (.mouseMoved, .left) }
        post(mouse: type, at: q, button: button)
    }

    func moveBy(dx: Double, dy: Double) {
        let p = state.withLock { $0.location }
        move(to: CGPoint(x: p.x + dx, y: p.y + dy))
    }

    /// Wire buttons: 1 left, 2 middle, 3 right, 4 and 5 back and forward.
    static func cgButton(_ b: UInt8) -> Int64 {
        switch b {
        case 1: 0
        case 3: 1
        case 2: 2
        default: Int64(b) - 1
        }
    }

    /// macOS knows 32 mouse buttons; the protocol counts them from 1. Anything else isn't a button.
    static func isButton(_ b: UInt8) -> Bool { (1...32).contains(b) }

    func button(_ b: UInt8, down: Bool) {
        guard Self.isButton(b) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let (location, clicks): (CGPoint, Int64) = state.withLock { s in
            if down {
                s.buttons.insert(b)
                var count: Int64 = 1
                if let last = s.lastClick, last.button == b, now - last.time < NSEvent.doubleClickInterval,
                   abs(last.location.x - s.location.x) < 5, abs(last.location.y - s.location.y) < 5 {
                    count = last.count + 1
                }
                s.lastClick = (b, now, s.location, count)
                return (s.location, count)
            } else {
                guard s.buttons.remove(b) != nil else { return (s.location, 0) }
                return (s.location, s.lastClick?.count ?? 1)
            }
        }
        guard clicks > 0 else { return }
        let cg = Self.cgButton(b)
        let type: CGEventType = switch (cg, down) {
        case (0, true): .leftMouseDown
        case (0, false): .leftMouseUp
        case (1, true): .rightMouseDown
        case (1, false): .rightMouseUp
        case (_, true): .otherMouseDown
        case (_, false): .otherMouseUp
        }
        guard let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: location,
                              mouseButton: CGMouseButton(rawValue: UInt32(cg)) ?? .center) else { return }
        e.setIntegerValueField(.mouseEventClickState, value: clicks)
        e.setIntegerValueField(.mouseEventButtonNumber, value: cg)
        e.flags = state.withLock { $0.modifiers }.cgFlags
        e.post(tap: .cghidEventTap)
    }

    /// Wheel movement in wire units (120 per notch, positive is up or right).
    func scroll(dx: Int16, dy: Int16, reversed: Bool) {
        let sign: Double = reversed ? -1 : 1
        let (px, py): (Int32, Int32) = state.withLock { s in
            let x = s.scrollRemainder.x + Double(dx) * Self.pixelsPerNotch / 120 * sign
            let y = s.scrollRemainder.y + Double(dy) * Self.pixelsPerNotch / 120 * sign
            let ix = x.rounded(.towardZero), iy = y.rounded(.towardZero)
            s.scrollRemainder = CGPoint(x: x - ix, y: y - iy)
            return (Int32(ix), Int32(iy))
        }
        guard px != 0 || py != 0,
              let e = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: py, wheel2: -px, wheel3: 0) else { return }
        e.post(tap: .cghidEventTap)
    }

    func post(_ stroke: MacKeystroke) {
        switch stroke {
        case let .key(keyCode, down, modifiers, text):
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down) else { return }
            let held = state.withLock { $0.modifiers }
            e.flags = held.union(modifiers).cgFlags
            if let text {
                let units = Array(text.utf16)
                e.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            }
            e.post(tap: .cghidEventTap)
        case let .modifier(keyCode, down, modifiers):
            state.withLock { $0.modifiers = modifiers }
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down) else { return }
            e.type = .flagsChanged
            e.flags = modifiers.cgFlags
            e.post(tap: .cghidEventTap)
        case let .media(type, down):
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
            let data1 = (type << 16) | ((down ? 0xA : 0xB) << 8)
            DispatchQueue.main.async {
                NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                                   context: nil, subtype: 8, data1: data1, data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
            }
        }
    }

    /// Lets go of every mouse button still held.
    func releaseButtons() {
        let held = state.withLock { $0.buttons }
        for b in held.sorted() { button(b, down: false) }
        state.withLock { $0.modifiers = [] }
    }

    var location: CGPoint { state.withLock { $0.location } }

    private func post(mouse type: CGEventType, at p: CGPoint, button: CGMouseButton) {
        guard let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: button) else { return }
        e.flags = state.withLock { $0.modifiers }.cgFlags
        e.post(tap: .cghidEventTap)
    }
}
