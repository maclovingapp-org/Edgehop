import Foundation

/// A key's meaning on the wire. Printable keys are their Unicode character (`a`, `A`, `@`, `é`); other
/// keys use the protocol's private range 0xE000 to 0xEFFF, laid out like X11 keysyms (0xEFxx is X11's
/// 0xFFxx) and, for media keys, like Windows virtual key codes (0xE0xx). Dead keys are the combining
/// accent (0x0300 to 0x036F).
public struct KeyID: RawRepresentable, Hashable, Sendable, CustomStringConvertible {
    public var rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }
    public init(_ raw: UInt16) { rawValue = raw }

    public static let none = KeyID(0)

    // Editing and whitespace
    public static let backspace = KeyID(0xEF08)
    public static let tab = KeyID(0xEF09)
    public static let leftTab = KeyID(0xEE20)
    public static let clear = KeyID(0xEF0B)
    public static let returnKey = KeyID(0xEF0D)
    public static let pause = KeyID(0xEF13)
    public static let scrollLock = KeyID(0xEF14)
    public static let sysReq = KeyID(0xEF15)
    public static let escape = KeyID(0xEF1B)
    public static let delete = KeyID(0xEFFF)
    // Japanese and Korean input keys
    public static let muhenkan = KeyID(0xEF22)
    public static let henkan = KeyID(0xEF23)
    public static let kana = KeyID(0xEF2D)
    public static let eisuToggle = KeyID(0xEF30)
    public static let hangul = KeyID(0xEF31)
    public static let hanja = KeyID(0xEF34)
    // Navigation
    public static let home = KeyID(0xEF50)
    public static let left = KeyID(0xEF51)
    public static let up = KeyID(0xEF52)
    public static let right = KeyID(0xEF53)
    public static let down = KeyID(0xEF54)
    public static let pageUp = KeyID(0xEF55)
    public static let pageDown = KeyID(0xEF56)
    public static let end = KeyID(0xEF57)
    public static let begin = KeyID(0xEF58)
    // Misc functions
    public static let select = KeyID(0xEF60)
    public static let print = KeyID(0xEF61)
    public static let execute = KeyID(0xEF62)
    public static let insert = KeyID(0xEF63)
    public static let undo = KeyID(0xEF65)
    public static let redo = KeyID(0xEF66)
    public static let menu = KeyID(0xEF67)
    public static let find = KeyID(0xEF68)
    public static let cancel = KeyID(0xEF69)
    public static let help = KeyID(0xEF6A)
    public static let breakKey = KeyID(0xEF6B)
    public static let altGr = KeyID(0xEF7E)
    public static let numLock = KeyID(0xEF7F)
    // Keypad
    public static let kpSpace = KeyID(0xEF80)
    public static let kpTab = KeyID(0xEF89)
    public static let kpEnter = KeyID(0xEF8D)
    public static let kpHome = KeyID(0xEF95)
    public static let kpLeft = KeyID(0xEF96)
    public static let kpUp = KeyID(0xEF97)
    public static let kpRight = KeyID(0xEF98)
    public static let kpDown = KeyID(0xEF99)
    public static let kpPageUp = KeyID(0xEF9A)
    public static let kpPageDown = KeyID(0xEF9B)
    public static let kpEnd = KeyID(0xEF9C)
    public static let kpBegin = KeyID(0xEF9D)
    public static let kpInsert = KeyID(0xEF9E)
    public static let kpDelete = KeyID(0xEF9F)
    public static let kpMultiply = KeyID(0xEFAA)
    public static let kpAdd = KeyID(0xEFAB)
    public static let kpSeparator = KeyID(0xEFAC)
    public static let kpSubtract = KeyID(0xEFAD)
    public static let kpDecimal = KeyID(0xEFAE)
    public static let kpDivide = KeyID(0xEFAF)
    public static let kpEqual = KeyID(0xEFBD)
    public static func kp(_ digit: Int) -> KeyID { KeyID(0xEFB0 + UInt16(digit)) }
    /// F1 to F35.
    public static func f(_ n: Int) -> KeyID { KeyID(0xEFBE + UInt16(n - 1)) }
    // Modifiers
    public static let shiftL = KeyID(0xEFE1)
    public static let shiftR = KeyID(0xEFE2)
    public static let controlL = KeyID(0xEFE3)
    public static let controlR = KeyID(0xEFE4)
    public static let capsLock = KeyID(0xEFE5)
    public static let shiftLock = KeyID(0xEFE6)
    public static let metaL = KeyID(0xEFE7)
    public static let metaR = KeyID(0xEFE8)
    public static let altL = KeyID(0xEFE9)
    public static let altR = KeyID(0xEFEA)
    public static let superL = KeyID(0xEFEB)
    public static let superR = KeyID(0xEFEC)
    public static let hyperL = KeyID(0xEFED)
    public static let hyperR = KeyID(0xEFEE)
    // Media and system keys (Windows virtual key code + 0xE000)
    public static let eject = KeyID(0xE001)
    public static let sleep = KeyID(0xE05F)
    public static let browserBack = KeyID(0xE0A6)
    public static let browserForward = KeyID(0xE0A7)
    public static let browserRefresh = KeyID(0xE0A8)
    public static let browserStop = KeyID(0xE0A9)
    public static let browserSearch = KeyID(0xE0AA)
    public static let browserFavorites = KeyID(0xE0AB)
    public static let browserHome = KeyID(0xE0AC)
    public static let volumeMute = KeyID(0xE0AD)
    public static let volumeDown = KeyID(0xE0AE)
    public static let volumeUp = KeyID(0xE0AF)
    public static let mediaNext = KeyID(0xE0B0)
    public static let mediaPrevious = KeyID(0xE0B1)
    public static let mediaStop = KeyID(0xE0B2)
    public static let mediaPlayPause = KeyID(0xE0B3)
    public static let launchMail = KeyID(0xE0B4)
    public static let launchMedia = KeyID(0xE0B5)
    public static let launchApp1 = KeyID(0xE0B6)
    public static let launchApp2 = KeyID(0xE0B7)
    public static let brightnessDown = KeyID(0xE0B8)
    public static let brightnessUp = KeyID(0xE0B9)

    // Dead keys: the combining form of the accent.
    public static let deadGrave = KeyID(0x0300)
    public static let deadAcute = KeyID(0x0301)
    public static let deadCircumflex = KeyID(0x0302)
    public static let deadTilde = KeyID(0x0303)
    public static let deadMacron = KeyID(0x0304)
    public static let deadBreve = KeyID(0x0306)
    public static let deadAbovedot = KeyID(0x0307)
    public static let deadDiaeresis = KeyID(0x0308)
    public static let deadAbovering = KeyID(0x030A)
    public static let deadDoubleacute = KeyID(0x030B)
    public static let deadCaron = KeyID(0x030C)
    public static let deadCedilla = KeyID(0x0327)
    public static let deadOgonek = KeyID(0x0328)

    /// True for keys in the protocol's private range (not a character).
    public var isSpecial: Bool { rawValue >= 0xE000 && rawValue <= 0xEFFF }
    public var isDeadKey: Bool { rawValue >= 0x0300 && rawValue <= 0x036F }
    public var isModifier: Bool { rawValue >= 0xEFE1 && rawValue <= 0xEFEE || self == .altGr }
    /// The character for printable keys.
    public var character: Character? {
        guard !isSpecial, !isDeadKey, rawValue >= 0x20, let scalar = Unicode.Scalar(rawValue) else { return nil }
        return Character(scalar)
    }

    /// The spacing accent a dead key types when followed by Space, and back.
    public static let deadKeySpacing: [KeyID: Character] = [
        .deadGrave: "`", .deadAcute: "´", .deadCircumflex: "^", .deadTilde: "~", .deadMacron: "¯",
        .deadBreve: "˘", .deadAbovedot: "˙", .deadDiaeresis: "¨", .deadAbovering: "˚",
        .deadDoubleacute: "˝", .deadCaron: "ˇ", .deadCedilla: "¸", .deadOgonek: "˛",
    ]
    public static func deadKey(forSpacingAccent c: Character) -> KeyID? {
        if c == "'" { return .deadAcute }
        if c == "\"" { return .deadDiaeresis }
        return deadKeySpacing.first { $0.value == c }?.key
    }

    public var description: String {
        if let c = character { return "'\(c)'" }
        return String(format: "0x%04X", rawValue)
    }
}

/// Which modifiers are held, as the protocol encodes them.
public struct ModifierMask: OptionSet, Hashable, Sendable, CustomStringConvertible {
    public var rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }

    public static let shift = ModifierMask(rawValue: 0x0001)
    public static let control = ModifierMask(rawValue: 0x0002)
    public static let alt = ModifierMask(rawValue: 0x0004)
    public static let meta = ModifierMask(rawValue: 0x0008)
    public static let `super` = ModifierMask(rawValue: 0x0010)
    public static let altGr = ModifierMask(rawValue: 0x0020)
    public static let level5Lock = ModifierMask(rawValue: 0x0040)
    public static let capsLock = ModifierMask(rawValue: 0x1000)
    public static let numLock = ModifierMask(rawValue: 0x2000)
    public static let scrollLock = ModifierMask(rawValue: 0x4000)

    /// The modifiers a person holds down (not the locks).
    public static let held: ModifierMask = [.shift, .control, .alt, .meta, .super, .altGr]
    public static let locks: ModifierMask = [.capsLock, .numLock, .scrollLock]

    public var description: String {
        var parts: [String] = []
        if contains(.shift) { parts.append("Shift") }
        if contains(.control) { parts.append("Control") }
        if contains(.alt) { parts.append("Alt") }
        if contains(.meta) { parts.append("Meta") }
        if contains(.super) { parts.append("Super") }
        if contains(.altGr) { parts.append("AltGr") }
        if contains(.capsLock) { parts.append("CapsLock") }
        if contains(.numLock) { parts.append("NumLock") }
        if contains(.scrollLock) { parts.append("ScrollLock") }
        return parts.isEmpty ? "none" : parts.joined(separator: "+")
    }
}

/// A mouse button on the wire.
public struct MouseButton: RawRepresentable, Hashable, Sendable {
    public var rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let left = MouseButton(rawValue: 1)
    public static let middle = MouseButton(rawValue: 2)
    public static let right = MouseButton(rawValue: 3)
    /// Back and forward on most mice.
    public static let extra1 = MouseButton(rawValue: 4)
    public static let extra2 = MouseButton(rawValue: 5)
}

/// One notch of a scroll wheel on the wire.
public let wheelNotch: Int16 = 120
