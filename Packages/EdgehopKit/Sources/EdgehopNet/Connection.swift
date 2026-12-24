import EdgehopProtocol
import Foundation
import Network
import Security
import Synchronization

/// How a connection is secured.
public enum Security: Sendable {
    /// TLS with this Mac's identity. `verify` decides whether the other computer's certificate is accepted,
    /// by fingerprint; it runs during the handshake and must answer quickly. Both sides always present a
    /// certificate (Deskflow does too), and a connection without one is refused: with peer authentication
    /// not required, Network.framework would ignore a refusal from `verify`.
    case tls(identity: TLSIdentity, verify: @Sendable (Fingerprint?) -> Bool)
    /// No encryption. Only when the person turned it on, with a warning.
    case plain
}

extension Security {
    func parameters() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 10
        tcp.keepaliveInterval = 5
        tcp.keepaliveCount = 3
        tcp.connectionTimeout = 10
        switch self {
        case .plain:
            let p = NWParameters(tls: nil, tcp: tcp)
            p.allowLocalEndpointReuse = true
            return p
        case let .tls(identity, verify):
            let tls = NWProtocolTLS.Options()
            let sec = tls.securityProtocolOptions
            sec_protocol_options_set_min_tls_protocol_version(sec, .TLSv12)
            if let local = sec_identity_create(identity.identity) {
                sec_protocol_options_set_local_identity(sec, local)
            }
            sec_protocol_options_set_peer_authentication_required(sec, true)
            sec_protocol_options_set_verify_block(sec, { _, trust, complete in
                let fingerprint = Self.leafFingerprint(trust)
                complete(verify(fingerprint))
            }, DispatchQueue.global(qos: .userInitiated))
            let p = NWParameters(tls: tls, tcp: tcp)
            p.allowLocalEndpointReuse = true
            return p
        }
    }

    static func leafFingerprint(_ trust: sec_trust_t) -> Fingerprint? {
        let secTrust = sec_trust_copy_ref(trust).takeRetainedValue()
        guard let chain = SecTrustCopyCertificateChain(secTrust) as? [SecCertificate], let leaf = chain.first else { return nil }
        return Fingerprint(certificateDER: SecCertificateCopyData(leaf) as Data)
    }
}

/// A protocol connection: TCP (and TLS) carrying length-prefixed messages. Callbacks arrive on `queue`.
public final class FramedConnection: Sendable {
    public enum Event: Sendable {
        case ready
        case frame([UInt8])
        /// The connection ended; the string says why, for the log and the menu.
        case closed(String?)
    }

    public let connection: NWConnection
    public let queue: DispatchQueue
    private let state = Mutex(State())
    private struct State {
        var framer = Framer()
        var handler: (@Sendable (Event) -> Void)?
        var closed = false
        var bytesOut = 0
        var bytesIn = 0
    }

    /// The other computer's address, for display.
    public var remoteDescription: String {
        switch connection.endpoint {
        case .hostPort(let host, _):
            switch host {
            case .ipv4(let a): return "\(a)"
            case .ipv6(let a): return "\(a)"
            case .name(let n, _): return n
            @unknown default: return "\(host)"
            }
        default: return "\(connection.endpoint)"
        }
    }

    public init(connection: NWConnection, queue: DispatchQueue) {
        self.connection = connection
        self.queue = queue
    }

    public convenience init(host: String, port: UInt16, security: Security, queue: DispatchQueue) {
        let c = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: security.parameters())
        self.init(connection: c, queue: queue)
    }

    public func start(_ handler: @escaping @Sendable (Event) -> Void) {
        state.withLock { $0.handler = handler }
        connection.stateUpdateHandler = { [weak self] s in
            guard let self else { return }
            switch s {
            case .ready:
                self.emit(.ready)
                self.receive()
            case .failed(let error):
                self.finish(Self.describe(error))
            case .waiting(let error):
                // Unreachable for now (no route, refused). Treat as a failed attempt so reconnection can back off.
                self.finish(Self.describe(error))
            case .cancelled:
                self.finish(nil)
            default:
                break
            }
        }
        connection.start(queue: queue)
    }

    private func emit(_ e: Event) {
        let h = state.withLock { $0.closed ? nil : $0.handler }
        h?(e)
    }

    private func finish(_ reason: String?) {
        let h: (@Sendable (Event) -> Void)? = state.withLock {
            if $0.closed { return nil }
            $0.closed = true
            let h = $0.handler
            $0.handler = nil
            return h
        }
        h?(.closed(reason))
        connection.cancel()
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                var frames: [[UInt8]] = []
                var failure: String?
                self.state.withLock { s in
                    s.bytesIn += data.count
                    s.framer.append(data)
                    do {
                        while let f = try s.framer.next() { frames.append(f) }
                    } catch {
                        failure = "The other computer sent a message that was too large."
                    }
                }
                for f in frames { self.emit(.frame(f)) }
                if let failure { self.finish(failure); return }
            }
            if let error { self.finish(Self.describe(error)); return }
            if isComplete { self.finish("The other computer closed the connection."); return }
            self.receive()
        }
    }

    /// Sends messages as one write.
    public func send(_ messages: [Message]) {
        guard !messages.isEmpty else { return }
        var out: [UInt8] = []
        for m in messages { out += Framer.frame(m.encode()) }
        write(out)
    }

    public func send(_ message: Message) { write(Framer.frame(message.encode())) }

    /// Sends a raw message body (the greeting).
    public func sendRaw(_ body: [UInt8]) { write(Framer.frame(body)) }

    private func write(_ bytes: [UInt8]) {
        let closed = state.withLock { s -> Bool in
            s.bytesOut += bytes.count
            return s.closed
        }
        guard !closed else { return }
        connection.send(content: Data(bytes), completion: .contentProcessed { [weak self] error in
            if let error { self?.finish(Self.describe(error)) }
        })
    }

    public func close() { finish(nil) }

    /// The other computer's certificate fingerprint, once the secure connection is up. Nil without TLS.
    public var peerFingerprint: Fingerprint? {
        guard let meta = connection.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata else { return nil }
        let found = Mutex<Fingerprint?>(nil)
        sec_protocol_metadata_access_peer_certificate_chain(meta.securityProtocolMetadata) { cert in
            let der = SecCertificateCopyData(sec_certificate_copy_ref(cert).takeRetainedValue()) as Data
            found.withLock { if $0 == nil { $0 = Fingerprint(certificateDER: der) } }
        }
        return found.withLock { $0 }
    }

    public var isClosed: Bool { state.withLock { $0.closed } }
    public var byteCounts: (sent: Int, received: Int) { state.withLock { ($0.bytesOut, $0.bytesIn) } }

    static func describe(_ error: NWError) -> String {
        switch error {
        case .posix(let code):
            switch code {
            case .ECONNREFUSED: return "Nothing is listening at that address. Is Deskflow running?"
            case .EHOSTUNREACH, .ENETUNREACH: return "That computer can't be reached on the network."
            case .ETIMEDOUT: return "The connection timed out."
            case .ECONNRESET: return "The other computer reset the connection."
            case .ENETDOWN: return "The network is down."
            default: return "Network error \(code.rawValue)."
            }
        case .tls(let status):
            if status == errSSLPeerBadCert || status == errSSLBadCert || status == errSSLXCertChainInvalid
                || status == errSSLPeerCertUnknown || status == errSSLUnknownRootCert {
                return "The other computer's certificate was not accepted."
            }
            if status == errSSLClosedAbort || status == errSSLClosedGraceful || status == errSSLPeerHandshakeFail {
                return "The other computer ended the secure connection. It may not have accepted this Mac yet, or it may have encryption turned off."
            }
            return "Secure connection failed (\(status))."
        case .dns(let code):
            return "That name couldn't be found on the network (\(code))."
        default:
            return "\(error)"
        }
    }
}

/// Listens for computers connecting to this Mac.
public final class ConnectionListener: Sendable {
    public enum Event: Sendable {
        case ready(port: UInt16)
        case connection(FramedConnection)
        case failed(String)
    }

    private let listener: NWListener
    private let queue: DispatchQueue
    public let port: UInt16

    /// `loopbackOnly` listens on 127.0.0.1 alone (tests); port 0 picks a free port, reported with `.ready`.
    public init(port: UInt16, security: Security, loopbackOnly: Bool = false, queue: DispatchQueue) throws {
        let params = security.parameters()
        if loopbackOnly {
            params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port)!)
            listener = try NWListener(using: params)
        } else {
            listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: port)!)
        }
        self.queue = queue
        self.port = port
    }

    public func start(_ handler: @escaping @Sendable (Event) -> Void) {
        let queue = self.queue
        listener.stateUpdateHandler = { [weak self] s in
            switch s {
            case .ready:
                handler(.ready(port: self?.listener.port?.rawValue ?? 0))
            case .failed(let error):
                if case .posix(.EADDRINUSE) = error {
                    handler(.failed("Another app is already using port \(self?.port ?? 24800). Quit Deskflow or Synergy on this Mac, or change the port."))
                } else {
                    handler(.failed(FramedConnection.describe(error)))
                }
            default:
                break
            }
        }
        listener.newConnectionHandler = { c in
            handler(.connection(FramedConnection(connection: c, queue: queue)))
        }
        listener.start(queue: queue)
    }

    public func stop() { listener.cancel() }
}
