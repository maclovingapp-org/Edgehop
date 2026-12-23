import AppKit
import SwiftUI

/// Edgehop's own glyphs, drawn on a 16-point grid with one stroke weight (1.5 pt at 16 pt), round ends, like
/// the chalk on the plan. No SF Symbols in Edgehop's windows.
enum Glyph: String, CaseIterable {
    case screen, laptop, plus, minus, lock, unlock, doorway, shield, shieldOff, key, warning, check, cross, gear, guide,
         pointer, copy, refresh, power, arrowRight, arrowLeft, arrowsSwap, keyboard, clipboard, link, dot, chevronDown, info

    /// The glyph's strokes and fills in a 16 × 16 box (y down).
    func path(scale s: CGFloat) -> (stroke: Path, fill: Path) {
        var p = Path()
        var f = Path()
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: y * s) }
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x * s, y: y * s, width: w * s, height: h * s) }
        func line(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) { p.move(to: pt(a.0, a.1)); p.addLine(to: pt(b.0, b.1)) }
        func poly(_ pts: [(CGFloat, CGFloat)], close: Bool = false) {
            p.move(to: pt(pts[0].0, pts[0].1))
            for q in pts.dropFirst() { p.addLine(to: pt(q.0, q.1)) }
            if close { p.closeSubpath() }
        }
        switch self {
        case .screen:
            p.addRect(rect(1.75, 2.75, 12.5, 8.5))
            line((8, 11.25), (8, 13.5)); line((5, 13.5), (11, 13.5))
        case .laptop:
            p.addRect(rect(3, 3.25, 10, 7))
            line((1.25, 12.75), (14.75, 12.75))
        case .plus:
            line((8, 3), (8, 13)); line((3, 8), (13, 8))
        case .minus:
            line((3, 8), (13, 8))
        case .lock:
            p.addRect(rect(3.25, 7.25, 9.5, 6.5))
            p.move(to: pt(5.25, 7.25)); p.addLine(to: pt(5.25, 5))
            p.addArc(center: pt(8, 5), radius: 2.75 * s, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            p.addLine(to: pt(10.75, 7.25))
        case .unlock:
            p.addRect(rect(3.25, 7.25, 9.5, 6.5))
            p.move(to: pt(5.25, 7.25)); p.addLine(to: pt(5.25, 5))
            p.addArc(center: pt(8, 5), radius: 2.75 * s, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        case .doorway:
            // Two screen edges meeting, with the crossing marked.
            poly([(6.5, 2.5), (1.5, 2.5), (1.5, 13.5), (6.5, 13.5)])
            poly([(9.5, 2.5), (14.5, 2.5), (14.5, 13.5), (9.5, 13.5)])
            line((8, 5), (8, 6.5)); line((8, 9.5), (8, 11))
        case .shield:
            poly([(8, 1.75), (13.25, 3.75), (13.25, 8), (8, 14.25), (2.75, 8), (2.75, 3.75)], close: true)
            poly([(5.5, 8), (7.25, 9.75), (10.5, 6.25)])
        case .shieldOff:
            poly([(8, 1.75), (13.25, 3.75), (13.25, 8), (8, 14.25), (2.75, 8), (2.75, 3.75)], close: true)
            line((5.75, 5.75), (10.25, 10.25)); line((10.25, 5.75), (5.75, 10.25))
        case .key:
            p.addEllipse(in: rect(1.75, 4.75, 6.5, 6.5))
            line((8.25, 8), (14.25, 8)); line((12, 8), (12, 10.5)); line((14.25, 8), (14.25, 10))
        case .warning:
            poly([(8, 2), (14.5, 13.5), (1.5, 13.5)], close: true)
            line((8, 6.25), (8, 9.5))
            f.addEllipse(in: rect(7.1, 10.85, 1.8, 1.8))
        case .check:
            poly([(3, 8.5), (6.5, 12), (13, 4.5)])
        case .cross:
            line((4, 4), (12, 12)); line((12, 4), (4, 12))
        case .gear:
            p.addEllipse(in: rect(5.5, 5.5, 5, 5))
            for i in 0..<8 {
                let a = Double(i) * .pi / 4
                line((8 + 4.5 * cos(a), 8 + 4.5 * sin(a)), (8 + 6.5 * cos(a), 8 + 6.5 * sin(a)))
            }
        case .guide:
            poly([(8, 3.5), (8, 13.5)])
            poly([(8, 3.5), (5, 2.5), (1.75, 2.5), (1.75, 12.5), (5, 12.5), (8, 13.5)])
            poly([(8, 3.5), (11, 2.5), (14.25, 2.5), (14.25, 12.5), (11, 12.5), (8, 13.5)])
        case .pointer:
            poly([(3.5, 1.75), (3.5, 13.25), (6.5, 10.5), (8.75, 14.75), (10.75, 13.75), (8.5, 9.5), (12.5, 9.25)], close: true)
        case .copy:
            p.addRect(rect(5.25, 5.25, 8.5, 8.5))
            poly([(10.75, 5.25), (10.75, 2.25), (2.25, 2.25), (2.25, 10.75), (5.25, 10.75)])
        case .refresh:
            p.addArc(center: pt(8, 8), radius: 5.25 * s, startAngle: .degrees(-60), endAngle: .degrees(240), clockwise: false)
            poly([(10.5, 1.75), (10.7, 3.6), (8.9, 4.5)])
        case .power:
            line((8, 1.75), (8, 7.5))
            p.addArc(center: pt(8, 8.75), radius: 5.25 * s, startAngle: .degrees(-55), endAngle: .degrees(235), clockwise: false)
        case .arrowRight:
            line((2.5, 8), (13.5, 8)); poly([(9.5, 4), (13.5, 8), (9.5, 12)])
        case .arrowLeft:
            line((2.5, 8), (13.5, 8)); poly([(6.5, 4), (2.5, 8), (6.5, 12)])
        case .arrowsSwap:
            line((2.5, 5), (12.5, 5)); poly([(10, 2.5), (12.5, 5), (10, 7.5)])
            line((13.5, 11), (3.5, 11)); poly([(6, 8.5), (3.5, 11), (6, 13.5)])
        case .keyboard:
            p.addRect(rect(1.25, 4.25, 13.5, 8))
            for x in stride(from: 3.75, through: 12.25, by: 2.83) { f.addEllipse(in: rect(x - 0.6, 6.4, 1.2, 1.2)) }
            line((5, 10), (11, 10))
        case .clipboard:
            p.addRect(rect(3.25, 3.25, 9.5, 11))
            p.addRect(rect(5.75, 1.75, 4.5, 2.75))
            line((5.75, 8), (10.25, 8)); line((5.75, 10.75), (9, 10.75))
        case .link:
            p.addRoundedRect(in: rect(1.75, 5.25, 7, 5.5), cornerSize: CGSize(width: 2.75 * s, height: 2.75 * s))
            p.addRoundedRect(in: rect(7.25, 5.25, 7, 5.5), cornerSize: CGSize(width: 2.75 * s, height: 2.75 * s))
        case .dot:
            f.addEllipse(in: rect(4.5, 4.5, 7, 7))
        case .chevronDown:
            poly([(4, 6.25), (8, 10.25), (12, 6.25)])
        case .info:
            p.addEllipse(in: rect(1.75, 1.75, 12.5, 12.5))
            line((8, 7.25), (8, 11.25))
            f.addEllipse(in: rect(7.15, 4.15, 1.7, 1.7))
        }
        return (p, f)
    }
}

/// A glyph at a size, in the current foreground colour.
struct GlyphView: View {
    let glyph: Glyph
    var size: CGFloat = 16
    var color: Color? = nil

    var body: some View {
        let s = size / 16
        let (stroke, fill) = glyph.path(scale: s)
        ZStack {
            stroke.stroke(style: StrokeStyle(lineWidth: max(1, 1.5 * s), lineCap: .round, lineJoin: .round))
            fill.fill()
        }
        .foregroundStyle(color.map(AnyShapeStyle.init) ?? AnyShapeStyle(.foreground))
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension Glyph {
    /// The glyph as a template image for the menu bar (18 × 18 points).
    static func menuBarImage(locked: Bool, remote: Bool, attention: Bool) -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setLineWidth(1.5)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setFillColor(NSColor.black.cgColor)
            // Two screens sharing an edge, the right one filled when the pointer is on another computer.
            let left = CGRect(x: 1.75, y: 5.25, width: 7.25, height: 7.5)
            let right = CGRect(x: 9, y: 3.25, width: 7.25, height: 9.5)
            ctx.move(to: CGPoint(x: left.maxX, y: left.minY)); ctx.addLine(to: CGPoint(x: left.minX, y: left.minY))
            ctx.addLine(to: CGPoint(x: left.minX, y: left.maxY)); ctx.addLine(to: CGPoint(x: left.maxX, y: left.maxY))
            ctx.strokePath()
            if remote { ctx.fill(right.insetBy(dx: 0.75, dy: 0.75)) }
            // The right screen without its left edge, then that edge: solid above the doorway, and dashed
            // along it while the pointer can cross (solid when locked).
            ctx.move(to: CGPoint(x: right.minX, y: right.minY)); ctx.addLine(to: CGPoint(x: right.maxX, y: right.minY))
            ctx.addLine(to: CGPoint(x: right.maxX, y: right.maxY)); ctx.addLine(to: CGPoint(x: right.minX, y: right.maxY))
            ctx.strokePath()
            ctx.move(to: CGPoint(x: right.minX, y: right.minY)); ctx.addLine(to: CGPoint(x: right.minX, y: left.minY)); ctx.strokePath()
            if !locked { ctx.setLineDash(phase: 0.5, lengths: [1.5, 1.7]) }
            ctx.move(to: CGPoint(x: right.minX, y: left.minY)); ctx.addLine(to: CGPoint(x: right.minX, y: left.maxY)); ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
            ctx.move(to: CGPoint(x: 5.4, y: 15.5)); ctx.addLine(to: CGPoint(x: 12.6, y: 15.5)); ctx.strokePath()
            if attention { ctx.fillEllipse(in: CGRect(x: 13, y: 0.5, width: 4.5, height: 4.5)) }
            return true
        }
        img.isTemplate = true
        return img
    }
}
