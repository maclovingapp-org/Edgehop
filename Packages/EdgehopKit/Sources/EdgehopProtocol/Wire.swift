import Foundation

/// Errors from reading a protocol message.
public enum WireError: Error, Equatable, Sendable {
    case truncated(needed: Int, available: Int)
    case stringTooLong(Int)
    case frameTooLarge(Int)
    case badHello
    case invalidUTF8
}

/// Appends big-endian integers and length-prefixed strings, the protocol's only encodings.
public struct WireWriter: Sendable {
    public private(set) var bytes: [UInt8] = []

    public init(capacity: Int = 32) { bytes.reserveCapacity(capacity) }

    public mutating func u8(_ v: UInt8) { bytes.append(v) }
    public mutating func u16(_ v: UInt16) { bytes.append(UInt8(v >> 8)); bytes.append(UInt8(v & 0xFF)) }
    public mutating func i16(_ v: Int16) { u16(UInt16(bitPattern: v)) }
    public mutating func u32(_ v: UInt32) {
        bytes.append(UInt8((v >> 24) & 0xFF)); bytes.append(UInt8((v >> 16) & 0xFF))
        bytes.append(UInt8((v >> 8) & 0xFF)); bytes.append(UInt8(v & 0xFF))
    }
    public mutating func raw(_ data: some Sequence<UInt8>) { bytes.append(contentsOf: data) }
    public mutating func ascii(_ s: StaticString) {
        s.withUTF8Buffer { bytes.append(contentsOf: $0) }
    }
    /// A string: 4-byte length, then the bytes.
    public mutating func string(_ data: [UInt8]) { u32(UInt32(data.count)); bytes.append(contentsOf: data) }
    public mutating func string(_ s: String) { string(Array(s.utf8)) }
    /// A list of 4-byte integers: 4-byte count, then the values.
    public mutating func u32List(_ values: [UInt32]) { u32(UInt32(values.count)); values.forEach { u32($0) } }
}

/// Reads big-endian integers and length-prefixed strings from one message.
public struct WireReader: Sendable {
    public let bytes: [UInt8]
    public private(set) var offset: Int

    public init(_ bytes: [UInt8], offset: Int = 0) {
        self.bytes = bytes
        self.offset = offset
    }

    public var remaining: Int { bytes.count - offset }

    private mutating func need(_ n: Int) throws {
        if remaining < n { throw WireError.truncated(needed: n, available: remaining) }
    }

    public mutating func u8() throws -> UInt8 {
        try need(1); defer { offset += 1 }
        return bytes[offset]
    }
    public mutating func u16() throws -> UInt16 {
        try need(2); defer { offset += 2 }
        return UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])
    }
    public mutating func i16() throws -> Int16 { Int16(bitPattern: try u16()) }
    public mutating func u32() throws -> UInt32 {
        try need(4); defer { offset += 4 }
        return UInt32(bytes[offset]) << 24 | UInt32(bytes[offset + 1]) << 16
            | UInt32(bytes[offset + 2]) << 8 | UInt32(bytes[offset + 3])
    }
    public mutating func raw(_ n: Int) throws -> [UInt8] {
        try need(n); defer { offset += n }
        return Array(bytes[offset..<offset + n])
    }
    public mutating func stringBytes(limit: Int = Framer.maximumFrame) throws -> [UInt8] {
        let n = Int(try u32())
        if n > limit { throw WireError.stringTooLong(n) }
        return try raw(n)
    }
    public mutating func string() throws -> String {
        let b = try stringBytes()
        guard let s = String(validating: b, as: UTF8.self) else { throw WireError.invalidUTF8 }
        return s
    }
    public mutating func u32List() throws -> [UInt32] {
        let n = Int(try u32())
        if n > remaining / 4 { throw WireError.truncated(needed: n * 4, available: remaining) }
        return try (0..<n).map { _ in try u32() }
    }
}

/// Splits a byte stream into messages. Every message is a 4-byte big-endian length followed by that
/// many bytes. A frame larger than `maximumFrame` is a protocol error and ends the connection.
public struct Framer: Sendable {
    /// Clipboard data arrives in chunks, so no legitimate message comes close to this.
    public static let maximumFrame = 4 * 1024 * 1024

    private var buffer: [UInt8] = []
    private var start = 0

    public init() {}

    public mutating func append(_ data: some Sequence<UInt8>) { buffer.append(contentsOf: data) }

    /// The next complete message, or nil if more bytes are needed.
    public mutating func next() throws -> [UInt8]? {
        let available = buffer.count - start
        guard available >= 4 else { compact(); return nil }
        let length = Int(buffer[start]) << 24 | Int(buffer[start + 1]) << 16
            | Int(buffer[start + 2]) << 8 | Int(buffer[start + 3])
        if length > Self.maximumFrame { throw WireError.frameTooLarge(length) }
        guard available >= 4 + length else { compact(); return nil }
        let frame = Array(buffer[(start + 4)..<(start + 4 + length)])
        start += 4 + length
        if start == buffer.count { buffer.removeAll(keepingCapacity: true); start = 0 }
        return frame
    }

    private mutating func compact() {
        if start > 0 && start > buffer.count / 2 {
            buffer.removeFirst(start)
            start = 0
        }
    }

    /// Wraps a message body in its length prefix.
    public static func frame(_ body: [UInt8]) -> [UInt8] {
        var w = WireWriter(capacity: body.count + 4)
        w.u32(UInt32(body.count))
        w.raw(body)
        return w.bytes
    }
}
