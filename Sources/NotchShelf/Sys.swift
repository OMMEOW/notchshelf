import Foundation
import Darwin
import IOKit.ps

/// Reads CPU/RAM/disk/battery/network via public Mach, IOKit and BSD APIs.
final class SysStats {
    private var prevTicks: [UInt32]?
    private var prevNet: (rx: UInt64, tx: UInt64, t: Date)?

    func cpu() -> Double {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard r == KERN_SUCCESS else { return 0 }
        let t = [info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3] // user, system, idle, nice
        defer { prevTicks = t }
        guard let p = prevTicks else { return 0 }
        let d = zip(t, p).map { Double($0 &- $1) }
        let total = d.reduce(0, +)
        return total > 0 ? (total - d[2]) / total : 0
    }

    func ram() -> (used: Double, total: Double) {
        var s = vm_statistics64()
        var c = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &s) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(c)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &c) }
        }
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        guard r == KERN_SUCCESS else { return (0, total) }
        let used = Double(s.active_count + s.wire_count + s.compressor_page_count) * Double(getpagesize())
        return (used, total)
    }

    func disk() -> (used: Double, total: Double) {
        let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        let total = Double(v?.volumeTotalCapacity ?? 0)
        let free = Double(v?.volumeAvailableCapacityForImportantUsage ?? 0)
        return (max(total - free, 0), total)
    }

    func battery() -> (pct: Double, charging: Bool)? {
        let snap = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let list = IOPSCopyPowerSourcesList(snap).takeRetainedValue() as [CFTypeRef]
        for ps in list {
            if let d = IOPSGetPowerSourceDescription(snap, ps)?.takeUnretainedValue() as? [String: Any],
               let cur = d[kIOPSCurrentCapacityKey] as? Int, let mx = d[kIOPSMaxCapacityKey] as? Int, mx > 0 {
                return (Double(cur) / Double(mx), d[kIOPSIsChargingKey] as? Bool ?? false)
            }
        }
        return nil // desktop Mac
    }

    /// bytes/sec down, up across en* interfaces. shortcut: 32-bit counters can wrap once, harmless blip.
    func net() -> (down: Double, up: Double) {
        var rx: UInt64 = 0, tx: UInt64 = 0
        var ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0 else { return (0, 0) }
        var p = ifap
        while let a = p {
            let i = a.pointee
            if let addr = i.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK), String(cString: i.ifa_name).hasPrefix("en"), let d = i.ifa_data {
                let nd = d.assumingMemoryBound(to: if_data.self).pointee
                rx += UInt64(nd.ifi_ibytes); tx += UInt64(nd.ifi_obytes)
            }
            p = i.ifa_next
        }
        freeifaddrs(ifap)
        let now = Date()
        defer { prevNet = (rx, tx, now) }
        guard let pn = prevNet, now.timeIntervalSince(pn.t) > 0.1 else { return (0, 0) }
        let dt = now.timeIntervalSince(pn.t)
        return (Double(rx &- pn.rx) / dt, Double(tx &- pn.tx) / dt)
    }
}

func fmtBytes(_ b: Double) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .memory)
}
