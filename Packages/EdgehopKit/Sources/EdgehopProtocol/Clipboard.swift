import Foundation

/// A clipboard's contents on the wire: a count, then for each format its ID, length and bytes.
/// Edgehop 1.0 shares text only; other formats are read past and dropped.
public struct ClipboardContent: Sendable, Equatable {
    public enum Format: UInt32, Sendable {
        case text = 0
        case html = 1
        case bitmap = 2
    }

    /// UTF-8 text with Unix line endings, as the protocol carries it.
    public var text: String?

    public init(text: String?) { self.text = text }

    /// The clipboard as the protocol carries it: "\n" line endings.
    public func encode() -> [UInt8] {
        var w = WireWriter()
        guard let text else { w.u32(0); return w.bytes }
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        w.u32(1)
        w.u32(Format.text.rawValue)
        w.string(Array(normalized.utf8))
        return w.bytes
    }

    public static func decode(_ bytes: [UInt8]) throws -> ClipboardContent {
        var r = WireReader(bytes)
        if bytes.isEmpty { return ClipboardContent(text: nil) }
        let count = try r.u32()
        var text: String?
        for _ in 0..<count {
            let format = try r.u32()
            let data = try r.stringBytes(limit: ClipboardTransfer.maximumSize)
            if format == Format.text.rawValue {
                text = String(decoding: data, as: UTF8.self)
            }
        }
        return ClipboardContent(text: text)
    }
}

/// Splits a clipboard into `DCLP` messages and puts received ones back together.
public enum ClipboardTransfer {
    /// The size of each chunk. Deskflow uses chunks of this order; any size works.
    public static let chunkSize = 32 * 1024
    /// Larger clipboards are not sent. Text this large is rare; the limit keeps memory bounded.
    public static let maximumSize = 16 * 1024 * 1024

    /// The messages that send `content` as clipboard `id`.
    public static func messages(for content: ClipboardContent, id: UInt8 = 0, sequence: UInt32) -> [Message] {
        let data = content.encode()
        var out: [Message] = [.clipboard(id: id, sequence: sequence, mark: .start, data: Array(String(data.count).utf8))]
        var i = 0
        while i < data.count {
            let end = min(i + chunkSize, data.count)
            out.append(.clipboard(id: id, sequence: sequence, mark: .chunk, data: Array(data[i..<end])))
            i = end
        }
        out.append(.clipboard(id: id, sequence: sequence, mark: .end, data: []))
        return out
    }

    /// Collects chunks until a transfer ends.
    public struct Assembler: Sendable {
        private var expected: Int?
        private var buffer: [UInt8] = []
        private var id: UInt8 = 0

        public init() {}

        public enum Outcome: Equatable, Sendable {
            case needMore
            case complete(id: UInt8, content: ClipboardContent)
            /// A malformed or oversized transfer; dropped.
            case discarded
        }

        public mutating func add(id: UInt8, mark: ClipboardMark, data: [UInt8]) -> Outcome {
            switch mark {
            case .start:
                buffer.removeAll(keepingCapacity: true)
                self.id = id
                guard let size = Int(String(decoding: data, as: UTF8.self)), size >= 0,
                      size <= ClipboardTransfer.maximumSize else {
                    expected = nil
                    return .discarded
                }
                expected = size
                buffer.reserveCapacity(size)
                return .needMore
            case .chunk:
                guard let expected, id == self.id else { return .needMore }
                buffer.append(contentsOf: data)
                if buffer.count > expected { self.expected = nil; buffer.removeAll(); return .discarded }
                return .needMore
            case .end:
                guard let expected, id == self.id else { return .discarded }
                defer { self.expected = nil; buffer.removeAll(keepingCapacity: false) }
                guard buffer.count == expected, let content = try? ClipboardContent.decode(buffer) else { return .discarded }
                return .complete(id: id, content: content)
            }
        }
    }
}
