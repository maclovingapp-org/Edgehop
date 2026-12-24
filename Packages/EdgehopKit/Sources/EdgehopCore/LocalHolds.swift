import Foundation

/// Keys that were already down on this Mac when the pointer left for another computer. This Mac saw them go
/// down, so it has to see them come up too: otherwise the key stays stuck here.
public struct LocalHolds: Sendable, Equatable {
    private var keys: Set<UInt16> = []

    public init() {}

    /// A key or modifier changed while the pointer is on this Mac.
    public mutating func changedHere(_ keyCode: UInt16, down: Bool) {
        if down { keys.insert(keyCode) } else { keys.remove(keyCode) }
    }

    /// A key or modifier changed while the pointer is away. True if this Mac must see the event as well: the
    /// release of a key that went down here.
    public mutating func changedAway(_ keyCode: UInt16, down: Bool) -> Bool {
        !down && keys.remove(keyCode) != nil
    }
}
