import EdgehopProtocol
import Foundation

/// Keys that mean the same on every system, by Mac key code.
enum SpecialKeys {
    static let macToWire: [UInt16: KeyID] = {
        var m: [UInt16: KeyID] = [
            MacKey.returnKey: .returnKey, MacKey.tab: .tab, MacKey.delete: .backspace, MacKey.escape: .escape,
            MacKey.forwardDelete: .delete, MacKey.home: .home, MacKey.end: .end, MacKey.pageUp: .pageUp,
            MacKey.pageDown: .pageDown, MacKey.leftArrow: .left, MacKey.rightArrow: .right, MacKey.upArrow: .up,
            MacKey.downArrow: .down, MacKey.help: .insert, MacKey.contextualMenu: .menu,
            MacKey.keypadDecimal: .kpDecimal, MacKey.keypadMultiply: .kpMultiply, MacKey.keypadPlus: .kpAdd,
            MacKey.keypadDivide: .kpDivide, MacKey.keypadMinus: .kpSubtract, MacKey.keypadEquals: .kpEqual,
            MacKey.keypadEnter: .kpEnter, MacKey.keypadClear: .numLock,
            MacKey.jisEisu: .eisuToggle, MacKey.jisKana: .kana,
            MacKey.volumeUp: .volumeUp, MacKey.volumeDown: .volumeDown, MacKey.mute: .volumeMute,
        ]
        for (i, code) in MacKey.keypadDigits.enumerated() { m[code] = .kp(i) }
        for (i, code) in MacKey.functionKeys.enumerated() { m[code] = .f(i + 1) }
        // F13 to F15 sit where a PC keyboard has Print Screen, Scroll Lock and Pause.
        m[105] = .print; m[107] = .scrollLock; m[113] = .pause
        return m
    }()

    static let wireToMac: [KeyID: UInt16] = {
        var m: [KeyID: UInt16] = [:]
        for (code, id) in macToWire { m[id] = code }
        // Keys a PC has that a Mac doesn't, sent to their nearest Mac key.
        m[.kpHome] = MacKey.home; m[.kpEnd] = MacKey.end; m[.kpPageUp] = MacKey.pageUp; m[.kpPageDown] = MacKey.pageDown
        m[.kpLeft] = MacKey.leftArrow; m[.kpRight] = MacKey.rightArrow; m[.kpUp] = MacKey.upArrow; m[.kpDown] = MacKey.downArrow
        m[.kpInsert] = MacKey.help; m[.kpDelete] = MacKey.forwardDelete; m[.kpBegin] = MacKey.keypadDigits[5]
        m[.kpSeparator] = MacKey.keypadDecimal; m[.kpSpace] = MacKey.space; m[.kpTab] = MacKey.tab
        m[.leftTab] = MacKey.tab; m[.clear] = MacKey.keypadClear; m[.henkan] = MacKey.jisKana; m[.muhenkan] = MacKey.jisEisu
        m[.f(13)] = 105; m[.f(14)] = 107; m[.f(15)] = 113
        return m
    }()

    /// Media and system keys, which macOS delivers as "system defined" events rather than key codes.
    /// Keyed by the `NX_KEYTYPE_` value.
    static let mediaToWire: [Int: KeyID] = [
        0: .volumeUp, 1: .volumeDown, 2: .brightnessUp, 3: .brightnessDown, 7: .volumeMute,
        14: .eject, 16: .mediaPlayPause, 17: .mediaNext, 18: .mediaPrevious, 19: .mediaNext, 20: .mediaPrevious,
    ]
    static let wireToMedia: [KeyID: Int] = [
        .volumeUp: 0, .volumeDown: 1, .brightnessUp: 2, .brightnessDown: 3, .volumeMute: 7, .eject: 14,
        .mediaPlayPause: 16, .mediaNext: 17, .mediaPrevious: 18, .mediaStop: 16,
    ]
}

/// Turns the Mac's key events into protocol key messages for one other computer.
public struct OutgoingKeyMapper: Sendable {
    public var options: KeyboardOptions
    public var layout: KeyboardLayoutTable
    /// What each held Mac key was sent as, so its release says the same thing.
    private var pressed: [UInt16: KeyID] = [:]

    public init(options: KeyboardOptions, layout: KeyboardLayoutTable) {
        self.options = options
        self.layout = layout
    }

    /// Media keys use buttons above the Mac's key code range so they never clash with a real key.
    public static func mediaButton(_ nxKeyType: Int) -> UInt16 { UInt16(0x200 + nxKeyType) }
    /// The protocol's button for a Mac key: the key code plus one, since 0 means "no button".
    public static func button(for keyCode: UInt16) -> UInt16 { keyCode + 1 }

    /// The protocol modifiers for the Mac's held modifiers.
    public func mask(for m: MacModifiers, optionTypesCharacter: Bool = false) -> ModifierMask {
        var mask: ModifierMask = []
        if m.hasShift { mask.insert(.shift) }
        if m.contains(.capsLock) { mask.insert(.capsLock) }
        switch options.commandControl {
        case .swapped:
            if m.hasCommand { mask.insert(.control) }
            if m.hasControl { mask.insert(.super) }
        case .asLabelled:
            if m.hasCommand { mask.insert(.super) }
            if m.hasControl { mask.insert(.control) }
        }
        if optionTypesCharacter {
            mask.insert(.altGr)
            // A left Option that still acts as Alt stays Alt.
            if options.optionKeys == .rightTypesCharacters && m.contains(.leftOption) { mask.insert(.alt) }
        } else {
            if m.contains(.leftOption) { mask.insert(.alt) }
            if m.contains(.rightOption) {
                mask.insert(options.optionKeys == .rightTypesCharacters ? .altGr : .alt)
            }
        }
        return mask
    }

    /// The protocol key a modifier key is sent as.
    public func modifierKeyID(_ keyCode: UInt16) -> KeyID? {
        let swapped = options.commandControl == .swapped
        switch keyCode {
        case MacKey.shift: return .shiftL
        case MacKey.rightShift: return .shiftR
        case MacKey.control: return swapped ? .superL : .controlL
        case MacKey.rightControl: return swapped ? .superR : .controlR
        case MacKey.command: return swapped ? .controlL : .superL
        case MacKey.rightCommand: return swapped ? .controlR : .superR
        case MacKey.option: return .altL
        case MacKey.rightOption: return options.optionKeys == .rightTypesCharacters ? .altGr : .altR
        case MacKey.capsLock: return .capsLock
        default: return nil
        }
    }

    /// What a non-modifier Mac key means with these modifiers, and whether Option went into typing it.
    public func keyID(for keyCode: UInt16, modifiers m: MacModifiers) -> (KeyID, optionTyped: Bool)? {
        if let special = SpecialKeys.macToWire[keyCode] { return (special, false) }
        let shortcut = m.hasCommand || m.hasControl
        let optionTypes: Bool = {
            guard !shortcut else { return false }
            switch options.optionKeys {
            case .alt: return false
            case .rightTypesCharacters: return m.contains(.rightOption)
            case .typesCharacters: return m.hasOption
            }
        }()
        func id(for t: KeyTranslation) -> KeyID? {
            switch t {
            case .character(let c):
                guard let scalar = c.unicodeScalars.first, c.unicodeScalars.count == 1,
                      scalar.value >= 0x20, scalar.value != 0x7F, scalar.value < 0xE000 else { return nil }
                return KeyID(UInt16(scalar.value))
            case .deadKey(let spacing):
                return KeyID.deadKey(forSpacingAccent: spacing)
            case .nothing:
                return nil
            }
        }
        let caps = m.contains(.capsLock) && !shortcut
        if optionTypes, let k = id(for: layout.translate(keyCode: keyCode, shift: m.hasShift, option: true, capsLock: caps)) {
            return (k, true)
        }
        if let k = id(for: layout.translate(keyCode: keyCode, shift: m.hasShift, option: false, capsLock: caps)) {
            return (k, false)
        }
        if let k = id(for: layout.translate(keyCode: keyCode, shift: false, option: false, capsLock: false)) {
            return (k, false)
        }
        return nil
    }

    /// Messages for a key press, repeat or release. Returns nothing for keys with no meaning elsewhere (Fn).
    public mutating func keyEvent(keyCode: UInt16, down: Bool, isRepeat: Bool = false, modifiers m: MacModifiers) -> [Message] {
        let button = Self.button(for: keyCode)
        if !down {
            guard let id = pressed.removeValue(forKey: keyCode) else { return [] }
            return [.keyUp(id: id, modifiers: mask(for: m), button: button)]
        }
        if isRepeat, let id = pressed[keyCode] {
            return [.keyRepeat(id: id, modifiers: mask(for: m), count: 1, button: button)]
        }
        guard let (id, optionTyped) = keyID(for: keyCode, modifiers: m) else { return [] }
        if let previous = pressed[keyCode] {
            // A press without its release (the release went to another app): release it first.
            pressed[keyCode] = id
            return [.keyUp(id: previous, modifiers: mask(for: m), button: button),
                    .keyDown(id: id, modifiers: mask(for: m, optionTypesCharacter: optionTyped), button: button)]
        }
        pressed[keyCode] = id
        return [.keyDown(id: id, modifiers: mask(for: m, optionTypesCharacter: optionTyped), button: button)]
    }

    /// Messages for a modifier key changing. `after` is the state after the change.
    public mutating func modifierChanged(keyCode: UInt16, after m: MacModifiers) -> [Message] {
        guard let flag = MacModifiers.forKey(keyCode), let id = modifierKeyID(keyCode) else { return [] }
        let button = Self.button(for: keyCode)
        if keyCode == MacKey.capsLock {
            // Caps Lock reports its toggled state; tap it once either way.
            return [.keyDown(id: id, modifiers: mask(for: m), button: button), .keyUp(id: id, modifiers: mask(for: m), button: button)]
        }
        if m.contains(flag) {
            pressed[keyCode] = id
            return [.keyDown(id: id, modifiers: mask(for: m), button: button)]
        } else {
            pressed.removeValue(forKey: keyCode)
            return [.keyUp(id: id, modifiers: mask(for: m), button: button)]
        }
    }

    /// Messages for a media key (`NX_KEYTYPE_` value).
    public func mediaKey(_ nxKeyType: Int, down: Bool, modifiers m: MacModifiers) -> [Message] {
        guard let id = SpecialKeys.mediaToWire[nxKeyType] else { return [] }
        let button = Self.mediaButton(nxKeyType)
        return [down ? .keyDown(id: id, modifiers: mask(for: m), button: button)
                     : .keyUp(id: id, modifiers: mask(for: m), button: button)]
    }

    /// Releases for every key still held, for leaving a computer or losing the connection.
    public mutating func releaseAll(modifiers m: MacModifiers = []) -> [Message] {
        defer { pressed.removeAll() }
        return pressed.sorted { $0.key < $1.key }.map { .keyUp(id: $0.value, modifiers: [], button: Self.button(for: $0.key)) }
    }

    public var heldKeyCount: Int { pressed.count }
}

/// What to post on the Mac for one received key message.
public enum MacKeystroke: Equatable, Sendable {
    /// A key press or release with these modifiers held. `text` overrides the typed text for characters the
    /// layout can't type.
    case key(keyCode: UInt16, down: Bool, modifiers: MacModifiers, text: String?)
    /// A modifier key changing; `modifiers` is the state after.
    case modifier(keyCode: UInt16, down: Bool, modifiers: MacModifiers)
    /// A media or system key (`NX_KEYTYPE_` value).
    case media(nxKeyType: Int, down: Bool)
}

/// Turns received key messages into Mac keystrokes, and remembers what is held so a lost connection can
/// release everything.
public struct IncomingKeyMapper: Sendable {
    public var options: KeyboardOptions
    public var layout: KeyboardLayoutTable
    /// What each of the other computer's buttons was posted as.
    private var pressed: [UInt16: MacKeystroke] = [:]
    /// Modifiers held by modifier-key presses from the other computer.
    public private(set) var heldModifiers: MacModifiers = []

    public init(options: KeyboardOptions, layout: KeyboardLayoutTable) {
        self.options = options
        self.layout = layout
    }

    /// The Mac key a protocol modifier key presses.
    public func macModifierKey(_ id: KeyID) -> UInt16? {
        let swapped = options.commandControl == .swapped
        switch id {
        case .shiftL: return MacKey.shift
        case .shiftR: return MacKey.rightShift
        case .controlL: return swapped ? MacKey.command : MacKey.control
        case .controlR: return swapped ? MacKey.rightCommand : MacKey.rightControl
        case .superL, .metaL, .hyperL: return swapped ? MacKey.control : MacKey.command
        case .superR, .metaR, .hyperR: return swapped ? MacKey.rightControl : MacKey.rightCommand
        case .altL: return MacKey.option
        case .altR, .altGr: return MacKey.rightOption
        case .capsLock, .shiftLock: return MacKey.capsLock
        default: return nil
        }
    }

    /// The Mac modifiers for a protocol mask. AltGr, or Control and Alt together (how Windows reports AltGr),
    /// becomes Option alone.
    public func macModifiers(for mask: ModifierMask) -> MacModifiers {
        var m: MacModifiers = []
        let altGrLike = mask.contains(.altGr) || (mask.contains(.control) && mask.contains(.alt))
        if mask.contains(.shift) { m.insert(.leftShift) }
        if mask.contains(.capsLock) { m.insert(.capsLock) }
        if altGrLike {
            m.insert(.rightOption)
            return m
        }
        if mask.contains(.alt) { m.insert(.leftOption) }
        let swapped = options.commandControl == .swapped
        if mask.contains(.control) { m.insert(swapped ? .leftCommand : .leftControl) }
        if mask.contains(.super) || mask.contains(.meta) { m.insert(swapped ? .leftControl : .leftCommand) }
        return m
    }

    public mutating func keyDown(_ id: KeyID, mask: ModifierMask, button: UInt16) -> [MacKeystroke] {
        if pressed[button] != nil { return keyUp(id, mask: mask, button: button) + keyDown(id, mask: mask, button: button, fresh: true) }
        return keyDown(id, mask: mask, button: button, fresh: true)
    }

    private mutating func keyDown(_ id: KeyID, mask: ModifierMask, button: UInt16, fresh: Bool) -> [MacKeystroke] {
        if let code = macModifierKey(id) {
            guard let flag = MacModifiers.forKey(code) else { return [] }
            if code == MacKey.capsLock {
                heldModifiers.formSymmetricDifference(.capsLock)
                return [.modifier(keyCode: code, down: true, modifiers: heldModifiers)]
            }
            heldModifiers.insert(flag)
            let stroke = MacKeystroke.modifier(keyCode: code, down: true, modifiers: heldModifiers)
            pressed[button] = stroke
            return [stroke]
        }
        if let media = SpecialKeys.wireToMedia[id] {
            let stroke = MacKeystroke.media(nxKeyType: media, down: true)
            pressed[button] = stroke
            return [stroke]
        }
        guard let stroke = keystroke(for: id, mask: mask) else { return [] }
        pressed[button] = stroke
        return [stroke]
    }

    /// The Mac key press for a non-modifier key.
    public func keystroke(for id: KeyID, mask: ModifierMask) -> MacKeystroke? {
        let held = macModifiers(for: mask)
        if let code = SpecialKeys.wireToMac[id] {
            return .key(keyCode: code, down: true, modifiers: held, text: nil)
        }
        if id.isDeadKey {
            guard let spacing = KeyID.deadKeySpacing[id], let s = layout.keystroke(forDeadKey: spacing) else { return nil }
            return .key(keyCode: s.keyCode, down: true, modifiers: Self.modifiers(s), text: nil)
        }
        guard let c = id.character else { return nil }
        if c == " " { return .key(keyCode: MacKey.space, down: true, modifiers: held, text: nil) }
        let isShortcut = held.hasCommand || held.hasControl
        if isShortcut {
            // A shortcut: press the key that types the base character, with the shortcut's modifiers.
            let base = Character(String(c).lowercased())
            if let s = layout.keystroke(for: base) ?? layout.keystroke(for: c) {
                var m = held
                if s.shift { m.insert(.leftShift) }
                return .key(keyCode: s.keyCode, down: true, modifiers: m, text: nil)
            }
            return nil
        }
        if let s = layout.keystroke(for: c) {
            var m = Self.modifiers(s)
            // Alt held on the other computer (a menu key on Windows) is Option here, as typing it would be.
            if held.contains(.leftOption) && !s.option { m.insert(.leftOption) }
            if held.contains(.capsLock) { m.insert(.capsLock) }
            return .key(keyCode: s.keyCode, down: true, modifiers: m, text: nil)
        }
        // Not on this layout: type it directly.
        return .key(keyCode: 0, down: true, modifiers: [], text: String(c))
    }

    private static func modifiers(_ s: LayoutKeystroke) -> MacModifiers {
        var m: MacModifiers = []
        if s.shift { m.insert(.leftShift) }
        if s.option { m.insert(.leftOption) }
        return m
    }

    public mutating func keyRepeat(_ id: KeyID, mask: ModifierMask, count: UInt16, button: UInt16) -> [MacKeystroke] {
        guard let stroke = pressed[button], case .key = stroke else { return [] }
        return Array(repeating: stroke, count: Int(min(count, 32)))
    }

    public mutating func keyUp(_ id: KeyID, mask: ModifierMask, button: UInt16) -> [MacKeystroke] {
        guard let stroke = pressed.removeValue(forKey: button) else {
            // Caps Lock toggles on press; its release has nothing to undo.
            return []
        }
        switch stroke {
        case let .key(code, _, m, text):
            return [.key(keyCode: code, down: false, modifiers: m, text: text)]
        case let .modifier(code, _, _):
            if let flag = MacModifiers.forKey(code) { heldModifiers.remove(flag) }
            return [.modifier(keyCode: code, down: false, modifiers: heldModifiers)]
        case let .media(type, _):
            return [.media(nxKeyType: type, down: false)]
        }
    }

    /// Releases everything still held: on leaving this Mac, a lost connection or a stop.
    public mutating func releaseAll() -> [MacKeystroke] {
        var out: [MacKeystroke] = []
        for (button, stroke) in pressed.sorted(by: { $0.key < $1.key }) {
            if case .modifier = stroke { continue }
            out += keyUp(.none, mask: [], button: button)
        }
        for (button, _) in pressed.sorted(by: { $0.key < $1.key }) {
            out += keyUp(.none, mask: [], button: button)
        }
        heldModifiers.remove(MacModifiers(rawValue: ~MacModifiers.capsLock.rawValue))
        return out
    }

    public var heldKeyCount: Int { pressed.count }
}
