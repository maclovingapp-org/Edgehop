import Foundation

/// Identifies a computer on the desk other than this Mac.
public struct PeerID: Hashable, Sendable, Codable, CustomStringConvertible {
    public var rawValue: String
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public static func make() -> PeerID { PeerID(UUID().uuidString) }
    public var description: String { rawValue }
}

/// One of the panes the pointer can be on: one of this Mac's displays, or another computer.
public enum Pane: Hashable, Sendable, Codable, CustomStringConvertible {
    case mac(displayID: UInt32)
    case peer(PeerID)

    public var isMac: Bool { if case .mac = self { true } else { false } }
    public var peerID: PeerID? { if case .peer(let id) = self { id } else { nil } }
    public var description: String {
        switch self {
        case .mac(let d): "mac#\(d)"
        case .peer(let p): "peer:\(p.rawValue.prefix(8))"
        }
    }
}

/// How keys map between this Mac and one other computer.
public struct KeyboardOptions: Hashable, Sendable, Codable {
    /// Command and Control on a PC keyboard sit the other way round.
    public enum CommandControl: String, Sendable, Codable, CaseIterable {
        /// Command acts as Ctrl and Control acts as the Windows key, so Mac shortcuts keep working.
        case swapped
        /// Command acts as the Windows key and Control acts as Ctrl, as the keys are labelled.
        case asLabelled
    }

    /// What the Option keys do on the other computer.
    public enum OptionKeys: String, Sendable, Codable, CaseIterable {
        /// Both Option keys act as Alt.
        case alt
        /// Left Option acts as Alt; right Option types the characters it types on the Mac (as AltGr).
        case rightTypesCharacters
        /// Both type the characters they type on the Mac; with a non-character key they act as Alt.
        case typesCharacters
    }

    public var commandControl: CommandControl
    public var optionKeys: OptionKeys
    /// Scroll the other way on this computer.
    public var reverseScrolling: Bool

    public init(commandControl: CommandControl = .swapped, optionKeys: OptionKeys = .rightTypesCharacters,
                reverseScrolling: Bool = false) {
        self.commandControl = commandControl
        self.optionKeys = optionKeys
        self.reverseScrolling = reverseScrolling
    }

    /// Missing keys take their defaults, so options saved by an earlier version still load.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        commandControl = try c.decodeIfPresent(CommandControl.self, forKey: .commandControl) ?? .swapped
        optionKeys = try c.decodeIfPresent(OptionKeys.self, forKey: .optionKeys) ?? .rightTypesCharacters
        reverseScrolling = try c.decodeIfPresent(Bool.self, forKey: .reverseScrolling) ?? false
    }
}

/// Another computer on the desk.
public struct PeerScreen: Hashable, Sendable, Codable, Identifiable {
    public var id: PeerID
    /// The screen name both sides use on the wire. It must match the name set in Deskflow.
    public var name: String
    /// Top-left corner on the desk plan.
    public var origin: DeskPoint
    /// The size the computer last reported, in its own pixels.
    public var pixelWidth: Int
    public var pixelHeight: Int
    /// Pixels per desk point: 1 at 100% display scaling, 1.5 at 150%, 2 at 200%.
    public var scale: Double
    public var keyboard: KeyboardOptions
    /// Whether the computer has ever reported its size. Until it has, the plan shows a guess.
    public var sizeIsKnown: Bool

    public init(id: PeerID = .make(), name: String, origin: DeskPoint, pixelWidth: Int = 1920, pixelHeight: Int = 1080,
                scale: Double = 1, keyboard: KeyboardOptions = KeyboardOptions(), sizeIsKnown: Bool = false) {
        self.id = id
        self.name = name
        self.origin = origin
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.scale = scale
        self.keyboard = keyboard
        self.sizeIsKnown = sizeIsKnown
    }

    public var deskFrame: DeskRect {
        DeskRect(x: origin.x, y: origin.y, width: Double(pixelWidth) / scale, height: Double(pixelHeight) / scale)
    }
}

/// One of this Mac's displays, in macOS global coordinates (points, y down, origin at the main display).
public struct MacDisplay: Hashable, Sendable, Codable {
    public var id: UInt32
    public var frame: DeskRect
    public var name: String
    public init(id: UInt32, frame: DeskRect, name: String = "") { self.id = id; self.frame = frame; self.name = name }
}

/// A shared stretch of edge where the pointer can cross from one pane to another.
public struct Doorway: Hashable, Sendable {
    public var from: Pane
    public var to: Pane
    /// The side of `from` the doorway is on.
    public var side: Side
    /// The x (left, right) or y (top, bottom) of the edge on the desk.
    public var coordinate: Double
    /// Where along the edge the doorway runs, on the desk.
    public var span: Span
}

/// The desk plan: where this Mac's displays and the other computers sit relative to each other.
public struct DeskLayout: Hashable, Sendable, Codable {
    public static let currentVersion = 1
    public var version: Int = DeskLayout.currentVersion
    /// Where the Mac's global origin (the top-left of its main display) sits on the desk.
    public var macOrigin: DeskPoint
    public var macDisplays: [MacDisplay]
    public var peers: [PeerScreen]
    /// Points kept clear at each screen corner so hot corners and corner menus still work.
    public var cornerGuard: Double

    /// Edges closer than this count as touching.
    public static let touchTolerance = 1.0
    /// Doorways shorter than this are ignored.
    public static let minimumDoorway = 8.0

    public init(macOrigin: DeskPoint = .zero, macDisplays: [MacDisplay] = [], peers: [PeerScreen] = [], cornerGuard: Double = 16) {
        self.macOrigin = macOrigin
        self.macDisplays = macDisplays
        self.peers = peers
        self.cornerGuard = cornerGuard
    }

    public func peer(_ id: PeerID) -> PeerScreen? { peers.first { $0.id == id } }
    public func peer(named name: String) -> PeerScreen? {
        peers.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }
    public mutating func updatePeer(_ id: PeerID, _ change: (inout PeerScreen) -> Void) {
        guard let i = peers.firstIndex(where: { $0.id == id }) else { return }
        change(&peers[i])
    }

    /// A display's frame on the desk.
    public func deskFrame(of display: MacDisplay) -> DeskRect {
        display.frame.offsetBy(dx: macOrigin.x, dy: macOrigin.y)
    }

    public func deskFrame(of pane: Pane) -> DeskRect? {
        switch pane {
        case .mac(let id): macDisplays.first { $0.id == id }.map(deskFrame(of:))
        case .peer(let id): peer(id)?.deskFrame
        }
    }

    /// The smallest rectangle around all of this Mac's displays, on the desk.
    public var macBounds: DeskRect? {
        let frames = macDisplays.map(deskFrame(of:))
        guard !frames.isEmpty else { return nil }
        let minX = frames.map(\.minX).min()!, minY = frames.map(\.minY).min()!
        let maxX = frames.map(\.maxX).max()!, maxY = frames.map(\.maxY).max()!
        return DeskRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    public var panes: [(Pane, DeskRect)] {
        macDisplays.map { (Pane.mac(displayID: $0.id), deskFrame(of: $0)) } + peers.map { (Pane.peer($0.id), $0.deskFrame) }
    }

    private static func machine(_ p: Pane) -> String {
        switch p {
        case .mac: "mac"
        case .peer(let id): id.rawValue
        }
    }

    /// Every doorway on the desk. Edges between two of this Mac's own displays are macOS's business and
    /// never doorways.
    public var doorways: [Doorway] {
        var out: [Doorway] = []
        let all = panes
        for (a, ra) in all {
            for side in Side.allCases {
                let edge = ra.coordinate(of: side)
                let along = ra.span(of: side)
                for (b, rb) in all where Self.machine(a) != Self.machine(b) {
                    guard abs(rb.coordinate(of: side.opposite) - edge) <= Self.touchTolerance,
                          let shared = along.intersection(rb.span(of: side.opposite)),
                          shared.length >= Self.minimumDoorway else { continue }
                    // A doorway on a Mac display only where the Mac's own displays don't continue.
                    var spans = [shared]
                    if a.isMac {
                        for (c, rc) in all where c.isMac && c != a {
                            guard abs(rc.coordinate(of: side.opposite) - edge) <= Self.touchTolerance else { continue }
                            spans = spans.flatMap { $0.subtracting(rc.span(of: side.opposite)) }
                        }
                    }
                    for s in spans where s.length >= Self.minimumDoorway {
                        out.append(Doorway(from: a, to: b, side: side, coordinate: edge, span: s))
                    }
                }
            }
        }
        return out
    }

    /// Pairs of panes that overlap on the plan. The editor keeps this empty.
    public var overlaps: [(Pane, Pane)] {
        let all = panes
        var out: [(Pane, Pane)] = []
        for i in all.indices {
            for j in all.indices where j > i && Self.machine(all[i].0) != Self.machine(all[j].0) {
                if all[i].1.overlapArea(all[j].1) > 1 { out.append((all[i].0, all[j].0)) }
            }
        }
        return out
    }

    /// Peers with no doorway at all: the pointer can never reach them.
    public var unreachablePeers: [PeerID] {
        let reachable = Set(doorways.compactMap { $0.to.peerID })
        return peers.map(\.id).filter { !reachable.contains($0) }
    }

    /// A free spot for a new computer: to the right of everything, top-aligned with the Mac.
    public func suggestedOrigin(for size: DeskSize) -> DeskPoint {
        let rights = panes.map(\.1.maxX)
        let top = macBounds?.minY ?? 0
        return DeskPoint(x: (rights.max() ?? 0), y: top)
    }
}

extension Span {
    /// This span with `other` cut out of it.
    public func subtracting(_ other: Span) -> [Span] {
        guard let cut = intersection(other) else { return [self] }
        var out: [Span] = []
        if cut.start > start { out.append(Span(start, cut.start)) }
        if cut.end < end { out.append(Span(cut.end, end)) }
        return out
    }
}
