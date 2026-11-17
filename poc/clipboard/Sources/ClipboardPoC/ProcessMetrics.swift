import Darwin
import Foundation

struct ProcessMetrics {
    let cpuSeconds: Double
    let residentBytes: UInt64?
    let interruptWakeups: UInt64?
    let platformIdleWakeups: UInt64?
    let machPowerStatus: Int32

    static func sample() -> ProcessMetrics {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let cpu = Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
            + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
        var memory = mach_task_basic_info()
        var memoryCount = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let memoryStatus = withUnsafeMutablePointer(to: &memory) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(memoryCount)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &memoryCount)
            }
        }
        var power = task_power_info()
        var powerCount = mach_msg_type_number_t(MemoryLayout<task_power_info>.size / MemoryLayout<natural_t>.size)
        let powerStatus = withUnsafeMutablePointer(to: &power) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(powerCount)) {
                task_info(mach_task_self_, task_flavor_t(TASK_POWER_INFO), $0, &powerCount)
            }
        }
        return ProcessMetrics(cpuSeconds: cpu, residentBytes: memoryStatus == KERN_SUCCESS ? memory.resident_size : nil,
                              interruptWakeups: powerStatus == KERN_SUCCESS ? power.task_interrupt_wakeups : nil,
                              platformIdleWakeups: powerStatus == KERN_SUCCESS ? power.task_platform_idle_wakeups : nil,
                              machPowerStatus: powerStatus)
    }
}
