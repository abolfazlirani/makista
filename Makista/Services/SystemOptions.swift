import MakistaKit
import Observation
import SwiftUI

/// What the user can change about the readings.
struct SystemSettings: Codable, Equatable {
    enum Degrees: String, Codable, CaseIterable { case system, celsius, fahrenheit }
    enum HeatFigure: String, Codable, CaseIterable { case average, highest }

    /// Seconds between readings of the processor, memory, graphics, network and disk activity.
    var refresh = 2.0
    /// Seconds between readings of temperatures and local servers.
    var slowRefresh = 10.0
    /// Seconds between readings of free space.
    var storageRefresh = 30.0
    var slowerInLowPower = true
    var degrees = Degrees.system
    var heatFigure = HeatFigure.average
    var networkInBits = false
    /// Counts space macOS can free by itself, as Finder does.
    var countPurgeableSpace = true
    /// VPN interfaces that do not count, such as "utun4".
    var ignoredTunnels: [String] = []
    /// Lists macOS's own servers with the user's.
    var showSystemServers = false
    var ignoredPorts: [Int] = []
    var ignoredServerPrograms: [String] = []
}

extension SystemSettings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        refresh = max(0.5, c.read(.refresh, refresh))
        slowRefresh = max(1, c.read(.slowRefresh, slowRefresh))
        storageRefresh = max(5, c.read(.storageRefresh, storageRefresh))
        slowerInLowPower = c.read(.slowerInLowPower, slowerInLowPower)
        degrees = c.read(.degrees, degrees)
        heatFigure = c.read(.heatFigure, heatFigure)
        networkInBits = c.read(.networkInBits, networkInBits)
        countPurgeableSpace = c.read(.countPurgeableSpace, countPurgeableSpace)
        ignoredTunnels = c.readList(.ignoredTunnels, ignoredTunnels)
        showSystemServers = c.read(.showSystemServers, showSystemServers)
        ignoredPorts = c.readList(.ignoredPorts, ignoredPorts)
        ignoredServerPrograms = c.readList(.ignoredServerPrograms, ignoredServerPrograms)
    }
}

/// The readers' copy of the settings. The app keeps it equal to the saved ones.
@MainActor @Observable final class SystemOptions {
    static let shared = SystemOptions()
    var settings = SystemSettings()

    func pace(_ seconds: Double) -> Double {
        settings.slowerInLowPower && ProcessInfo.processInfo.isLowPowerModeEnabled ? seconds * 2 : seconds
    }
}

/// Rows for a settings form.
struct SystemSettingsSection: View {
    @Binding var settings: SystemSettings

    var body: some View {
        Section(t("Readings", "خواندن اطلاعات")) {
            interval(t("Activity", "فعالیت"), $settings.refresh, [1, 2, 3, 5, 10])
            #if !APPSTORE
            interval(t("Temperatures and local servers", "دما و سرورهای محلی"), $settings.slowRefresh, [5, 10, 20, 30, 60])
            #endif
            interval(t("Free space", "فضای خالی"), $settings.storageRefresh, [15, 30, 60, 300])
            Toggle(t("Read half as often in Low Power Mode", "در حالت کم‌مصرف، نصف دفعات بخوان"), isOn: $settings.slowerInLowPower)
        }
        Section(t("Units", "واحدها")) {
            #if !APPSTORE
            Picker(t("Temperature", "دما"), selection: $settings.degrees) {
                Text(t("Same as macOS", "مثل خود مک")).tag(SystemSettings.Degrees.system)
                Text(t("Celsius", "سلسیوس")).tag(SystemSettings.Degrees.celsius)
                Text(t("Fahrenheit", "فارنهایت")).tag(SystemSettings.Degrees.fahrenheit)
            }
            Picker(t("When a part has several sensors", "وقتی یک قطعه چند حسگر دارد"), selection: $settings.heatFigure) {
                Text(t("Show the average", "میانگین را نشان بده")).tag(SystemSettings.HeatFigure.average)
                Text(t("Show the hottest", "داغ‌ترین را نشان بده")).tag(SystemSettings.HeatFigure.highest)
            }
            #endif
            Toggle(t("Network speed in bits", "سرعت شبکه به بیت"), isOn: $settings.networkInBits)
            Toggle(t("Count space macOS can free by itself", "فضایی را که مک خودش می‌تواند آزاد کند هم حساب کن"), isOn: $settings.countPurgeableSpace)
        }
        #if APPSTORE
        Section("VPN") { list(t("Ignored VPN interfaces", "رابط‌های VPN که حساب نشوند"), "utun4, utun5", $settings.ignoredTunnels) }
        #else
        Section(t("Local servers and VPN", "سرورهای محلی و VPN")) {
            Toggle(t("Show macOS's own servers", "سرورهای خود مک را هم نشان بده"), isOn: $settings.showSystemServers)
            list(t("Ignored VPN interfaces", "رابط‌های VPN که حساب نشوند"), "utun4, utun5", $settings.ignoredTunnels)
            list(t("Ignored ports", "پورت‌هایی که حساب نشوند"), "5000, 7000", Binding(
                get: { settings.ignoredPorts.map(String.init) },
                set: { settings.ignoredPorts = $0.compactMap { Int($0) }.filter { (1...65_535).contains($0) } }))
            list(t("Ignored programs", "برنامه‌هایی که حساب نشوند"), "node, postgres", $settings.ignoredServerPrograms)
        }
        #endif
    }

    private func interval(_ title: String, _ value: Binding<Double>, _ choices: [Double]) -> some View {
        Picker(title, selection: value) {
            ForEach(choices.contains(value.wrappedValue) ? choices : (choices + [value.wrappedValue]).sorted(), id: \.self) { seconds in
                Text(t("Every \(SystemFormat.duration(seconds))", "هر \(SystemFormat.duration(seconds))")).tag(seconds)
            }
        }
    }

    private func list(_ title: String, _ example: String, _ values: Binding<[String]>) -> some View {
        SystemListField(title: title, example: example, values: values)
    }
}

/// Edits a short list as text separated by commas. It is stored when the user finishes.
private struct SystemListField: View {
    let title: String, example: String
    @Binding var values: [String]
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(title, text: $text, prompt: Text(t("such as \(example)", "مثلاً \(example.replacingOccurrences(of: ",", with: "،"))")))
            .focused($focused)
            .onAppear { text = values.joined(separator: ", ") }
            .onChange(of: values) { if !focused { text = values.joined(separator: ", ") } }
            .onChange(of: focused) { if !focused { store() } }
            .onSubmit(store)
            .onDisappear(perform: store)
    }

    private func store() {
        // Persian commas and digits are what a Persian keyboard types.
        let latin = String(text.map { c in c.isNumber ? c.wholeNumberValue.map { Character(String($0)) } ?? c : c })
        let parts = latin.split(whereSeparator: { (Typed.commas + ";\n").contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if parts != values { values = parts }
        text = values.joined(separator: ", ")
    }
}
