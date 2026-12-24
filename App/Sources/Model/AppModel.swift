import AppKit
import EdgehopCore
import EdgehopNet
import Foundation
import Observation
import ServiceManagement

/// A computer asking to be approved.
struct Approval: Identifiable, Equatable {
    enum Kind: Equatable {
        /// A computer connecting to this Mac (main role).
        case computer
        /// The computer this Mac connects to (secondary role).
        case server
    }
    var id: String { fingerprint.colonHex }
    var kind: Kind
    /// The name it gave (main role) or its address (secondary role).
    var name: String
    var address: String
    var fingerprint: Fingerprint
}

/// What the app knows about one other computer right now.
struct PeerState: Equatable {
    enum Phase: Equatable { case connected, waiting, refused(String) }
    var phase: Phase = .waiting
    var address: String?
    var fingerprint: Fingerprint?
    var lastError: String?
}

/// Edgehop's state and the actions on it. Owned by the app; the views and the menu bar read it.
@MainActor
@Observable
final class AppModel {
    // Persisted
    var settings: AppSettings { didSet { if settings != oldValue { settingsChanged(from: oldValue) } } }
    private(set) var layout: DeskLayout
    private(set) var trustEntries: [(name: String, fingerprint: Fingerprint)] = []

    // Live
    var peers: [String: PeerState] = [:]
    var approvals: [Approval] = []
    var pointerOn: PeerID?
    var locked = false
    var secureInputNoticeAt: Date?
    var listeningPort: UInt16?
    var engineProblem: String?
    var serverState: PeerState = PeerState()
    var controlledByServer = false
    var permissions: [Permission: Bool] = [:]
    var storageProblems: [Storage.LoadProblem] = []
    var keyboardLayoutName = ""
    var identityFingerprint: Fingerprint?
    var selection: PeerID?
    /// Set while the app shows sample data (Debug fixture mode). Nothing is saved and nothing connects.
    let isFixture: Bool

    @ObservationIgnored let undoManager = UndoManager()
    @ObservationIgnored private let storage: Storage
    @ObservationIgnored private let trust: Locked<TrustStore>
    @ObservationIgnored private var mainEngine: MainEngine?
    @ObservationIgnored private var secondaryEngine: SecondaryEngine?
    @ObservationIgnored private var identity: TLSIdentity?
    @ObservationIgnored private let pasteboard: ClipboardStore
    /// Debug dry runs: real engines, recorded input. Always false in Release.
    @ObservationIgnored let isDryRun: Bool
    @ObservationIgnored private var watch: SystemWatch?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var keyboardTable = KeyboardLayoutTable(identifier: "none", translations: [:])

    init(fixture: Bool = false) {
        isFixture = fixture
        #if DEBUG
        let dry = DryRun.config
        #else
        let dry: Bool? = nil
        #endif
        isDryRun = dry != nil
        #if DEBUG
        if let dry {
            storage = Storage(directory: Storage.applicationSupport(fixture: false).deletingLastPathComponent().appendingPathComponent("Edgehop Dry Run"))
            pasteboard = MemoryClipboard(text: dry.clipboard)
        } else {
            storage = Storage(directory: Storage.applicationSupport(fixture: fixture))
            pasteboard = Pasteboard()
        }
        #else
        storage = Storage(directory: Storage.applicationSupport(fixture: fixture))
        pasteboard = Pasteboard()
        #endif
        let loadedSettings = storage.load(AppSettings.self, file: "settings.json", currentVersion: AppSettings.currentVersion) ?? AppSettings()
        var loadedLayout = storage.load(DeskLayout.self, file: "layout.json", currentVersion: DeskLayout.currentVersion) ?? DeskLayout()
        let loadedTrust = storage.load(TrustStore.self, file: "trust.json", currentVersion: TrustStore.currentVersion) ?? TrustStore()
        loadedLayout.macDisplays = Displays.current()
        settings = loadedSettings
        layout = loadedLayout
        trust = Locked(loadedTrust)
        storageProblems = storage.problems
        if fixture { Fixtures.apply(to: self) }
        #if DEBUG
        if let dry {
            settings.role = dry.role
            if let server = dry.server { settings.serverAddress = server }
            settings.screenName = dry.name ?? "edgehop-dry"
        }
        #endif
        trustEntries = loadedTrust.entries
        layout.cornerGuard = settings.cornerGuard
    }

    @ObservationIgnored private var started = false
    private static let maximumApprovals = 8

    /// Starts watching the system and the chosen role. Called once at launch.
    func start() {
        refreshPermissions()
        started = true
        reloadKeyboardLayout()
        guard !isFixture else { return }
        watch = SystemWatch { [weak self] e in self?.systemEvent(e) }
        observers.append(KeyboardLayoutReader.observe { [weak self] in Task { @MainActor in self?.reloadKeyboardLayout() } })
        observers.append(DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name("com.apple.accessibility.api"),
                                                                           object: nil, queue: .main) { [weak self] _ in
            // The Accessibility list changed; macOS updates it a moment after the notification.
            Task { @MainActor in try? await Task.sleep(for: .milliseconds(400)); self?.refreshPermissions() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshPermissions() }
        })
        if settings.role != .off { identityFingerprint = try? currentIdentity().fingerprint }
        #if DEBUG
        if isDryRun { DryRun.record("this Mac's fingerprint \(identityFingerprint?.colonHex ?? "none")") }
        #endif
        startRole()
    }

    func shutdown() {
        stopRole()
        watch?.stop()
    }

    // MARK: Role

    private func startRole() {
        #if DEBUG
        if isDryRun { DryRun.record("starting role \(settings.role.rawValue)") }
        #endif
        stopRole()
        engineProblem = nil
        guard !isFixture else { return }
        switch settings.role {
        case .off:
            return
        case .main:
            guard permissions[.accessibility] == true || isDryRun else {
                engineProblem = "Edgehop needs Accessibility before this Mac can be the main computer."
                return
            }
            let security: Security
            do { security = try mainSecurity() } catch { engineProblem = "\(error)"; return }
            let engine = MainEngine(config: .init(port: settings.port, security: security, shareClipboard: settings.shareClipboard,
                                                  mediaKeysFollowPointer: settings.mediaKeysFollowPointer),
                                    layout: layout, keyboard: keyboardTable, trust: trust,
                                    parker: makeParker(),
                                    clipboard: { [weak self] in self?.pasteboard.takeChangedText() },
                                    emit: { [weak self] e in Task { @MainActor in self?.handle(e) } })
            mainEngine = engine
            engine.setLocked(locked)
            engine.start(useTap: !isDryRun)
            #if DEBUG
            if let script = DryRun.config?.script, let frame = layout.macDisplays.first?.frame {
                DryRunDriver.run(script: script, engine: engine, macFrame: CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height))
            }
            #endif
        case .secondary:
            guard permissions[.accessibility] == true || isDryRun else {
                engineProblem = "Edgehop needs Accessibility to type and click for the other computer."
                return
            }
            let host = settings.serverAddress.trimmingCharacters(in: .whitespaces)
            guard !host.isEmpty else {
                engineProblem = "Enter the address of the computer that controls this Mac."
                return
            }
            let id: TLSIdentity?
            do { id = settings.allowUnencrypted ? nil : try currentIdentity() } catch { engineProblem = "\(error)"; return }
            let trust = self.trust
            let emit: @Sendable (EngineEvent) -> Void = { [weak self] e in Task { @MainActor in self?.handle(e) } }
            let key = "server:\(host.lowercased())"
            let security: @Sendable () -> Security = {
                guard let id else { return .plain }
                return .tls(identity: id) { fp in
                    guard let fp else { return false }
                    switch trust.withLock({ $0.decide(name: key, fingerprint: fp) }) {
                    case .trusted: return true
                    case .unknown:
                        Task { @MainActor in emit(.approvalNeeded(name: host, fingerprint: fp, address: host)) }
                        return false
                    case .changed(let expected):
                        Task { @MainActor in emit(.fingerprintChanged(name: host, expected: expected, got: fp)) }
                        return false
                    }
                }
            }
            let engine = SecondaryEngine(config: .init(host: host, port: settings.port, screenName: settings.screenName,
                                                       keyboard: settings.serverKeyboard, shareClipboard: settings.shareClipboard,
                                                       security: security),
                                         keyboard: keyboardTable, screen: Displays.bounds(), poster: makePoster(),
                                         clipboard: { [weak self] in self?.pasteboard.takeChangedText() },
                                         emit: emit)
            secondaryEngine = engine
            serverState = PeerState(phase: .waiting, address: host)
            engine.start()
        }
    }

    private func makePoster() -> InputPoster {
        #if DEBUG
        if isDryRun { return RecordingPoster() }
        #endif
        return Injector()
    }

    private func makeParker() -> PointerParker {
        #if DEBUG
        if isDryRun { return RecordingParker() }
        #endif
        return PointerParking()
    }

    private func stopRole() {
        mainEngine?.stop()
        mainEngine = nil
        secondaryEngine?.stop()
        secondaryEngine = nil
        listeningPort = nil
        pointerOn = nil
        controlledByServer = false
        for k in peers.keys { peers[k]?.phase = .waiting }
    }

    private func mainSecurity() throws -> Security {
        if settings.allowUnencrypted { return .plain }
        let id = try currentIdentity()
        // Any certificate may finish the handshake; the computer is only accepted once it has said its name
        // and that name's fingerprint is approved (see MainEngine.identify).
        return .tls(identity: id) { $0 != nil }
    }

    private func currentIdentity() throws -> TLSIdentity {
        if let identity { return identity }
        let id = try isDryRun ? IdentityStore.loadOrCreateFile(in: storage.directory) : IdentityStore.loadOrCreate()
        identity = id
        identityFingerprint = id.fingerprint
        return id
    }

    /// Makes this Mac a new certificate. Every other computer has to approve it again.
    func resetIdentity() {
        do {
            identity = try IdentityStore.regenerate()
            identityFingerprint = identity?.fingerprint
            startRole()
        } catch { engineProblem = "\(error)" }
    }

    func setRole(_ role: Role) {
        guard role != settings.role else { return }
        settings.role = role
        for p in Permission.needed(for: role) where permissions[p] != true { p.request() }
    }

    private func settingsChanged(from old: AppSettings) {
        if !isFixture { storage.save(settings, file: "settings.json") }
        layout.cornerGuard = settings.cornerGuard
        let restartKeys = old.role != settings.role || old.port != settings.port || old.allowUnencrypted != settings.allowUnencrypted
            || old.serverAddress != settings.serverAddress || old.screenName != settings.screenName
            || old.shareClipboard != settings.shareClipboard || old.mediaKeysFollowPointer != settings.mediaKeysFollowPointer
        // (With @Observable this also runs for changes made while the model is set up; start() begins the role.)
        if restartKeys && started {
            if settings.role != .off { identityFingerprint = try? currentIdentity().fingerprint }
            startRole()
        } else {
            mainEngine?.update(layout: layout)
            secondaryEngine?.update(options: settings.serverKeyboard)
        }
    }

    // MARK: Engine events

    private func handle(_ e: EngineEvent) {
        #if DEBUG
        if isDryRun { DryRun.record("event \(e)") }
        #endif
        switch e {
        case .listening(let port):
            listeningPort = port
        case .failed(let s):
            engineProblem = s
        case let .peerConnected(name, address, fingerprint):
            peers[name.lowercased()] = PeerState(phase: .connected, address: address, fingerprint: fingerprint)
            if layout.peer(named: name) == nil { addArrivedPeer(name: name) }
            if let fp = fingerprint, trust.withLock({ $0.fingerprint(for: name) == nil }) {
                trust.withLock { $0.approve(name: name, fingerprint: fp) }
                saveTrust()
            }
            approvals.removeAll { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        case let .peerScreen(name, width, height):
            if let peer = layout.peer(named: name) {
                editLayout(recordUndo: false) { l in
                    l.updatePeer(peer.id) { p in
                        p.pixelWidth = width; p.pixelHeight = height; p.sizeIsKnown = true
                    }
                }
            }
        case let .peerDisconnected(name, reason):
            peers[name.lowercased(), default: PeerState()].phase = .waiting
            peers[name.lowercased()]?.lastError = reason
        case let .approvalNeeded(name, fingerprint, address):
            let kind: Approval.Kind = settings.role == .secondary ? .server : .computer
            // Anyone on the network can ask; past a handful, more questions only bury the real one.
            if !approvals.contains(where: { $0.fingerprint == fingerprint }), kind == .server || approvals.count < Self.maximumApprovals {
                approvals.append(Approval(kind: kind, name: name ?? address, address: address, fingerprint: fingerprint))
                NSApp.requestUserAttention(.informationalRequest)
            }
            #if DEBUG
            if DryRun.config?.autoApprove == true, let a = approvals.first(where: { $0.fingerprint == fingerprint }) {
                DryRun.record("approving \(a.name) \(fingerprint.colonHex)")
                approve(a)
                return
            }
            #endif
            if kind == .server { serverState.phase = .refused("Waiting for you to approve this computer’s certificate.") }
        case let .fingerprintChanged(name, expected, got):
            let message = "\(name) presented a different certificate than the one you approved. Edgehop refused it. If you reinstalled Deskflow there, remove \(name) under Approved Computers in Settings, then approve the new one."
            if settings.role == .secondary { serverState.phase = .refused(message) }
            else { peers[name.lowercased(), default: PeerState()].phase = .refused(message) }
            _ = (expected, got)
        case .pointerOn(let peer):
            pointerOn = peer
        case .clipboardReceived(let text):
            pasteboard.write(text)
        case .lockChanged(let l):
            locked = l
        case .secureInputBlocked:
            secureInputNoticeAt = Date()
        case .tapUnavailable:
            engineProblem = "Edgehop couldn’t watch the keyboard and mouse. Check Accessibility and Input Monitoring in System Settings."
            refreshPermissions()
        case let .serverConnected(address, _):
            serverState = PeerState(phase: .connected, address: address, fingerprint: nil)
        case let .serverDisconnected(reason, retry):
            if case .refused = serverState.phase {} else {
                serverState.phase = .waiting
                serverState.lastError = reason.map { r in retry.map { "\(r) Trying again in \(Int($0.components.seconds.clamped(to: 1...60))) s." } ?? r }
            }
        case .controlled(let c):
            controlledByServer = c
        }
    }

    private func addArrivedPeer(name: String) {
        let size = DeskSize(width: 1920, height: 1080)
        let peer = PeerScreen(name: name, origin: layout.suggestedOrigin(for: size))
        editLayout(actionName: "Add Computer") { $0.peers.append(peer) }
        mainEngine?.bind(name: name, to: peer.id)
    }

    // MARK: Approvals and trust

    func approve(_ a: Approval) {
        trust.withLock { t in
            switch a.kind {
            case .server: t.approve(name: "server:\(a.address.lowercased())", fingerprint: a.fingerprint)
            case .computer: t.approve(name: a.name, fingerprint: a.fingerprint)
            }
        }
        saveTrust()
        approvals.removeAll { $0 == a }
        if a.kind == .server {
            serverState.phase = .waiting
            secondaryEngine?.reconnectNow()
        }
    }

    func decline(_ a: Approval) { approvals.removeAll { $0 == a } }

    func forget(name: String) {
        trust.withLock { $0.forget(name: name) }
        saveTrust()
    }

    private func saveTrust() {
        let t = trust.value
        trustEntries = t.entries
        if !isFixture { storage.save(t, file: "trust.json") }
    }

    // MARK: Layout editing (undoable)

    func editLayout(actionName: String? = nil, recordUndo: Bool = true, _ change: (inout DeskLayout) -> Void) {
        let before = layout
        change(&layout)
        guard layout != before else { return }
        if recordUndo {
            undoManager.registerUndo(withTarget: self) { m in m.replaceLayout(before, actionName: actionName) }
            if let actionName { undoManager.setActionName(actionName) }
        }
        layoutChanged()
    }

    private func replaceLayout(_ l: DeskLayout, actionName: String?) {
        let current = layout
        layout = l
        undoManager.registerUndo(withTarget: self) { m in m.replaceLayout(current, actionName: actionName) }
        if let actionName { undoManager.setActionName(actionName) }
        layoutChanged()
    }

    private func layoutChanged() {
        if !isFixture { storage.save(layout, file: "layout.json") }
        mainEngine?.update(layout: layout)
    }

    func addComputer() {
        var n = 1
        var name = "PC"
        while layout.peer(named: name) != nil { n += 1; name = "PC-\(n)" }
        let peer = PeerScreen(name: name, origin: layout.suggestedOrigin(for: DeskSize(width: 1920, height: 1080)))
        editLayout(actionName: "Add Computer") { $0.peers.append(peer) }
        selection = peer.id
    }

    func removeComputer(_ id: PeerID) {
        guard let peer = layout.peer(id) else { return }
        editLayout(actionName: "Remove \(peer.name)") { $0.peers.removeAll { $0.id == id } }
        if selection == id { selection = nil }
    }

    func movePeer(_ id: PeerID, to origin: DeskPoint, actionName: String = "Move Computer") {
        editLayout(actionName: actionName) { l in l.updatePeer(id) { $0.origin = origin } }
    }

    func moveMac(to origin: DeskPoint) {
        editLayout(actionName: "Move This Mac") { $0.macOrigin = origin }
    }

    func updatePeer(_ id: PeerID, actionName: String, _ change: (inout PeerScreen) -> Void) {
        editLayout(actionName: actionName) { l in l.updatePeer(id, change) }
    }

    // MARK: Pointer

    func toggleLock() {
        locked.toggle()
        mainEngine?.setLocked(locked)
    }

    func bringPointerHome() { mainEngine?.goHome(reason: nil) }

    // MARK: System

    func refreshPermissions() {
        var p: [Permission: Bool] = [:]
        for perm in Permission.allCases { p[perm] = isFixture ? (Fixtures.permissionsGranted) : perm.isGranted }
        let changed = p != permissions
        permissions = p
        if changed && started && !isFixture && settings.role != .off && mainEngine == nil && secondaryEngine == nil {
            startRole()
        }
    }

    private func reloadKeyboardLayout() {
        keyboardTable = KeyboardLayoutReader.current()
        keyboardLayoutName = keyboardTable.identifier.components(separatedBy: ".").last ?? keyboardTable.identifier
        mainEngine?.update(keyboard: keyboardTable)
        secondaryEngine?.update(keyboard: keyboardTable)
    }

    private func systemEvent(_ e: SystemWatch.Event) {
        switch e {
        case .willSleep, .sessionResigned:
            mainEngine?.goHome(reason: nil)
        case .didWake, .networkChanged, .sessionBecameActive:
            secondaryEngine?.reconnectNow()
        case .displaysChanged:
            editLayout(recordUndo: false) { $0.macDisplays = Displays.current() }
            secondaryEngine?.update(screen: Displays.bounds())
        }
    }

    // MARK: Launch at login

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch { engineProblem = "Couldn’t change Open at Login: \(error.localizedDescription)" }
        }
    }

    // MARK: Status words

    var statusLine: String {
        switch settings.role {
        case .off: return "Edgehop is off"
        case .main:
            if let engineProblem { return engineProblem }
            let connected = peers.values.filter { $0.phase == .connected }.count
            if let on = pointerOn, let p = layout.peer(on) { return "Pointer on \(p.name)" }
            return connected == 0 ? "Main computer · waiting for computers" : "Main computer · \(connected) connected"
        case .secondary:
            if let engineProblem { return engineProblem }
            switch serverState.phase {
            case .connected: return controlledByServer ? "Controlled by \(settings.serverAddress)" : "Connected to \(settings.serverAddress)"
            case .waiting: return "Connecting to \(settings.serverAddress)…"
            case .refused: return "Waiting for approval"
            }
        }
    }

    func state(of peer: PeerScreen) -> PeerState { peers[peer.name.lowercased()] ?? PeerState() }

    func setPeerState(_ name: String, _ s: PeerState) { peers[name.lowercased()] = s }
    func setLayoutForFixture(_ l: DeskLayout) { layout = l }
}

private extension Comparable {
    func clamped(to r: ClosedRange<Self>) -> Self { min(max(self, r.lowerBound), r.upperBound) }
}
