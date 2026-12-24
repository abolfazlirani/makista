import AppKit
import CoreAudio
import Observation

/// Where sound can come out, and choosing it. Follows macOS's notices and has no timer.
@MainActor @Observable final class SystemOutputs: SystemReader {
    static let shared = SystemOutputs()
    struct Output: Equatable, Identifiable, Sendable {
        /// Stays the same when the device is unplugged and comes back.
        var id: String
        var device: AudioDeviceID
        var name: String
        var symbol: String
    }
    private(set) var outputs: [Output] = []
    private(set) var currentID: String?
    var current: Output? { outputs.first { $0.id == currentID } }

    @ObservationIgnored private(set) lazy var watch = SystemWatch(pausesWithScreen: false, start: { [weak self] in
        for s in SystemOutputs.selectors { SystemAudioObject.system.listen(s, systemOutputsChanged) }
        self?.refresh()
    }, stop: {
        for s in SystemOutputs.selectors { SystemAudioObject.system.stopListening(s, systemOutputsChanged) }
    })
    private static let selectors = [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice]
    private init() {}

    func refresh() {
        Task { take(await SystemWork.run(Self.read)) }
    }

    /// Sends sound to this device, as the Sound menu does. False when macOS did not accept it.
    @discardableResult func select(_ output: Output) async -> Bool {
        let id = output.id
        let (state, done) = await SystemWork.run { () -> (([Output], String?), Bool) in
            // Its number may have changed since the list was read.
            let device = Self.read().0.first { $0.id == id }?.device
            let done = device.map { SystemAudioObject.system.set(kAudioHardwarePropertyDefaultOutputDevice, $0) } ?? false
            return (Self.read(), done)
        }
        take(state)
        return done
    }

    private func take(_ new: ([Output], String?)) {
        if new.0 != outputs { outputs = new.0 }
        if new.1 != currentID { currentID = new.1 }
    }

    @Sendable nonisolated private static func read() -> ([Output], String?) {
        let outputs = SystemAudioObject.system.list(kAudioHardwarePropertyDevices).compactMap { device -> Output? in
            guard !device.list(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput).isEmpty,
                  device.number(kAudioDevicePropertyDeviceCanBeDefaultDevice, scope: kAudioObjectPropertyScopeOutput) != 0,
                  device.number(kAudioDevicePropertyIsHidden) != 1,
                  let uid = device.text(kAudioDevicePropertyDeviceUID), let name = device.text(kAudioObjectPropertyName) else { return nil }
            return Output(id: uid, device: device.id, name: name, symbol: symbol(name, device.number(kAudioDevicePropertyTransportType) ?? 0))
        }
        let current = SystemAudioObject.system.number(kAudioHardwarePropertyDefaultOutputDevice).flatMap { SystemAudioObject(id: $0).text(kAudioDevicePropertyDeviceUID) }
        return (outputs, current)
    }

    nonisolated private static func symbol(_ name: String, _ transport: UInt32) -> String {
        let name = name.lowercased()
        if name.contains("airpods max") { return "airpods.max" }
        if name.contains("airpods pro") { return "airpods.pro" }
        if name.contains("airpods") { return "airpods" }
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return name.contains("headphone") ? "headphones" : "laptopcomputer"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "display"
        default: return "hifispeaker"
        }
    }
}

/// Which apps are listening through a microphone. Follows macOS's notices and has no timer.
@MainActor @Observable final class SystemMicrophone: SystemReader {
    static let shared = SystemMicrophone()
    private(set) var isInUse = false
    /// Names of the apps that listen, when macOS says.
    private(set) var apps: [String] = []

    struct Reading: Sendable {
        var clients: [UInt32: pid_t] = [:]
        var listening: [pid_t] = []
        var devices: [UInt32] = []
        var inUse = false
    }

    @ObservationIgnored private(set) lazy var watch = SystemWatch(pausesWithScreen: false, start: { [weak self] in self?.start() }, stop: { [weak self] in self?.stop() })
    @ObservationIgnored private var heard: Set<UInt32> = []
    @ObservationIgnored private var heardDevices: Set<UInt32> = []
    private static let selectors = [kAudioHardwarePropertyProcessObjectList, kAudioHardwarePropertyDevices]
    private init() {}

    private func start() {
        for s in Self.selectors { SystemAudioObject.system.listen(s, systemMicrophoneChanged) }
        refresh()
    }
    private func stop() {
        for s in Self.selectors { SystemAudioObject.system.stopListening(s, systemMicrophoneChanged) }
        follow(clients: [], devices: [])
    }
    private func follow(clients: Set<UInt32>, devices: Set<UInt32>) {
        for id in clients.subtracting(heard) { SystemAudioObject(id: id).listen(kAudioProcessPropertyIsRunningInput, systemMicrophoneChanged) }
        for id in heard.subtracting(clients) { SystemAudioObject(id: id).stopListening(kAudioProcessPropertyIsRunningInput, systemMicrophoneChanged) }
        for id in devices.subtracting(heardDevices) { SystemAudioObject(id: id).listen(kAudioDevicePropertyDeviceIsRunningSomewhere, systemMicrophoneChanged) }
        for id in heardDevices.subtracting(devices) { SystemAudioObject(id: id).stopListening(kAudioDevicePropertyDeviceIsRunningSomewhere, systemMicrophoneChanged) }
        heard = clients
        heardDevices = devices
    }

    func refresh() {
        Task {
            let new = await SystemWork.run(Self.read)
            guard watch.isRunning else { return }
            follow(clients: Set(new.clients.keys), devices: Set(new.devices))
            if new.inUse != isInUse { isInUse = new.inUse }
            var names: [String] = []
            for pid in new.listening {
                if let name = Self.name(pid), !names.contains(name) { names.append(name) }
            }
            if names != apps { apps = names }
        }
    }

    private static func name(_ pid: pid_t) -> String? {
        #if APPSTORE
        NSRunningApplication(processIdentifier: pid)?.localizedName
        #else
        NSRunningApplication(processIdentifier: pid)?.localizedName ?? SystemPorts.programName(pid)
        #endif
    }

    @Sendable nonisolated private static func read() -> Reading {
        var reading = Reading()
        let clients = SystemAudioObject.system.list(kAudioHardwarePropertyProcessObjectList)
        for client in clients {
            guard let pid = client.number(kAudioProcessPropertyPID) else { continue }
            reading.clients[client.id] = pid_t(bitPattern: pid)
            if client.number(kAudioProcessPropertyIsRunningInput) == 1 { reading.listening.append(pid_t(bitPattern: pid)) }
        }
        let inputs = SystemAudioObject.system.list(kAudioHardwarePropertyDevices).filter {
            !$0.list(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput).isEmpty
        }
        reading.devices = inputs.map(\.id)
        if clients.isEmpty {
            // Before macOS 14.2. A headset that also plays sound would be "in use" by the sound alone, so it does not count.
            reading.inUse = inputs.contains {
                $0.list(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput).isEmpty && $0.number(kAudioDevicePropertyDeviceIsRunningSomewhere) == 1
            }
        } else {
            reading.inUse = !reading.listening.isEmpty
        }
        return reading
    }
}

// Core Audio calls these on a thread of its own. Plain functions can be removed again, which Swift closures cannot.
private func systemOutputsChanged(_: AudioObjectID, _: UInt32, _: UnsafePointer<AudioObjectPropertyAddress>, _: UnsafeMutableRawPointer?) -> OSStatus {
    DispatchQueue.main.async { SystemOutputs.shared.refresh() }
    return noErr
}
private func systemMicrophoneChanged(_: AudioObjectID, _: UInt32, _: UnsafePointer<AudioObjectPropertyAddress>, _: UnsafeMutableRawPointer?) -> OSStatus {
    DispatchQueue.main.async { SystemMicrophone.shared.refresh() }
    return noErr
}

/// One object of Core Audio: the system, a device or an app.
struct SystemAudioObject: Sendable {
    let id: AudioObjectID
    static let system = SystemAudioObject(id: AudioObjectID(kAudioObjectSystemObject))

    private func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    func number(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var a = address(selector, scope), value = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == noErr ? value : nil
    }

    func text(_ selector: AudioObjectPropertySelector) -> String? {
        var a = address(selector), value: Unmanaged<CFString>?, size = UInt32(MemoryLayout<CFString?>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    func list(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [SystemAudioObject] {
        var a = address(selector, scope), size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size).map(SystemAudioObject.init)
    }

    func set(_ selector: AudioObjectPropertySelector, _ value: UInt32) -> Bool {
        var a = address(selector), value = value
        return AudioObjectSetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
    }

    func listen(_ selector: AudioObjectPropertySelector, _ changed: AudioObjectPropertyListenerProc) {
        var a = address(selector)
        AudioObjectAddPropertyListener(id, &a, changed, nil)
    }
    func stopListening(_ selector: AudioObjectPropertySelector, _ changed: AudioObjectPropertyListenerProc) {
        var a = address(selector)
        AudioObjectRemovePropertyListener(id, &a, changed, nil)
    }
}
