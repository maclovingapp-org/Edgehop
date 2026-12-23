#!/usr/bin/env swift
// Draws Edgehop's app icon: a slate with two screens in chalk, the shared edge marked as a doorway in yellow
// chalk, and the pointer hopping across it. Writes the light, dark and tinted layers of App/Resources/AppIcon.icon.
//   swift script/make-icon.swift [output-dir]
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "App/Resources/AppIcon.icon/Assets"

struct Palette { var slate: NSColor; var chalk: NSColor; var yellow: NSColor; var fill: NSColor }
func hex(_ v: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: a)
}
let light = Palette(slate: hex(0x2B3D42), chalk: hex(0xF1F3EC), yellow: hex(0xF3D36F), fill: hex(0xF1F3EC, 0.16))
let dark = Palette(slate: hex(0x172226), chalk: hex(0xE4E9E2), yellow: hex(0xE9C85E), fill: hex(0xE4E9E2, 0.13))
let tinted = Palette(slate: hex(0x000000, 0), chalk: hex(0xFFFFFF), yellow: hex(0xFFFFFF, 0.78), fill: hex(0xFFFFFF, 0.14))

/// A chalk line: exact geometry, round ends.
func chalk(_ path: NSBezierPath, _ color: NSColor, width: CGFloat, background: NSColor, dash: [CGFloat]? = nil) {
    path.lineWidth = width
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    if let dash { path.setLineDash(dash, count: dash.count, phase: 0) }
    color.setStroke()
    path.stroke()
}

func draw(_ p: Palette, to file: String) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    // Flip so y grows downwards, like the desk plan.
    ctx.translateBy(x: 0, y: size); ctx.scaleBy(x: 1, y: -1)

    p.slate.setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: size, height: size)).fill()

    let w: CGFloat = 34
    // This Mac (left) and the other computer (right), sharing the edge x = 500 from y 400 to 690.
    let mac = NSRect(x: 104, y: 400, width: 396, height: 290)
    let pc = NSRect(x: 500, y: 300, width: 420, height: 390)
    // The active screen is filled in.
    p.fill.setFill()
    NSBezierPath(rect: pc).fill()

    // Outlines, leaving the doorway out of both.
    let macPath = NSBezierPath()
    macPath.move(to: NSPoint(x: mac.maxX, y: mac.minY))
    macPath.line(to: NSPoint(x: mac.minX, y: mac.minY))
    macPath.line(to: NSPoint(x: mac.minX, y: mac.maxY))
    macPath.line(to: NSPoint(x: mac.maxX, y: mac.maxY))
    chalk(macPath, p.chalk, width: w, background: p.slate)
    let pcPath = NSBezierPath()
    pcPath.move(to: NSPoint(x: pc.minX, y: mac.minY))
    pcPath.line(to: NSPoint(x: pc.minX, y: pc.minY))
    pcPath.line(to: NSPoint(x: pc.maxX, y: pc.minY))
    pcPath.line(to: NSPoint(x: pc.maxX, y: pc.maxY))
    pcPath.line(to: NSPoint(x: pc.minX, y: pc.maxY))
    chalk(pcPath, p.chalk, width: w, background: p.slate)

    // Stands.
    for (r, stem) in [(mac, CGFloat(84)), (pc, CGFloat(84))] {
        let s = NSBezierPath()
        s.move(to: NSPoint(x: r.midX, y: r.maxY + 24)); s.line(to: NSPoint(x: r.midX, y: r.maxY + stem))
        s.move(to: NSPoint(x: r.midX - 84, y: r.maxY + stem)); s.line(to: NSPoint(x: r.midX + 84, y: r.maxY + stem))
        chalk(s, p.chalk, width: w * 0.85, background: p.slate)
    }

    // The doorway: the shared edge, in yellow chalk, dashed.
    let door = NSBezierPath()
    door.move(to: NSPoint(x: 500, y: mac.minY + 10)); door.line(to: NSPoint(x: 500, y: mac.maxY - 10))
    chalk(door, p.yellow, width: w * 1.1, background: p.slate, dash: [40, 34])

    // The hop: a dotted arc from the Mac over the doorway, ending at the pointer.
    let hop = NSBezierPath()
    hop.move(to: NSPoint(x: 300, y: 560))
    hop.curve(to: NSPoint(x: 650, y: 452), controlPoint1: NSPoint(x: 360, y: 330), controlPoint2: NSPoint(x: 600, y: 300))
    chalk(hop, p.yellow, width: w * 0.62, background: .clear, dash: [1, 40])

    // The pointer, a filled arrow in yellow chalk.
    let tip = NSPoint(x: 672, y: 450)
    let arrow = NSBezierPath()
    arrow.move(to: tip)
    arrow.line(to: NSPoint(x: tip.x, y: tip.y + 150))
    arrow.line(to: NSPoint(x: tip.x + 36, y: tip.y + 116))
    arrow.line(to: NSPoint(x: tip.x + 62, y: tip.y + 172))
    arrow.line(to: NSPoint(x: tip.x + 90, y: tip.y + 159))
    arrow.line(to: NSPoint(x: tip.x + 64, y: tip.y + 104))
    arrow.line(to: NSPoint(x: tip.x + 112, y: tip.y + 102))
    arrow.close()
    p.yellow.setFill()
    arrow.fill()
    chalk(arrow, p.yellow, width: 10, background: .clear)

    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: file))
}

try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
draw(light, to: out + "/light.png")
draw(dark, to: out + "/dark.png")
draw(tinted, to: out + "/tinted.png")
print("wrote \(out)")
