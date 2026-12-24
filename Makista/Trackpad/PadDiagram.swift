import MakistaKit
import PadKit
import SwiftUI

/// The pad as a picture. Settings use it to pick a part; the on-screen display uses it to show the finger.
/// It mirrors the real trackpad, so it is never flipped for right-to-left languages.
struct PadDiagram: View {
    let layout: PadLayout
    var selected: PadZone?
    var levels: [PadZone: Double] = [:]
    var stroke: [PadPoint] = []
    var finger: PadPoint?
    var onSelect: ((PadZone) -> Void)?

    static let aspect = 1.48

    var body: some View {
        GeometryReader { geo in
            let s = geo.size, gap = max(3, s.width * 0.008)
            ZStack(alignment: .topLeading) {
                ForEach(parts, id: \.zone) { part in
                    let r = CGRect(x: part.rect.minX * s.width, y: (1 - part.rect.maxY) * s.height,
                                   width: part.rect.width * s.width, height: part.rect.height * s.height)
                        .insetBy(dx: gap / 2, dy: gap / 2)
                    cell(part.zone, size: r.size)
                        .frame(width: max(r.width, 1), height: max(r.height, 1))
                        .offset(x: r.minX, y: r.minY)
                }
                if stroke.count > 1 {
                    StrokeShape(points: stroke).stroke(.tint, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                        .allowsHitTesting(false)
                }
                if let finger {
                    Circle().fill(.white.opacity(0.9)).frame(width: 20, height: 20).shadow(radius: 3)
                        .position(x: finger.x * s.width, y: (1 - finger.y) * s.height).allowsHitTesting(false)
                }
            }
            .padding(0)
        }
        .aspectRatio(Self.aspect, contentMode: .fit)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.quaternary.opacity(0.6)))
        .environment(\.layoutDirection, .leftToRight)
    }

    private struct Part { let zone: PadZone; let rect: CGRect }

    private var parts: [Part] {
        let editing = onSelect != nil
        let top = layout.showsButtons || editing ? layout.topSize : 0
        let left = layout.left.kind != .off || editing ? layout.leftSize : 0
        let right = layout.right.kind != .off || editing ? layout.rightSize : 0
        let bottom = layout.bottom.kind != .off || editing ? layout.bottomSize : 0
        var out: [Part] = []
        if top > 0 {
            var start = 0.0
            let ends = layout.showsButtons ? layout.buttonEnds : [1]
            for (i, end) in ends.enumerated() {
                out.append(Part(zone: .button(i), rect: CGRect(x: start, y: 1 - top, width: end - start, height: top)))
                start = end
            }
        }
        if left > 0 { out.append(Part(zone: .left, rect: CGRect(x: 0, y: 0, width: left, height: 1 - top))) }
        if right > 0 { out.append(Part(zone: .right, rect: CGRect(x: 1 - right, y: 0, width: right, height: 1 - top))) }
        if bottom > 0 { out.append(Part(zone: .bottom, rect: CGRect(x: left, y: 0, width: 1 - left - right, height: bottom))) }
        out.append(Part(zone: .draw, rect: CGRect(x: left, y: bottom, width: 1 - left - right, height: 1 - top - bottom)))
        return out
    }

    @ViewBuilder private func cell(_ zone: PadZone, size: CGSize) -> some View {
        let isSelected = selected == zone
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let content = ZStack(alignment: zone == .bottom ? .leading : .bottom) {
            shape.fill(isSelected ? AnyShapeStyle(.tint.opacity(0.28)) : AnyShapeStyle(.primary.opacity(0.09)))
            if let level = levels[zone] {
                Rectangle().fill(.tint)
                    .frame(width: zone == .bottom ? size.width * level : nil, height: zone == .bottom ? nil : size.height * level)
            }
            label(zone, size: size).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.08)), lineWidth: isSelected ? 2 : 1))
        if let onSelect {
            Button { onSelect(zone) } label: { content.contentShape(shape) }
                .buttonStyle(.plain)
                .accessibilityLabel(name(zone))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
        } else {
            content
        }
    }

    private func name(_ zone: PadZone) -> String {
        switch zone {
        case .left: t("Left edge", "لبهٔ چپ") + ": " + layout.left.kind.title
        case .right: t("Right edge", "لبهٔ راست") + ": " + layout.right.kind.title
        case .bottom: t("Bottom edge", "لبهٔ پایین") + ": " + layout.bottom.kind.title
        case .button(let i): layout.showsButtons && layout.buttons.indices.contains(i) ? layout.buttons[i].label : t("Buttons", "دکمه‌ها")
        case .draw: t("Draw", "رسم")
        }
    }

    @ViewBuilder private func label(_ zone: PadZone, size: CGSize) -> some View {
        switch zone {
        case .left, .right, .bottom:
            let kind = layout.slider(for: zone)!.kind
            Image(systemName: kind.symbol).font(.system(size: 15)).opacity(kind == .off ? 0.35 : 1)
        case .button(let i):
            if layout.showsButtons, layout.buttons.indices.contains(i) {
                VStack(spacing: 3) {
                    Image(systemName: layout.buttons[i].icon).font(.system(size: 15))
                    if size.width > 64 { Text(layout.buttons[i].label).font(.system(size: 10)).lineLimit(1).padding(.horizontal, 4) }
                }
            } else {
                Text(t("No buttons", "بدون دکمه")).font(.caption).foregroundStyle(.secondary)
            }
        case .draw:
            if onSelect != nil {
                VStack(spacing: 4) {
                    Image(systemName: "scribble.variable").font(.title2)
                    Text(layout.drawEnabled ? t("Draw shapes here", "اینجا شکل بکشید") : t("Drawing is off", "رسم خاموش است")).font(.caption)
                }
                .foregroundStyle(.secondary)
            }
        }
    }
}

struct StrokeShape: Shape {
    let points: [PadPoint]
    func path(in r: CGRect) -> Path {
        Path { p in
            p.addLines(points.map { CGPoint(x: r.minX + $0.x * r.width, y: r.minY + (1 - $0.y) * r.height) })
        }
    }
}
