import Foundation

/// The name a peer greets with. Deskflow and Synergy 1 say "Synergy"; Barrier and Input Leap say "Barrier".
/// Apart from the greeting the two are the same protocol.
public enum ProtocolDialect: String, Sendable, Codable, CaseIterable {
    case synergy = "Synergy"
    case barrier = "Barrier"
}

/// The protocol version a peer speaks. Edgehop speaks 1.6, which every Deskflow, Input Leap, Barrier and
/// Synergy 1.x release since 2014 accepts. Newer features (language sync, file transfer) are not used.
public struct ProtocolVersion: Sendable, Equatable, Comparable, CustomStringConvertible {
    public var major: UInt16
    public var minor: UInt16
    public init(_ major: UInt16, _ minor: UInt16) { self.major = major; self.minor = minor }

    public static let edgehop = ProtocolVersion(1, 6)
    /// The oldest version that sends clipboard data in chunks, which Edgehop requires.
    public static let minimumSupported = ProtocolVersion(1, 6)

    public static func < (a: Self, b: Self) -> Bool { (a.major, a.minor) < (b.major, b.minor) }
    public var description: String { "\(major).\(minor)" }
}

/// The greeting exchanged when a connection opens. The server sends `Hello`; the client answers with
/// `HelloBack`, which adds its screen name.
public struct Hello: Sendable, Equatable {
    public var dialect: ProtocolDialect
    public var version: ProtocolVersion
    /// Only in the client's answer.
    public var name: String?
    /// Longer than any real screen name. The name is shown, saved and compared before the computer is approved.
    public static let maximumNameLength = 255

    public init(dialect: ProtocolDialect, version: ProtocolVersion, name: String? = nil) {
        self.dialect = dialect
        self.version = version
        self.name = name
    }

    public func encode() -> [UInt8] {
        var w = WireWriter()
        w.raw(Array(dialect.rawValue.utf8))
        w.u16(version.major)
        w.u16(version.minor)
        if let name { w.string(name) }
        return w.bytes
    }

    public static func decode(_ body: [UInt8]) throws -> Hello {
        for dialect in ProtocolDialect.allCases {
            let tag = Array(dialect.rawValue.utf8)
            guard body.count >= tag.count + 4, Array(body[0..<tag.count]) == tag else { continue }
            var r = WireReader(body, offset: tag.count)
            let major = try r.u16()
            let minor = try r.u16()
            var name: String?
            if r.remaining >= 4 {
                let text = try r.string()
                guard text.utf8.count <= maximumNameLength,
                      !text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control || $0.properties.generalCategory == .format })
                else { throw WireError.badHello }
                name = text
            }
            return Hello(dialect: dialect, version: ProtocolVersion(major, minor), name: name)
        }
        throw WireError.badHello
    }
}

/// A screen's shape, as a client reports it (`DINF`). Coordinates are in the client's own pixels.
public struct ScreenInfo: Sendable, Equatable {
    public var x: Int16, y: Int16, width: Int16, height: Int16
    /// Obsolete; always 0.
    public var warpZone: Int16
    public var mouseX: Int16, mouseY: Int16

    public init(x: Int16, y: Int16, width: Int16, height: Int16, warpZone: Int16 = 0, mouseX: Int16, mouseY: Int16) {
        self.x = x; self.y = y; self.width = width; self.height = height
        self.warpZone = warpZone; self.mouseX = mouseX; self.mouseY = mouseY
    }
}

/// Where a clipboard chunk sits in a transfer (`DCLP`).
public enum ClipboardMark: UInt8, Sendable {
    /// The first message; its data is the total size as decimal text.
    case start = 1
    case chunk = 2
    case end = 3
}

/// Every message after the greeting. Each starts with a four-letter code.
public enum Message: Sendable, Equatable {
    // Commands
    case noOp                                    // CNOP
    case close                                   // CBYE
    case enter(x: Int16, y: Int16, sequence: UInt32, modifiers: ModifierMask) // CINN
    case leave                                   // COUT
    case grabClipboard(id: UInt8, sequence: UInt32) // CCLP
    case screensaver(on: Bool)                   // CSEC
    case resetOptions                            // CROP
    case infoAcknowledged                        // CIAK
    case keepAlive                               // CALV
    // Data
    case keyDown(id: KeyID, modifiers: ModifierMask, button: UInt16)          // DKDN
    case keyDownWithLanguage(id: KeyID, modifiers: ModifierMask, button: UInt16, language: String) // DKDL
    case keyRepeat(id: KeyID, modifiers: ModifierMask, count: UInt16, button: UInt16) // DKRP
    case keyUp(id: KeyID, modifiers: ModifierMask, button: UInt16)            // DKUP
    case mouseDown(button: MouseButton)          // DMDN
    case mouseUp(button: MouseButton)            // DMUP
    case mouseMove(x: Int16, y: Int16)           // DMMV
    case mouseRelativeMove(dx: Int16, dy: Int16) // DMRM
    case mouseWheel(dx: Int16, dy: Int16)        // DMWM
    case clipboard(id: UInt8, sequence: UInt32, mark: ClipboardMark, data: [UInt8]) // DCLP
    case info(ScreenInfo)                        // DINF
    case setOptions([UInt32])                    // DSOP
    // Queries
    case queryInfo                               // QINF
    // Errors
    case incompatible(major: UInt16, minor: UInt16) // EICV
    case busy                                    // EBSY
    case unknownClient                           // EUNK
    case protocolError                           // EBAD
    /// A message Edgehop does not use (file transfer, language sync, secure input notices). Ignored.
    case unknown(code: String, body: [UInt8])

    public var code: String {
        switch self {
        case .noOp: "CNOP"
        case .close: "CBYE"
        case .enter: "CINN"
        case .leave: "COUT"
        case .grabClipboard: "CCLP"
        case .screensaver: "CSEC"
        case .resetOptions: "CROP"
        case .infoAcknowledged: "CIAK"
        case .keepAlive: "CALV"
        case .keyDown: "DKDN"
        case .keyDownWithLanguage: "DKDL"
        case .keyRepeat: "DKRP"
        case .keyUp: "DKUP"
        case .mouseDown: "DMDN"
        case .mouseUp: "DMUP"
        case .mouseMove: "DMMV"
        case .mouseRelativeMove: "DMRM"
        case .mouseWheel: "DMWM"
        case .clipboard: "DCLP"
        case .info: "DINF"
        case .setOptions: "DSOP"
        case .queryInfo: "QINF"
        case .incompatible: "EICV"
        case .busy: "EBSY"
        case .unknownClient: "EUNK"
        case .protocolError: "EBAD"
        case .unknown(let code, _): code
        }
    }

    public func encode() -> [UInt8] {
        var w = WireWriter()
        w.raw(Array(code.utf8))
        switch self {
        case .noOp, .close, .leave, .resetOptions, .infoAcknowledged, .keepAlive, .queryInfo,
             .busy, .unknownClient, .protocolError:
            break
        case let .enter(x, y, sequence, modifiers):
            w.i16(x); w.i16(y); w.u32(sequence); w.u16(modifiers.rawValue)
        case let .grabClipboard(id, sequence):
            w.u8(id); w.u32(sequence)
        case let .screensaver(on):
            w.u8(on ? 1 : 0)
        case let .keyDown(id, modifiers, button), let .keyUp(id, modifiers, button):
            w.u16(id.rawValue); w.u16(modifiers.rawValue); w.u16(button)
        case let .keyDownWithLanguage(id, modifiers, button, language):
            w.u16(id.rawValue); w.u16(modifiers.rawValue); w.u16(button); w.string(language)
        case let .keyRepeat(id, modifiers, count, button):
            w.u16(id.rawValue); w.u16(modifiers.rawValue); w.u16(count); w.u16(button)
        case let .mouseDown(button), let .mouseUp(button):
            w.u8(button.rawValue)
        case let .mouseMove(x, y):
            w.i16(x); w.i16(y)
        case let .mouseRelativeMove(dx, dy), let .mouseWheel(dx, dy):
            w.i16(dx); w.i16(dy)
        case let .clipboard(id, sequence, mark, data):
            w.u8(id); w.u32(sequence); w.u8(mark.rawValue); w.string(data)
        case let .info(i):
            w.i16(i.x); w.i16(i.y); w.i16(i.width); w.i16(i.height); w.i16(i.warpZone); w.i16(i.mouseX); w.i16(i.mouseY)
        case let .setOptions(values):
            w.u32List(values)
        case let .incompatible(major, minor):
            w.u16(major); w.u16(minor)
        case let .unknown(_, body):
            w.raw(body)
        }
        return w.bytes
    }

    public static func decode(_ body: [UInt8]) throws -> Message {
        guard body.count >= 4 else { throw WireError.truncated(needed: 4, available: body.count) }
        let code = String(decoding: body[0..<4], as: UTF8.self)
        var r = WireReader(body, offset: 4)
        switch code {
        case "CNOP": return .noOp
        case "CBYE": return .close
        case "CINN":
            return .enter(x: try r.i16(), y: try r.i16(), sequence: try r.u32(), modifiers: ModifierMask(rawValue: try r.u16()))
        case "COUT": return .leave
        case "CCLP": return .grabClipboard(id: try r.u8(), sequence: try r.u32())
        case "CSEC": return .screensaver(on: try r.u8() != 0)
        case "CROP": return .resetOptions
        case "CIAK": return .infoAcknowledged
        case "CALV": return .keepAlive
        case "DKDN":
            return .keyDown(id: KeyID(rawValue: try r.u16()), modifiers: ModifierMask(rawValue: try r.u16()), button: try r.u16())
        case "DKDL":
            return .keyDownWithLanguage(id: KeyID(rawValue: try r.u16()), modifiers: ModifierMask(rawValue: try r.u16()),
                                        button: try r.u16(), language: try r.string())
        case "DKRP":
            return .keyRepeat(id: KeyID(rawValue: try r.u16()), modifiers: ModifierMask(rawValue: try r.u16()),
                              count: try r.u16(), button: try r.u16())
        case "DKUP":
            return .keyUp(id: KeyID(rawValue: try r.u16()), modifiers: ModifierMask(rawValue: try r.u16()), button: try r.u16())
        case "DMDN": return .mouseDown(button: MouseButton(rawValue: try r.u8()))
        case "DMUP": return .mouseUp(button: MouseButton(rawValue: try r.u8()))
        case "DMMV": return .mouseMove(x: try r.i16(), y: try r.i16())
        case "DMRM": return .mouseRelativeMove(dx: try r.i16(), dy: try r.i16())
        case "DMWM": return .mouseWheel(dx: try r.i16(), dy: try r.i16())
        case "DCLP":
            let id = try r.u8(), seq = try r.u32(), markRaw = try r.u8()
            guard let mark = ClipboardMark(rawValue: markRaw) else {
                // Before 1.6 the whole clipboard came in one message with no mark; Edgehop needs 1.6.
                throw WireError.badHello
            }
            return .clipboard(id: id, sequence: seq, mark: mark, data: try r.stringBytes())
        case "DINF":
            return .info(ScreenInfo(x: try r.i16(), y: try r.i16(), width: try r.i16(), height: try r.i16(),
                                    warpZone: try r.i16(), mouseX: try r.i16(), mouseY: try r.i16()))
        case "DSOP": return .setOptions(try r.u32List())
        case "QINF": return .queryInfo
        case "EICV": return .incompatible(major: try r.u16(), minor: try r.u16())
        case "EBSY": return .busy
        case "EUNK": return .unknownClient
        case "EBAD": return .protocolError
        default: return .unknown(code: code, body: Array(body[4...]))
        }
    }
}

/// Options a server sends with `DSOP`: pairs of a four-letter option code and a value.
public enum ProtocolOption {
    public static func code(_ s: StaticString) -> UInt32 {
        s.withUTF8Buffer { b in b.reduce(UInt32(0)) { $0 << 8 | UInt32($1) } }
    }
    /// Keep-alive interval in milliseconds.
    public static let heartbeat = code("HART")
    /// Caps Lock, Num Lock and Scroll Lock that only report presses (old Macs); unused.
    public static let halfDuplexCapsLock = code("HDCL")
    public static let halfDuplexNumLock = code("HDNL")
    public static let halfDuplexScrollLock = code("HDSL")
    /// Remap a modifier on the client: Shift, Control, Alt, AltGr, Meta, Super.
    public static let modifierMapForShift = code("MMFS")
    public static let modifierMapForControl = code("MMFC")
    public static let modifierMapForAlt = code("MMFA")
    public static let modifierMapForAltGr = code("MMFG")
    public static let modifierMapForMeta = code("MMFM")
    public static let modifierMapForSuper = code("MMFR")
    public static let screensaverSync = code("SSVR")
    public static let relativeMouseMoves = code("MDLT")
    public static let clipboardSharing = code("CLPS")
    public static let clipboardSharingSize = code("CLSZ")

    /// Reads option pairs into a dictionary.
    public static func pairs(_ values: [UInt32]) -> [UInt32: UInt32] {
        var out: [UInt32: UInt32] = [:]
        var i = 0
        while i + 1 < values.count { out[values[i]] = values[i + 1]; i += 2 }
        return out
    }
}
