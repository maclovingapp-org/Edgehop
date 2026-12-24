import EdgehopCore
@testable import EdgehopNet
import EdgehopProtocol
import Foundation
import Synchronization
import Testing

@Suite("Certificates")
struct IdentityTests {
    @Test func generatedCertificateRoundTripsThroughStorage() throws {
        let id = try TLSIdentity.generate(commonName: "Edgehop")
        let stored = try JSONEncoder().encode(id.material)
        let back = try TLSIdentity(material: JSONDecoder().decode(IdentityMaterial.self, from: stored))
        #expect(back.fingerprint == id.fingerprint)
        #expect(id.fingerprint.bytes.count == 32)
        #expect(id.pem.contains("BEGIN CERTIFICATE"))
    }

    @Test func fingerprintFormats() throws {
        let fp = try #require(Fingerprint(hex: "18f823c75e3e8ee305356cc6841a2c983d4702406c1a2a7c3e5ce7a61082c630"))
        #expect(fp.colonHex.hasPrefix("18:F8:23:C7"))
        #expect(Fingerprint(hex: fp.colonHex) == fp)
        #expect(fp.groupedLines.count == 8)
        #expect(Fingerprint(hex: "12:34") == nil)
    }

    @Test func dateEncodingSwitchesToGeneralizedTimeIn2050() {
        #expect(DER.time(Date(timeIntervalSince1970: 0)).first == 0x17)
        #expect(DER.time(Date(timeIntervalSince1970: 2_600_000_000)).first == 0x18)
    }
}

@Suite("Trust")
struct TrustTests {
    @Test func firstSeenThenTrustedThenChanged() throws {
        let a = try #require(Fingerprint(hex: String(repeating: "ab", count: 32)))
        let b = try #require(Fingerprint(hex: String(repeating: "cd", count: 32)))
        var t = TrustStore()
        #expect(t.decide(name: "PC", fingerprint: a) == .unknown)
        t.approve(name: "PC", fingerprint: a)
        #expect(t.decide(name: "pc", fingerprint: a) == .trusted)
        #expect(t.decide(name: "PC", fingerprint: b) == .changed(expected: a))
        t.forget(name: "pc")
        #expect(t.decide(name: "PC", fingerprint: a) == .unknown)
    }

    @Test func allowedBeforeTheNameIsKnownThenBound() throws {
        let a = try #require(Fingerprint(hex: String(repeating: "ab", count: 32)))
        let b = try #require(Fingerprint(hex: String(repeating: "cd", count: 32)))
        var t = TrustStore()
        #expect(!t.isApproved(a))
        t.allow(a)
        #expect(t.isApproved(a))
        #expect(t.admit(name: "Studio-PC", fingerprint: a) == .trusted)
        #expect(t.fingerprint(for: "studio-pc") == a)
        #expect(t.admit(name: "Studio-PC", fingerprint: b) == .changed(expected: a))
        #expect(t.admit(name: "Other", fingerprint: b) == .unknown)
    }
}

/// Two Edgehop ends over real TLS on this Mac's loopback: the server's pinning and the client's.
@Suite("TLS loopback", .serialized)
struct LoopbackTests {
    final class Box<T: Sendable>: Sendable {
        let m: Mutex<T>
        init(_ v: T) { m = Mutex(v) }
    }

    func run(serverTrusts: @escaping @Sendable (Fingerprint?) -> Bool, clientTrusts: @escaping @Sendable (Fingerprint?) -> Bool) async throws -> [String] {
        let serverID = try TLSIdentity.generate(commonName: "server")
        let clientID = try TLSIdentity.generate(commonName: "client")
        let queue = DispatchQueue(label: "loopback")
        let listener = try ConnectionListener(port: 0, security: .tls(identity: serverID, verify: serverTrusts), loopbackOnly: true, queue: queue)
        let bound = Box<UInt16>(0)
        let log = Box<[String]>([])
        let held = Box<[FramedConnection]>([])
        listener.start { e in
            if case .ready(let port) = e { bound.m.withLock { $0 = port } }
            if case .connection(let c) = e {
                held.m.withLock { $0.append(c) }
                c.start { ev in
                    switch ev {
                    case .ready: c.sendRaw(Hello(dialect: .barrier, version: .edgehop).encode())
                    case .frame(let f): log.m.withLock { $0.append("server got \(String(decoding: f.prefix(7), as: UTF8.self))") }
                    case .closed: break
                    }
                }
            }
        }
        for _ in 0..<100 where bound.m.withLock({ $0 }) == 0 { try await Task.sleep(for: .milliseconds(20)) }
        let port = bound.m.withLock { $0 }
        try #require(port != 0)
        let client = FramedConnection(host: "127.0.0.1", port: port, security: .tls(identity: clientID, verify: clientTrusts), queue: queue)
        client.start { ev in
            switch ev {
            case .ready: log.m.withLock { $0.append("client ready") }
            case .frame(let f):
                log.m.withLock { $0.append("client got \(String(decoding: f.prefix(7), as: UTF8.self))") }
                client.sendRaw(Hello(dialect: .barrier, version: .edgehop, name: "c").encode())
            case .closed(let r): log.m.withLock { $0.append("client closed \(r ?? "")") }
            }
        }
        try await Task.sleep(for: .milliseconds(800))
        client.close()
        listener.stop()
        return log.m.withLock { $0 }
    }

    @Test func bothSidesTrusted() async throws {
        let log = try await run(serverTrusts: { $0 != nil }, clientTrusts: { $0 != nil })
        #expect(log.contains("client got Barrier"))
        #expect(log.contains("server got Barrier"))
    }

    @Test func clientRefusesAnUnapprovedServer() async throws {
        let log = try await run(serverTrusts: { _ in true }, clientTrusts: { _ in false })
        #expect(!log.contains("client ready"))
        #expect(!log.contains("client got Barrier"))
    }

    @Test func serverRefusesAnUnapprovedClient() async throws {
        let log = try await run(serverTrusts: { _ in false }, clientTrusts: { _ in true })
        #expect(!log.contains("server got Barrier"))
    }
}
