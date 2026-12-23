// Drives the real pointer and keyboard for Edgehop's real-input test. Run ONLY while holding the shared screen
// lock, with Edgehop's own window in front. Pushes the pointer past the right edge of the rightmost display,
// moves on the other computer, types "ok", and comes back.
//   swift testing/real-input/drive.swift <screenshot-dir>
import AppKit
import CoreGraphics

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp"
var count: UInt32 = 0
CGGetActiveDisplayList(0, nil, &count)
var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
CGGetActiveDisplayList(count, &ids, &count)
let rightmost = ids.map(CGDisplayBounds).max { $0.maxX < $1.maxX }!
let src = CGEventSource(stateID: .hidSystemState)
var p = CGPoint(x: rightmost.maxX - 120, y: rightmost.midY)
CGWarpMouseCursorPosition(p)
usleep(200_000)

func move(_ dx: Double, _ dy: Double, _ n: Int) {
    for _ in 0..<n {
        p.x = min(max(p.x + dx, rightmost.minX), rightmost.maxX - 1)
        p.y = min(max(p.y + dy, rightmost.minY), rightmost.maxY - 1)
        let e = CGEvent(mouseEventSource: src, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)!
        e.setIntegerValueField(.mouseEventDeltaX, value: Int64(dx))
        e.setIntegerValueField(.mouseEventDeltaY, value: Int64(dy))
        e.post(tap: .cghidEventTap)
        usleep(8_333)
    }
}
func key(_ code: CGKeyCode) {
    // Flags set explicitly: an event made from the HID state source copies whatever modifiers macOS thinks are
    // held (in the first run that included Command, so Edgehop correctly sent Ctrl-O).
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)!
        e.flags = CGEventFlags(rawValue: 0x100)
        e.post(tap: .cghidEventTap)
        usleep(30_000)
    }
}
func shot(_ name: String) {
    let t = Process(); t.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    t.arguments = ["-C", "-x", "-R\(Int(rightmost.minX)),\(Int(rightmost.minY)),\(Int(rightmost.width)),\(Int(rightmost.height))", "\(out)/\(name).png"]
    try? t.run(); t.waitUntilExit()
}

print("start at", p, "cursor", NSEvent.mouseLocation)
move(10, 0, 30)            // push past the right edge
usleep(300_000)
print("after crossing, Mac cursor at", CGEvent(source: nil)!.location)
move(4, 2, 120)            // move on the other computer at 120 Hz
shot("while-away")         // is the Mac's cursor visible?
key(31); key(40)           // "o" "k": must reach the other computer, not this Mac
usleep(300_000)
move(-30, 0, 120)          // come back
usleep(300_000)
print("back, Mac cursor at", CGEvent(source: nil)!.location)
shot("back-home")
