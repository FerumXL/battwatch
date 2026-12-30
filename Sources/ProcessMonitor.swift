import AppKit
import Foundation

struct EnergyProcess {
    let name: String
    let primaryPID: Int32
    let pids: [Int32]
    let cpuPercent: Double
    let powerScore: Double        // Apple top POWER (CPU + wakeups)
    let impactScore: Double       // Combined load score (POWER + RAM + sleep assertions)
    let memoryMB: Double
    let idleWakeups: Int
    let preventsDisplaySleep: Bool
    let preventsSystemSleep: Bool
    let canQuit: Bool
}

struct SystemLoadSnapshot {
    let totalCPUPercent: Double   // user + sys (0–100)
    let usedRAMGB: Double
    let totalRAMGB: Double
    let topProcesses: [EnergyProcess]
}

enum ProcessMonitor {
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
        "perfpowerservice",
        "systemstats",
        "sysmond",
        "mediaremoted",
        "contextstored",
        "battwatch",
        "top",
        "ps",
        "zsh",
        "bash",
    ]

    static func sampleSystemLoad(limit: Int = 3) -> SystemLoadSnapshot {
        let totalRAMGB = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0
        let assertions = readSleepAssertions()
        let pidNames = readFullProcessNames()

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/top")
        // 2 samples so %CPU, POWER (Energy Impact), and IDLEW have real deltas (no root needed)
        proc.arguments = ["-l", "2", "-s", "1", "-n", "40", "-o", "power", "-stats", "pid,cpu,mem,power,idlew"]

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice

        do {
            try proc.run()
        } catch {
            return SystemLoadSnapshot(totalCPUPercent: 0, usedRAMGB: 0, totalRAMGB: totalRAMGB, topProcesses: [])
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()

        guard proc.terminationStatus == 0,
              let fullText = String(data: data, encoding: .utf8)
        else {
            return SystemLoadSnapshot(totalCPUPercent: 0, usedRAMGB: 0, totalRAMGB: totalRAMGB, topProcesses: [])
        }

        // Take only the 2nd sample block (first block starts at byte 0 without leading newline)
        let blocks = fullText.components(separatedBy: "\nProcesses:")
        let sampleBlock = blocks.count >= 2 ? ("Processes:" + blocks[blocks.count - 1]) : fullText

        var totalCPU = 0.0
        var usedRAMGB = 0.0
        var inTable = false

        struct Bucket {
            var name: String
            var primaryPID: Int32
            var topPower: Double
            var pids: [Int32]
            var totalCPU: Double
            var totalPower: Double
            var totalMemMB: Double
            var totalIdleW: Int
            var preventsDisplay: Bool
            var preventsSystem: Bool
        }

        let selfPID = getpid()
        let topPID = proc.processIdentifier
        var buckets: [String: Bucket] = [:]

        for rawLine in sampleBlock.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("CPU usage:") {
                // "CPU usage: 24.6% user, 39.83% sys, 36.9% idle"
                let user = extractNumber(in: line, pattern: #"([0-9]+(?:\.[0-9]+)?)%\s+user"#) ?? 0
                let sys = extractNumber(in: line, pattern: #"([0-9]+(?:\.[0-9]+)?)%\s+sys"#) ?? 0
                totalCPU = min(100.0, user + sys)
                continue
            }
            if line.hasPrefix("PhysMem:") {
                // "PhysMem: 7775M used (1732M wired, 40M compressor), 416M unused."
                if let usedM = extractMemoryMB(in: line, pattern: #"([0-9]+(?:\.[0-9]+[KMG]?))\s+used"#) {
                    usedRAMGB = usedM / 1024.0
                }
                continue
            }
            if line.hasPrefix("PID") && line.contains("POWER") {
                inTable = true
                continue
            }
            guard inTable, !line.isEmpty else { continue }

            let cols = line.split(whereSeparator: { $0.isWhitespace })
            guard cols.count >= 5,
                  let pidInt = Int32(cols[0]),
                  let cpu = Double(cols[1].replacingOccurrences(of: "%", with: "")),
                  let memMB = parseMemTokenMB(String(cols[2])),
                  let power = Double(cols[3].replacingOccurrences(of: "+", with: "").replacingOccurrences(of: "-", with: ""))
            else { continue }

            if pidInt == selfPID || pidInt == topPID { continue }
            let idleW = Int(cols[4].replacingOccurrences(of: "+", with: "").replacingOccurrences(of: "-", with: "")) ?? 0

            guard let rawName = pidNames[pidInt] else { continue }
            let appName = normalizeAppName(rawName)
            let key = appName.lowercased()
            if key == "top" || key == "battwatch" { continue }

            let pDisp = assertions.display.contains(pidInt)
            let pSys = assertions.system.contains(pidInt)

            if var b = buckets[key] {
                b.pids.append(pidInt)
                b.totalCPU += cpu
                b.totalPower += power
                b.totalMemMB += memMB
                b.totalIdleW += idleW
                b.preventsDisplay = b.preventsDisplay || pDisp
                b.preventsSystem = b.preventsSystem || pSys
                if power > b.topPower {
                    b.topPower = power
                    b.primaryPID = pidInt
                }
                buckets[key] = b
            } else {
                buckets[key] = Bucket(
                    name: appName,
                    primaryPID: pidInt,
                    topPower: power,
                    pids: [pidInt],
                    totalCPU: cpu,
                    totalPower: power,
                    totalMemMB: memMB,
                    totalIdleW: idleW,
                    preventsDisplay: pDisp,
                    preventsSystem: pSys
                )
            }
        }

        // Also include sleep-preventing apps even if they weren't in top-40 power
        for pid in assertions.display.union(assertions.system) {
            if pid == selfPID || pid == topPID { continue }
            guard let rawName = pidNames[pid] else { continue }
            let appName = normalizeAppName(rawName)
            let key = appName.lowercased()
            let pDisp = assertions.display.contains(pid)
            let pSys = assertions.system.contains(pid)
            if var b = buckets[key] {
                b.preventsDisplay = b.preventsDisplay || pDisp
                b.preventsSystem = b.preventsSystem || pSys
                buckets[key] = b
            } else {
                buckets[key] = Bucket(
                    name: appName,
                    primaryPID: pid,
                    topPower: 0,
                    pids: [pid],
                    totalCPU: 0,
                    totalPower: 0,
                    totalMemMB: 0,
                    totalIdleW: 0,
                    preventsDisplay: pDisp,
                    preventsSystem: pSys
                )
            }
        }

        let scored: [EnergyProcess] = buckets.values.map { b in
            let ramContribution = (b.totalMemMB / 1024.0) * 4.0
            let sleepBonus = (b.preventsDisplay ? 12.0 : 0.0) + (b.preventsSystem && !b.preventsDisplay ? 5.0 : 0.0)
            let impact = b.totalPower + ramContribution + sleepBonus
            let isProtected = protectedNames.contains(b.name.lowercased())
            return EnergyProcess(
                name: b.name,
                primaryPID: b.primaryPID,
                pids: b.pids,
                cpuPercent: b.totalCPU,
                powerScore: b.totalPower,
                impactScore: impact,
                memoryMB: b.totalMemMB,
                idleWakeups: b.totalIdleW,
                preventsDisplaySleep: b.preventsDisplay,
                preventsSystemSleep: b.preventsSystem,
                canQuit: !isProtected
            )
        }
        .filter { $0.impactScore >= 2.0 || $0.preventsDisplaySleep || $0.preventsSystemSleep }
        .sorted { $0.impactScore > $1.impactScore }

        return SystemLoadSnapshot(
            totalCPUPercent: totalCPU,
            usedRAMGB: usedRAMGB,
            totalRAMGB: totalRAMGB,
            topProcesses: Array(scored.prefix(limit))
        )
    }

    private static func readFullProcessNames() -> [Int32: String] {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/ps")
        proc.arguments = ["-axo", "pid=,comm="]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do { try proc.run() } catch { return [:] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard let text = String(data: data, encoding: .utf8) else { return [:] }

        var map: [Int32: String] = [:]
        for line in text.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            let parts = t.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
            if parts.count == 2, let pid = Int32(parts[0]) {
                map[pid] = String(parts[1])
            }
        }
        return map
    }

    private static func readSleepAssertions() -> (display: Set<Int32>, system: Set<Int32>) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        proc.arguments = ["-g", "assertions"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do { try proc.run() } catch { return ([], []) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard let text = String(data: data, encoding: .utf8) else { return ([], []) }

        var display: Set<Int32> = []
        var system: Set<Int32> = []
        guard let regex = try? NSRegularExpression(pattern: #"pid\s+([0-9]+)\("#) else { return ([], []) }

        for line in text.split(separator: "\n") {
            let s = String(line)
            let range = NSRange(s.startIndex..., in: s)
            guard let match = regex.firstMatch(in: s, range: range),
                  let r = Range(match.range(at: 1), in: s),
                  let pid = Int32(s[r])
            else { continue }

            if s.contains("NoDisplaySleepAssertion") || s.contains("PreventUserIdleDisplaySleep") {
                display.insert(pid)
            } else if s.contains("PreventUserIdleSystemSleep") || s.contains("NoIdleSleepAssertion") {
                system.insert(pid)
            }
        }
        return (display, system)
    }

    private static func normalizeAppName(_ raw: String) -> String {
        var name = URL(fileURLWithPath: raw).lastPathComponent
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
        if name.hasPrefix("com.apple.WebKit") {
            return "Safari / WebKit"
        }
        if name.count > 24 {
            name = String(name.prefix(23)) + "…"
        }
        return name
    }

    private static func extractNumber(in text: String, pattern: String) -> Double? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(m.range(at: 1), in: text)
        else { return nil }
        return Double(text[r])
    }

    private static func extractMemoryMB(in text: String, pattern: String) -> Double? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(m.range(at: 1), in: text)
        else { return nil }
        return parseMemTokenMB(String(text[r]))
    }

    private static func parseMemTokenMB(_ token: String) -> Double? {
        let cleaned = token.replacingOccurrences(of: "+", with: "").replacingOccurrences(of: "-", with: "").uppercased()
        guard !cleaned.isEmpty else { return nil }
        let last = cleaned.last!
        if last == "G", let v = Double(cleaned.dropLast()) { return v * 1024.0 }
        if last == "M", let v = Double(cleaned.dropLast()) { return v }
        if last == "K", let v = Double(cleaned.dropLast()) { return v / 1024.0 }
        if last == "B", let v = Double(cleaned.dropLast()) { return v / 1_048_576.0 }
        return Double(cleaned)
    }

    static func quit(_ process: EnergyProcess) {
        guard process.canQuit else { return }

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
        kill(process.primaryPID, SIGTERM)
    }
}
