import AppKit
import EdgehopCore
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel
    @State private var portText = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                section("General", glyph: .gear) {
                    Toggle("Open Edgehop at login", isOn: Binding(get: { model.launchAtLogin }, set: { model.launchAtLogin = $0 }))
                        .toggleStyle(.chalk)
                    Toggle("Share clipboard text", isOn: $model.settings.shareClipboard).toggleStyle(.chalk)
                    Toggle("Media keys control the computer the pointer is on", isOn: $model.settings.mediaKeysFollowPointer).toggleStyle(.chalk)
                    Button("Show Welcome Again") { Onboarding.show(model: model) }.buttonStyle(.chalk)
                }
                section("Pointer", glyph: .pointer) {
                    FieldRow(label: "Corner guard", hint: "The pointer doesn’t cross this close to a screen corner, so hot corners and corner menus keep working.") {
                        ChalkSegmented(options: [(0.0, "Off"), (8.0, "Small"), (16.0, "Medium"), (32.0, "Large")],
                                       selection: $model.settings.cornerGuard, label: "Corner guard")
                    }
                    HStack {
                        Text("Lock pointer to its screen").font(TextRole.body).foregroundStyle(Palette.chalk)
                        Spacer()
                        KeyCaps(keys: ["⌃", "⌥", "⌘", "L"])
                    }
                    HStack {
                        Text("Bring pointer back to this Mac").font(TextRole.body).foregroundStyle(Palette.chalk)
                        Spacer()
                        KeyCaps(keys: ["⌃", "⌥", "⌘", "M"])
                    }
                }
                section("Connection", glyph: .link) {
                    FieldRow(label: "Port", hint: "Deskflow uses 24800 unless you changed it there too.") {
                        ChalkField(label: "Port", text: $portText, prompt: "24800", monospaced: true)
                            .frame(width: 120)
                            .onSubmit(applyPort)
                            .onAppear { portText = String(model.settings.port) }
                    }
                    Toggle("Require encryption", isOn: Binding(get: { !model.settings.allowUnencrypted }, set: { on in
                        if on { model.settings.allowUnencrypted = false } else { confirmUnencrypted() }
                    }))
                    .toggleStyle(.chalk)
                    if model.settings.allowUnencrypted {
                        HStack(alignment: .top, spacing: Space.s) {
                            GlyphView(glyph: .shieldOff, size: 15, color: Palette.bad)
                            Text("Encryption is off. Anyone on this network can read what you type on the other computer. Turn TLS off in Deskflow too, or nothing connects.")
                                .font(TextRole.caption).foregroundStyle(Palette.bad).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                section("Approved computers", glyph: .shield) {
                    if model.trustEntries.isEmpty {
                        Text("None yet. Edgehop asks before a computer connects for the first time.")
                            .font(TextRole.caption).foregroundStyle(Palette.chalk3)
                    }
                    ForEach(model.trustEntries, id: \.name) { e in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(e.name.replacingOccurrences(of: "server:", with: "Server ")).font(TextRole.bodyStrong).foregroundStyle(Palette.chalk)
                                Text(e.fingerprint.colonHex.prefix(23) + "…").font(TextRole.number).foregroundStyle(Palette.chalk3)
                            }
                            Spacer()
                            Button("Forget") { model.forget(name: e.name) }.buttonStyle(.chalk)
                        }
                    }
                    Button("Reset This Mac’s Certificate…", action: confirmReset).buttonStyle(.chalkDestructive)
                }
                section("Permissions", glyph: .key) {
                    ForEach(Permission.allCases, id: \.self) { p in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.title).font(TextRole.bodyStrong).foregroundStyle(Palette.chalk)
                                Text(p.reason).font(TextRole.caption).foregroundStyle(Palette.chalk3).fixedSize(horizontal: false, vertical: true)
                                StatusBadge(tone: model.permissions[p] == true ? .good : .waiting,
                                            text: model.permissions[p] == true ? "Allowed" : "Not allowed yet")
                            }
                            Spacer()
                            if model.permissions[p] != true {
                                Button("Open Settings…") { p.request() }.buttonStyle(.chalk)
                            }
                        }
                    }
                }
            }
            .padding(Space.xl)
        }
        .frame(minWidth: 520, idealWidth: 560, minHeight: 480, idealHeight: 640)
        .background(Palette.window)
        .task {
            while !Task.isCancelled {
                model.refreshPermissions()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func section<C: View>(_ title: String, glyph: Glyph, @ViewBuilder _ content: () -> C) -> some View {
        ChalkSection(title: title, glyph: glyph) { content() }
            .padding(Space.l)
            .background(RoundedRectangle(cornerRadius: Radius.panel).fill(Palette.panel))
    }

    private func applyPort() {
        if let p = UInt16(portText), p >= 1024 { model.settings.port = p } else { portText = String(model.settings.port) }
    }

    private func confirmUnencrypted() {
        let alert = NSAlert()
        alert.messageText = "Turn off encryption?"
        alert.informativeText = "Without encryption, anyone on this network can read your keystrokes and clipboard as they travel to the other computer. Only do this on a network you trust, and only if Deskflow there has TLS turned off."
        alert.alertStyle = .critical
        alert.addButton(withTitle: "Keep Encryption")
        alert.addButton(withTitle: "Turn Off")
        if alert.runModal() == .alertSecondButtonReturn { model.settings.allowUnencrypted = true }
    }

    private func confirmReset() {
        let alert = NSAlert()
        alert.messageText = "Reset this Mac’s certificate?"
        alert.informativeText = "Edgehop makes a new certificate. Every other computer will see a new fingerprint and must approve this Mac again."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Reset")
        if alert.runModal() == .alertSecondButtonReturn { model.resetIdentity() }
    }
}
