import SwiftUI

/// The pieces every face is drawn from. All sizes follow the Dock's height, so a face looks the same at 16 and at 128 points.
enum FaceSize {
    /// Width of a wide face, in heights.
    static let wide = 2.9
}

/// Square face. VoiceOver reads the widget's name and `value`.
struct SmallFace<Content: View>: View {
    let height: CGFloat, name: String, value: String
    @ViewBuilder let content: Content

    var body: some View {
        content.frame(width: height, height: height).face(name, value)
    }
}

/// A picture or gauge at the side, and two lines of text.
struct WideFace<Leading: View>: View {
    let height: CGFloat, name: String, title: String
    var detail = ""
    var titleTint: Color?
    @ViewBuilder let leading: Leading

    var body: some View {
        HStack(spacing: height * 0.15) {
            leading.frame(width: height * 0.66, height: height * 0.72)
            VStack(alignment: .leading, spacing: height * 0.02) {
                Text(title).font(.system(size: height * 0.265, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(titleTint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary)).minimumScaleFactor(0.75)
                if !detail.isEmpty {
                    Text(detail).font(.system(size: height * 0.205)).monospacedDigit().foregroundStyle(.secondary).minimumScaleFactor(0.8)
                }
            }
            .lineLimit(1).truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, height * 0.14).padding(.trailing, height * 0.16)
        .frame(width: height * FaceSize.wide, height: height)
        .face(name, [title, detail].filter { !$0.isEmpty }.joined(separator: ", "))
    }
}

/// A figure over a word.
struct FaceStat: View {
    let height: CGFloat, figure: String
    var caption = ""
    var tint: Color?

    var body: some View {
        VStack(spacing: -height * 0.01) {
            Text(figure).font(.system(size: height * 0.36, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary)).minimumScaleFactor(0.4)
            if !caption.isEmpty {
                Text(caption).font(.system(size: height * 0.18, weight: .medium)).foregroundStyle(.secondary).minimumScaleFactor(0.65)
            }
        }
        .lineLimit(1).padding(.horizontal, height * 0.07)
    }
}

/// How full something is, with anything in the middle. `share` is 0...1; nil draws only the track.
struct FaceRing<Center: View>: View {
    let height: CGFloat, share: Double?
    var tint = Color.accentColor
    var diameter = 0.76
    @ViewBuilder let center: Center

    var body: some View {
        let line = height * 0.085
        ZStack {
            Circle().stroke(.primary.opacity(0.14), lineWidth: line)
            if let share, share > 0 {
                Circle().trim(from: 0, to: min(1, share)).stroke(tint, style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90))
            }
            center.frame(maxWidth: height * diameter - line * 2.6)
        }
        .frame(width: height * diameter, height: height * diameter)
        // A gauge fills clockwise in every language.
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// The figure inside a ring.
struct RingText: View {
    let height: CGFloat, text: String
    var body: some View {
        Text(text).font(.system(size: height * 0.22, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
    }
}

struct FaceSymbol: View {
    let height: CGFloat, name: String
    var tint: Color?
    var size = 0.44
    var body: some View {
        Image(systemName: name).font(.system(size: height * size, weight: .medium)).symbolRenderingMode(.hierarchical)
            .foregroundStyle(tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
    }
}

/// A symbol over a word, for widgets that have nothing to measure.
struct FaceLabel: View {
    let height: CGFloat, symbol: String, text: String
    var tint: Color?
    var body: some View {
        VStack(spacing: height * 0.05) {
            FaceSymbol(height: height, name: symbol, tint: tint, size: 0.34).frame(height: height * 0.42)
            Text(text).font(.system(size: height * 0.175, weight: .medium)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.65)
        }
        .padding(.horizontal, height * 0.05)
    }
}

/// The last minute of a figure. Time runs left to right in every language, as on the Mac's own graphs.
struct HistoryGraph: View {
    let values: [Double]
    /// The value at the top. Nil fits the highest one.
    var top: Double?
    var tint = Color.accentColor

    var body: some View {
        GeometryReader { g in
            let most = max(top ?? values.max() ?? 1, 0.000_001), step = g.size.width / CGFloat(max(1, SystemHistory.length - 1))
            let first = g.size.width - step * CGFloat(max(0, values.count - 1))
            let line = Path { p in
                for (i, v) in values.enumerated() {
                    let point = CGPoint(x: first + step * CGFloat(i), y: g.size.height * (1 - CGFloat(min(1, max(0, v / most))) * 0.94 - 0.03))
                    if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
                }
            }
            if values.count > 1 {
                Path { p in
                    p.addPath(line)
                    p.addLine(to: CGPoint(x: g.size.width, y: g.size.height)); p.addLine(to: CGPoint(x: first, y: g.size.height)); p.closeSubpath()
                }.fill(tint.opacity(0.18))
                line.stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
        .environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
    }
}

extension View {
    fileprivate func face(_ name: String, _ value: String) -> some View {
        contentShape(Rectangle()).inMakistaLanguage()
            .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityValue(value).accessibilityAddTraits(.isButton)
    }

    /// Direction and numerals of the language chosen in Makista, wherever the view is shown.
    func inMakistaLanguage() -> some View {
        environment(\.layoutDirection, Store.shared.settings.language.direction).environment(\.locale, Store.shared.settings.language.locale)
    }

    /// In a right-to-left view a text field starts at the left with either alignment, so it is laid out left to right and aligned to the right. What is typed keeps its own direction.
    func fromLeadingEdge() -> some View { multilineTextAlignment(pick(.leading, .trailing)).leftToRight() }

    /// For codes, addresses and formulas, which read left to right in Persian too.
    func leftToRight() -> some View { environment(\.layoutDirection, .leftToRight) }
}
