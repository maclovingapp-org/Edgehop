import EdgehopCore
import SwiftUI

/// What to install and set on the other computer, with this Mac's real address, name and fingerprint filled in.
struct SetupGuideView: View {
    @Bindable var model: AppModel
    @State private var system: OtherSystem = .windows

    enum OtherSystem: String, CaseIterable { case windows = "Windows", linux = "Linux" }

    private var addresses: [String] {
        model.isFixture ? ["192.168.1.14"] : LocalAddresses.ipv4().map(\.address)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Set up the other computer").font(TextRole.title).foregroundStyle(Palette.chalk)
                        .accessibilityAddTraits(.isHeader)
                    Text("Edgehop talks to Deskflow, a free app for Windows and Linux. Install it on the other computer and set it up as below.")
                        .font(TextRole.body).foregroundStyle(Palette.chalk2).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: Space.m) {
                    ChalkSegmented(options: Role.allCases.filter { $0 != .off }.map { ($0, $0 == .main ? "This Mac controls it" : "It controls this Mac") },
                                   selection: Binding(get: { model.settings.role == .secondary ? .secondary : .main }, set: { model.setRole($0) }),
                                   label: "Which computer has the keyboard and mouse")
                    ChalkSegmented(options: OtherSystem.allCases.map { ($0, $0.rawValue) }, selection: $system, label: "The other computer’s system")
                        .frame(width: 200)
                }
                if model.settings.role == .secondary { secondarySteps } else { mainSteps }
            }
            .padding(Space.xl)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.window)
    }

    private var install: Step<EmptyView> {
        Step(n: 1, title: "Install Deskflow", body: system == .windows
             ? "Download Deskflow from deskflow.org, or run “winget install deskflow” in Terminal. Open it."
             : "Install it from your distribution (“sudo apt install deskflow” on Ubuntu and Debian) or from Flathub. Open it.")
    }

    private var mainSteps: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            install
            Step(n: 2, title: "Make it a client", body: "Choose to use another computer’s keyboard and mouse (client). In the server address, enter this Mac’s address:") {
                AddressList(addresses: addresses, port: model.settings.port)
            }
            Step(n: 3, title: "Give it a name", body: "In Deskflow’s settings, set the computer name. Use the same name for it on Edgehop’s desk plan. Names on the plan now:") {
                if model.layout.peers.isEmpty {
                    Text("None yet. Edgehop adds the computer when it first connects.").font(TextRole.caption).foregroundStyle(Palette.chalk3)
                } else {
                    ForEach(model.layout.peers) { p in CopyRow(text: p.name) }
                }
            }
            Step(n: 4, title: "Keep encryption on", body: "Leave TLS encryption on in Deskflow’s security settings. When it first connects, Deskflow shows this Mac’s fingerprint. Accept it only if it matches:") {
                if let fp = model.identityFingerprint { FingerprintBlock(fingerprint: fp) }
                else { Text("Choose Main below the plan to make this Mac’s certificate.").font(TextRole.caption).foregroundStyle(Palette.chalk3) }
            }
            Step(n: 5, title: "Approve it here", body: "Edgehop asks before the computer can connect, and shows its fingerprint. Compare it with Deskflow’s, then approve. After that, push the pointer off the edge where the yellow line is.")
        }
    }

    private var secondarySteps: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            install
            Step(n: 2, title: "Make it the server", body: "Choose to use this computer’s keyboard and mouse (server), then open the server configuration.")
            Step(n: 3, title: "Add this Mac to its layout", body: "Drag a new computer next to it on Deskflow’s grid, where this Mac sits on your desk, and name it exactly:") {
                CopyRow(text: model.settings.screenName)
            }
            Step(n: 4, title: "Enter its address here", body: "Type the other computer’s address in “Controlled by” on Edgehop’s desk plan (select This Mac). Edgehop connects on port \(model.settings.port).")
            Step(n: 5, title: "Approve both ways", body: "Keep TLS on. Edgehop shows the server’s fingerprint to approve; Deskflow asks to trust this Mac. This Mac’s fingerprint:") {
                if let fp = model.identityFingerprint { FingerprintBlock(fingerprint: fp) }
                else { Text("Choose Secondary below the plan to make this Mac’s certificate.").font(TextRole.caption).foregroundStyle(Palette.chalk3) }
            }
        }
    }
}

private struct Step<Extra: View>: View {
    let n: Int
    let title: String
    let text: String
    @ViewBuilder var extra: Extra

    init(n: Int, title: String, body: String, @ViewBuilder extra: () -> Extra = { EmptyView() }) {
        self.n = n; self.title = title; self.text = body; self.extra = extra()
    }

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            Text("\(n)")
                .font(TextRole.bodyStrong)
                .foregroundStyle(Palette.yellow)
                .frame(width: 26, height: 26)
                .overlay(Circle().strokeBorder(Palette.yellow, lineWidth: Stroke.control))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.s) {
                Text(title).font(TextRole.heading).foregroundStyle(Palette.chalk)
                Text(text).font(TextRole.body).foregroundStyle(Palette.chalk2).fixedSize(horizontal: false, vertical: true)
                extra
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Step \(n): \(title)")
    }
}

private struct AddressList: View {
    let addresses: [String]
    let port: UInt16
    var body: some View {
        if addresses.isEmpty {
            Text("This Mac isn’t on a network. Connect it to the same network as the other computer.")
                .font(TextRole.caption).foregroundStyle(Palette.bad)
        } else {
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(addresses, id: \.self) { CopyRow(text: $0) }
                if port != 24800 { Text("Port \(port)").font(TextRole.caption).foregroundStyle(Palette.chalk3) }
            }
        }
    }
}

private struct CopyRow: View {
    let text: String
    var body: some View {
        HStack(spacing: Space.s) {
            Text(text).font(TextRole.number).foregroundStyle(Palette.chalk).textSelection(.enabled)
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            } label: { GlyphView(glyph: .copy, size: 13) }
                .buttonStyle(.chalkQuiet)
                .accessibilityLabel("Copy \(text)")
        }
        .padding(.horizontal, Space.s)
        .frame(height: Space.control)
        .background(RoundedRectangle(cornerRadius: Radius.control).fill(Palette.raised))
    }
}
