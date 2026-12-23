import EdgehopCore
import EdgehopNet
import Foundation

/// Sample data for screenshots and tests (Debug builds, `-EdgehopFixtures`). It lives in its own folder,
/// never touches the person's settings, and never connects or captures input.
@MainActor
enum Fixtures {
    static var permissionsGranted = true
    static var scenario = "connected"

    static func apply(to model: AppModel) {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-EdgehopScenario"), i + 1 < args.count { scenario = args[i + 1] }
        permissionsGranted = scenario != "permissions"

        let mac = MacDisplay(id: 1, frame: DeskRect(x: 0, y: 0, width: 1512, height: 982), name: "Built-in Retina Display")
        let studio = PeerScreen(id: PeerID("studio"), name: "Studio-PC", origin: DeskPoint(x: 1512, y: -170),
                                pixelWidth: 2560, pixelHeight: 1440, scale: 1.25, sizeIsKnown: true)
        let linux = PeerScreen(id: PeerID("linux"), name: "Linux-Box", origin: DeskPoint(x: 1512 + 2048, y: 120),
                               pixelWidth: 1920, pixelHeight: 1080, scale: 1.5, sizeIsKnown: true)
        var layout = DeskLayout(macOrigin: .zero, macDisplays: [mac], peers: [], cornerGuard: 16)
        model.settings.screenName = "Studio-Mac"
        model.settings.serverAddress = "192.168.1.20"

        switch scenario {
        case "empty":
            model.settings.role = .main
        case "permissions":
            model.settings.role = .main
            layout.peers = [studio]
            model.engineProblem = "Edgehop needs Accessibility before this Mac can be the main computer."
        case "approval":
            model.settings.role = .main
            layout.peers = [studio]
            model.approvals = [Approval(kind: .computer, name: "Studio-PC", address: "192.168.1.20",
                                        fingerprint: Fingerprint(hex: "3A:91:C4:0E:5B:7F:22:D8:61:AF:09:E3:4C:B7:15:6D:88:F2:30:9A:C1:5E:7B:04:DD:63:2F:A8:91:46:EB:0C")!)]
        case "secondary":
            model.settings.role = .secondary
            model.serverState = PeerState(phase: .connected, address: "192.168.1.20")
            model.controlledByServer = true
        case "error":
            model.settings.role = .main
            layout.peers = [studio]
            model.engineProblem = "Another app is already using port 24800. Quit Deskflow or Synergy on this Mac, or change the port."
        default:
            model.settings.role = .main
            layout.peers = [studio, linux]
            model.setPeerState("Studio-PC", PeerState(phase: .connected, address: "192.168.1.20",
                                                     fingerprint: Fingerprint(hex: String(repeating: "3a91c40e", count: 8))))
            model.setPeerState("Linux-Box", PeerState(phase: .waiting, address: nil))
            model.pointerOn = studio.id
            model.listeningPort = 24800
            model.selection = studio.id
        }
        model.setLayoutForFixture(layout)
        model.identityFingerprint = Fingerprint(hex: "18F823C75E3E8EE305356CC6841A2C983D4702406C1A2A7C3E5CE7A61082C630")
    }
}
