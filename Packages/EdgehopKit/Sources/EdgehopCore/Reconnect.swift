import Foundation

/// How long to wait before trying a lost connection again: quickly at first, then backing off to a calm
/// retry every 15 seconds so a computer that is off costs nothing. A wake from sleep or a network change
/// resets it so the next try is immediate.
public struct ReconnectPolicy: Sendable, Equatable {
    public static let first: Duration = .milliseconds(500)
    public static let ceiling: Duration = .seconds(15)
    private var attempts = 0

    public init() {}

    public mutating func nextDelay() -> Duration {
        defer { attempts += 1 }
        let factor = 1 << min(attempts, 5)
        return min(Self.first * factor, Self.ceiling)
    }

    public mutating func succeeded() { attempts = 0 }
    /// The other computer answered but won't have this Mac (wrong name, wrong version): trying again quickly
    /// can't help, so go straight to the slowest pace.
    public mutating func refused() { attempts = max(attempts, 5) }
    public var attemptCount: Int { attempts }
}
