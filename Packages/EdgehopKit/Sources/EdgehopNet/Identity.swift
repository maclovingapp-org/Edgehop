import CryptoKit
import Foundation
import Security

/// A computer's certificate fingerprint: the SHA-256 of its certificate, as Deskflow shows it.
public struct Fingerprint: Hashable, Sendable, Codable, CustomStringConvertible {
    public var bytes: [UInt8]
    public init(bytes: [UInt8]) { self.bytes = bytes }

    public init(certificateDER: Data) {
        bytes = Array(SHA256.hash(data: certificateDER))
    }

    /// Parses "AB:CD:…" or plain hex, as people copy it from Deskflow.
    public init?(hex: String) {
        let clean = hex.uppercased().filter { $0.isHexDigit }
        guard clean.count == 64 else { return nil }
        var out: [UInt8] = []
        var i = clean.startIndex
        while i < clean.endIndex {
            let j = clean.index(i, offsetBy: 2)
            guard let b = UInt8(clean[i..<j], radix: 16) else { return nil }
            out.append(b)
            i = j
        }
        bytes = out
    }

    /// "AB:CD:EF:…", Deskflow's format.
    public var colonHex: String { bytes.map { String(format: "%02X", $0) }.joined(separator: ":") }
    /// Eight lines of four pairs, for comparing by eye.
    public var groupedLines: [String] {
        stride(from: 0, to: bytes.count, by: 4).map { i in
            bytes[i..<min(i + 4, bytes.count)].map { String(format: "%02X", $0) }.joined(separator: " ")
        }
    }
    public var description: String { colonHex }
}

/// This Mac's TLS key and self-signed certificate, as stored in the Keychain.
public struct IdentityMaterial: Codable, Sendable, Equatable {
    /// The RSA private key (PKCS #1).
    public var privateKey: Data
    public var certificate: Data

    public init(privateKey: Data, certificate: Data) {
        self.privateKey = privateKey
        self.certificate = certificate
    }
}

public enum IdentityError: Error, CustomStringConvertible {
    case keyGeneration(String)
    case signing(String)
    case badMaterial
    case unavailable(String)

    public var description: String {
        switch self {
        case .keyGeneration(let s): "Couldn't make an encryption key: \(s)"
        case .signing(let s): "Couldn't sign the certificate: \(s)"
        case .badMaterial: "The saved certificate is damaged."
        case .unavailable(let s): "This Mac's certificate couldn't be read from the Keychain (\(s)). It hasn't been changed; try again."
        }
    }
}

/// A ready-to-use TLS identity.
public struct TLSIdentity: @unchecked Sendable {
    public let material: IdentityMaterial
    public let identity: SecIdentity
    public let certificate: SecCertificate
    public var fingerprint: Fingerprint { Fingerprint(certificateDER: material.certificate) }

    public init(material: IdentityMaterial) throws {
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: kSecAttrKeyClassPrivate,
        ]
        guard let key = SecKeyCreateWithData(material.privateKey as CFData, attributes as CFDictionary, nil),
              let cert = SecCertificateCreateWithData(nil, material.certificate as CFData),
              let identity = SecIdentityCreate(nil, cert, key) else { throw IdentityError.badMaterial }
        self.material = material
        self.identity = identity
        self.certificate = cert
    }

    /// Makes a new 2048-bit RSA key and a self-signed certificate valid for ten years.
    public static func generate(commonName: String, now: Date = Date()) throws -> TLSIdentity {
        var error: Unmanaged<CFError>?
        let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048]
        guard let privateKey = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else {
            throw IdentityError.keyGeneration(error.map { "\($0.takeRetainedValue())" } ?? "unknown")
        }
        guard let publicKey = SecKeyCopyPublicKey(privateKey),
              let publicDER = SecKeyCopyExternalRepresentation(publicKey, &error) as Data?,
              let privateDER = SecKeyCopyExternalRepresentation(privateKey, &error) as Data? else {
            throw IdentityError.keyGeneration(error.map { "\($0.takeRetainedValue())" } ?? "unknown")
        }

        var serial = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, serial.count, &serial)
        serial[0] &= 0x7F
        serial[0] |= 0x01

        let algorithm = DER.sequence(DER.OID.sha256WithRSA, DER.null)
        let name = DER.sequence(
            DER.set(DER.sequence(DER.OID.organization, DER.utf8String("Edgehop"))),
            DER.set(DER.sequence(DER.OID.commonName, DER.utf8String(commonName)))
        )
        let validity = DER.sequence(DER.time(now.addingTimeInterval(-86_400)), DER.time(now.addingTimeInterval(10 * 365 * 86_400)))
        let spki = DER.sequence(DER.sequence(DER.OID.rsaEncryption, DER.null), DER.bitString(Array(publicDER)))
        let extensions = DER.explicit(3, DER.sequence(
            DER.sequence(DER.OID.basicConstraints, DER.boolean(true), DER.octetString(DER.sequence()))
        ))
        let tbs = DER.sequence(DER.explicit(0, DER.integer(2)), DER.integer(serial), algorithm, name, validity, name, spki, extensions)

        guard let signature = SecKeyCreateSignature(privateKey, .rsaSignatureMessagePKCS1v15SHA256, Data(tbs) as CFData, &error) as Data? else {
            throw IdentityError.signing(error.map { "\($0.takeRetainedValue())" } ?? "unknown")
        }
        let certificate = DER.sequence(tbs, algorithm, DER.bitString(Array(signature)))
        return try TLSIdentity(material: IdentityMaterial(privateKey: privateDER, certificate: Data(certificate)))
    }

    /// The certificate and key as PEM, the way Deskflow keeps its own (`deskflow.pem`). Used by tests only.
    public var pem: String {
        func wrap(_ label: String, _ data: Data) -> String {
            let b64 = data.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
            return "-----BEGIN \(label)-----\n\(b64)\n-----END \(label)-----\n"
        }
        return wrap("RSA PRIVATE KEY", material.privateKey) + wrap("CERTIFICATE", material.certificate)
    }
}
