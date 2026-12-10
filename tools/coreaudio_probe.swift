// Read-only Core Audio probe: lists output devices and their volume/mute controls,
// channels and sample rates. Changes nothing.
// Run: swift coreaudio_probe.swift [name-filter]
import CoreAudio
import Foundation

func addr(_ sel: AudioObjectPropertySelector,
          _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
          _ elem: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: elem)
}

func fourCC(_ v: UInt32) -> String {
    let b = [24, 16, 8, 0].map { UInt8((v >> UInt32($0)) & 0xff) }
    return String(bytes: b, encoding: .ascii) ?? String(v)
}

func getString(_ id: AudioObjectID, _ sel: AudioObjectPropertySelector) -> String {
    var a = addr(sel)
    var s: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &s) == noErr, let v = s else { return "?" }
    return v.takeRetainedValue() as String
}

func getArray<T: BitwiseCopyable>(_ id: AudioObjectID, _ a0: AudioObjectPropertyAddress, _ t: T.Type) -> [T] {
    var a = a0
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
    let n = Int(size) / MemoryLayout<T>.stride
    let p = UnsafeMutablePointer<T>.allocate(capacity: n)
    defer { p.deallocate() }
    guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, p) == noErr else { return [] }
    return Array(UnsafeBufferPointer(start: p, count: n))
}

func getScalar<T: BitwiseCopyable>(_ id: AudioObjectID, _ a0: AudioObjectPropertyAddress, _ zero: T) -> T? {
    var a = a0
    guard AudioObjectHasProperty(id, &a) else { return nil }
    var v = zero
    var size = UInt32(MemoryLayout<T>.size)
    return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr ? v : nil
}

func settable(_ id: AudioObjectID, _ a0: AudioObjectPropertyAddress) -> String {
    var a = a0
    guard AudioObjectHasProperty(id, &a) else { return "absent" }
    var s: DarwinBoolean = false
    return AudioObjectIsPropertySettable(id, &a, &s) == noErr ? (s.boolValue ? "settable" : "read-only") : "?"
}

let filter = CommandLine.arguments.count > 1 ? CommandLine.arguments[1].lowercased() : ""
let out = kAudioObjectPropertyScopeOutput
let devices = getArray(AudioObjectID(kAudioObjectSystemObject), addr(kAudioHardwarePropertyDevices), AudioObjectID.self)
let defaultOut = getScalar(AudioObjectID(kAudioObjectSystemObject), addr(kAudioHardwarePropertyDefaultOutputDevice), AudioObjectID(0))

for d in devices {
    let name = getString(d, kAudioObjectPropertyName)
    let streams = getArray(d, addr(kAudioDevicePropertyStreams, out), AudioStreamID.self)
    if streams.isEmpty { continue } // output devices only
    if !filter.isEmpty && !name.lowercased().contains(filter) { continue }

    print("=== \(name)  (id \(d)\(d == defaultOut ? ", DEFAULT OUTPUT" : ""))")
    print("  manufacturer: \(getString(d, kAudioObjectPropertyManufacturer))")
    print("  UID: \(getString(d, kAudioDevicePropertyDeviceUID))")
    if let t = getScalar(d, addr(kAudioDevicePropertyTransportType), UInt32(0)) { print("  transport: \(fourCC(t))") }

    var ch = 0
    var la = addr(kAudioDevicePropertyStreamConfiguration, out)
    var lsize: UInt32 = 0
    if AudioObjectGetPropertyDataSize(d, &la, 0, nil, &lsize) == noErr {
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(lsize), alignment: 16)
        defer { raw.deallocate() }
        if AudioObjectGetPropertyData(d, &la, 0, nil, &lsize, raw) == noErr {
            let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
            ch = list.reduce(0) { $0 + Int($1.mNumberChannels) }
        }
    }
    print("  output channels: \(ch)")

    if let sr = getScalar(d, addr(kAudioDevicePropertyNominalSampleRate), Float64(0)) { print("  nominal sample rate: \(sr)") }
    let rates = getArray(d, addr(kAudioDevicePropertyAvailableNominalSampleRates), AudioValueRange.self)
    print("  available rates: " + rates.map { $0.mMinimum == $0.mMaximum ? "\(Int($0.mMinimum))" : "\(Int($0.mMinimum))-\(Int($0.mMaximum))" }.joined(separator: ", "))
    for s in streams {
        if let f = getScalar(s, addr(kAudioStreamPropertyPhysicalFormat), AudioStreamBasicDescription()) {
            print("  stream \(s) physical format: \(Int(f.mSampleRate)) Hz, \(f.mBitsPerChannel) bit, \(f.mChannelsPerFrame) ch, fmt \(fourCC(f.mFormatID))")
        }
    }

    // Volume / mute per element: 0 = main, 1..ch = individual channels.
    for e in 0...UInt32(max(ch, 2)) {
        let vol = addr(kAudioDevicePropertyVolumeScalar, out, e)
        let db = addr(kAudioDevicePropertyVolumeDecibels, out, e)
        let mute = addr(kAudioDevicePropertyMute, out, e)
        let v = getScalar(d, vol, Float32(-1))
        let dbv = getScalar(d, db, Float32(-999))
        let m = getScalar(d, mute, UInt32(9))
        print("  element \(e): volume=\(v.map { String($0) } ?? "none") [\(settable(d, vol))], dB=\(dbv.map { String($0) } ?? "none"), mute=\(m.map { String($0) } ?? "none") [\(settable(d, mute))]")
    }

    // Controls the driver published (volume, mute, data source, ...).
    let controls = getArray(d, addr(kAudioObjectPropertyControlList), AudioObjectID.self)
    if controls.isEmpty { print("  control objects: none") }
    for c in controls {
        let cls = getScalar(c, addr(kAudioObjectPropertyClass), UInt32(0)) ?? 0
        let sc = getScalar(c, addr(kAudioControlPropertyScope), UInt32(0)) ?? 0
        let el = getScalar(c, addr(kAudioControlPropertyElement), UInt32(0)) ?? 0
        print("  control \(c): class=\(fourCC(cls)) scope=\(fourCC(sc)) element=\(el)")
    }
}
