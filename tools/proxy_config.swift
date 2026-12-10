// Configures Proxy Audio Device without its settings app, the way that app does it
// (ProxyAudioDeviceSettings/WindowDelegate.mm): each "key=value" is written as the name of the proxy's box object.
// Run: swift tools/proxy_config.swift outputDevice=<device-UID> outputDeviceHideWhenUnavailable=1 outputDeviceBufferFrameSize=512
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

let settings = CommandLine.arguments.dropFirst()
guard !settings.isEmpty, settings.allSatisfy({ $0.contains("=") }) else {
    print("usage: proxy_config.swift key=value ..."); exit(1)
}

// kBox_UID in proxyAudioDevice/ProxyAudioDevice.h
guard let box = objectForUID("ProxyAudioBox_UID", list: kAudioHardwarePropertyBoxList, uidSelector: kAudioBoxPropertyBoxUID) else {
    print("Proxy Audio Device is not installed or Core Audio was not restarted."); exit(1)
}

var failed = false
for setting in settings {
    var name = setting as CFString
    var na = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    // The HAL expects a pointer to the CFStringRef itself.
    let err = withUnsafePointer(to: &name) { AudioObjectSetPropertyData(box, &na, 0, nil, UInt32(MemoryLayout<CFString>.size), $0) }
    print("\(setting): \(err == noErr ? "ok" : "error \(err)")")
    failed = failed || err != noErr
}
exit(failed ? 1 : 0)
