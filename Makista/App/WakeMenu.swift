import AppKit
import SwiftUI

/// The computers in the menu of Makista's own icon: one click wakes one, and the line below its name says how it is.
@MainActor final class WakeMenu: NSObject {
    static let shared = WakeMenu()
    private var items: [UUID: NSMenuItem] = [:]
    private let message = WindowMessagePanel()

    override private init() {
        super.init()
        WakeData.shared.onChange = { [weak self] in self?.refresh($0) }
    }

    private var computers: [WakeComputer] { DataStore.shared.settings.computers.filter(\.isComplete) }

    /// Empty when there is none to wake.
    func menuItems() -> [NSMenuItem] {
        items = [:]
        return computers.map { computer in
            let item = NSMenuItem(title: "", action: #selector(choose), keyEquivalent: "")
            item.target = self
            item.representedObject = computer.id
            items[computer.id] = item
            refresh(computer.id)
            return item
        }
    }
    func menuWillOpen() { for computer in computers { Task { await WakeData.shared.look(at: computer) } } }

    private func refresh(_ id: UUID) {
        guard let item = items[id], let computer = computers.first(where: { $0.id == id }) else { return }
        let state = WakeData.shared.state(computer), isWaking = WakeData.shared.isWaking(id)
        let title = isWaking ? t("Stop Waking \(computer.title)", "توقف بیدار کردن \(computer.title)") : t("Wake \(computer.title)", "بیدار کردن \(computer.title)")
        let words = Self.words(state)
        if #available(macOS 14.4, *) { item.title = title; item.subtitle = words } else { item.title = words.isEmpty ? title : t("\(title) (\(words))", "\(title) (\(words))") }
        let look = NSImage.SymbolConfiguration(paletteColors: [state == .awake ? .systemGreen : isWaking ? .systemOrange : .secondaryLabelColor])
        item.image = NSImage(systemSymbolName: isWaking ? "sunrise" : "desktopcomputer", accessibilityDescription: nil)?.withSymbolConfiguration(look)
    }

    static func words(_ state: WakeData.State) -> String {
        switch state {
        case .unknown: ""
        case .asking: t("Checking…", "در حال بررسی…")
        case .awake: t("On", "روشن")
        case .silent: t("Doesn’t answer", "جواب نمی‌دهد")
        case .waking: t("Waking, up to two minutes", "در حال بیدار شدن، تا دو دقیقه")
        }
    }

    @objc private func choose(_ item: NSMenuItem) {
        guard let id = item.representedObject as? UUID, let computer = computers.first(where: { $0.id == id }) else { return }
        wake(computer)
    }

    /// Also for the button in Sources.
    func wake(_ computer: WakeComputer) {
        let data = WakeData.shared, name = computer.title
        if data.isWaking(computer.id) { data.stop(computer.id); tell(Self.words(.stopped, name)); return }
        if data.state(computer) != .awake { tell(t("Waking \(name)…", "در حال بیدار کردن \(name)…")) }
        Task {
            let outcome = await data.wake(computer)
            switch outcome {
            case .stopped: return // whoever stopped it has said so
            case .woke: NSSound(named: "Glass")?.play()
            case .silent, .notSent, .blocked: NSSound(named: "Funk")?.play()
            case .already: break
            }
            let isGood = outcome == .woke || outcome == .already
            tell(Self.words(outcome, name), isGood: isGood, seconds: isGood ? 5 : 12)
        }
    }
    private func tell(_ text: String, isGood: Bool = false, seconds: Double? = nil) {
        message.show(text, isGood: isGood, seconds: seconds)
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    static func words(_ outcome: WakeData.Outcome, _ name: String) -> String {
        switch outcome {
        case .already: t("\(name) is already on.", "\(name) از قبل روشن است.")
        case .woke: t("\(name) is on.", "\(name) روشن شد.")
        case .silent: t("\(name) didn’t answer for two minutes. It may still be off, or the service Makista asks isn’t turned on there.", "\(name) تا دو دقیقه جواب نداد. شاید هنوز خاموش است، یا سرویسی که مکیستا سراغش را می‌گیرد در آن روشن نیست.")
        case .blocked: t("macOS doesn’t let Makista reach your network. Allow it in System Settings, under Privacy & Security, Local Network.", "مک نمی‌گذارد مکیستا به شبکهٔ شما برسد. در تنظیمات سیستم، بخش Privacy & Security و بعد Local Network، اجازه بدهید.")
        case .notSent: t("Nothing could be sent to \(name). Check this Mac’s connection and the computer’s address.", "چیزی به \(name) فرستاده نشد. اتصال این مک و نشانی کامپیوتر را بررسی کنید.")
        case .stopped: t("Stopped waking \(name).", "بیدار کردن \(name) متوقف شد.")
        }
    }
}

/// One computer on the Sources page.
struct WakeComputerRow: View {
    @Binding var computer: WakeComputer
    let remove: () -> Void
    @State private var isOpen: Bool

    /// A new one is open, since it has to be filled in.
    init(computer: Binding<WakeComputer>, opens: Bool? = nil, remove: @escaping () -> Void) {
        _computer = computer; self.remove = remove; _isOpen = State(initialValue: opens ?? !computer.wrappedValue.isComplete)
    }
    private var data: WakeData { .shared }

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            TextField(t("Name", "نام"), text: $computer.name)
            LatinField(title: t("Address", "نشانی"), text: $computer.address, example: "192.168.1.20")
            LatinField(title: t("Hardware (MAC) address", "نشانی سخت‌افزاری (MAC)"), text: $computer.hardware, example: "02:00:5E:10:0A:BC")
            Picker(t("Where it is", "کجاست"), selection: $computer.reach) {
                Text(t("On the same network", "در همین شبکه")).tag(WakeComputer.Reach.home)
                Text(t("Somewhere else, through its router", "جای دیگر، از راه مودمش")).tag(WakeComputer.Reach.internet)
            }
            if computer.reach == .internet {
                note(t("Use the address its router has on the internet. The router has to pass both ports on to the computer. They are then open to the whole internet, so use a strong password there.", "نشانی اینترنتی مودمش را بنویسید. مودم باید هر دو پورت را به آن کامپیوتر برساند. این پورت‌ها آن‌وقت به روی همهٔ اینترنت بازند؛ رمز آن کامپیوتر را قوی بگذارید.")).frame(maxWidth: .infinity, alignment: .leading)
            }
            TextField(t("Port for waking", "پورت بیدار کردن"), value: $computer.wakePort, format: .number.grouping(.never))
            Picker(t("It is on when this answers", "وقتی این جواب بدهد روشن است"), selection: $computer.proof) {
                Text(t("Remote Desktop", "Remote Desktop")).tag(WakeComputer.Proof.remoteDesktop)
                Text(t("SSH", "SSH")).tag(WakeComputer.Proof.ssh)
                Text(t("Any service", "هر سرویسی")).tag(WakeComputer.Proof.port)
            }
            .onChange(of: computer.proof) { old, new in if computer.port == old.usualPort { computer.port = new.usualPort } }
            if computer.proof == .port {
                note(t("Asked only over Wi-Fi or Ethernet, because a VPN can answer in its place. Behind a VPN, choose Remote Desktop or SSH.", "فقط از راه وای‌فای یا کابل بررسی می‌شود، چون VPN می‌تواند به‌جای آن جواب بدهد. اگر پشت VPN است، Remote Desktop یا SSH را انتخاب کنید.")).frame(maxWidth: .infinity, alignment: .leading)
            }
            TextField(t("Port of that service", "پورت آن سرویس"), value: $computer.port, format: .number.grouping(.never))
            HStack {
                Button(t("Check", "بررسی")) { Task { await data.look(at: computer) } }.disabled(!computer.isComplete || data.isWaking(computer.id))
                Button(waking ? t("Stop", "توقف") : t("Wake", "بیدار کن")) { WakeMenu.shared.wake(computer) }.disabled(!waking && !computer.isComplete)
                note(missing ?? WakeMenu.words(data.state(computer)))
                Spacer()
                Button(t("Remove", "حذف"), role: .destructive, action: remove)
            }
        } label: { Text(verbatim: computer.title) }
    }
    private var waking: Bool { data.isWaking(computer.id) }
    private func note(_ text: String) -> some View { Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
    /// It appears in the menu once nothing is missing.
    private var missing: String? {
        switch computer.gap {
        case nil: nil
        case .address: computer.host.isEmpty ? t("It still needs an address.", "هنوز نشانی ندارد.") : t("An address has no spaces.", "نشانی فاصله ندارد.")
        case .hardware: t("The hardware address has six pairs, such as 02:00:5E:10:0A:BC.", "نشانی سخت‌افزاری شش جفت است، مثل ‎02:00:5E:10:0A:BC‎.")
        case .port: t("A port is a number from 1 to 65535.", "پورت عددی از ۱ تا ۶۵۵۳۵ است.")
        }
    }
}
