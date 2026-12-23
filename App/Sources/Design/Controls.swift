import SwiftUI

// Edgehop's controls, drawn in the chalk look. They are still real SwiftUI controls: keyboard focus, VoiceOver
// roles and values, and disabled states come from the system.

/// Buttons: a filled yellow-chalk primary, an outlined secondary, a red destructive, and a quiet borderless one.
struct ChalkButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, destructive, quiet }
    var kind: Kind = .secondary
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let fg: Color = switch kind {
        case .primary: Palette.onYellow
        case .secondary, .quiet: Palette.chalk
        case .destructive: Palette.bad
        }
        configuration.label
            .font(TextRole.bodyStrong)
            .foregroundStyle(fg)
            .padding(.horizontal, kind == .quiet ? Space.s : Space.m)
            .frame(minHeight: Space.control)
            .background {
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .fill(kind == .primary ? Palette.yellowFill : (configuration.isPressed ? Palette.selectedWash : .clear))
            }
            .overlay {
                if kind == .secondary || kind == .destructive {
                    RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                        .strokeBorder(kind == .destructive ? Palette.bad : Palette.line, lineWidth: Stroke.control)
                }
            }
            .opacity(isEnabled ? (configuration.isPressed ? 0.82 : 1) : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: Radius.control))
            .animation(Motion.choose(Motion.quick, reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == ChalkButtonStyle {
    static var chalk: ChalkButtonStyle { ChalkButtonStyle() }
    static var chalkPrimary: ChalkButtonStyle { ChalkButtonStyle(kind: .primary) }
    static var chalkDestructive: ChalkButtonStyle { ChalkButtonStyle(kind: .destructive) }
    static var chalkQuiet: ChalkButtonStyle { ChalkButtonStyle(kind: .quiet) }
}

/// A switch: a chalk-outlined track; on, it fills with yellow chalk.
struct ChalkToggleStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                configuration.label
                    .font(TextRole.body)
                    .foregroundStyle(Palette.chalk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule().fill(configuration.isOn ? Palette.yellowFill : .clear)
                    Capsule().strokeBorder(configuration.isOn ? Palette.yellowFill : Palette.line, lineWidth: Stroke.control)
                    Circle()
                        .fill(configuration.isOn ? Palette.onYellow : Palette.chalk)
                        .frame(width: 14, height: 14)
                        .padding(3)
                }
                .frame(width: 36, height: 20)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.45)
        .animation(Motion.choose(Motion.quick, reduceMotion: reduceMotion), value: configuration.isOn)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}

extension ToggleStyle where Self == ChalkToggleStyle {
    static var chalk: ChalkToggleStyle { ChalkToggleStyle() }
}

/// Two to four side-by-side choices. The chosen one is underlined in yellow chalk and filled.
struct ChalkSegmented<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    var label: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var ns

    var body: some View {
        HStack(spacing: Space.xxs) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let on = option.0 == selection
                Button {
                    withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { selection = option.0 }
                } label: {
                    Text(option.1)
                        .font(on ? TextRole.bodyStrong : TextRole.body)
                        .foregroundStyle(on ? Palette.chalk : Palette.chalk2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .padding(.horizontal, Space.m)
                        .frame(maxWidth: .infinity, minHeight: Space.control - 4)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: Radius.control - 2, style: .continuous)
                                    .fill(Palette.raised)
                                    .overlay(alignment: .bottom) {
                                        Capsule().fill(Palette.yellow).frame(height: 2).padding(.horizontal, Space.m)
                                    }
                                    .matchedGeometryEffect(id: "segment", in: ns)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.1)
                .accessibilityAddTraits(on ? [.isSelected] : [])
            }
        }
        .padding(Space.xxs)
        .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(Palette.line, lineWidth: Stroke.control))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// A text field in the chalk look.
struct ChalkField: View {
    let label: String
    @Binding var text: String
    var prompt: String = ""
    var monospaced = false
    @FocusState private var focused: Bool

    var body: some View {
        TextField(label, text: $text, prompt: Text(prompt).foregroundStyle(Palette.chalk3))
            .textFieldStyle(.plain)
            .font(monospaced ? TextRole.number : TextRole.body)
            .foregroundStyle(Palette.chalk)
            .focused($focused)
            .padding(.horizontal, Space.s)
            .frame(height: Space.control)
            .background(RoundedRectangle(cornerRadius: Radius.control, style: .continuous).fill(Palette.raised))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .strokeBorder(focused ? Palette.focus : Palette.line, lineWidth: focused ? Stroke.focus : Stroke.control)
            }
            .labelsHidden()
            .accessibilityLabel(label)
    }
}

/// A labelled row: the label on the left, the control on the right.
struct FieldRow<Content: View>: View {
    let label: String
    var hint: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(label).font(TextRole.captionStrong).foregroundStyle(Palette.chalk2)
            content
            if let hint {
                Text(hint).font(TextRole.caption).foregroundStyle(Palette.chalk3).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A panel section with a heading.
struct ChalkSection<Content: View>: View {
    let title: String
    var glyph: Glyph? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.s) {
                if let glyph { GlyphView(glyph: glyph, size: 14, color: Palette.chalk2) }
                Text(title).font(TextRole.heading).foregroundStyle(Palette.chalk)
                    .accessibilityAddTraits(.isHeader)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A connection state, as a dot and words. Colour never carries the meaning alone.
struct StatusBadge: View {
    enum Tone { case good, waiting, bad, off }
    let tone: Tone
    let text: String

    var body: some View {
        HStack(spacing: Space.xs + 2) {
            Group {
                switch tone {
                case .good: Circle().fill(Palette.good)
                case .waiting: Circle().strokeBorder(Palette.warning, lineWidth: 2)
                case .bad: GlyphView(glyph: .warning, size: 11, color: Palette.bad)
                case .off: Circle().strokeBorder(Palette.line, lineWidth: 1.5)
                }
            }
            .frame(width: 9, height: 9)
            if !text.isEmpty {
                Text(text).font(TextRole.caption).foregroundStyle(tone == .bad ? Palette.bad : Palette.chalk2)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A key cap for showing shortcuts.
struct KeyCaps: View {
    let keys: [String]
    var body: some View {
        HStack(spacing: Space.xxs) {
            ForEach(keys, id: \.self) { k in
                Text(k)
                    .font(TextRole.captionStrong)
                    .foregroundStyle(Palette.chalk)
                    .frame(minWidth: 20, minHeight: 20)
                    .padding(.horizontal, 3)
                    .background(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.line, lineWidth: 1.2))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(keys.joined(separator: " "))
    }
}

/// A short list of exclusive choices, one per line, for options whose names are too long for a segmented
/// control. The chosen one has a filled yellow-chalk dot.
struct ChalkRadioGroup<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    var label: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let on = option.0 == selection
                Button { selection = option.0 } label: {
                    HStack(spacing: Space.s) {
                        ZStack {
                            Circle().strokeBorder(on ? Palette.yellowFill : Palette.line, lineWidth: Stroke.control)
                            if on { Circle().fill(Palette.yellowFill).padding(4) }
                        }
                        .frame(width: 16, height: 16)
                        Text(option.1).font(on ? TextRole.bodyStrong : TextRole.body).foregroundStyle(Palette.chalk)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 24)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.1)
                .accessibilityAddTraits(on ? [.isSelected] : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

extension View {
    /// A visible focus ring in blue chalk around a custom control.
    func chalkFocusRing(_ on: Bool, radius: CGFloat = Radius.control) -> some View {
        overlay {
            if on {
                RoundedRectangle(cornerRadius: radius + 2, style: .continuous)
                    .strokeBorder(Palette.focus, lineWidth: Stroke.focus)
                    .padding(-3)
            }
        }
    }
}
