import Darwin
import Foundation

// What the kernel has counted for one process so far, on one line:
//   <processor seconds> <of them on performance cores> <instructions> <cycles> <joules> <bytes of memory>
// app_cost.sh and walk_cost.sh read it at the start and the end of a stretch. Processor time alone
// misleads on an Apple chip: a light load runs on slower cores and at a lower clock, so the same
// work takes more processor time than it does under a heavier load. Instructions say how much work
// was done; joules say what it cost (the processor's share only, not the graphics chip or screen).
// A simulator app is an ordinary process of the Mac, so this works on it as on any other.

guard CommandLine.arguments.count == 2, let pid = pid_t(CommandLine.arguments[1]) else {
    FileHandle.standardError.write(Data("usage: app_counters <pid>\n".utf8))
    exit(2)
}
var info = rusage_info_v6()
let failed = withUnsafeMutablePointer(to: &info) { pointer in
    pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
}
guard failed == 0 else { exit(1) }
var timebase = mach_timebase_info_data_t()
mach_timebase_info(&timebase)
func seconds(_ ticks: UInt64) -> Double { Double(ticks) * Double(timebase.numer) / Double(timebase.denom) / 1e9 }
print(String(format: "%.4f %.4f %llu %llu %.6f %llu",
             seconds(info.ri_user_time + info.ri_system_time), seconds(info.ri_user_ptime + info.ri_system_ptime),
             info.ri_instructions, info.ri_cycles, Double(info.ri_energy_nj) / 1e9, info.ri_phys_footprint))
