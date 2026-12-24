import EdgehopCore
import EdgehopNet
import Foundation
import os
import Security

let log = Logger(subsystem: "com.macloving.edgehop", category: "app")

/// The version field every saved file starts with.
private struct VersionStamp: Decodable { var version: Int? }

/// Versioned JSON files in Application Support, written atomically. A damaged file is moved aside and
/// reported, never silently replaced. A file from a newer Edgehop is left untouched and the app runs with
/// defaults without saving over it.
final class Storage: @unchecked Sendable {
    enum LoadProblem: Equatable {
        case damaged(file: String, movedTo: String)
        case newerVersion(file: String)
    }

    let directory: URL
    private(set) var problems: [LoadProblem] = []
    /// Files that must not be written (they came from a newer Edgehop).
    private var readOnly: Set<String> = []

    init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    static func applicationSupport(fixture: Bool) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent(fixture ? "Edgehop Fixtures" : "Edgehop", isDirectory: true)
    }

    func load<T: Decodable>(_ type: T.Type, file: String, currentVersion: Int) -> T? {
        let url = directory.appendingPathComponent(file)
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let v = try? JSONDecoder().decode(VersionStamp.self, from: data), let version = v.version, version > currentVersion {
            readOnly.insert(file)
            problems.append(.newerVersion(file: file))
            log.error("\(file, privacy: .public) is from a newer Edgehop (version \(version)); not changing it")
            return nil
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let aside = directory.appendingPathComponent("\(file).damaged-\(stamp)")
            try? FileManager.default.moveItem(at: url, to: aside)
            problems.append(.damaged(file: file, movedTo: aside.lastPathComponent))
            log.error("\(file, privacy: .public) was damaged; moved aside")
            return nil
        }
    }

    func save<T: Encodable>(_ value: T, file: String) {
        guard !readOnly.contains(file) else { return }
        let url = directory.appendingPathComponent(file)
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(value).write(to: url, options: [.atomic])
        } catch {
            log.error("Couldn't save \(file, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// This Mac's TLS identity, kept in the login Keychain as one generic password item (the private key and
/// certificate). Made once, on first use.
enum IdentityStore {
    static let service = "com.macloving.edgehop.tls-identity"

    static func loadOrCreate(account: String = "this-mac") throws -> TLSIdentity {
        if let material = try read(account: account), let id = try? TLSIdentity(material: material) { return id }
        let id = try TLSIdentity.generate(commonName: "Edgehop")
        write(id.material, account: account)
        return id
    }

    /// Debug dry runs keep their identity in a file in their own folder, never in the Keychain.
    static func loadOrCreateFile(in directory: URL) throws -> TLSIdentity {
        let url = directory.appendingPathComponent("identity.json")
        if let data = try? Data(contentsOf: url), let m = try? JSONDecoder().decode(IdentityMaterial.self, from: data),
           let id = try? TLSIdentity(material: m) { return id }
        let id = try TLSIdentity.generate(commonName: "Edgehop")
        try JSONEncoder().encode(id.material).write(to: url, options: [.atomic])
        return id
    }

    /// Makes a new identity, for "Reset this Mac's certificate". Every other computer must approve it again.
    static func regenerate(account: String = "this-mac") throws -> TLSIdentity {
        delete(account: account)
        return try loadOrCreate(account: account)
    }

    private static func query(_ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }

    /// The saved identity, or nil when there is none (or it's damaged). Any other Keychain trouble is an error: a
    /// new identity made because of it would replace the one every other computer has approved.
    static func read(account: String) throws -> IdentityMaterial? {
        var q = query(account)
        q[kSecReturnData] = true
        q[kSecMatchLimit] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = out as? Data else {
            throw IdentityError.unavailable(SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)")
        }
        return try? JSONDecoder().decode(IdentityMaterial.self, from: data)
    }

    static func write(_ material: IdentityMaterial, account: String) {
        guard let data = try? JSONEncoder().encode(material) else { return }
        delete(account: account)
        var q = query(account)
        q[kSecValueData] = data
        q[kSecAttrLabel] = "Edgehop connection certificate"
        q[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(q as CFDictionary, nil)
        if status != errSecSuccess { log.error("Keychain write failed: \(status)") }
    }

    static func delete(account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}
