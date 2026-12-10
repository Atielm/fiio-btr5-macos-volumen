// Sets the default and system output device by UID, and optionally the volume (0..1)
// on every element that exposes a settable volume.
// Run: swift tools/set_output.swift <device-UID> [volume]
// Undo example: swift tools/set_output.swift "<BTR5 UID from coreaudio_probe.swift>"
import CoreAudio
import Foundation

func stringProperty(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    var a = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(object, &a, 0, nil, &size, &value) == noErr, let v = value else { return nil }
    return v.takeRetainedValue() as String
}

// Finds an object by UID in a system list (devices or boxes); no pointer juggling with AudioValueTranslation.
func objectForUID(_ uid: String, list: AudioObjectPropertySelector, uidSelector: AudioObjectPropertySelector) -> AudioObjectID? {
    var a = AudioObjectPropertyAddress(mSelector: list, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size) == noErr else { return nil }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &ids) == noErr else { return nil }
    return ids.first { stringProperty($0, uidSelector) == uid }
}

let args = CommandLine.arguments
guard args.count >= 2 else { print("usage: set_output.swift <UID> [volume]"); exit(1) }

guard var dev = objectForUID(args[1], list: kAudioHardwarePropertyDevices, uidSelector: kAudioDevicePropertyDeviceUID) else {
    print("device not found: \(args[1])"); exit(1)
}

for sel in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice] {
    var p = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal,
                                       mElement: kAudioObjectPropertyElementMain)
    let err = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &p, 0, nil,
                                         UInt32(MemoryLayout<AudioObjectID>.size), &dev)
    print("set \(sel == kAudioHardwarePropertyDefaultOutputDevice ? "default" : "system") output -> \(dev): \(err == noErr ? "ok" : "error \(err)")")
}

if args.count >= 3, var vol = Float32(args[2]) {
    for e: UInt32 in 0...2 {
        var p = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar,
                                           mScope: kAudioObjectPropertyScopeOutput, mElement: e)
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(dev, &p),
              AudioObjectIsPropertySettable(dev, &p, &settable) == noErr, settable.boolValue else { continue }
        let err = AudioObjectSetPropertyData(dev, &p, 0, nil, UInt32(MemoryLayout<Float32>.size), &vol)
        print("volume element \(e) -> \(vol): \(err == noErr ? "ok" : "error \(err)")")
    }
}
