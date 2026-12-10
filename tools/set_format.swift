// Sets a device's sample rate and, when the device offers it, the physical bit depth of its output stream.
// Run: swift tools/set_format.swift <device-UID> <rate> [bits]
// Example: swift tools/set_format.swift "<BTR5 UID from coreaudio_probe.swift>" 48000 32
// Undo:    swift tools/set_format.swift "<BTR5 UID from coreaudio_probe.swift>" 44100 16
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

func addr(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}

let args = CommandLine.arguments
guard args.count >= 3, let rate = Float64(args[2]) else {
    print("usage: set_format.swift <device-UID> <rate> [bits]"); exit(1)
}
let bits = args.count >= 4 ? UInt32(args[3]) : nil

guard var dev = objectForUID(args[1], list: kAudioHardwarePropertyDevices, uidSelector: kAudioDevicePropertyDeviceUID) else {
    print("device not found: \(args[1])"); exit(1)
}

// Physical format first: a USB device changes its rate together with the format.
if let bits {
    var sa = addr(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput)
    var ss: UInt32 = 0
    AudioObjectGetPropertyDataSize(dev, &sa, 0, nil, &ss)
    var streams = [AudioStreamID](repeating: 0, count: Int(ss) / MemoryLayout<AudioStreamID>.size)
    AudioObjectGetPropertyData(dev, &sa, 0, nil, &ss, &streams)
    for stream in streams {
        var fa = addr(kAudioStreamPropertyAvailablePhysicalFormats)
        var fs: UInt32 = 0
        AudioObjectGetPropertyDataSize(stream, &fa, 0, nil, &fs)
        var formats = [AudioStreamRangedDescription](repeating: AudioStreamRangedDescription(),
                                                     count: Int(fs) / MemoryLayout<AudioStreamRangedDescription>.stride)
        AudioObjectGetPropertyData(stream, &fa, 0, nil, &fs, &formats)
        guard var match = formats.first(where: { $0.mFormat.mBitsPerChannel == bits && $0.mFormat.mSampleRate == rate })?.mFormat else {
            print("stream \(stream): no \(bits)-bit \(Int(rate)) Hz format offered"); exit(1)
        }
        var pa = addr(kAudioStreamPropertyPhysicalFormat)
        let err = AudioObjectSetPropertyData(stream, &pa, 0, nil, UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &match)
        print("stream \(stream) physical format -> \(bits) bit \(Int(rate)) Hz: \(err == noErr ? "ok" : "error \(err)")")
    }
}

var r = rate
var ra = addr(kAudioDevicePropertyNominalSampleRate)
let err = AudioObjectSetPropertyData(dev, &ra, 0, nil, UInt32(MemoryLayout<Float64>.size), &r)
print("nominal rate -> \(Int(rate)) Hz: \(err == noErr ? "ok" : "error \(err)")")
