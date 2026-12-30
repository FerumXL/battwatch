import AppKit
import Foundation

struct EnergyProcess {
    let name: String
    let primaryPID: Int32
    let pids: [Int32]
    let cpuPercent: Double
    let memoryMB: Double
    let canQuit: Bool
}

enum ProcessMonitor {
    // Critical system/self processes where Quit button should never appear
    private static let protectedNames: Set<String> = [
        "windowserver",
        "kernel_task",
        "launchd",
        "loginwindow",
        "finder",
        "dock",
        "systemuiserver",
        "controlcenter",
        "notificationcenter",
        "coreaudiod",
        "bluetoothd",
        "airportd",
        "configd",
        "mds",
        "mds_stores",
        "opendirectoryd",
        "logd",
        "powerd",
        "notifyd",
        "hidd",
        "battwatch",
        "ps",
        "zsh",
        "bash",
    ]

    static func topProcesses(limit: Int = 3, minCPU: Double = 0.8) -> [EnergyProcess] {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/ps")
        proc.arguments = ["-arcwwwxo", "pid=,pcpu=,rss=,comm="]

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice

        do {
            try proc.run()
        } catch {
            return []
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()

        guard proc.terminationStatus == 0,
              let output = String(data: data, encoding: .utf8)
        else { return [] }

        struct Bucket {
            var name: String
            var primaryPID: Int32
            var topCPU: Double
            var pids: [Int32]
            var totalCPU: Double
            var totalRSSKB: Double
        }

        let selfPID = getpid()
        var buckets: [String: Bucket] = [:]

        for rawLine in output.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }

            // Parse first 3 whitespace-separated numeric fields; remainder is command name
            let scanner = Scanner(string: line)
            scanner.charactersToBeSkipped = .whitespaces
            guard let pidInt = scanner.scanInt(),
                  let cpu = scanner.scanDouble(),
                  let rss = scanner.scanDouble()
            else { continue }

            let pid = Int32(pidInt)
            if pid == selfPID { continue }
            guard cpu >= 0.2 || rss >= 50_000 else { continue }

            let cmdStart = scanner.currentIndex
            let rawComm = String(line[cmdStart...]).trimmingCharacters(in: .whitespaces)
            guard !rawComm.isEmpty else { continue }

            let appName = normalizeAppName(rawComm)
            let key = appName.lowercased()

            if var existing = buckets[key] {
                existing.pids.append(pid)
                existing.totalCPU += cpu
                existing.totalRSSKB += rss
                if cpu > existing.topCPU {
                    existing.topCPU = cpu
                    existing.primaryPID = pid
                }
                buckets[key] = existing
            } else {
                buckets[key] = Bucket(
                    name: appName,
                    primaryPID: pid,
                    topCPU: cpu,
                    pids: [pid],
                    totalCPU: cpu,
                    totalRSSKB: rss
                )
            }
        }

        let sorted = buckets.values
            .filter { $0.totalCPU >= minCPU && $0.name.lowercased() != "battwatch" }
            .sorted { $0.totalCPU > $1.totalCPU }
            .prefix(limit)

        return sorted.map { b in
            let isProtected = protectedNames.contains(b.name.lowercased())
            return EnergyProcess(
                name: b.name,
                primaryPID: b.primaryPID,
                pids: b.pids,
                cpuPercent: b.totalCPU,
                memoryMB: b.totalRSSKB / 1024.0,
                canQuit: !isProtected
            )
        }
    }

    private static func normalizeAppName(_ raw: String) -> String {
        var name = URL(fileURLWithPath: raw).lastPathComponent
        // Group Chromium / Electron / WebKit helper processes under parent app name
        let suffixes = [
            " Helper (Renderer)",
            " Helper (GPU)",
            " Helper (Plugin)",
            " Helper (Alerts)",
            " Helper (Networking)",
            " Helper",
            " Graphics and Media",
            " Networking",
            " Web Content",
        ]
        for s in suffixes where name.hasSuffix(s) {
            name = String(name.dropLast(s.count))
        }
        if name == "com.apple.WebKit" || name == "com.apple.WebKit.WebContent" || name == "com.apple.WebKit.GPU" {
            return "Safari / WebKit"
        }
        if name.count > 26 {
            name = String(name.prefix(25)) + "…"
        }
        return name
    }

    static func quit(_ process: EnergyProcess) {
        guard process.canQuit else { return }

        // Prefer graceful NSRunningApplication terminate when a matching GUI app exists
        for pid in process.pids {
            if let app = NSRunningApplication(processIdentifier: pid) {
                app.terminate()
                return
            }
        }
        if let app = NSWorkspace.shared.runningApplications.first(where: {
            ($0.localizedName ?? "").caseInsensitiveCompare(process.name) == .orderedSame
        }) {
            app.terminate()
            return
        }

        // Fallback: graceful SIGTERM to user process
        kill(process.primaryPID, SIGTERM)
    }
}
