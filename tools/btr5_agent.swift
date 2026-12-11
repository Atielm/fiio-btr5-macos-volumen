// Keeps Proxy Audio Device pointed at the FiiO BTR5 on any USB-C port. Runs as a LaunchAgent (see scripts/instalar.sh).
// macOS builds a USB audio device UID from the port's location ID (AppleUSBAudioEngine:FiiO:FiiO BTR5:<location>:1),
// so another port gives the BTR5 another UID, and the proxy, which matches its target UID exactly, hides itself.
// On every device-list change this agent finds the BTR5 by name and transport, and when the proxy points at an old
// UID it sets the BTR5 to 48 kHz / 32 bit, re-targets the proxy and makes the proxy the Mac's output again.
// Upstream fix in the driver, pending: https://github.com/briankendall/proxy-audio-device/pull/71
// Build: swiftc -O tools/btr5_agent.swift -o btr5_agent
import CoreAudio
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)  // launchd writes stdout to a file: flush each line
let system = AudioObjectID(kAudioObjectSystemObject)
let proxyDeviceUID = "ProxyAudioDevice_UID"  // kDevice_UID in proxyAudioDevice/ProxyAudioDevice.h
let proxyBoxUID = "ProxyAudioBox_UID"        // kBox_UID
let rate: Float64 = 48000
let bits: UInt32 = 32

func log(_ message: String) { print("\(ISO8601DateFormatter().string(from: Date())) \(message)") }

func addr(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}

func stringProperty(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    var a = addr(selector)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(object, &a, 0, nil, &size, &value) == noErr, let v = value else { return nil }
    return v.takeRetainedValue() as String
}

func objectList(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
    var a = addr(selector, scope)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(object, &a, 0, nil, &size) == noErr else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(object, &a, 0, nil, &size, &ids) == noErr else { return [] }
    return ids
}

// Same rule as uid_of in scripts/instalar.sh: a USB device named BTR5 (the proxy is named after it, but is not USB).
func findBTR5() -> (AudioObjectID, String)? {
    for device in objectList(system, kAudioHardwarePropertyDevices) {
        var a = addr(kAudioDevicePropertyTransportType)
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &a, 0, nil, &size, &transport) == noErr,
              transport == kAudioDeviceTransportTypeUSB,
              stringProperty(device, kAudioObjectPropertyName)?.contains("BTR5") == true,
              let uid = stringProperty(device, kAudioDevicePropertyDeviceUID) else { continue }
        return (device, uid)
    }
    return nil
}

// The driver's configurator protocol, as in tools/proxy_config.swift: write our pid to "identify" to become the
// configurator, write "key=value" as the box name to change a setting, write -1 to "identify" to read outputDevice.
func identify(_ box: AudioObjectID, _ value: Int32) -> Bool {
    var a = addr(kAudioObjectPropertyIdentify)
    var v = value
    return AudioObjectSetPropertyData(box, &a, 0, nil, UInt32(MemoryLayout<Int32>.size), &v) == noErr
}

func proxyTarget(_ box: AudioObjectID) -> String? {
    guard identify(box, getpid()), identify(box, -1) else { return nil }
    return stringProperty(box, kAudioObjectPropertyName)
}

func setProxyTarget(_ box: AudioObjectID, _ uid: String) -> Bool {
    guard identify(box, getpid()) else { return false }
    var a = addr(kAudioObjectPropertyName)
    var name = "outputDevice=\(uid)" as CFString
    // The HAL expects a pointer to the CFStringRef itself.
    let err = withUnsafePointer(to: &name) { AudioObjectSetPropertyData(box, &a, 0, nil, UInt32(MemoryLayout<CFString>.size), $0) }
    return err == noErr && proxyTarget(box) == uid
}

// Same steps as tools/set_format.swift: physical format first (a USB device changes its rate with it), then nominal rate.
func ensureFormat(_ device: AudioObjectID) {
    for stream in objectList(device, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput) {
        var pa = addr(kAudioStreamPropertyPhysicalFormat)
        var current = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        if AudioObjectGetPropertyData(stream, &pa, 0, nil, &size, &current) == noErr,
           current.mBitsPerChannel == bits, current.mSampleRate == rate { continue }
        var fa = addr(kAudioStreamPropertyAvailablePhysicalFormats)
        var fs: UInt32 = 0
        AudioObjectGetPropertyDataSize(stream, &fa, 0, nil, &fs)
        var formats = [AudioStreamRangedDescription](repeating: AudioStreamRangedDescription(),
                                                     count: Int(fs) / MemoryLayout<AudioStreamRangedDescription>.stride)
        AudioObjectGetPropertyData(stream, &fa, 0, nil, &fs, &formats)
        guard var match = formats.first(where: { $0.mFormat.mBitsPerChannel == bits && $0.mFormat.mSampleRate == rate })?.mFormat else {
            log("stream \(stream): no \(bits)-bit \(Int(rate)) Hz format offered"); continue
        }
        let err = AudioObjectSetPropertyData(stream, &pa, 0, nil, size, &match)
        log("BTR5 stream \(stream) -> \(bits) bit \(Int(rate)) Hz: \(err == noErr ? "ok" : "error \(err)")")
    }
    var ra = addr(kAudioDevicePropertyNominalSampleRate)
    var r = rate
    let err = AudioObjectSetPropertyData(device, &ra, 0, nil, UInt32(MemoryLayout<Float64>.size), &r)
    if err != noErr { log("BTR5 nominal rate -> \(Int(rate)) Hz: error \(err)") }
}

func setDefaultOutput(_ device: AudioObjectID) {
    for selector in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice] {
        var a = addr(selector)
        var d = device
        let err = AudioObjectSetPropertyData(system, &a, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &d)
        if err != noErr { log("set output \(selector): error \(err)") }
    }
}

let queue = DispatchQueue(label: "btr5-agent")
var proxyShouldBecomeOutput = false
var pending: DispatchWorkItem?

// Only runs on `queue`. A plug fires several device-list changes, and the BTR5 needs a moment before it takes a
// format: wait 1 s after the last change.
func schedule() {
    pending?.cancel()
    let work = DispatchWorkItem { check() }
    pending = work
    queue.asyncAfter(deadline: .now() + 1, execute: work)
}

func check() {
    if proxyShouldBecomeOutput,
       let proxy = objectList(system, kAudioHardwarePropertyDevices).first(where: { stringProperty($0, kAudioDevicePropertyDeviceUID) == proxyDeviceUID }) {
        setDefaultOutput(proxy)
        proxyShouldBecomeOutput = false
        log("output -> FiiO BTR5 · volumen")
    }
    guard let (device, uid) = findBTR5(), let box = objectList(system, kAudioHardwarePropertyBoxList)
            .first(where: { stringProperty($0, kAudioBoxPropertyBoxUID) == proxyBoxUID }),
          let target = proxyTarget(box), target != uid else { return }
    log("BTR5 on another port: \(target) -> \(uid)")
    ensureFormat(device)
    guard setProxyTarget(box, uid) else { log("could not re-target the proxy"); return }
    proxyShouldBecomeOutput = true
    schedule()  // the proxy shows up asynchronously; its device-list change also lands here
}

var devicesAddress = addr(kAudioHardwarePropertyDevices)
let err = AudioObjectAddPropertyListenerBlock(system, &devicesAddress, queue) { _, _ in schedule() }
guard err == noErr else { log("could not listen for device changes: error \(err)"); exit(1) }
log("watching for the FiiO BTR5")
queue.async { check() }
dispatchMain()
