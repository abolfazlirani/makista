import ApplicationServices
import Observation
import SwiftUI

/// Whether macOS lets Makista read and send input events.
@MainActor @Observable final class Permission {
    static let shared = Permission()
    enum Status { case none, someApps, full }
    private(set) var status = Permission.check()
    var granted: Bool { status == .full }
    @ObservationIgnored var onChange: ((Bool) -> Void)?

    private init() {
        // macOS sends no reliable notice when the switch changes, so look now and then.
        let timer = Timer(timeInterval: 2, repeats: true) { _ in MainActor.assumeIsolated { Permission.shared.refresh() } }
        timer.tolerance = 0.5
        // Sent when the list in System Settings changes. The new answer is there a moment later.
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.accessibility.api"), object: nil, queue: .main) { _ in
            for delay in [0.0, 0.3] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated { Permission.shared.refresh() } }
            }
        }
        RunLoop.main.add(timer, forMode: .common) // also while a menu is open
    }

    func refresh() {
        let now = Self.check()
        if now != status { status = now; onChange?(granted) }
    }

    /// From macOS 27.3 an app can be allowed for a few apps only, and then the plain check still says yes.
    private static func check() -> Status {
        guard AXIsProcessTrusted() else { return .none }
        if #available(macOS 27.3, *) {
            let options = [kAXTrustedCheckOptionTargetBundleIdentifier: kAXTrustedCheckTargetAllApplications] as CFDictionary
            return AXIsProcessTrustedWithOptions(options) ? .full : .someApps
        }
        return .full
    }

    /// The name of the page in System Settings, which Apple changed twice in macOS 27.
    var pageName: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        if v.majorVersion > 27 || (v.majorVersion == 27 && v.minorVersion >= 3) { return "System & App Protection Override" }
        return v.majorVersion == 27 ? "Device Control and Data Access" : "Accessibility"
    }

    func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}

struct PermissionRow: View {
    private let permission = Permission.shared

    var body: some View {
        if permission.granted {
            Label(t("Makista is allowed to use the trackpad and keyboard.", "مکیستا اجازهٔ کار با ترک‌پد و صفحه‌کلید را دارد."),
                  systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Label(t("Makista needs one permission", "مکیستا یک مجوز لازم دارد"), systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).font(.headline)
                Text(t("It holds the pointer still and presses keys for you while you hold your key. Allow it once in System Settings, under Privacy & Security:",
                       "تا وقتی کلید را نگه داشته‌اید نشانگر را ثابت نگه می‌دارد و به‌جای شما کلید می‌زند. یک بار در تنظیمات سیستم، بخش Privacy & Security اجازه بدهید:"))
                Text(verbatim: permission.pageName).bold().environment(\.layoutDirection, .leftToRight)
                if permission.status == .someApps {
                    Text(t("Makista is allowed for some apps only. Select it in the list, click −, then add it again as below.",
                           "مکیستا فقط برای چند برنامه اجازه دارد. آن را در فهرست انتخاب کنید، − را بزنید و دوباره مثل زیر اضافه کنید."))
                        .foregroundStyle(.orange)
                }
                if permission.pageName.hasPrefix("System & App") {
                    Text(t("Click +, choose Makista, then click the gray button that overrides system protections, not the blue Choose Apps.",
                           "روی + بزنید، مکیستا را انتخاب کنید و بعد دکمهٔ خاکستری Override System Protections را بزنید، نه دکمهٔ آبی Choose Apps."))
                }
                Button(t("Open System Settings", "باز کردن تنظیمات سیستم")) { permission.openSettings() }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}
