import Foundation

/// A point on the desk plan. Desk units are macOS points; y grows downwards, as in Quartz.
public struct DeskPoint: Hashable, Sendable, Codable, CustomStringConvertible {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
    public static let zero = DeskPoint(x: 0, y: 0)
    public static func + (a: Self, b: Self) -> Self { DeskPoint(x: a.x + b.x, y: a.y + b.y) }
    public static func - (a: Self, b: Self) -> Self { DeskPoint(x: a.x - b.x, y: a.y - b.y) }
    public var description: String { "(\(x.formatted()), \(y.formatted()))" }
}

public struct DeskSize: Hashable, Sendable, Codable {
    public var width: Double
    public var height: Double
    public init(width: Double, height: Double) { self.width = width; self.height = height }
}

/// A rectangle on the desk plan.
public struct DeskRect: Hashable, Sendable, Codable, CustomStringConvertible {
    public var origin: DeskPoint
    public var size: DeskSize

    public init(x: Double, y: Double, width: Double, height: Double) {
        origin = DeskPoint(x: x, y: y)
        size = DeskSize(width: width, height: height)
    }
    public init(origin: DeskPoint, size: DeskSize) { self.origin = origin; self.size = size }

    public var minX: Double { origin.x }
    public var minY: Double { origin.y }
    public var maxX: Double { origin.x + size.width }
    public var maxY: Double { origin.y + size.height }
    public var width: Double { size.width }
    public var height: Double { size.height }
    public var midX: Double { origin.x + size.width / 2 }
    public var midY: Double { origin.y + size.height / 2 }

    public func offsetBy(dx: Double, dy: Double) -> DeskRect {
        DeskRect(x: minX + dx, y: minY + dy, width: width, height: height)
    }

    public func contains(_ p: DeskPoint) -> Bool {
        p.x >= minX && p.x < maxX && p.y >= minY && p.y < maxY
    }

    public func intersects(_ r: DeskRect) -> Bool {
        minX < r.maxX && r.minX < maxX && minY < r.maxY && r.minY < maxY
    }

    /// Area shared with `r`, zero if they don't overlap.
    public func overlapArea(_ r: DeskRect) -> Double {
        let w = min(maxX, r.maxX) - max(minX, r.minX)
        let h = min(maxY, r.maxY) - max(minY, r.minY)
        return w > 0 && h > 0 ? w * h : 0
    }

    public var description: String { "[\(minX.formatted()), \(minY.formatted()), \(width.formatted()) × \(height.formatted())]" }
}

/// One side of a screen.
public enum Side: String, Sendable, Codable, CaseIterable, Hashable {
    case left, right, top, bottom

    public var opposite: Side {
        switch self {
        case .left: .right
        case .right: .left
        case .top: .bottom
        case .bottom: .top
        }
    }

    /// True for left and right: the side runs vertically, so positions along it are y values.
    public var isVertical: Bool { self == .left || self == .right }

    public var label: String {
        switch self {
        case .left: "left"
        case .right: "right"
        case .top: "top"
        case .bottom: "bottom"
        }
    }
}

/// A span along an edge: y values for left and right sides, x values for top and bottom.
public struct Span: Hashable, Sendable, Codable {
    public var start: Double
    public var end: Double
    public init(_ start: Double, _ end: Double) { self.start = min(start, end); self.end = max(start, end) }
    public var length: Double { end - start }
    public func contains(_ v: Double) -> Bool { v >= start && v < end }
    public func intersection(_ o: Span) -> Span? {
        let s = max(start, o.start), e = min(end, o.end)
        return e > s ? Span(s, e) : nil
    }
    /// Shrinks the span by `inset` at the ends that meet a screen corner.
    public func guarded(_ inset: Double, near corners: Span) -> Span? {
        var s = start, e = end
        if abs(s - corners.start) < inset { s = corners.start + inset }
        if abs(e - corners.end) < inset { e = corners.end - inset }
        return e > s ? Span(s, e) : nil
    }
}

extension DeskRect {
    /// The coordinate of a side: x for left and right, y for top and bottom.
    public func coordinate(of side: Side) -> Double {
        switch side {
        case .left: minX
        case .right: maxX
        case .top: minY
        case .bottom: maxY
        }
    }

    /// The span a side covers.
    public func span(of side: Side) -> Span {
        side.isVertical ? Span(minY, maxY) : Span(minX, maxX)
    }
}
