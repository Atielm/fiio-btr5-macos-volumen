// Configures Proxy Audio Device without its settings app, with the driver's own protocol
// (proxyAudioDevice/ProxyAudioDevice.cpp, SetBoxPropertyData): a process writes its pid to the box's
// "identify" property to become the configurator; then each "key=value" written as the box's name changes a
// setting, and writing -<setting number> to "identify" makes the next read of the name return that setting.
// Run:   swift tools/proxy_config.swift outputDevice=<device-UID> deviceName="FiiO BTR5 · volumen"
// Keys:  outputDevice, outputDeviceBufferFrameSize, deviceName, outputDeviceActiveCondition (0, 1, 2),
//        outputDeviceHideWhenUnavailable (0, 1). No arguments: print the current settings.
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

// ConfigType in proxyAudioDevice/ProxyAudioDevice.h; the order is the setting number.
let keys = ["outputDevice", "outputDeviceBufferFrameSize", "deviceName",
            "outputDeviceActiveCondition", "outputDeviceHideWhenUnavailable"]

let settings = CommandLine.arguments.dropFirst().map { arg -> (String, String) in
    let parts = arg.split(separator: "=", maxSplits: 1).map(String.init)
    guard parts.count == 2, keys.contains(parts[0]) else { print("unknown setting: \(arg)\nkeys: \(keys)"); exit(1) }
    return (parts[0], parts[1])
}

// kBox_UID in proxyAudioDevice/ProxyAudioDevice.h
guard let box = objectForUID("ProxyAudioBox_UID", list: kAudioHardwarePropertyBoxList, uidSelector: kAudioBoxPropertyBoxUID) else {
    print("Proxy Audio Device is not installed or Core Audio was not restarted."); exit(1)
}
var nameAddress = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                             mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

func identify(_ value: Int32) {
    var a = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyIdentify,
                                       mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var v = value
    guard AudioObjectSetPropertyData(box, &a, 0, nil, UInt32(MemoryLayout<Int32>.size), &v) == noErr else {
        print("could not talk to the proxy driver"); exit(1)
    }
}

func read(_ key: String) -> String {
    identify(-Int32(keys.firstIndex(of: key)! + 1))
    return stringProperty(box, kAudioObjectPropertyName) ?? "?"
}

identify(getpid())  // become the configurator; any other process writing the name only renames the box
var failed = false
for (key, value) in settings {
    var name = "\(key)=\(value)" as CFString
    // The HAL expects a pointer to the CFStringRef itself.
    let err = withUnsafePointer(to: &name) { AudioObjectSetPropertyData(box, &nameAddress, 0, nil, UInt32(MemoryLayout<CFString>.size), $0) }
    let now = read(key)
    let ok = err == noErr && now == value
    print("\(key) = \(now)\(ok ? "" : "   <- expected \(value) (error \(err))")")
    failed = failed || !ok
}
if settings.isEmpty {
    for key in keys { print("\(key) = \(read(key))") }
}
exit(failed ? 1 : 0)
