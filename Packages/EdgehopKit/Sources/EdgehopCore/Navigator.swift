import Foundation

/// Where the pointer goes when it crosses a doorway.
public struct Crossing: Equatable, Sendable {
    public var from: Pane
    public var to: Pane
    public var doorway: Doorway
    /// The entry point on the desk.
    public var deskPoint: DeskPoint
    /// For a peer: the entry point in that computer's pixels. For the Mac: the point in macOS global coordinates.
    public var localPoint: DeskPoint
}

/// Decides when the pointer leaves one pane for another. Pure geometry: no events, no state beyond the
/// layout and the lock.
public struct EdgeNavigator: Sendable {
    public var layout: DeskLayout
    /// While locked the pointer never leaves the pane it is on.
    public var locked: Bool
    private var doorways: [Doorway]

    public init(layout: DeskLayout, locked: Bool = false) {
        self.layout = layout
        self.locked = locked
        doorways = layout.doorways
    }

    public mutating func update(layout: DeskLayout) {
        self.layout = layout
        doorways = layout.doorways
    }

    /// How close to an edge counts as "at the edge" on the Mac, in points. macOS clamps the pointer to the
    /// last pixel row, so this is about one pixel.
    public static let macEdgeSlack = 1.0

    /// Checks a pointer move on the Mac. `location` is the pointer's new position in macOS global coordinates
    /// (after macOS clamped it to the screen) and `delta` the device movement in points. Returns the crossing
    /// when the move pushes past an outer edge through a doorway.
    public func crossingFromMac(location: DeskPoint, delta: DeskPoint) -> Crossing? {
        guard !locked, delta.x != 0 || delta.y != 0 else { return nil }
        let desk = location + layout.macOrigin
        guard let display = layout.macDisplays.first(where: { layout.deskFrame(of: $0).contains(desk) })
            ?? layout.macDisplays.min(by: { distance(desk, layout.deskFrame(of: $0)) < distance(desk, layout.deskFrame(of: $1)) })
        else { return nil }
        let frame = layout.deskFrame(of: display)
        let pane = Pane.mac(displayID: display.id)
        // Which sides the move pushes against.
        var candidates: [(Side, Double)] = []
        if delta.x > 0, desk.x >= frame.maxX - 1 - Self.macEdgeSlack { candidates.append((.right, delta.x)) }
        if delta.x < 0, desk.x <= frame.minX + Self.macEdgeSlack { candidates.append((.left, -delta.x)) }
        if delta.y > 0, desk.y >= frame.maxY - 1 - Self.macEdgeSlack { candidates.append((.bottom, delta.y)) }
        if delta.y < 0, desk.y <= frame.minY + Self.macEdgeSlack { candidates.append((.top, -delta.y)) }
        for (side, push) in candidates.sorted(by: { $0.1 > $1.1 }) {
            let along = side.isVertical ? desk.y + delta.y : desk.x + delta.x
            if let crossing = cross(from: pane, frame: frame, side: side, along: along, overshoot: push) {
                return crossing
            }
        }
        return nil
    }

    /// The result of moving the pointer while it is on another computer.
    public enum PeerMove: Equatable, Sendable {
        /// Still on the same computer, at this pixel position.
        case stay(DeskPoint)
        case cross(Crossing)
    }

    /// Moves the pointer on a peer by `delta` points of device movement from `pixel`, its position in the
    /// peer's pixels.
    public func move(onPeer id: PeerID, from pixel: DeskPoint, delta: DeskPoint) -> PeerMove {
        guard let peer = layout.peer(id) else { return .stay(pixel) }
        let w = Double(peer.pixelWidth), h = Double(peer.pixelHeight)
        var next = DeskPoint(x: pixel.x + delta.x * peer.scale, y: pixel.y + delta.y * peer.scale)
        let frame = peer.deskFrame
        if !locked {
            var candidates: [(Side, Double)] = []
            if next.x < 0 { candidates.append((.left, -next.x / peer.scale)) }
            if next.x > w - 1 { candidates.append((.right, (next.x - (w - 1)) / peer.scale)) }
            if next.y < 0 { candidates.append((.top, -next.y / peer.scale)) }
            if next.y > h - 1 { candidates.append((.bottom, (next.y - (h - 1)) / peer.scale)) }
            for (side, push) in candidates.sorted(by: { $0.1 > $1.1 }) {
                let clamped = side.isVertical ? min(max(next.y, 0), h - 1) : min(max(next.x, 0), w - 1)
                let along = (side.isVertical ? frame.minY : frame.minX) + clamped / peer.scale
                if let crossing = cross(from: .peer(id), frame: frame, side: side, along: along, overshoot: push) {
                    return .cross(crossing)
                }
            }
        }
        next.x = min(max(next.x, 0), w - 1)
        next.y = min(max(next.y, 0), h - 1)
        return .stay(next)
    }

    /// The doorway out of `pane` on `side` at desk position `along`, honouring the corner guard.
    public func doorway(from pane: Pane, frame: DeskRect, side: Side, along: Double) -> Doorway? {
        let corners = frame.span(of: side)
        return doorways.first { d in
            guard d.from == pane, d.side == side else { return false }
            let guarded = d.span.guarded(layout.cornerGuard, near: corners) ?? Span(0, 0)
            return guarded.contains(along)
        }
    }

    private func cross(from pane: Pane, frame: DeskRect, side: Side, along: Double, overshoot: Double) -> Crossing? {
        guard let door = doorway(from: pane, frame: frame, side: side, along: along),
              let target = layout.deskFrame(of: door.to) else { return nil }
        // Step just inside the target, carrying the part of the move that went past the edge.
        let depth = max(1, min(overshoot, 32))
        var desk: DeskPoint
        switch side {
        case .right: desk = DeskPoint(x: target.minX + depth, y: along)
        case .left: desk = DeskPoint(x: target.maxX - depth, y: along)
        case .bottom: desk = DeskPoint(x: along, y: target.minY + depth)
        case .top: desk = DeskPoint(x: along, y: target.maxY - depth)
        }
        desk.x = min(max(desk.x, target.minX), target.maxX - 1)
        desk.y = min(max(desk.y, target.minY), target.maxY - 1)
        let local: DeskPoint
        switch door.to {
        case .mac:
            local = desk - layout.macOrigin
        case .peer(let id):
            let peer = layout.peer(id)!
            local = DeskPoint(x: min(max(((desk.x - target.minX) * peer.scale).rounded(.down), 0), Double(peer.pixelWidth - 1)),
                              y: min(max(((desk.y - target.minY) * peer.scale).rounded(.down), 0), Double(peer.pixelHeight - 1)))
        }
        return Crossing(from: pane, to: door.to, doorway: door, deskPoint: desk, localPoint: local)
    }

    private func distance(_ p: DeskPoint, _ r: DeskRect) -> Double {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX)
        let dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return dx * dx + dy * dy
    }
}
