import Darwin
import Foundation
import IOKit

public enum SystemProbe {
    public static func read() -> Reading {
        Reading(time: Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9,
                disks: diskCounters(), memory: memoryStats())
    }

    private static func diskCounters() -> [UInt64: DiskCounters] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"),
                                           &iterator) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(iterator) }
        var results = [UInt64: DiskCounters]()
        while case let drive = IOIteratorNext(iterator), drive != 0 {
            defer { IOObjectRelease(drive) }
            var id: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(drive, &id) == KERN_SUCCESS,
                  let stats = IORegistryEntryCreateCFProperty(drive, "Statistics" as CFString,
                                                              kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? [String: NSNumber],
                  let read = stats["Bytes (Read)"], let write = stats["Bytes (Write)"],
                  let reads = stats["Operations (Read)"], let writes = stats["Operations (Write)"]
            else { continue }
            results[id] = DiskCounters(read: read.uint64Value, write: write.uint64Value,
                                       operations: reads.uint64Value &+ writes.uint64Value)
        }
        return results
    }

    private static func memoryStats() -> MemoryStats {
        var swap = xsw_usage()
        var swapSize = MemoryLayout.size(ofValue: swap)
        let used = sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 ? swap.xsu_used : nil
        var level: UInt32 = 0
        var length = MemoryLayout.size(ofValue: level)
        _ = sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &length, nil, 0)
        let pressure: Pressure = switch UInt(level) {
        case DispatchSource.MemoryPressureEvent.normal.rawValue: .normal
        case DispatchSource.MemoryPressureEvent.warning.rawValue: .warning
        case DispatchSource.MemoryPressureEvent.critical.rawValue: .critical
        default: .unknown
        }

        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var vm = vm_statistics64_data_t()
        let size = MemoryLayout.size(ofValue: vm) / MemoryLayout<integer_t>.stride
        var count = mach_msg_type_number_t(size)
        let result = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: size) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        // A page count estimates logical swap traffic, not actual SSD bytes.
        let out = result == KERN_SUCCESS ? vm.swapouts &* UInt64(getpagesize()) : nil
        return MemoryStats(used: used, outBytes: out, pressure: pressure)
    }

    public static func capacity() -> Capacity? {
        var info = statfs()
        guard statfs("/System/Volumes/Data", &info) == 0 || statfs("/", &info) == 0 else { return nil }
        let size = Double(info.f_bsize)
        return Capacity(total: Double(info.f_blocks) * size, available: Double(info.f_bavail) * size)
    }
}
