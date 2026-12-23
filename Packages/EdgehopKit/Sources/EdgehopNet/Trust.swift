import Foundation

/// The other computers this Mac has approved, by certificate fingerprint. Kept by name, the name each
/// computer uses on the wire, so a computer that moves to another address is still recognised.
public struct TrustStore: Codable, Sendable, Equatable {
    public static let currentVersion = 1
    public var version = TrustStore.currentVersion
    public private(set) var approved: [String: Fingerprint] = [:]
    /// Fingerprints the person approved before the computer said its name (the TLS handshake comes first).
    /// The first name that arrives with one of these is bound to it.
    public private(set) var allowed: Set<Fingerprint> = []

    public init() {}

    public enum Decision: Equatable, Sendable {
        case trusted
        /// Never seen: ask the person.
        case unknown
        /// Seen before with a different certificate: refuse, and say so.
        case changed(expected: Fingerprint)
    }

    private static func key(_ name: String) -> String { name.lowercased() }

    public func decide(name: String, fingerprint: Fingerprint) -> Decision {
        guard let known = approved[Self.key(name)] else { return .unknown }
        return known == fingerprint ? .trusted : .changed(expected: known)
    }

    /// True if this fingerprint is approved for any computer (used during the TLS handshake, before the
    /// other computer has said its name).
    public func isApproved(_ fingerprint: Fingerprint) -> Bool {
        allowed.contains(fingerprint) || approved.values.contains(fingerprint)
    }

    /// Approves a fingerprint before its computer's name is known.
    public mutating func allow(_ fingerprint: Fingerprint) { allowed.insert(fingerprint) }

    /// Checks a computer that has said its name, binding the name to an allowed fingerprint the first time.
    public mutating func admit(name: String, fingerprint: Fingerprint) -> Decision {
        switch decide(name: name, fingerprint: fingerprint) {
        case .trusted: return .trusted
        case .changed(let expected): return .changed(expected: expected)
        case .unknown:
            if allowed.contains(fingerprint) || approved.values.contains(fingerprint) {
                allowed.remove(fingerprint)
                approved[Self.key(name)] = fingerprint
                return .trusted
            }
            return .unknown
        }
    }

    /// Every approved computer, by name.
    public var entries: [(name: String, fingerprint: Fingerprint)] {
        approved.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    public func fingerprint(for name: String) -> Fingerprint? { approved[Self.key(name)] }

    public mutating func approve(name: String, fingerprint: Fingerprint) { approved[Self.key(name)] = fingerprint }
    public mutating func forget(name: String) { approved.removeValue(forKey: Self.key(name)) }
    public mutating func forgetAll() { approved.removeAll(); allowed.removeAll() }
}
