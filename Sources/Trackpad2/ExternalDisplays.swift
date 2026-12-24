import CoreGraphics
import Foundation
import IOKit

/// Brightness of external monitors over DDC/CI, on Apple silicon.
///
/// Uses IOKit's private IOAVService calls (in IOKit itself, loaded at runtime). Monitors without DDC,
/// TVs, and most docks and DisplayLink adapters don't answer; those are skipped.
/// The level is cached per monitor, because DDC reads are slow (about 50 ms) and often fail.
enum ExternalDisplays {
    private typealias CreateWithService = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias WriteI2C = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    private typealias ReadI2C = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    private static let iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)
    private static let create = dlsym(iokit, "IOAVServiceCreateWithService").map { unsafeBitCast($0, to: CreateWithService.self) }
    private static let write = dlsym(iokit, "IOAVServiceWriteI2C").map { unsafeBitCast($0, to: WriteI2C.self) }
    private static let read = dlsym(iokit, "IOAVServiceReadI2C").map { unsafeBitCast($0, to: ReadI2C.self) }

    /// DDC's I2C address, the host's sub-address, and the VCP code for luminance.
    private static let ddcAddress: UInt32 = 0x37
    private static let hostAddress: UInt32 = 0x51
    private static let brightnessCode: UInt8 = 0x10

    private static let queue = DispatchQueue(label: "app.trackpad2.ddc")
    private static var services: [CFTypeRef]?
    /// (current, maximum) per service, as last read or written.
    private static var levels: [Int: (Int, Int)] = [:]
    private static var pending: Float?

    /// Whether any external display is attached at all (cheap; no DDC traffic).
    static var hasExternal: Bool {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &count)
        return ids.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) == 0 }
    }

    /// Sets every DDC monitor to `value` (0...1). Writes are coalesced so a fast swipe doesn't flood the bus.
    static func setBrightness(_ value: Float) {
        guard create != nil, write != nil, hasExternal else { return }
        let first = queue.sync { () -> Bool in
            let idle = pending == nil
            pending = value
            return idle
        }
        guard first else { return }
        queue.async {
            while let target = pending {
                pending = nil
                for (i, service) in allServices().enumerated() {
                    let maximum = levels[i]?.1 ?? readBrightness(service)?.1 ?? 100
                    let raw = Int((target * Float(maximum)).rounded())
                    if writeBrightness(service, raw) { levels[i] = (raw, maximum) }
                }
                usleep(20_000) // DDC needs a short gap between commands
            }
        }
    }

    /// Re-scans monitors (call when displays change).
    static func reset() {
        queue.async {
            services = nil
            levels = [:]
        }
    }

    private static func allServices() -> [CFTypeRef] {
        if let services { return services }
        var found: [CFTypeRef] = []
        var iterator: io_iterator_t = 0
        guard let create, IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            // Only external ports; the built-in panel is driven by DisplayServices.
            let location = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            guard location == "External", let service = create(kCFAllocatorDefault, entry)?.takeRetainedValue() else { continue }
            found.append(service)
        }
        services = found
        return found
    }

    private static func writeBrightness(_ service: CFTypeRef, _ value: Int) -> Bool {
        guard let write else { return false }
        var packet: [UInt8] = [0x84, 0x03, brightnessCode, UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF), 0]
        packet[5] = packet.prefix(5).reduce(UInt8(ddcAddress << 1) ^ UInt8(hostAddress)) { $0 ^ $1 }
        return packet.withUnsafeMutableBytes { write(service, ddcAddress, hostAddress, $0.baseAddress!, UInt32($0.count)) } == kIOReturnSuccess
    }

    private static func readBrightness(_ service: CFTypeRef) -> (Int, Int)? {
        guard let write, let read else { return nil }
        var request: [UInt8] = [0x82, 0x01, brightnessCode, 0]
        request[3] = request.prefix(3).reduce(UInt8(ddcAddress << 1) ^ UInt8(hostAddress)) { $0 ^ $1 }
        guard request.withUnsafeMutableBytes({ write(service, ddcAddress, hostAddress, $0.baseAddress!, UInt32($0.count)) }) == kIOReturnSuccess
        else { return nil }
        usleep(40_000)
        var reply = [UInt8](repeating: 0, count: 12)
        guard reply.withUnsafeMutableBytes({ read(service, ddcAddress, 0, $0.baseAddress!, UInt32($0.count)) }) == kIOReturnSuccess,
              reply[2] == 0x02, reply[3] == 0x00, reply[4] == brightnessCode else { return nil }
        let maximum = Int(reply[6]) << 8 | Int(reply[7])
        let current = Int(reply[8]) << 8 | Int(reply[9])
        return maximum > 0 ? (current, maximum) : nil
    }
}
