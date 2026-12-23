import EdgehopCore
import MaclovingKit
import EdgehopNet
import SwiftUI

/// The layout window: the desk plan, the inspector for the chosen screen, and the bar with the role.
struct DeskWindowView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ZStack(alignment: .top) {
                    DeskCanvas(model: model)
                    Banners(model: model).padding(Space.m)
                }
                Rectangle().fill(Palette.hairline).frame(width: 1)
                Inspector(model: model)
                    .frame(width: Space.inspector)
                    .background(Palette.panel)
            }
            Rectangle().fill(Palette.hairline).frame(height: 1)
            BottomBar(model: model)
        }
        .background(Palette.window)
        .frame(minWidth: 820, minHeight: 520)
    }
}

// MARK: - Bottom bar

struct BottomBar: View {
    @Bindable var model: AppModel

    var body: some View {
        HStack(spacing: Space.m) {
            ChalkSegmented(options: Role.allCases.map { ($0, $0.label) },
                           selection: Binding(get: { model.settings.role }, set: { model.setRole($0) }),
                           label: "This Mac’s role")
                .frame(width: 270)
            ViewThatFits(in: .horizontal) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.statusLine).font(TextRole.bodyStrong).foregroundStyle(Palette.chalk).lineLimit(1)
                    Text(model.settings.role.explanation).font(TextRole.caption).foregroundStyle(Palette.chalk3).lineLimit(1)
                }
                .fixedSize()
                Text(model.statusLine).font(TextRole.bodyStrong).foregroundStyle(Palette.chalk).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { model.toggleLock() } label: {
                HStack(spacing: Space.xs) {
                    GlyphView(glyph: model.locked ? .lock : .unlock, size: 13)
                    Text(model.locked ? "Locked" : "Lock")
                }
            }
            .buttonStyle(.chalk)
            .disabled(model.settings.role != .main)
            .help("Keep the pointer on the screen it’s on (⌃⌥⌘L)")
            .accessibilityLabel(model.locked ? "Pointer locked to this screen" : "Lock pointer to this screen")
            Button { WindowRouter.openGuide() } label: {
                HStack(spacing: Space.xs) { GlyphView(glyph: .guide, size: 13); Text("Setup Guide") }
            }
            .buttonStyle(.chalk)
            Button { model.addComputer() } label: {
                HStack(spacing: Space.xs) { GlyphView(glyph: .plus, size: 12); Text("Add Computer") }
            }
            .buttonStyle(.chalkPrimary)
            .disabled(model.settings.role == .secondary)
            .help(model.settings.role == .secondary ? "As the secondary computer, the other computer’s Deskflow decides the layout." : "Add a computer to the desk")
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .background(Palette.panel)
    }
}

// MARK: - Banners

/// Things that need the person's attention, over the plan: approvals first, then problems.
struct Banners: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: Space.s) {
            ForEach(model.approvals) { a in ApprovalCard(model: model, approval: a) }
            let missing = Permission.needed(for: model.settings.role).filter { model.permissions[$0] != true }
            if !missing.isEmpty {
                PermissionBanner(model: model, missing: missing)
            } else if let problem = model.engineProblem {
                Banner(glyph: .warning, tone: Palette.bad, title: "Edgehop can’t run as \(model.settings.role.label.lowercased()) computer", message: problem) {
                    Button("Settings…") { WindowRouter.openSettings() }.buttonStyle(.chalk)
                }
            }
            if let at = model.secureInputNoticeAt, Date().timeIntervalSince(at) < 20 {
                Banner(glyph: .shield, tone: Palette.warning, title: "Secure input is on",
                       message: "A password field on this Mac has secure input on, so the pointer stays here. Click away from the field to share again.") {
                    Button("OK") { model.secureInputNoticeAt = nil }.buttonStyle(.chalk)
                }
            }
            ForEach(model.storageProblems.indices, id: \.self) { i in
                Banner(glyph: .warning, tone: Palette.warning, title: "A saved file couldn’t be read", message: describe(model.storageProblems[i])) {
                    Button("OK") { model.storageProblems.remove(at: i) }.buttonStyle(.chalk)
                }
            }
        }
        .frame(maxWidth: 560)
    }

    private func describe(_ p: Storage.LoadProblem) -> String {
        switch p {
        case let .damaged(file, movedTo): "\(file) was damaged. Edgehop set it aside as \(movedTo) and started fresh."
        case .newerVersion(let file): "\(file) was saved by a newer Edgehop. This version won’t change it."
        }
    }
}

struct Banner<Actions: View>: View {
    let glyph: Glyph
    let tone: Color
    let title: String
    let message: String
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            GlyphView(glyph: glyph, size: 18, color: tone)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title).font(TextRole.bodyStrong).foregroundStyle(Palette.chalk)
                Text(message).font(TextRole.caption).foregroundStyle(Palette.chalk2).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            actions
        }
        .padding(Space.m)
        .background(RoundedRectangle(cornerRadius: Radius.panel).fill(Palette.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(tone.opacity(0.7), lineWidth: Stroke.control))
        .accessibilityElement(children: .contain)
    }
}

struct PermissionBanner: View {
    @Bindable var model: AppModel
    let missing: [Permission]

    var body: some View {
        Banner(glyph: .key, tone: Palette.warning, title: "Allow Edgehop in System Settings",
               message: missing.map(\.reason).joined(separator: " ")) {
            VStack(alignment: .trailing, spacing: Space.xs) {
                ForEach(missing, id: \.self) { p in
                    Button("Open \(p.title)…") { p.request() }.buttonStyle(.chalk)
                }
            }
        }
        .task {
            // Live status while the banner is up: the permission lists don't notify reliably.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                model.refreshPermissions()
            }
        }
    }
}

/// A computer asking to connect: its name, address and fingerprint, to compare with what Deskflow shows.
struct ApprovalCard: View {
    @Bindable var model: AppModel
    let approval: Approval

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.s) {
                GlyphView(glyph: .shield, size: 18, color: Palette.yellow)
                Text(approval.kind == .computer ? "\(approval.name) wants to connect" : "Approve \(approval.address)?")
                    .font(TextRole.heading).foregroundStyle(Palette.chalk)
            }
            Text(approval.kind == .computer
                 ? "Check that this fingerprint matches the one Deskflow shows on \(approval.name) (Edit › Settings › Security, or the dialog it shows when it connects). Approve only if they match."
                 : "Check that this fingerprint matches the server fingerprint Deskflow shows on that computer. Approve only if they match.")
                .font(TextRole.caption).foregroundStyle(Palette.chalk2).fixedSize(horizontal: false, vertical: true)
            FingerprintBlock(fingerprint: approval.fingerprint)
            HStack {
                Text(approval.address).font(TextRole.number).foregroundStyle(Palette.chalk3)
                Spacer()
                Button("Not Now") { model.decline(approval) }.buttonStyle(.chalk).keyboardShortcut(.cancelAction)
                Button("Approve") { model.approve(approval) }.buttonStyle(.chalkPrimary).keyboardShortcut(.defaultAction)
            }
        }
        .padding(Space.l)
        .background(RoundedRectangle(cornerRadius: Radius.panel).fill(Palette.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(Palette.yellow, lineWidth: Stroke.control))
        .accessibilityElement(children: .contain)
    }
}

/// A fingerprint in eight groups of four pairs, as Deskflow shows it, with a copy button.
struct FingerprintBlock: View {
    let fingerprint: Fingerprint
    /// Groups per row: 4 where there is room, 2 in the narrow inspector.
    var columns = 4

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            let lines = fingerprint.groupedLines
            Grid(alignment: .leading, horizontalSpacing: Space.m, verticalSpacing: Space.xxs) {
                ForEach(0..<(8 / columns), id: \.self) { row in
                    GridRow { ForEach(0..<columns, id: \.self) { Text(lines[row * columns + $0]) } }
                }
            }
            .font(TextRole.fingerprint)
            .foregroundStyle(Palette.chalk)
            .textSelection(.enabled)
            Spacer(minLength: 0)
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(fingerprint.colonHex, forType: .string)
            } label: { GlyphView(glyph: .copy, size: 14) }
                .buttonStyle(.chalkQuiet)
                .help("Copy fingerprint")
                .accessibilityLabel("Copy fingerprint")
        }
        .padding(Space.s)
        .background(RoundedRectangle(cornerRadius: Radius.control).fill(Palette.raised))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Fingerprint \(fingerprint.colonHex.replacingOccurrences(of: ":", with: " "))")
    }
}

// MARK: - Inspector

struct Inspector: View {
    @Bindable var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                if let id = model.selection, let peer = model.layout.peer(id) {
                    PeerInspector(model: model, peer: peer)
                } else {
                    MacInspector(model: model)
                }
            }
            .padding(Space.l)
        }
    }
}

struct MacInspector: View {
    @Bindable var model: AppModel

    var body: some View {
        ChalkSection(title: "This Mac", glyph: .laptop) {
            FieldRow(label: "Name in Deskflow", hint: "The other computer’s Deskflow must use exactly this name for this Mac.") {
                ChalkField(label: "Name in Deskflow", text: Binding(get: { model.settings.screenName },
                                                                    set: { model.settings.screenName = AppSettings.sanitize($0, whileTyping: true) }))
            }
            FieldRow(label: "Addresses") {
                let addresses = model.isFixture ? [("en0", "192.168.1.14")] : LocalAddresses.ipv4()
                if addresses.isEmpty {
                    Text("Not on a network").font(TextRole.body).foregroundStyle(Palette.chalk3)
                } else {
                    ForEach(addresses, id: \.1) { a in
                        Text(a.1).font(TextRole.number).foregroundStyle(Palette.chalk).textSelection(.enabled)
                    }
                }
            }
            if model.settings.role == .secondary {
                FieldRow(label: "Controlled by", hint: "The address of the computer running Deskflow as the server.") {
                    ChalkField(label: "Server address", text: $model.settings.serverAddress, prompt: "192.168.1.20", monospaced: true)
                }
                StatusBadge(tone: model.serverState.phase == .connected ? .good : .waiting, text: model.statusLine)
                if let e = model.serverState.lastError { Text(e).font(TextRole.caption).foregroundStyle(Palette.chalk3) }
                if case .refused(let why) = model.serverState.phase {
                    Text(why).font(TextRole.caption).foregroundStyle(Palette.bad).fixedSize(horizontal: false, vertical: true)
                }
                KeyboardOptionsEditor(options: $model.settings.serverKeyboard, incoming: true)
            }
            if let fp = model.identityFingerprint {
                FieldRow(label: "This Mac’s fingerprint", hint: "Deskflow shows this when it first connects. Accept it only if it matches.") {
                    FingerprintBlock(fingerprint: fp, columns: 2)
                }
            }
        }
    }
}

struct PeerInspector: View {
    @Bindable var model: AppModel
    let peer: PeerScreen

    var body: some View {
        let state = model.state(of: peer)
        ChalkSection(title: peer.name, glyph: .screen) {
            Group {
                switch state.phase {
                case .connected: StatusBadge(tone: .good, text: "Connected\(state.address.map { " from \($0)" } ?? "")")
                case .waiting: StatusBadge(tone: .waiting, text: model.settings.role == .main ? "Waiting for Deskflow on \(peer.name)" : "Not in use")
                case .refused(let why): Text(why).font(TextRole.caption).foregroundStyle(Palette.bad).fixedSize(horizontal: false, vertical: true)
                }
            }
            FieldRow(label: "Name in Deskflow", hint: "Set the same computer name in Deskflow on \(peer.name).") {
                ChalkField(label: "Name in Deskflow", text: Binding(get: { peer.name }, set: { v in
                    let name = AppSettings.sanitize(v, whileTyping: true)
                    guard !name.isEmpty else { return }
                    model.updatePeer(peer.id, actionName: "Rename") { $0.name = name }
                }))
            }
            FieldRow(label: "Screen", hint: peer.sizeIsKnown ? nil : "Deskflow reports the size when it connects.") {
                HStack {
                    Text(verbatim: "\(peer.pixelWidth) × \(peer.pixelHeight) pixels").font(TextRole.number).foregroundStyle(Palette.chalk)
                }
            }
            FieldRow(label: "Display scaling", hint: "Match the scaling set on that computer, so the pointer moves at the same speed on both.") {
                ChalkSegmented(options: [(1.0, "100%"), (1.25, "125%"), (1.5, "150%"), (2.0, "200%")],
                               selection: Binding(get: { peer.scale }, set: { v in model.updatePeer(peer.id, actionName: "Change Scaling") { $0.scale = v } }),
                               label: "Display scaling")
            }
        }
        KeyboardOptionsEditor(options: Binding(get: { peer.keyboard },
                                               set: { v in model.updatePeer(peer.id, actionName: "Change Keyboard") { $0.keyboard = v } }),
                              incoming: false)
        HStack {
            if let fp = state.fingerprint ?? model.trustEntries.first(where: { $0.name == peer.name.lowercased() })?.fingerprint {
                Button("Forget Fingerprint") { model.forget(name: peer.name) }.buttonStyle(.chalk)
                    .help("Edgehop will ask again the next time \(peer.name) connects.")
                    .accessibilityHint("Approved fingerprint \(fp.colonHex)")
            }
            Spacer()
            Button("Remove") { model.removeComputer(peer.id) }.buttonStyle(.chalkDestructive)
        }
    }
}

/// Command and Control, Option, and scrolling, for one other computer.
struct KeyboardOptionsEditor: View {
    @Binding var options: KeyboardOptions
    /// True when the other computer types on this Mac (secondary role).
    let incoming: Bool

    var body: some View {
        ChalkSection(title: "Keyboard", glyph: .keyboard) {
            FieldRow(label: "Command and Control", hint: options.commandControl == .swapped
                     ? (incoming ? "Ctrl on the PC acts as Command here, and the Windows key as Control." : "Command acts as Ctrl on the PC, so ⌘C copies there too. Control acts as the Windows key.")
                     : (incoming ? "Ctrl stays Control, and the Windows key acts as Command." : "Command acts as the Windows key, and Control as Ctrl.")) {
                ChalkSegmented(options: [(KeyboardOptions.CommandControl.swapped, "Swapped"), (.asLabelled, "As labelled")],
                               selection: $options.commandControl, label: "Command and Control")
            }
            if !incoming {
                FieldRow(label: "Option keys") {
                    ChalkRadioGroup(options: [(KeyboardOptions.OptionKeys.alt, "Both act as Alt"),
                                              (.rightTypesCharacters, "Right Option types characters"),
                                              (.typesCharacters, "Both type characters")],
                                    selection: $options.optionKeys, label: "Option keys")
                    Text(hint(options.optionKeys)).font(TextRole.caption).foregroundStyle(Palette.chalk3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Toggle("Reverse scrolling", isOn: $options.reverseScrolling).toggleStyle(.chalk)
        }
    }

    private func hint(_ o: KeyboardOptions.OptionKeys) -> String {
        switch o {
        case .alt: "Both Option keys act as Alt."
        case .rightTypesCharacters: "Left Option acts as Alt. Right Option types the characters it types on this Mac, like AltGr."
        case .typesCharacters: "Option types the characters it types on this Mac. With other keys it acts as Alt."
        }
    }
}
