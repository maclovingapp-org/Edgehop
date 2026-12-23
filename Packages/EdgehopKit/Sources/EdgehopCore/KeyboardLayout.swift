import Foundation

/// macOS virtual key codes (the `kVK_` constants) that are not characters.
public enum MacKey {
    public static let returnKey: UInt16 = 36, tab: UInt16 = 48, space: UInt16 = 49, delete: UInt16 = 51
    public static let escape: UInt16 = 53, rightCommand: UInt16 = 54, command: UInt16 = 55, shift: UInt16 = 56
    public static let capsLock: UInt16 = 57, option: UInt16 = 58, control: UInt16 = 59, rightShift: UInt16 = 60
    public static let rightOption: UInt16 = 61, rightControl: UInt16 = 62, function: UInt16 = 63
    public static let keypadDecimal: UInt16 = 65, keypadMultiply: UInt16 = 67, keypadPlus: UInt16 = 69
    public static let keypadClear: UInt16 = 71, volumeUp: UInt16 = 72, volumeDown: UInt16 = 73, mute: UInt16 = 74
    public static let keypadDivide: UInt16 = 75, keypadEnter: UInt16 = 76, keypadMinus: UInt16 = 78
    public static let keypadEquals: UInt16 = 81
    public static let keypadDigits: [UInt16] = [82, 83, 84, 85, 86, 87, 88, 89, 91, 92]
    public static let jisYen: UInt16 = 93, jisUnderscore: UInt16 = 94, jisKeypadComma: UInt16 = 95
    public static let jisEisu: UInt16 = 102, jisKana: UInt16 = 104
    public static let contextualMenu: UInt16 = 110, help: UInt16 = 114, home: UInt16 = 115, pageUp: UInt16 = 116
    public static let forwardDelete: UInt16 = 117, end: UInt16 = 119, pageDown: UInt16 = 121
    public static let leftArrow: UInt16 = 123, rightArrow: UInt16 = 124, downArrow: UInt16 = 125, upArrow: UInt16 = 126
    /// F1 to F20 in order.
    public static let functionKeys: [UInt16] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]

    public static let modifierKeys: Set<UInt16> = [command, rightCommand, shift, rightShift, option, rightOption,
                                                   control, rightControl, capsLock, function]
}

/// The modifier keys held on the Mac, with left and right told apart.
public struct MacModifiers: OptionSet, Hashable, Sendable {
    public var rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }
    public static let leftShift = MacModifiers(rawValue: 1 << 0)
    public static let rightShift = MacModifiers(rawValue: 1 << 1)
    public static let leftControl = MacModifiers(rawValue: 1 << 2)
    public static let rightControl = MacModifiers(rawValue: 1 << 3)
    public static let leftOption = MacModifiers(rawValue: 1 << 4)
    public static let rightOption = MacModifiers(rawValue: 1 << 5)
    public static let leftCommand = MacModifiers(rawValue: 1 << 6)
    public static let rightCommand = MacModifiers(rawValue: 1 << 7)
    public static let capsLock = MacModifiers(rawValue: 1 << 8)
    public static let function = MacModifiers(rawValue: 1 << 9)

    public static let shift: MacModifiers = [.leftShift, .rightShift]
    public static let control: MacModifiers = [.leftControl, .rightControl]
    public static let option: MacModifiers = [.leftOption, .rightOption]
    public static let command: MacModifiers = [.leftCommand, .rightCommand]

    public var hasShift: Bool { !intersection(.shift).isEmpty }
    public var hasControl: Bool { !intersection(.control).isEmpty }
    public var hasOption: Bool { !intersection(.option).isEmpty }
    public var hasCommand: Bool { !intersection(.command).isEmpty }

    /// The modifier a modifier key sets.
    public static func forKey(_ keyCode: UInt16) -> MacModifiers? {
        switch keyCode {
        case MacKey.shift: .leftShift
        case MacKey.rightShift: .rightShift
        case MacKey.control: .leftControl
        case MacKey.rightControl: .rightControl
        case MacKey.option: .leftOption
        case MacKey.rightOption: .rightOption
        case MacKey.command: .leftCommand
        case MacKey.rightCommand: .rightCommand
        case MacKey.capsLock: .capsLock
        case MacKey.function: .function
        default: nil
        }
    }
}

/// What one key types on the Mac's current keyboard layout.
public enum KeyTranslation: Hashable, Sendable {
    case character(Character)
    /// A dead key, waiting for the next key. Carries the accent it types when followed by Space.
    case deadKey(spacing: Character)
    case nothing
}

/// A key and the modifiers needed to type something with it.
public struct LayoutKeystroke: Hashable, Sendable {
    public var keyCode: UInt16
    public var shift: Bool
    public var option: Bool
    public init(keyCode: UInt16, shift: Bool = false, option: Bool = false) {
        self.keyCode = keyCode; self.shift = shift; self.option = option
    }
}

/// A snapshot of a keyboard layout: what each key types with Shift, Option and Caps Lock, and back.
/// The app fills it from the Mac's current layout; tests use fixtures.
public struct KeyboardLayoutTable: Sendable, Hashable {
    public struct Combo: Hashable, Sendable {
        public var keyCode: UInt16, shift: Bool, option: Bool, capsLock: Bool
        public init(keyCode: UInt16, shift: Bool, option: Bool, capsLock: Bool) {
            self.keyCode = keyCode; self.shift = shift; self.option = option; self.capsLock = capsLock
        }
    }

    public var identifier: String
    public private(set) var translations: [Combo: KeyTranslation] = [:]
    private var reverse: [Character: LayoutKeystroke] = [:]
    private var reverseDead: [Character: LayoutKeystroke] = [:]

    public init(identifier: String, translations: [Combo: KeyTranslation]) {
        self.identifier = identifier
        self.translations = translations
        // Prefer the simplest way to type each character: no modifiers, then Shift, then Option, then both.
        let order: [(Bool, Bool)] = [(false, false), (true, false), (false, true), (true, true)]
        for (shift, option) in order {
            for keyCode in UInt16(0)...127 where !MacKey.modifierKeys.contains(keyCode) && !Self.isKeypad(keyCode) {
                let combo = Combo(keyCode: keyCode, shift: shift, option: option, capsLock: false)
                switch translations[combo] {
                case .character(let c)?:
                    if reverse[c] == nil { reverse[c] = LayoutKeystroke(keyCode: keyCode, shift: shift, option: option) }
                case .deadKey(let s)?:
                    if reverseDead[s] == nil { reverseDead[s] = LayoutKeystroke(keyCode: keyCode, shift: shift, option: option) }
                default: break
                }
            }
        }
    }

    static func isKeypad(_ k: UInt16) -> Bool {
        MacKey.keypadDigits.contains(k) || [MacKey.keypadDecimal, MacKey.keypadMultiply, MacKey.keypadPlus,
                                            MacKey.keypadDivide, MacKey.keypadMinus, MacKey.keypadEquals,
                                            MacKey.keypadEnter, MacKey.keypadClear].contains(k)
    }

    public func translate(keyCode: UInt16, shift: Bool, option: Bool, capsLock: Bool) -> KeyTranslation {
        translations[Combo(keyCode: keyCode, shift: shift, option: option, capsLock: capsLock)]
            ?? translations[Combo(keyCode: keyCode, shift: shift, option: option, capsLock: false)]
            ?? .nothing
    }

    public func keystroke(for c: Character) -> LayoutKeystroke? { reverse[c] }
    public func keystroke(forDeadKey spacing: Character) -> LayoutKeystroke? { reverseDead[spacing] }
}
