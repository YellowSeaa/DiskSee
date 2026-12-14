// Run through 'make profile'. This standalone command is not bundled with the app.
import AppKit
import Darwin

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "app.diskseesee.DiskSee")
guard apps.count == 1, let app = apps.first else {
    fail("Open one copy of DiskSee.app before profiling.")
}
let seconds = Int(CommandLine.arguments.dropFirst().first ?? "30") ?? 0
guard (1...3600).contains(seconds) else { fail("Set DURATION to a value between 1 and 3600.") }

func counters(for pid: pid_t) -> rusage_info_v2 {
    var info = rusage_info_v2()
    let status = withUnsafeMutablePointer(to: &info) { ptr in
        ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
        }
    }
    guard status == 0 else { fail("DiskSee stopped or its process counters are unavailable.") }
    return info
}

let pid = app.processIdentifier
print("Measuring DiskSee for \(seconds) seconds…")
let startTime = mach_absolute_time()
let start = counters(for: pid)
var current = start
var footprint = 0.0
for _ in 0..<seconds {
    Thread.sleep(forTimeInterval: 1)
    current = counters(for: pid)
    guard current.ri_proc_start_abstime == start.ri_proc_start_abstime else { fail("DiskSee restarted.") }
    footprint += Double(current.ri_phys_footprint) / 1_048_576
}
let elapsed = mach_absolute_time() - startTime
let cpu = current.ri_user_time - start.ri_user_time + (current.ri_system_time - start.ri_system_time)
print(String(format: "Mean CPU (one core = 100%%)   %.3f%%", 100 * Double(cpu) / Double(elapsed)))
print(String(format: "Mean physical footprint      %.2f MiB", footprint / Double(seconds)))
print("Disk writes attributed to app  \(current.ri_diskio_byteswritten - start.ri_diskio_byteswritten) bytes")
