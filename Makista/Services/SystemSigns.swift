import AppKit
import CoreMediaIO
import Observation

/// Which cameras are on. It only asks macOS and never opens one, so it needs no permission.
@MainActor @Observable final class SystemCamera: SystemReader {
    static let shared = SystemCamera()
    private(set) var isInUse = false
    /// Names of the cameras that are on.
    private(set) var cameras: [String] = []

    @ObservationIgnored private(set) lazy var watch = SystemWatch(pausesWithScreen: false, start: { [weak self] in
        SystemCameraObject.system.listen(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices), systemCameraChanged)
        self?.refresh()
    }, stop: { [weak self] in
        SystemCameraObject.system.stopListening(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices), systemCameraChanged)
        self?.follow([])
    })
    @ObservationIgnored private var followed: Set<UInt32> = []
    private static let running = CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere)
    private init() {}

    private func follow(_ devices: Set<UInt32>) {
        for id in devices.subtracting(followed) { SystemCameraObject(id: id).listen(Self.running, systemCameraChanged) }
        for id in followed.subtracting(devices) { SystemCameraObject(id: id).stopListening(Self.running, systemCameraChanged) }
        followed = devices
    }

    func refresh() {
        let running = Self.running
        Task {
            let (all, on) = await SystemWork.run {
                let devices = SystemCameraObject.system.devices
                return (devices.map(\.id), devices.filter { $0.number(running) == 1 }.map { $0.name ?? "" })
            }
            guard watch.isRunning else { return }
            follow(Set(all))
            if isInUse != !on.isEmpty { isInUse = !on.isEmpty }
            let names = on.filter { !$0.isEmpty }
            if names != cameras { cameras = names }
        }
    }
}

private func systemCameraChanged(_: CMIOObjectID, _: UInt32, _: UnsafePointer<CMIOObjectPropertyAddress>?, _: UnsafeMutableRawPointer?) -> OSStatus {
    DispatchQueue.main.async { SystemCamera.shared.refresh() }
    return noErr
}

private struct SystemCameraObject: Sendable {
    let id: CMIOObjectID
    static let system = SystemCameraObject(id: CMIOObjectID(kCMIOObjectSystemObject))

    private func address(_ selector: CMIOObjectPropertySelector) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector: selector, mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                  mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    }
    func number(_ selector: CMIOObjectPropertySelector) -> UInt32? {
        var a = address(selector), value = UInt32(0), used = UInt32(0)
        return CMIOObjectGetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &value) == noErr ? value : nil
    }
    var name: String? {
        var a = address(CMIOObjectPropertySelector(kCMIOObjectPropertyName)), value: Unmanaged<CFString>?, used = UInt32(0)
        guard CMIOObjectGetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<CFString?>.size), &used, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
    var devices: [SystemCameraObject] {
        var a = address(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices)), size = UInt32(0), used = UInt32(0)
        guard CMIOObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        guard CMIOObjectGetPropertyData(id, &a, 0, nil, size, &used, &ids) == noErr else { return [] }
        return ids.prefix(Int(used) / MemoryLayout<CMIOObjectID>.size).map(SystemCameraObject.init)
    }
    func listen(_ selector: CMIOObjectPropertySelector, _ changed: CMIOObjectPropertyListenerProc) {
        var a = address(selector)
        CMIOObjectAddPropertyListener(id, &a, changed, nil)
    }
    func stopListening(_ selector: CMIOObjectPropertySelector, _ changed: CMIOObjectPropertyListenerProc) {
        var a = address(selector)
        CMIOObjectRemovePropertyListener(id, &a, changed, nil)
    }
}

/// Whether Caps Lock is on. Being told of the key needs a permission, so this looks a few times a second while watched.
@MainActor @Observable final class SystemCapsLock: SystemReader {
    static let shared = SystemCapsLock()
    private(set) var isOn = SystemCapsLock.now

    @ObservationIgnored private(set) lazy var watch = SystemWatch(pausesWithScreen: true, start: { [weak self] in self?.start() }, stop: { [weak self] in self?.stop() })
    @ObservationIgnored private var timer: Timer?
    private init() {}

    private static var now: Bool { CGEventSource.flagsState(.combinedSessionState).contains(.maskAlphaShift) }

    private func start() {
        refresh()
        let timer = Timer(timeInterval: 0.3, repeats: true) { _ in MainActor.assumeIsolated { SystemCapsLock.shared.refresh() } }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
    private func stop() { timer?.invalidate(); timer = nil }

    /// Also for a key watcher that already has the permission and wants the sign at once.
    func refresh() {
        let new = Self.now
        if new != isOn { isOn = new }
    }
}
