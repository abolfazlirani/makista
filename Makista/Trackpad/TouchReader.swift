import Foundation
import IOKit
import MakistaKit
import PadKit
import os

/// Reads finger positions from every trackpad. Frames are dropped unless `isListening`, and nothing is kept.
final class TouchReader: @unchecked Sendable {
    static let shared = TouchReader()

    private struct API {
        let createList: @convention(c) () -> Unmanaged<CFArray>?
        let register: @convention(c) (UnsafeMutableRawPointer, MakistaFrameCallback) -> Void
        let unregister: @convention(c) (UnsafeMutableRawPointer, MakistaFrameCallback) -> Void
        let start: @convention(c) (UnsafeMutableRawPointer, Int32) -> Int32
        let stop: @convention(c) (UnsafeMutableRawPointer) -> Int32
        let deviceID: @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<UInt64>) -> Int32

        init?() {
            guard let lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW) else { return nil }
            func load<T>(_ name: String, _ type: T.Type) -> T? { dlsym(lib, name).map { unsafeBitCast($0, to: type) } }
            guard let a = load("MTDeviceCreateList", (@convention(c) () -> Unmanaged<CFArray>?).self),
                  let b = load("MTRegisterContactFrameCallback", (@convention(c) (UnsafeMutableRawPointer, MakistaFrameCallback) -> Void).self),
                  let c = load("MTUnregisterContactFrameCallback", (@convention(c) (UnsafeMutableRawPointer, MakistaFrameCallback) -> Void).self),
                  let d = load("MTDeviceStart", (@convention(c) (UnsafeMutableRawPointer, Int32) -> Int32).self),
                  let e = load("MTDeviceStop", (@convention(c) (UnsafeMutableRawPointer) -> Int32).self),
                  let f = load("MTDeviceGetDeviceID", (@convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<UInt64>) -> Int32).self)
            else { return nil }
            (createList, register, unregister, start, stop, deviceID) = (a, b, c, d, e, f)
        }
    }

    private let api = API()
    private var list: CFArray?
    private var devices: [UnsafeMutableRawPointer] = []
    private let listening = OSAllocatedUnfairLock(initialState: false)
    /// Trackpads with a finger on them, known even when not listening.
    private let touched = OSAllocatedUnfairLock(initialState: Set<UInt>())
    private var notifications: IONotificationPortRef?
    private var restarting: DispatchWorkItem?
    /// Called on the main thread with the device's address and the fingers that are down.
    @MainActor var onFrame: ((UInt, [Contact]) -> Void)?

    var isListening: Bool {
        get { listening.withLock { $0 } }
        set { listening.withLock { $0 = newValue } }
    }
    var isTouched: Bool { touched.withLock { !$0.isEmpty } }
    var isAvailable: Bool { api != nil }
    var deviceCount: Int { devices.count }

    var deviceIDs: [UInt64] {
        guard let api else { return [] }
        return devices.compactMap { var id: UInt64 = 0; return api.deviceID($0, &id) == 0 ? id : nil }
    }

    private static let callback: MakistaFrameCallback = { device, touches, count, _, _ in
        let reader = TouchReader.shared
        guard let device else { return 0 }
        let key = UInt(bitPattern: device)
        let isDown = touches.map { UnsafeBufferPointer(start: $0, count: Int(max(count, 0))).contains { $0.state == 3 || $0.state == 4 } } ?? false
        reader.touched.withLock { if isDown { $0.insert(key) } else { $0.remove(key) } }
        guard reader.isListening else { return 0 }
        var contacts: [Contact] = []
        if let touches, count > 0 {
            for t in UnsafeBufferPointer(start: touches, count: Int(count)) {
                // 3 and 4 are fingers on the glass; the rest hover, land or leave. A very wide contact is a palm.
                guard t.state == 3 || t.state == 4, t.majorAxis < 24 else { continue }
                contacts.append(Contact(id: Int(t.path), point: PadPoint(Double(t.x), Double(t.y))))
            }
        }
        DispatchQueue.main.async { MainActor.assumeIsolated { reader.onFrame?(key, contacts) } }
        return 0
    }

    func start() {
        guard let api, devices.isEmpty, let found = api.createList()?.takeRetainedValue() else { return }
        list = found // the devices live as long as this list
        for i in 0..<CFArrayGetCount(found) {
            guard let raw = CFArrayGetValueAtIndex(found, i) else { continue }
            let device = UnsafeMutableRawPointer(mutating: raw)
            api.register(device, Self.callback)
            if api.start(device, 0) == 0 { devices.append(device) } else { api.unregister(device, Self.callback) }
        }
    }

    func stop() {
        guard let api else { return }
        for device in devices {
            api.unregister(device, Self.callback)
            _ = api.stop(device)
        }
        devices = []
        list = nil
        touched.withLock { $0 = [] }
    }

    /// Opens a trackpad that is connected later, and lets go of one that leaves.
    func watchForDevices(_ changed: @escaping @MainActor () -> Void) {
        guard notifications == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notifications = port
        IONotificationPortSetDispatchQueue(port, .main)
        onDevices = changed
        for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var found: io_iterator_t = 0
            let status = IOServiceAddMatchingNotification(port, kind, IOServiceMatching("AppleMultitouchDevice"), { _, iterator in
                TouchReader.drain(iterator)
                let reader = TouchReader.shared
                reader.restarting?.cancel()
                // Several notices come for one trackpad, and it needs a moment before it answers.
                let work = DispatchWorkItem { MainActor.assumeIsolated { reader.onDevices?() } }
                reader.restarting = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
            }, nil, &found)
            if status == KERN_SUCCESS { Self.drain(found) }
        }
    }
    private var onDevices: (@MainActor () -> Void)?

    private static func drain(_ iterator: io_iterator_t) {
        while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
    }

    func restart() { stop(); start() }
}
