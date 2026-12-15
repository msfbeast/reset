import AppKit
import Darwin

/// Keeps Reset's memory near what it actually uses, and records how it changes so a slow climb can be traced.
///
/// After five days one copy held 526 MB with only 87 MB of live objects: about 115 MB was malloc memory freed after
/// heavy work (usage scans, the cache save, the dashboard) that the allocator kept, and 258 MB was graphics memory
/// that short tests never reproduced. `relieve()` hands the first back; the log is for finding the second.
enum MemoryWatch {
    struct Reading: Equatable {
        /// What Activity Monitor calls Memory.
        var footprint: Int64
        /// The part of it that is graphics memory (window backing stores, images on the GPU).
        var graphics: Int64
    }

    /// This process's footprint, from the kernel's own accounting.
    static func read() -> Reading? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        guard kr == KERN_SUCCESS else { return nil }
        return Reading(footprint: Int64(info.phys_footprint), graphics: info.ledger_tag_graphics_footprint)
    }

    /// Returns memory the allocator holds but no longer uses to macOS. Off the main thread: it walks every zone.
    static func relieve(_ reason: String) {
        DispatchQueue.global(qos: .utility).async {
            let freed = malloc_zone_pressure_relief(nil, 0)
            if freed >= 16 << 20 { log("released \(freed >> 20) MB after \(reason)") }
        }
    }

    // MARK: Log

    static var logURL: URL { WidgetSnapshot.url.deletingLastPathComponent().appendingPathComponent("memory-log.txt") }

    /// The log stays small: past this it keeps its newer half.
    static let maxLogBytes = 256 * 1024

    private static let queue = DispatchQueue(label: "reset.memorywatch")
    private static var observers: [NSObjectProtocol] = []

    /// One line: time, footprint and graphics in MB, and what happened.
    static func line(_ r: Reading?, event: String, at date: Date = Date()) -> String {
        let mb: (Int64) -> String = { String($0 >> 20) }
        return "\(ISO8601DateFormatter().string(from: date)) footprint=\(r.map { mb($0.footprint) } ?? "?")MB"
            + " graphics=\(r.map { mb($0.graphics) } ?? "?")MB \(event)"
    }

    static func log(_ event: String) {
        let text = line(read(), event: event) + "\n"
        queue.async {
            let url = logURL
            if let h = try? FileHandle(forWritingTo: url) {
                defer { try? h.close() }
                let end = (try? h.seekToEnd()) ?? 0
                try? h.write(contentsOf: Data(text.utf8))
                if end > UInt64(maxLogBytes), let all = try? Data(contentsOf: url) {
                    try? trimmed(all).write(to: url, options: .atomic)
                }
            } else {
                try? Data(text.utf8).write(to: url, options: .atomic)
            }
        }
    }

    /// The newer half of the log, starting at a whole line.
    static func trimmed(_ data: Data) -> Data {
        let half = data.suffix(data.count / 2)
        guard let nl = half.firstIndex(of: UInt8(ascii: "\n")) else { return half }
        return Data(half[half.index(after: nl)...])
    }

    /// Logs the events graphics memory might follow: waking, displays changing, and an hourly reading.
    static func start() {
        let ws = NSWorkspace.shared.notificationCenter
        observers = [
            ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in log("woke") },
            NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
                log("displays changed")
            },
        ]
        log("launched")
        Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in log("hourly") }
    }
}
