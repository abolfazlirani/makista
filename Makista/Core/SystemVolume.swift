import AudioToolbox
import CoreAudio

/// Sound level of the current output device.
enum SystemVolume {
    private static var device: AudioDeviceID {
        var id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var a = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id)
        return id
    }
    private static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    /// Nil when the device has no level of its own, such as many displays.
    static var level: Double? {
        get {
            var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume), v = Float32(0), size = UInt32(4), settable = DarwinBoolean(false)
            let d = device
            guard AudioObjectIsPropertySettable(d, &a, &settable) == noErr, settable.boolValue,
                  AudioObjectGetPropertyData(d, &a, 0, nil, &size, &v) == noErr else { return nil }
            return Double(v)
        }
        set {
            guard let newValue else { return }
            var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume), v = Float32(min(max(newValue, 0), 1))
            AudioObjectSetPropertyData(device, &a, 0, nil, 4, &v)
        }
    }

    static var isMuted: Bool {
        get {
            var a = address(kAudioDevicePropertyMute), v = UInt32(0), size = UInt32(4)
            return AudioObjectGetPropertyData(device, &a, 0, nil, &size, &v) == noErr && v != 0
        }
        set {
            var a = address(kAudioDevicePropertyMute), v = UInt32(newValue ? 1 : 0)
            AudioObjectSetPropertyData(device, &a, 0, nil, 4, &v)
        }
    }
}
