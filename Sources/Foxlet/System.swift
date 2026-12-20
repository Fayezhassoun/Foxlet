import AppKit
import SwiftUI
import EventKit
import IOKit.ps
import FoxletCore
import Darwin

struct SpeedResult {
    var down: Double?
    var up: Double?
    var latency: Double?
    var response: Double?
    init(_ data: Data) throws {
        guard let obj = try JSONSerialization.jsonObject(with:data) as? [String:Any] else { throw ToolError("Invalid speed test response.") }
        func number(_ keys: String...) -> Double? {
            for k in keys { if let v = obj[k] as? NSNumber { return v.doubleValue } }
            return nil
        }
        down = number("dl_throughput","download_throughput").map { $0/1e6 }
        up = number("ul_throughput","upload_throughput").map { $0/1e6 }
        latency = number("base_rtt","responsiveness_base_rtt","idle_rtt")
        response = number("responsiveness","responsiveness_rpm")
        guard up != nil || down != nil else { throw ToolError("No speed data. Check your internet connection.") }
    }
}

@MainActor @Observable
final class SystemStats {
    var cpu: Double?
    var ram = 0.0
    var memory = 0.0
    var diskFree = 0.0
    var diskTotal = 0.0
    var history: [Double] = []
    var battery: Int?
    var charging = false
    var powerConnected = false
    var remaining: Int?
    var speedRunning = false
    var result: SpeedResult?
    var issue: String?
    @ObservationIgnored private var previous: [UInt32]?
    @ObservationIgnored private var process: Process?
    var uptime: String {
        let v = Int(ProcessInfo.processInfo.systemUptime)
        return "\(v/86400)d \((v%86400)/3600)h \((v%3600)/60)m"
    }
    func refresh() {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue:info)/MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to:&info) { ptr in
            ptr.withMemoryRebound(to:integer_t.self,capacity:Int(count)) {
                host_statistics(mach_host_self(),HOST_CPU_LOAD_INFO,$0,&count)
            }
        }
        if result == KERN_SUCCESS {
            let ticks = [info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3]
            if let previous {
                let diff = zip(ticks,previous).map { Double($0 &- $1) }
                let total = diff.reduce(0,+)
                if total > 0 {
                    let load = 1-diff[2]/total
                    cpu = load
                    history = Array((history + [load]).suffix(30))
                }
            }
            previous = ticks
        }
        var stats = vm_statistics64_data_t()
        var vCount = mach_msg_type_number_t(MemoryLayout.size(ofValue:stats)/MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to:&stats) { ptr in
            ptr.withMemoryRebound(to:integer_t.self,capacity:Int(vCount)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &vCount)
            }
        }
        memory = Double(ProcessInfo.processInfo.physicalMemory)/1073741824
        if status == KERN_SUCCESS {
            let used = Double(stats.internal_page_count) + Double(stats.wire_count) + Double(stats.compressor_page_count) - Double(stats.purgeable_count)
            ram = min(memory, max(0,used*Double(vm_kernel_page_size)/1073741824))
        }
        if let values = try? FileManager.default.homeDirectoryForCurrentUser.resourceValues(forKeys: [.volumeTotalCapacityKey,.volumeAvailableCapacityKey]) {
            diskFree = Double(values.volumeAvailableCapacity ?? 0)/1e9
            diskTotal = Double(values.volumeTotalCapacity ?? 0)/1e9
        }
        refreshPower()
    }
    private func refreshPower() {
        guard let value = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(value)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for item in list {
            guard let d = IOPSGetPowerSourceDescription(value,item)?.takeUnretainedValue() as? [String:Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let level = d[kIOPSCurrentCapacityKey] as? Int else { continue }
            let maximum = max(1,d[kIOPSMaxCapacityKey] as? Int ?? 100)
            battery = min(100, Int(round(100*Double(level)/Double(maximum))))
            charging = d[kIOPSIsChargingKey] as? Bool ?? false
            powerConnected = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            remaining = d[charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int
            return
        }
        battery = nil; charging = false; powerConnected = true; remaining = nil
    }
    func testSpeed() {
        guard !speedRunning else { return }
        issue = nil; result = nil; speedRunning = true
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath:"/usr/bin/networkQuality")
        p.arguments = ["-c"]
        p.standardOutput = out; p.standardError = FileHandle.nullDevice
        process = p
        do {
            try p.run()
            DispatchQueue.global(qos:.utility).async { [weak self] in
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.process === p else { return }
                    defer { self.speedRunning = false; self.process = nil }
                    do { self.result = try SpeedResult(data) } catch { self.issue = "Test unavailable. Check your connection and try again." }
                }
            }
        } catch { speedRunning = false; process = nil; issue = error.localizedDescription }
    }
    func cancelSpeed() {
        if let process, process.isRunning { process.terminate() }
        process = nil; speedRunning = false
    }
}

struct AgendaEntry: Identifiable {
    let id: String
    let title: String
    let date: Date
    let end: Date
    let calendar: String
    let color: Color
    let link: URL?
}
@MainActor @Observable
final class Agenda {
    @ObservationIgnored private var store: EKEventStore?
    @ObservationIgnored private var last = Date.distantPast
    var entries: [AgendaEntry] = []
    var enabled = false
    var issue: String?
    var loading = false
    func authorize() {
        guard !loading else { return }
        loading = true
        Task {
            defer { loading = false }
            do {
                let store = EKEventStore()
                guard try await store.requestFullAccessToEvents() else { throw ToolError("Allow Calendar access in System Settings to see events.") }
                self.store = store; enabled = true; issue = nil
                refreshIfNeeded(force:true)
            } catch { issue = error.localizedDescription }
        }
    }
    func disconnect() { store = nil; enabled = false; entries = []; issue = nil }
    func refreshIfNeeded(force:Bool = false) {
        guard enabled, let store, force || Date().timeIntervalSince(last) > 60 else { return }
        guard EKEventStore.authorizationStatus(for:.event) == .fullAccess else { disconnect(); return }
        last = Date()
        let query = store.predicateForEvents(withStart:Date(),end:Date().addingTimeInterval(7*86400),calendars:nil)
        entries = store.events(matching:query)
            .filter { $0.status != .canceled && !$0.isAllDay && $0.endDate > Date() }
            .sorted { $0.startDate < $1.startDate }.prefix(12)
            .map { e in
                AgendaEntry(id:(e.eventIdentifier ?? "") + "\(e.startDate.timeIntervalSince1970)",title:e.title ?? "Untitled",
                            date:e.startDate,end:e.endDate,calendar:e.calendar.title,color:Color(cgColor:e.calendar.cgColor),
                            link:e.url?.scheme == "https" ? e.url : nil)
            }
    }
}
