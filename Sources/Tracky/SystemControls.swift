import AppKit
import CoreAudio
import AudioToolbox

/// Reads and changes system state: output volume and built-in display brightness.
enum SystemControls {

    // MARK: Volume (CoreAudio, default output device)

    private static func defaultOutputDevice() -> AudioObjectID? {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    private static var volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain)

    static func volume() -> Float? {
        guard let device = defaultOutputDevice() else { return nil }
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectGetPropertyData(device, &volumeAddress, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }

    static func setVolume(_ value: Float) {
        guard let device = defaultOutputDevice() else { return }
        var volume = Float32(max(0, min(1, value)))
        AudioObjectSetPropertyData(device, &volumeAddress, 0, nil, UInt32(MemoryLayout<Float32>.size), &volume)

        // Raising the volume should unmute, like the hardware keys do.
        var muteAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                                     mScope: kAudioDevicePropertyScopeOutput,
                                                     mElement: kAudioObjectPropertyElementMain)
        var muted = UInt32(volume == 0 ? 1 : 0)
        if AudioObjectHasProperty(device, &muteAddress) {
            AudioObjectSetPropertyData(device, &muteAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size), &muted)
        }
    }

    // MARK: Brightness (private DisplayServices.framework, built-in display)

    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let displayServices = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let getBrightnessFn: GetBrightness? = displayServices
        .flatMap { dlsym($0, "DisplayServicesGetBrightness") }
        .map { unsafeBitCast($0, to: GetBrightness.self) }
    private static let setBrightnessFn: SetBrightness? = displayServices
        .flatMap { dlsym($0, "DisplayServicesSetBrightness") }
        .map { unsafeBitCast($0, to: SetBrightness.self) }

    /// The built-in panel if present, otherwise the main display.
    private static func brightnessDisplay() -> CGDirectDisplayID {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count = UInt32(0)
        CGGetOnlineDisplayList(16, &ids, &count)
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
    }

    static func brightness() -> Float? {
        guard let getBrightnessFn else { return nil }
        var value = Float(0)
        return getBrightnessFn(brightnessDisplay(), &value) == 0 ? value : nil
    }

    static func setBrightness(_ value: Float) {
        _ = setBrightnessFn?(brightnessDisplay(), max(0, min(1, value)))
    }

    // MARK: Edge levels

    static func level(_ side: Side) -> Float? {
        side == .left ? brightness() : volume()
    }

    static func setLevel(_ side: Side, to value: Float) {
        if side == .left {
            setBrightness(value)
            // External monitors follow the built-in one.
            ExternalDisplays.setBrightness(value)
        } else {
            setVolume(value)
        }
    }
}
