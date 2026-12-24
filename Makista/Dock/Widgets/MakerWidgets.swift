import SwiftUI
import UniformTypeIdentifiers

// MARK: - QR Code

enum QRCodeWidget: DockWidget {
    static let id = "qrCode"
    static var title: String { t("QR Code", "کد QR") }
    static let symbol = "qrcode"
    static let group = DockWidgetGroup.tools
    static var options: [WidgetOption] {
        [.text("text", t("Always this text or link", "همیشه این متن یا لینک")), .toggle("face", t("Show the code on the face", "نمایش کد روی ابزارک"), true),
         .choice("correction", t("If part of it is damaged", "اگر بخشی از آن آسیب ببیند"), [("", t("As in Makista’s settings", "مثل تنظیمات مکیستا"))] + QRStyle.Correction.allCases.map { ($0.rawValue, title($0)) })]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { QRCodeFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { QRCodeCard(widget: widget) }

    static func title(_ correction: QRStyle.Correction) -> String {
        let share = switch correction { case .low: 0.07; case .medium: 0.15; case .quarter: 0.25; case .high: 0.3 }
        return t("Still scans with \(percent(share)) missing", "با \(percent(share)) آسیب هم خوانده می‌شود")
    }
    static func style(_ widget: PlacedWidget) -> QRStyle {
        var style = DataStore.shared.settings.qr
        if let own = QRStyle.Correction(rawValue: widget.value("correction", "")) { style.correction = own }
        return style
    }
}

/// Draws a code away from the main thread, again only when the text or the style changes.
private struct QRPicture<Missing: View>: View {
    struct Order: Equatable { var text: String, style: QRStyle }
    let order: Order
    var onDone: (Result<CGImage, DataProblem>?) -> Void = { _ in }
    @ViewBuilder let missing: Missing
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image { Image(decorative: image, scale: 1).resizable().interpolation(.none).aspectRatio(contentMode: .fit) } else { missing }
        }
        .task(id: order) {
            let order = order
            guard !order.text.isEmpty else { image = nil; onDone(nil); return }
            let result = await Task.detached(priority: .userInitiated) { () -> Result<CGImage, DataProblem> in
                do { return .success(try QRCode.image(order.text, style: order.style)) } catch { return .failure(error as? DataProblem ?? .tooLong) }
            }.value
            guard !Task.isCancelled else { return }
            image = try? result.get()
            onDone(result)
        }
    }
}

private struct QRCodeFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let text = widget.value("text", ""), showsCode = widget.flag("face", true) && !text.isEmpty
        if widget.size == .wide {
            WideFace(height: height, name: QRCodeWidget.title, title: text.isEmpty ? QRCodeWidget.title : text.replacing(/^https?:\/\/(www\.)?/, with: ""), detail: text.isEmpty ? t("From any text or link", "از هر متن یا لینک") : QRCodeWidget.title) { picture(text, showsCode, height * 0.68) }
        } else { SmallFace(height: height, name: QRCodeWidget.title, value: text) { picture(text, showsCode, height * 0.76) } }
    }
    @ViewBuilder private func picture(_ text: String, _ showsCode: Bool, _ side: CGFloat) -> some View {
        if showsCode {
            // A thin edge is enough here; the card shows the code with the full one.
            QRPicture(order: .init(text: text, style: QRStyle(correction: .low, margin: 2, pixels: 256))) { FaceSymbol(height: height, name: QRCodeWidget.symbol) }
                .frame(width: side, height: side).clipShape(.rect(cornerRadius: height * 0.08, style: .continuous))
        } else { FaceSymbol(height: height, name: QRCodeWidget.symbol) }
    }
}

private struct QRCodeCard: View {
    let widget: PlacedWidget
    @State private var typed = ""
    @State private var image: CGImage?
    @State private var problem: DataProblem?
    @State private var copied = false

    var body: some View {
        let fixed = widget.value("text", ""), text = fixed.isEmpty ? typed : fixed
        WidgetCard(title: QRCodeWidget.title, symbol: QRCodeWidget.symbol, width: 280) {
            if fixed.isEmpty {
                TextField(t("Text or link", "متن یا لینک"), text: $typed, prompt: Text(t("Type or paste a text or link", "متن یا لینک را بنویسید یا بچسبانید")), axis: .vertical).textFieldStyle(.roundedBorder).fromLeadingEdge().lineLimit(1...4)
            } else { Text(verbatim: fixed).font(.callout).lineLimit(2).truncationMode(.middle).textSelection(.enabled) }
            QRPicture(order: .init(text: text, style: QRCodeWidget.style(widget))) { result in
                switch result { case .success(let made)?: image = made; problem = nil; case .failure(let why)?: image = nil; problem = why; case nil: image = nil; problem = nil }
            } missing: {
                if let problem { ProblemView(problem: problem).padding(8) }
                else { CardEmpty(symbol: QRCodeWidget.symbol, title: t("Nothing to show yet", "هنوز چیزی برای نمایش نیست"), advice: t("The code is made on this Mac as you type.", "کد هنگام نوشتن، روی همین مک ساخته می‌شود.")).padding(8) }
            }
            .frame(width: 248, height: 248).background(.primary.opacity(0.05)).clipShape(.rect(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .combine).accessibilityLabel(image == nil ? QRCodeWidget.title : t("QR code of \(text)", "کد QR برای \(text)"))
            HStack {
                Button { if let image { WidgetClipboard.copy(image); copied = true; Task { try? await Task.sleep(for: .seconds(1.4)); copied = false } } } label: { Label(copied ? t("Copied", "کپی شد") : t("Copy Image", "کپی تصویر"), systemImage: copied ? "checkmark" : "doc.on.doc") }
                Spacer()
                Button { save() } label: { Label(t("Save…", "ذخیره…"), systemImage: "square.and.arrow.down") }
            }
            .disabled(image == nil)
        }
    }

    private func save() {
        guard let image, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "QR.png"
        NSApp.activate()
        panel.begin { answer in
            guard answer == .OK, let url = panel.url else { return }
            do { try png.write(to: url, options: .atomic) } catch { problem = .failed(error.localizedDescription) }
        }
    }
}

// MARK: - Generator

enum GeneratorWidget: DockWidget {
    static let id = "generator"
    static var title: String { t("Generator", "رمزساز") }
    static let symbol = "key.fill"
    static let group = DockWidgetGroup.tools
    static var options: [WidgetOption] {
        [.choice("kind", t("Makes", "می‌سازد"), [("", t("The last kind used", "آخرین نوع به‌کاررفته"))] + SecretRecipe.Kind.allCases.map { ($0.rawValue, title($0)) }),
         .choice("click", t("Click", "کلیک"), [("card", t("Open the card", "باز کردن کارت")), ("copy", t("Make a new one and copy it", "ساختن و کپی یک رمز تازه"))]),
         .toggle("hidden", t("Cover the password in the card", "پوشاندن رمز در کارت"), false)]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { GeneratorFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { GeneratorCard(widget: widget) }
    static func click(_ widget: PlacedWidget) -> Bool {
        guard widget.value("click", "card") == "copy" else { return false }
        WidgetClipboard.copy(SecretMaker.make(recipe(widget)).text, isSecret: true)
        GeneratorNotice.shared.show(widget.id)
        return true
    }
    static func title(_ kind: SecretRecipe.Kind) -> String {
        switch kind {
        case .words: t("Words", "چند واژه")
        case .characters: t("Characters", "نویسه‌ها")
        case .digits: t("Digits", "رقم‌ها")
        }
    }
    static func recipe(_ widget: PlacedWidget) -> SecretRecipe {
        var recipe = DataStore.shared.settings.secret
        if let own = SecretRecipe.Kind(rawValue: widget.value("kind", "")) { recipe.kind = own }
        return recipe
    }
}

/// Lets a face say for a moment that a click has copied a password.
@MainActor @Observable final class GeneratorNotice {
    static let shared = GeneratorNotice()
    private(set) var widget: UUID?
    private var turn = 0
    func show(_ id: UUID) {
        widget = id; turn += 1
        let mine = turn
        Task { try? await Task.sleep(for: .seconds(1.6)); if turn == mine { widget = nil } }
    }
}

private struct GeneratorFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let copied = GeneratorNotice.shared.widget == widget.id
        ToolFace(widget: widget, height: height, name: GeneratorWidget.title, symbol: copied ? "checkmark" : GeneratorWidget.symbol,
                 detail: copied ? t("Copied", "کپی شد") : GeneratorWidget.title(GeneratorWidget.recipe(widget).kind), tint: copied ? .green : .indigo)
    }
}

private struct GeneratorCard: View {
    let widget: PlacedWidget
    @State private var made: MadeSecret?
    @State private var isCovered = true

    var body: some View {
        @Bindable var store = DataStore.shared
        let recipe = GeneratorWidget.recipe(widget), covered = isCovered && widget.flag("hidden", false)
        WidgetCard(title: GeneratorWidget.title, symbol: GeneratorWidget.symbol, width: 320) {
            if let made {
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: covered ? String(repeating: "•", count: 14) : made.text).font(.system(size: 16, weight: .medium, design: .monospaced)).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading).leftToRight()
                        .accessibilityLabel(covered ? t("Password covered", "رمز پوشیده است") : made.text)
                    CardBar(share: min(1, made.bits / 110), tint: tint(made.strength))
                    CardLine(title: t("Strength", "قدرت"), value: made.strength.title, tint: tint(made.strength))
                }
                .padding(10).background(.primary.opacity(0.06), in: .rect(cornerRadius: 10, style: .continuous))
                HStack {
                    CopyButton(text: made.text, isSecret: true, label: t("Copy", "کپی")).buttonStyle(.borderedProminent)
                    Button { make() } label: { Label(t("Another", "یکی دیگر"), systemImage: "arrow.clockwise") }
                    Spacer()
                    if widget.flag("hidden", false) { IconButton(symbol: isCovered ? "eye" : "eye.slash", label: isCovered ? t("Show", "نمایش") : t("Cover", "پوشاندن")) { isCovered.toggle() } }
                }
            }
            if widget.value("kind", "").isEmpty {
                Picker(t("Kind", "نوع"), selection: $store.settings.secret.kind) { ForEach(SecretRecipe.Kind.allCases, id: \.self) { Text(GeneratorWidget.title($0)).tag($0) } }.wideSegments()
            }
            VStack(alignment: .leading, spacing: 8) {
                switch recipe.kind {
                case .words:
                    amount(t("Words", "واژه"), $store.settings.secret.wordCount, 3...12)
                    Picker(t("Between words", "میان واژه‌ها"), selection: $store.settings.secret.separator) {
                        Text(t("Hyphen", "خط تیره")).tag("-"); Text(t("Period", "نقطه")).tag("."); Text(t("Underscore", "زیرخط")).tag("_"); Text(t("Space", "فاصله")).tag(" ")
                        if !["-", ".", "_", " "].contains(recipe.separator) { Text(verbatim: recipe.separator).tag(recipe.separator) }
                    }
                    Toggle(t("Capital first letters", "حرف اول بزرگ"), isOn: $store.settings.secret.capitalizes)
                    Toggle(t("Add a digit", "افزودن یک رقم"), isOn: $store.settings.secret.addsNumber)
                case .characters:
                    amount(t("Length", "طول"), $store.settings.secret.length, 8...64)
                    Toggle(t("Capital letters", "حروف بزرگ"), isOn: $store.settings.secret.usesUppercase)
                    Toggle(t("Digits", "رقم‌ها"), isOn: $store.settings.secret.usesDigits)
                    Toggle(t("Symbols", "نشانه‌ها"), isOn: $store.settings.secret.usesSymbols)
                    Toggle(t("Leave out look-alikes", "بدون نویسه‌های شبیه به هم"), isOn: $store.settings.secret.avoidsLookAlikes)
                case .digits: amount(t("Length", "طول"), $store.settings.secret.pinLength, 4...16)
                }
            }
            .font(.callout).toggleStyle(.checkbox)
            Text(t("Made on this Mac and never saved. A copy can be pasted only on this Mac, is marked so that clipboard histories skip it, and is cleared after a minute.", "روی همین مک ساخته می‌شود و هیچ‌جا ذخیره نمی‌شود. رمز کپی‌شده را فقط روی همین مک می‌توان چسباند، نشانه‌گذاری می‌شود تا در تاریخچهٔ کلیپ‌بورد نماند و پس از یک دقیقه پاک می‌شود.")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .onAppear(perform: make).onChange(of: recipe) { make() }
    }

    private func make() { made = SecretMaker.make(GeneratorWidget.recipe(widget)) }
    private func tint(_ strength: SecretStrength) -> Color { switch strength { case .weak: .red; case .fair: .orange; case .good: .yellow; case .strong, .excellent: .green } }
    private func amount(_ title: String, _ value: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
        HStack(spacing: 8) {
            Text(title)
            Slider(value: Binding(get: { Double(min(max(value.wrappedValue, range.lowerBound), range.upperBound)) }, set: { value.wrappedValue = Int($0.rounded()) }), in: Double(range.lowerBound)...Double(range.upperBound)).controlSize(.small).accessibilityLabel(title)
            Text(number(value.wrappedValue)).monospacedDigit().frame(width: 26, alignment: .trailing)
        }
    }
}

// MARK: - Text Tools

enum TextToolsWidget: DockWidget {
    static let id = "textTools"
    static var title: String { t("Text Tools", "ابزار متن") }
    static let symbol = "textformat"
    static let group = DockWidgetGroup.tools
    static var options: [WidgetOption] {
        [.choice("tool", t("Starts with", "شروع با"), TextTool.allCases.map { ($0.rawValue, $0.title) }, initial: TextTool.trim.rawValue),
         .choice("click", t("Click", "کلیک"), [("card", t("Open the card", "باز کردن کارت")), ("clipboard", t("Change the copied text with it", "اعمال روی متن کپی‌شده"))])]
    }
    static func face(_ widget: PlacedWidget, height: CGFloat) -> some View { TextToolsFace(widget: widget, height: height) }
    static func card(_ widget: PlacedWidget) -> some View { TextToolsCard(widget: widget) }
    static func tool(_ widget: PlacedWidget) -> TextTool { TextTool(rawValue: widget.value("tool", "")) ?? .trim }
    /// Reads the clipboard only here, on a click the user has set up for it.
    static func click(_ widget: PlacedWidget) -> Bool {
        guard widget.value("click", "card") == "clipboard", let text = NSPasteboard.general.string(forType: .string), !text.isEmpty, let result = try? tool(widget).apply(text) else { return false }
        WidgetClipboard.copy(result)
        GeneratorNotice.shared.show(widget.id)
        return true
    }
}

private struct TextToolsFace: View {
    let widget: PlacedWidget, height: CGFloat
    var body: some View {
        let done = GeneratorNotice.shared.widget == widget.id
        ToolFace(widget: widget, height: height, name: TextToolsWidget.title, symbol: done ? "checkmark" : TextToolsWidget.symbol,
                 detail: done ? t("Copied", "کپی شد") : widget.value("click", "card") == "clipboard" ? TextToolsWidget.tool(widget).title : t("Clean, sort, encode", "پاک‌سازی و مرتب‌سازی"), tint: done ? .green : .blue)
    }
}

private struct TextToolsCard: View {
    let widget: PlacedWidget
    @State private var text = ""
    @State private var chosen: TextTool?
    @State private var result = ""
    @State private var problem: DataProblem?

    private struct Order: Equatable { var text: String, tool: TextTool }

    var body: some View {
        let tool = chosen ?? TextToolsWidget.tool(widget), counts = TextTool.counts(text)
        WidgetCard(title: TextToolsWidget.title, symbol: TextToolsWidget.symbol, width: 340) {
            editor($text, t("Text", "متن")).overlay(alignment: .topLeading) {
                if text.isEmpty { Text(t("Type or paste a text", "متنی بنویسید یا بچسبانید")).font(.callout).foregroundStyle(.tertiary).padding(.horizontal, 11).padding(.vertical, 6).allowsHitTesting(false).accessibilityHidden(true) }
            }
            HStack {
                Menu {
                    ForEach(TextTool.Group.allCases, id: \.self) { group in
                        Section(group.title) { ForEach(TextTool.allCases.filter { $0.group == group }) { item in Button(item.title) { chosen = item } } }
                    }
                } label: { Text(tool.title) }.fixedSize()
                Spacer()
                Text(t("\(number(counts.characters)) characters, \(number(counts.words)) words", "\(number(counts.characters)) نویسه، \(number(counts.words)) واژه")).font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
            }
            if let problem { Text("\(problem.title). \(problem.advice)").font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading) }
            else { editor(.constant(result), t("Result", "نتیجه")) }
            HStack {
                CopyButton(text: result, label: t("Copy Result", "کپی نتیجه"))
                Spacer()
                Button(t("Use as Text", "ادامه با نتیجه")) { text = result }.disabled(result.isEmpty || result == text).help(t("Put the result above, to use another tool on it", "نتیجه را بالا می‌گذارد تا ابزار دیگری روی آن به کار ببرید"))
            }
        } accessory: { if !text.isEmpty { IconButton(symbol: "xmark.circle", label: t("Clear", "پاک کردن")) { text = "" } } }
        .task(id: Order(text: text, tool: tool)) {
            let text = text
            guard !text.isEmpty else { result = ""; problem = nil; return }
            let answer = await Task.detached(priority: .userInitiated) { () -> Result<String, DataProblem> in
                do { return .success(try tool.apply(text)) } catch { return .failure(error as? DataProblem ?? .failed(error.localizedDescription)) }
            }.value
            guard !Task.isCancelled else { return }
            switch answer { case .success(let new): result = new; problem = nil; case .failure(let why): result = ""; problem = why }
        }
    }

    private func editor(_ text: Binding<String>, _ name: String) -> some View {
        TextEditor(text: text).font(.callout).scrollContentBackground(.hidden).padding(6).frame(height: 84)
            .background(.primary.opacity(0.05), in: .rect(cornerRadius: 10, style: .continuous)).accessibilityLabel(name)
    }
}
