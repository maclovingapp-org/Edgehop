import EdgehopCore
import Foundation

/// What this Mac does.
enum Role: String, Codable, CaseIterable, Sendable {
    /// Edgehop is idle: no listening, no capturing.
    case off
    /// This Mac's keyboard and mouse control the others (it is the Deskflow "server").
    case main
    /// Another computer's keyboard and mouse control this Mac (it is a Deskflow "client").
    case secondary

    var label: String {
        switch self {
        case .off: "Off"
        case .main: "Main"
        case .secondary: "Secondary"
        }
    }

    var explanation: String {
        switch self {
        case .off: "Edgehop isn't sharing anything."
        case .main: "This Mac's keyboard and mouse control the other computers."
        case .secondary: "Another computer's keyboard and mouse control this Mac."
        }
    }
}

/// Edgehop's settings, saved as a versioned file.
struct AppSettings: Codable, Equatable, Sendable {
    static let currentVersion = 1
    var version = AppSettings.currentVersion

    var role: Role = .off
    /// The name this Mac uses on the wire. It must match the name set for it in Deskflow.
    var screenName: String = AppSettings.defaultScreenName()
    /// The port to listen on (main) or connect to (secondary). Deskflow's default.
    var port: UInt16 = 24800
    /// Main role only: share the clipboard's text.
    var shareClipboard = true
    /// Points kept clear at screen corners so hot corners still work.
    var cornerGuard: Double = 16
    /// Media keys (volume, play) go to the computer the pointer is on.
    var mediaKeysFollowPointer = true
    /// Allow connections without encryption. Off by default; turning it on shows a warning.
    var allowUnencrypted = false

    /// Secondary role: the address of the computer that controls this Mac.
    var serverAddress: String = ""
    /// Secondary role: how keys from that computer map onto this Mac.
    var serverKeyboard = KeyboardOptions()
    /// Secondary role: the server's screen name, once known (for showing it).
    var serverName: String?

    /// Whether onboarding has been shown (MaclovingOnboarding keeps its own flag; this one survives fixture mode).
    var lastSeenVersion: String?

    init() {}

    /// Missing keys take their defaults, so a file from an earlier version still loads.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? d.version
        role = try c.decodeIfPresent(Role.self, forKey: .role) ?? d.role
        screenName = try c.decodeIfPresent(String.self, forKey: .screenName) ?? d.screenName
        port = try c.decodeIfPresent(UInt16.self, forKey: .port) ?? d.port
        shareClipboard = try c.decodeIfPresent(Bool.self, forKey: .shareClipboard) ?? d.shareClipboard
        cornerGuard = try c.decodeIfPresent(Double.self, forKey: .cornerGuard) ?? d.cornerGuard
        mediaKeysFollowPointer = try c.decodeIfPresent(Bool.self, forKey: .mediaKeysFollowPointer) ?? d.mediaKeysFollowPointer
        allowUnencrypted = try c.decodeIfPresent(Bool.self, forKey: .allowUnencrypted) ?? d.allowUnencrypted
        serverAddress = try c.decodeIfPresent(String.self, forKey: .serverAddress) ?? d.serverAddress
        serverKeyboard = try c.decodeIfPresent(KeyboardOptions.self, forKey: .serverKeyboard) ?? d.serverKeyboard
        serverName = try c.decodeIfPresent(String.self, forKey: .serverName)
        lastSeenVersion = try c.decodeIfPresent(String.self, forKey: .lastSeenVersion)
    }

    /// A name Deskflow accepts: letters, digits and dashes, from the Mac's computer name.
    static func defaultScreenName() -> String {
        let raw = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
        return sanitize(raw).isEmpty ? "Mac" : sanitize(raw)
    }

    /// `whileTyping` keeps a trailing dash so a space typed between words survives until the next letter.
    static func sanitize(_ s: String, whileTyping: Bool = false) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: .current)
        var out = ""
        var lastDash = false
        for c in folded {
            if c.isASCII && (c.isLetter || c.isNumber) { out.append(c); lastDash = false }
            else if c == "-" || c.isWhitespace || c.isPunctuation || c.isSymbol, !lastDash, !out.isEmpty { out.append("-"); lastDash = true }
        }
        if !whileTyping { while out.hasSuffix("-") { out.removeLast() } }
        return String(out.prefix(63))
    }
}
