import SwiftUI
import UniformTypeIdentifiers

/// The common frame of a card: its name, an optional control at the end, and the content.
struct WidgetCard<Content: View, Accessory: View>: View {
    let title: String, symbol: String
    var width: CGFloat = 300
    @ViewBuilder let content: Content
    @ViewBuilder let accessory: Accessory

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: symbol).foregroundStyle(.secondary).accessibilityHidden(true)
                Text(title).font(.headline).lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                accessory.buttonStyle(.borderless)
            }
            .frame(minHeight: 20)
            content
        }
        .padding(16).frame(width: width).inMakistaLanguage()
    }
}

extension WidgetCard where Accessory == EmptyView {
    init(title: String, symbol: String, width: CGFloat = 300, @ViewBuilder content: () -> Content) {
        self.init(title: title, symbol: symbol, width: width, content: content, accessory: { EmptyView() })
    }
}

/// Says why there is nothing to show and what to do about it.
struct CardEmpty<Actions: View>: View {
    let symbol: String, title: String, advice: String
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 28, weight: .light)).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(title).font(.callout.weight(.semibold))
            if !advice.isEmpty { Text(advice).font(.callout).foregroundStyle(.secondary) }
            actions.padding(.top, 2)
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity).padding(.vertical, 8)
    }
}

extension CardEmpty where Actions == EmptyView {
    init(symbol: String, title: String, advice: String) { self.init(symbol: symbol, title: title, advice: advice) { EmptyView() } }
}

/// The empty state of a data source.
struct ProblemView<Actions: View>: View {
    let problem: DataProblem
    var symbol = "exclamationmark.circle"
    @ViewBuilder let actions: Actions
    var body: some View { CardEmpty(symbol: symbol, title: problem.title, advice: problem.advice) { actions } }
}

extension ProblemView where Actions == EmptyView {
    init(problem: DataProblem, symbol: String = "exclamationmark.circle") { self.init(problem: problem, symbol: symbol) { EmptyView() } }
}

struct CardLoading: View {
    var body: some View { ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 60) }
}

/// A name and its value.
struct CardLine: View {
    let title: String, value: String
    var tint: Color?
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value).monospacedDigit().multilineTextAlignment(.trailing).foregroundStyle(tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary))
        }
        .font(.callout).accessibilityElement(children: .combine)
    }
}

struct CardBar: View {
    let share: Double
    var tint = Color.accentColor
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.12))
                Capsule().fill(tint).frame(width: share <= 0 ? 0 : max(g.size.height, g.size.width * min(1, share)))
            }
        }
        .frame(height: 6).accessibilityHidden(true)
    }
}

/// Rows that scroll once there are more than `limit` of them.
struct CardList<Item: Identifiable, Row: View>: View {
    let items: [Item]
    var limit = 6
    var rowHeight: CGFloat = 40
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        let rows = VStack(spacing: 0) {
            ForEach(items) { item in
                row(item).frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading)
                if item.id != items.last?.id { Divider().opacity(0.5) }
            }
        }
        if items.count > limit {
            ScrollView { rows.padding(.trailing, 10) }.frame(height: (CGFloat(limit) + 0.5) * rowHeight)
        } else { rows }
    }
}

/// Two lines of text for a row in a list.
struct RowText: View {
    let title: String
    var detail = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.callout).lineLimit(1).truncationMode(.middle)
            if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
        }
    }
}

struct IconButton: View {
    let symbol: String, label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: symbol).frame(minWidth: 20, minHeight: 20).contentShape(Rectangle()) }
            .buttonStyle(.borderless).help(label).accessibilityLabel(label)
    }
}

/// Copies when clicked and says so for a moment.
struct CopyButton: View {
    let text: String
    /// Marked so that clipboard histories, Makista's too, leave it out.
    var isSecret = false
    var label: String?
    @State private var copied = false

    var body: some View {
        let title = copied ? t("Copied", "کپی شد") : label ?? t("Copy", "کپی")
        Button {
            WidgetClipboard.copy(text, isSecret: isSecret)
            copied = true
            Task { try? await Task.sleep(for: .seconds(1.4)); copied = false }
        } label: {
            if label == nil { Image(systemName: copied ? "checkmark" : "doc.on.doc").frame(minWidth: 20, minHeight: 20) }
            else { Label(title, systemImage: copied ? "checkmark" : "doc.on.doc") }
        }
        .help(title).accessibilityLabel(title).disabled(text.isEmpty)
    }
}

@MainActor enum WidgetClipboard {
    /// The checks use one of their own.
    static var board = NSPasteboard.general
    /// How long a password stays there.
    static var secretLife = Duration.seconds(60)
    /// The change count after Makista's last copy, so its own text isn't taken for another app's.
    private(set) static var ownCount = -1
    private static var secretCount: Int?

    static func copy(_ text: String, isSecret: Bool = false) {
        // A password isn't offered to the user's other devices.
        if isSecret { board.prepareForNewContents(with: .currentHostOnly) } else { board.clearContents() }
        board.setString(text, forType: .string)
        if isSecret { board.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")) }
        ownCount = board.changeCount
        secretCount = isSecret ? ownCount : nil
        guard let mine = secretCount else { return }
        Task { try? await Task.sleep(for: secretLife); if secretCount == mine { forgetSecret() } }
    }
    /// Clears a password Makista copied, unless something else was copied since. Nothing is read.
    static func forgetSecret() {
        if let secretCount, board.changeCount == secretCount { board.clearContents() }
        secretCount = nil
    }
    static func copy(_ image: CGImage) {
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return }
        board.clearContents()
        board.setData(png, forType: .png)
        ownCount = board.changeCount
    }
}

/// Opens a page of Privacy & Security.
@MainActor enum PrivacyPage {
    static func open(_ page: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(page)") { NSWorkspace.shared.open(url) }
    }
}

struct SystemSettingsButton: View {
    /// The last part of the page's address, such as "Camera".
    let page: String
    var body: some View { Button(t("Open System Settings", "باز کردن تنظیمات سیستم")) { PrivacyPage.open(page) } }
}

extension View {
    /// A segmented picker as wide as its card, where macOS can do that, and centered before.
    @ViewBuilder func wideSegments() -> some View {
        if #available(macOS 26, *) { pickerStyle(.segmented).labelsHidden().buttonSizing(.flexible) }
        else { pickerStyle(.segmented).labelsHidden().frame(maxWidth: .infinity) }
    }
}

// MARK: Options

private struct WidgetOptionSetterKey: EnvironmentKey { static let defaultValue: ((_ key: String, _ value: String) -> Void)? = nil }

extension EnvironmentValues {
    /// Given by the Dock, so that a card can change an option of its own copy. Without it, cards point to the settings instead.
    var setWidgetOption: ((_ key: String, _ value: String) -> Void)? {
        get { self[WidgetOptionSetterKey.self] }
        set { self[WidgetOptionSetterKey.self] = newValue }
    }
}

extension WidgetOption {
    static func toggle(_ id: String, _ title: String, _ initial: Bool) -> Self { .init(id: id, title: title, control: .toggle, initial: initial ? "true" : "false") }
    static func text(_ id: String, _ title: String, _ initial: String = "") -> Self { .init(id: id, title: title, control: .text, initial: initial) }
    static func number(_ id: String, _ title: String, _ range: ClosedRange<Double>, step: Double = 1, _ initial: Double) -> Self {
        .init(id: id, title: title, control: .number(range, step: step), initial: initial == initial.rounded() ? String(Int(initial)) : String(initial))
    }
    /// The first choice is the one a new copy starts with, unless `initial` names another.
    static func choice(_ id: String, _ title: String, _ choices: [(value: String, title: String)], initial: String? = nil) -> Self {
        .init(id: id, title: title, control: .choice(choices), initial: initial ?? choices.first?.value ?? "")
    }
}
