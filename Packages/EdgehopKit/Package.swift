// swift-tools-version: 6.2
import PackageDescription

// Edgehop's engine, with no interface code:
// - EdgehopProtocol: the Synergy 1 / Barrier / Deskflow wire protocol (framing, messages, key IDs, clipboard).
// - EdgehopCore: the desk layout, edge crossing, keyboard mapping, sessions, reconnection, certificates.
// - EdgehopNet: TCP and TLS with fingerprint pinning (Network.framework).
// - edgehop-probe: a command-line peer used to test the protocol against a real Deskflow headlessly.
let package = Package(
    name: "EdgehopKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "EdgehopProtocol", targets: ["EdgehopProtocol"]),
        .library(name: "EdgehopCore", targets: ["EdgehopCore"]),
        .library(name: "EdgehopNet", targets: ["EdgehopNet"]),
        .executable(name: "edgehop-probe", targets: ["edgehop-probe"]),
    ],
    targets: [
        .target(name: "EdgehopProtocol"),
        .target(name: "EdgehopCore", dependencies: ["EdgehopProtocol"]),
        .target(name: "EdgehopNet", dependencies: ["EdgehopCore", "EdgehopProtocol"]),
        .executableTarget(name: "edgehop-probe", dependencies: ["EdgehopNet", "EdgehopCore", "EdgehopProtocol"]),
        .testTarget(name: "EdgehopProtocolTests", dependencies: ["EdgehopProtocol"], resources: [.copy("Fixtures")]),
        .testTarget(name: "EdgehopCoreTests", dependencies: ["EdgehopCore"]),
        .testTarget(name: "EdgehopNetTests", dependencies: ["EdgehopNet", "EdgehopCore"]),
    ],
    swiftLanguageModes: [.v6]
)
