import EdgehopCore
import SwiftUI

/// The desk plan: a slate with every screen drawn in chalk, to scale, where it sits on the desk. Drag a
/// computer to where it really is; where two screens meet, a yellow doorway shows where the pointer crosses.
struct DeskCanvas: View {
    @Bindable var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @FocusState private var focused: Bool
    @State private var drag: DragState?

    struct DragState: Equatable {
        var target: Target
        var start: DeskPoint
        var current: DeskPoint
        var valid: DeskPoint
    }

    enum Target: Hashable { case mac, peer(PeerID) }

    /// The mapping from desk units to view points, fitted to the canvas.
    struct Fit {
        var scale: Double
        var offset: CGPoint
        var deskOrigin: DeskPoint
        func point(_ p: DeskPoint) -> CGPoint {
            CGPoint(x: (p.x - deskOrigin.x) * scale + offset.x, y: (p.y - deskOrigin.y) * scale + offset.y)
        }
        func rect(_ r: DeskRect) -> CGRect {
            let o = point(r.origin)
            return CGRect(x: o.x, y: o.y, width: r.width * scale, height: r.height * scale)
        }
    }

    /// The layout being shown: the saved one, with a drag in progress applied.
    private var shownLayout: DeskLayout {
        var l = model.layout
        guard let drag else { return l }
        switch drag.target {
        case .mac: l.macOrigin = drag.valid
        case .peer(let id): l.updatePeer(id) { $0.origin = drag.valid }
        }
        return l
    }

    var body: some View {
        GeometryReader { geo in
            let layout = shownLayout
            let fit = Self.fit(model.layout, in: geo.size)
            ZStack(alignment: .topLeading) {
                Palette.slate
                grid(fit: fit, size: geo.size)
                ForEach(layout.macDisplays, id: \.id) { d in
                    macScreen(d, layout: layout, fit: fit)
                }
                ForEach(layout.peers) { p in
                    peerScreen(p, fit: fit)
                }
                doorways(layout: layout, fit: fit)
                    .allowsHitTesting(false)
                if model.settings.role == .secondary {
                    secondaryHint.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(Space.xl)
                } else if model.layout.peers.isEmpty {
                    emptyHint.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(Space.xl)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { model.selection = nil }
            .clipped()
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .overlay { if focused { Rectangle().strokeBorder(Palette.focus, lineWidth: Stroke.focus) } }
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
            nudge(press.key, by: press.modifiers.contains(.shift) ? 1 : 10)
            return .handled
        }
        .onKeyPress(.tab) {
            // Tab moves through the computers, then on out of the plan to the inspector.
            cycleSelection() ? .handled : .ignored
        }
        .onDeleteCommand {
            if let s = model.selection { model.removeComputer(s) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Desk plan")
        .accessibilityHint("Use Tab to choose a computer and the arrow keys to move it.")
    }

    // MARK: Drawing

    private func grid(fit: Fit, size: CGSize) -> some View {
        Canvas { ctx, _ in
            // A faint chalk dot every 200 desk points, like a ruled slate.
            let step = 200 * fit.scale
            guard step > 8 else { return }
            let start = CGPoint(x: fit.offset.x.truncatingRemainder(dividingBy: step), y: fit.offset.y.truncatingRemainder(dividingBy: step))
            var path = Path()
            var x = start.x
            while x < size.width {
                var y = start.y
                while y < size.height {
                    path.addEllipse(in: CGRect(x: x - 0.75, y: y - 0.75, width: 1.5, height: 1.5))
                    y += step
                }
                x += step
            }
            ctx.fill(path, with: .color(Palette.chalk3.opacity(0.35)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func macScreen(_ d: MacDisplay, layout: DeskLayout, fit: Fit) -> some View {
        let r = fit.rect(layout.deskFrame(of: d))
        let active = (model.pointerOn == nil && model.settings.role == .main) || (model.settings.role == .secondary && model.controlledByServer)
        let selected = model.selection == nil
        let isFirst = d.id == layout.macDisplays.first?.id
        return ScreenTile(title: isFirst ? "This Mac" : d.name, subtitle: isFirst ? model.settings.screenName : nil,
                          detail: "\(Int(d.frame.width)) × \(Int(d.frame.height)) points",
                          status: nil, active: active, selected: selected, dimmed: false, isMac: true)
            .frame(width: r.width, height: r.height)
            .offset(x: r.minX, y: r.minY)
            .gesture(dragGesture(.mac, fit: fit))
            .onTapGesture { model.selection = nil }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(isFirst ? "This Mac, \(model.settings.screenName)" : d.name)
            .accessibilityValue("\(Int(d.frame.width)) by \(Int(d.frame.height)) points\(active ? ", pointer here" : "")")
            .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }

    private func peerScreen(_ p: PeerScreen, fit: Fit) -> some View {
        let r = fit.rect(p.deskFrame)
        let state = model.state(of: p)
        let status: StatusBadge = switch state.phase {
        case .connected: StatusBadge(tone: .good, text: "Connected")
        case .waiting: StatusBadge(tone: model.settings.role == .main ? .waiting : .off, text: model.settings.role == .main ? "Waiting" : "Not in use")
        case .refused: StatusBadge(tone: .bad, text: "Refused")
        }
        let active = model.pointerOn == p.id
        let selected = model.selection == p.id
        return ScreenTile(title: p.name, subtitle: nil,
                          detail: p.sizeIsKnown ? "\(p.pixelWidth) × \(p.pixelHeight)" : "Size not reported yet",
                          status: status, active: active, selected: selected, dimmed: state.phase != .connected, isMac: false)
            .frame(width: r.width, height: r.height)
            .offset(x: r.minX, y: r.minY)
            .gesture(dragGesture(.peer(p.id), fit: fit))
            .onTapGesture { model.selection = p.id }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(p.name)
            .accessibilityValue("\(status.text)\(active ? ", pointer here" : "")")
            .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
            .accessibilityAction { model.selection = p.id }
    }

    private func doorways(layout: DeskLayout, fit: Fit) -> some View {
        Canvas { ctx, _ in
            for d in layout.doorways {
                // Each doorway appears twice (once from each side); draw it from the left or top pane only.
                guard d.side == .right || d.side == .bottom else { continue }
                let guarded = d.span.guarded(layout.cornerGuard, near: layout.deskFrame(of: d.from)?.span(of: d.side) ?? d.span) ?? d.span
                var path = Path()
                if d.side.isVertical {
                    path.move(to: fit.point(DeskPoint(x: d.coordinate, y: guarded.start)))
                    path.addLine(to: fit.point(DeskPoint(x: d.coordinate, y: guarded.end)))
                } else {
                    path.move(to: fit.point(DeskPoint(x: guarded.start, y: d.coordinate)))
                    path.addLine(to: fit.point(DeskPoint(x: guarded.end, y: d.coordinate)))
                }
                ctx.stroke(path, with: .color(model.locked ? Palette.line : Palette.yellow),
                           style: StrokeStyle(lineWidth: Stroke.doorway, lineCap: .butt, dash: model.locked ? [2, 6] : Stroke.doorwayDash))
            }
        }
        .accessibilityHidden(true)
    }

    /// As the secondary computer, the layout belongs to the other computer's Deskflow.
    private var secondaryHint: some View {
        let address = model.settings.serverAddress.isEmpty ? "the other computer" : model.settings.serverAddress
        return VStack(alignment: .leading, spacing: Space.s) {
            Text(model.controlledByServer ? "Controlled by \(address)" : "This Mac follows \(address)")
                .font(TextRole.heading).foregroundStyle(Palette.chalk)
            Text("Where this Mac sits is set in Deskflow on \(address): add “\(model.settings.screenName)” beside it on its layout grid.")
                .font(TextRole.body).foregroundStyle(Palette.chalk2)
                .fixedSize(horizontal: false, vertical: true)
            Button { WindowRouter.openGuide() } label: { Text("Setup Guide") }.buttonStyle(.chalk)
        }
        .padding(Space.l)
        .frame(maxWidth: 380, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.panel).fill(Palette.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(Palette.hairline))
    }

    private var emptyHint: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Add the computer next to this Mac").font(TextRole.heading).foregroundStyle(Palette.chalk)
            Text("Then drag it to where it sits on your desk. The yellow line is where the pointer crosses.")
                .font(TextRole.body).foregroundStyle(Palette.chalk2)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.s) {
                Button { model.addComputer() } label: {
                    HStack(spacing: Space.xs) { GlyphView(glyph: .plus, size: 12); Text("Add Computer") }
                }.buttonStyle(.chalkPrimary)
                Button { WindowRouter.openGuide() } label: { Text("Setup Guide") }.buttonStyle(.chalk)
            }
        }
        .padding(Space.l)
        .frame(maxWidth: 380, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.panel).fill(Palette.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(Palette.hairline))
    }

    // MARK: Fitting

    static func fit(_ layout: DeskLayout, in size: CGSize) -> Fit {
        let rects = layout.panes.map(\.1)
        guard let first = rects.first else { return Fit(scale: 0.2, offset: .zero, deskOrigin: .zero) }
        var minX = first.minX, minY = first.minY, maxX = first.maxX, maxY = first.maxY
        for r in rects { minX = min(minX, r.minX); minY = min(minY, r.minY); maxX = max(maxX, r.maxX); maxY = max(maxY, r.maxY) }
        // Leave room around the screens to drag them, at least a quarter screen on every side.
        let pad = max(maxX - minX, maxY - minY) * 0.08 + 160
        minX -= pad; minY -= pad; maxX += pad; maxY += pad
        let scale = min(size.width / (maxX - minX), size.height / (maxY - minY))
        let usedW = (maxX - minX) * scale, usedH = (maxY - minY) * scale
        return Fit(scale: scale, offset: CGPoint(x: (size.width - usedW) / 2, y: (size.height - usedH) / 2),
                   deskOrigin: DeskPoint(x: minX, y: minY))
    }

    // MARK: Dragging with snapping

    private func dragGesture(_ target: Target, fit: Fit) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { v in
                let start: DeskPoint = drag?.start ?? origin(of: target)
                let raw = DeskPoint(x: start.x + v.translation.width / fit.scale, y: start.y + v.translation.height / fit.scale)
                let snapped = snap(target, raw, threshold: 14 / fit.scale)
                let valid = overlaps(target, snapped) ? (drag?.valid ?? start) : snapped
                drag = DragState(target: target, start: start, current: raw, valid: valid)
                if case .peer(let id) = target { model.selection = id } else { model.selection = nil }
            }
            .onEnded { _ in
                guard let d = drag else { return }
                withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) {
                    switch d.target {
                    case .mac: model.moveMac(to: d.valid)
                    case .peer(let id): model.movePeer(id, to: d.valid)
                    }
                    drag = nil
                }
            }
    }

    private func origin(of target: Target) -> DeskPoint {
        switch target {
        case .mac: model.layout.macOrigin
        case .peer(let id): model.layout.peer(id)?.origin ?? .zero
        }
    }

    /// The rectangles that move together with `target` (all the Mac's displays move as one).
    private func frames(of target: Target, at origin: DeskPoint) -> [DeskRect] {
        var l = model.layout
        switch target {
        case .mac:
            l.macOrigin = origin
            return l.macDisplays.map(l.deskFrame(of:))
        case .peer(let id):
            l.updatePeer(id) { $0.origin = origin }
            return l.peer(id).map { [$0.deskFrame] } ?? []
        }
    }

    private func others(than target: Target) -> [DeskRect] {
        model.layout.panes.compactMap { pane, rect in
            switch (target, pane) {
            case (.mac, .mac): nil
            case (.peer(let a), .peer(let b)) where a == b: nil
            default: rect
            }
        }
    }

    private func snap(_ target: Target, _ origin: DeskPoint, threshold: Double) -> DeskPoint {
        let moving = frames(of: target, at: origin)
        let others = others(than: target)
        var bestDX: Double?, bestDY: Double?
        for m in moving {
            for o in others {
                for dx in [o.maxX - m.minX, o.minX - m.maxX, o.minX - m.minX, o.maxX - m.maxX, o.midX - m.midX]
                where abs(dx) <= threshold && abs(dx) < abs(bestDX ?? .infinity) { bestDX = dx }
                for dy in [o.maxY - m.minY, o.minY - m.maxY, o.minY - m.minY, o.maxY - m.maxY, o.midY - m.midY]
                where abs(dy) <= threshold && abs(dy) < abs(bestDY ?? .infinity) { bestDY = dy }
            }
        }
        return DeskPoint(x: origin.x + (bestDX ?? 0), y: origin.y + (bestDY ?? 0))
    }

    private func overlaps(_ target: Target, _ origin: DeskPoint) -> Bool {
        let moving = frames(of: target, at: origin)
        let others = others(than: target)
        return moving.contains { m in others.contains { $0.overlapArea(m) > 1 } }
    }

    private func nudge(_ key: KeyEquivalent, by step: Double) {
        let target: Target = model.selection.map { .peer($0) } ?? .mac
        let o = origin(of: target)
        let d: DeskPoint = switch key {
        case .leftArrow: DeskPoint(x: -step, y: 0)
        case .rightArrow: DeskPoint(x: step, y: 0)
        case .upArrow: DeskPoint(x: 0, y: -step)
        default: DeskPoint(x: 0, y: step)
        }
        let next = o + d
        guard !overlaps(target, next) else { return }
        switch target {
        case .mac: model.moveMac(to: next)
        case .peer(let id): model.movePeer(id, to: next)
        }
    }

    /// Selects the next computer. Returns false after the last one (selection goes back to this Mac), so
    /// focus can move on.
    private func cycleSelection() -> Bool {
        let ids = model.layout.peers.map(\.id)
        guard !ids.isEmpty else { return false }
        if let s = model.selection, let i = ids.firstIndex(of: s) {
            guard i + 1 < ids.count else { model.selection = nil; return false }
            model.selection = ids[i + 1]
        } else {
            model.selection = ids.first
        }
        return true
    }
}

/// One screen on the plan: a chalk rectangle, filled when the pointer is on it.
struct ScreenTile: View {
    let title: String
    let subtitle: String?
    let detail: String
    let status: StatusBadge?
    let active: Bool
    let selected: Bool
    let dimmed: Bool
    let isMac: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.width < 150 || geo.size.height < 90
            ZStack(alignment: .topLeading) {
                Rectangle().fill(active ? Palette.activeWash : (selected ? Palette.selectedWash : Palette.slate.opacity(reduceTransparency ? 1 : 0.85)))
                Rectangle().strokeBorder(selected ? Palette.chalk : (dimmed ? Palette.line : Palette.chalk),
                                         style: StrokeStyle(lineWidth: selected ? Stroke.selected : Stroke.chalk, dash: dimmed && !selected ? [6, 4] : []))
                VStack(alignment: .leading, spacing: Space.xxs) {
                    HStack(spacing: Space.xs) {
                        GlyphView(glyph: isMac ? .laptop : .screen, size: 13, color: Palette.chalk2)
                        Text(title).font(TextRole.screenName).foregroundStyle(Palette.chalk).lineLimit(1)
                        if compact {
                            // Small tiles keep the essentials beside the name: where the pointer is, and the state.
                            if active { GlyphView(glyph: .pointer, size: 11, color: Palette.yellow) }
                            if let status { StatusBadge(tone: status.tone, text: "").fixedSize() }
                        }
                    }
                    if !compact {
                        if let subtitle { Text(subtitle).font(TextRole.caption).foregroundStyle(Palette.chalk2).lineLimit(1) }
                        Text(detail).font(TextRole.number).foregroundStyle(Palette.chalk3).lineLimit(1)
                        Spacer(minLength: 0)
                        if let status { status }
                        if active {
                            HStack(spacing: Space.xs) {
                                GlyphView(glyph: .pointer, size: 11, color: Palette.yellow)
                                Text("Pointer here").font(TextRole.captionStrong).foregroundStyle(Palette.yellow)
                            }
                        }
                    }
                }
                .padding(Space.s)
            }
        }
        .contentShape(Rectangle())
    }
}
