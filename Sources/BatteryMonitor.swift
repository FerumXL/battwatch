import Foundation
import IOKit
import IOKit.ps

enum BatteryCondition {
    case good
    case fair
    case serviceRecommended
    case unknown
}

struct PowerSample: Codable {
    let timestamp: TimeInterval
    let watts: Double
    let percent: Double
    let isCharging: Bool
    let isPluggedIn: Bool
}

struct BatterySnapshot {
    let timestamp: Date
    let isValid: Bool

    // Percentages & capacities
    let uiPercent: Int
    let rawCurrentMah: Int
    let rawMaxMah: Int
    let designMah: Int

    // Electrical metrics
    let voltageMv: Int
    let amperageMa: Int64        // negative = discharging, positive = charging
    let instantAmperageMa: Int64 // more responsive raw reading
    let wattsInstant: Double     // always >= 0 magnitude
    let wattsSmoothed: Double    // EMA-smoothed magnitude
    let remainingWh: Double

    // Status
    let externalConnected: Bool
    let isCharging: Bool
    let fullyCharged: Bool
    let adapterWatts: Int?

    // Health & thermals
    let cycleCount: Int
    let temperatureC: Double
    let healthPercent: Double
    let wearPercent: Double
    let lostMah: Int
    let condition: BatteryCondition
    let systemConditionRaw: String?

    // Time estimates in minutes (nil when unavailable / calculating)
    let etaInstantMinutes: Int?
    let etaSmoothedMinutes: Int?
    let etaSystemMinutes: Int?

    // Menu bar helper text, e.g. "2:45 · 14W"
    var menuBarTitle: String {
        guard isValid else { return "— · —W" }

        let w = Int(wattsSmoothed.rounded())
        if fullyCharged && externalConnected {
            return "100% · AC"
        }
        if isCharging {
            let eta = formatShortDuration(etaSmoothedMinutes ?? etaSystemMinutes)
            return eta == "—" ? "⚡ \(uiPercent)% · +\(w)W" : "⚡ \(eta) · +\(w)W"
        }
        if externalConnected {
            return "\(uiPercent)% · \(w)W"
        }
        let eta = formatShortDuration(etaSmoothedMinutes ?? etaInstantMinutes ?? etaSystemMinutes)
        return "\(eta) · \(w)W"
    }

    static func empty() -> BatterySnapshot {
        BatterySnapshot(
            timestamp: Date(),
            isValid: false,
            uiPercent: 0,
            rawCurrentMah: 0,
            rawMaxMah: 0,
            designMah: 0,
            voltageMv: 0,
            amperageMa: 0,
            instantAmperageMa: 0,
            wattsInstant: 0,
            wattsSmoothed: 0,
            remainingWh: 0,
            externalConnected: false,
            isCharging: false,
            fullyCharged: false,
            adapterWatts: nil,
            cycleCount: 0,
            temperatureC: 0,
            healthPercent: 0,
            wearPercent: 0,
            lostMah: 0,
            condition: .unknown,
            systemConditionRaw: nil,
            etaInstantMinutes: nil,
            etaSmoothedMinutes: nil,
            etaSystemMinutes: nil
        )
    }
}

func formatShortDuration(_ minutes: Int?) -> String {
    guard let m = minutes, m > 0, m < 48 * 60 else { return "—" }
    let h = m / 60
    let rem = m % 60
    return String(format: "%d:%02d", h, rem)
}

func formatRussianDuration(_ minutes: Int?) -> String {
    guard let m = minutes, m > 0, m < 48 * 60 else { return "расчёт…" }
    let h = m / 60
    let rem = m % 60
    if h == 0 { return "\(rem) мин" }
    return "\(h) ч \(rem) мин"
}

final class BatteryMonitor {
    private(set) var history: [PowerSample] = []
    private let maxHistorySeconds: TimeInterval = 3600 // 1 hour

    // EMA state for smoothed power & current
    private var emaAmperageMa: Double?
    private var emaWatts: Double?
    private var lastModeWasCharging: Bool?
    private let emaAlpha: Double = 0.22 // smooths brief 1–2s spikes while tracking load shifts

    private func signedInt64(from dict: NSDictionary, key: String) -> Int64? {
        guard let num = dict[key] as? NSNumber else { return nil }
        return Int64(bitPattern: num.uint64Value)
    }

    private func intValue(from dict: NSDictionary, key: String) -> Int? {
        guard let num = dict[key] as? NSNumber else { return nil }
        return num.intValue
    }

    private func boolValue(from dict: NSDictionary, key: String) -> Bool? {
        guard let num = dict[key] as? NSNumber else { return nil }
        return num.boolValue
    }

    private func readSmartBatteryDict() -> NSDictionary? {
        let matching = IOServiceMatching("AppleSmartBattery")
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        var props: Unmanaged<CFMutableDictionary>?
        let kr = IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0)
        guard kr == kIOReturnSuccess, let dict = props?.takeRetainedValue() as NSDictionary? else {
            return nil
        }
        return dict.count > 0 ? dict : nil
    }

    private func readPowerSourceSummary() -> (uiPercent: Int?, timeToEmpty: Int?, timeToFull: Int?, isCharging: Bool?, externalConnected: Bool?, healthCondition: String?) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
              let first = list.first,
              let desc = IOPSGetPowerSourceDescription(blob, first)?.takeUnretainedValue() as? [String: Any]
        else {
            return (nil, nil, nil, nil, nil, nil)
        }

        let cur = desc[kIOPSCurrentCapacityKey as String] as? Int
        let max = desc[kIOPSMaxCapacityKey as String] as? Int
        let uiPercent: Int? = (cur != nil && max != nil && max! > 0) ? Int((Double(cur!) / Double(max!) * 100.0).rounded()) : cur

        let tte = desc[kIOPSTimeToEmptyKey as String] as? Int
        let ttf = desc[kIOPSTimeToFullChargeKey as String] as? Int
        let isCharging = desc[kIOPSIsChargingKey as String] as? Bool
        let state = desc[kIOPSPowerSourceStateKey as String] as? String
        let ext = state.map { $0 == kIOPSACPowerValue }
        let cond = desc["BatteryHealthCondition"] as? String ?? desc["BatteryHealth"] as? String

        let validTte = (tte != nil && tte! > 0 && tte! < 48 * 60) ? tte : nil
        let validTtf = (ttf != nil && ttf! > 0 && ttf! < 48 * 60) ? ttf : nil
        return (uiPercent, validTte, validTtf, isCharging, ext, cond)
    }

    func sample(recordHistory: Bool = true) -> BatterySnapshot {
        guard let dict = readSmartBatteryDict() else {
            return BatterySnapshot.empty()
        }

        let ps = readPowerSourceSummary()

        let rawCurrent = intValue(from: dict, key: "AppleRawCurrentCapacity")
            ?? intValue(from: dict, key: "CurrentCapacity")
            ?? 0
        let rawMax = intValue(from: dict, key: "AppleRawMaxCapacity")
            ?? intValue(from: dict, key: "MaxCapacity")
            ?? 0
        let designMah = intValue(from: dict, key: "DesignCapacity") ?? rawMax

        let voltageMv = intValue(from: dict, key: "Voltage") ?? 0
        let avgAmp = signedInt64(from: dict, key: "Amperage") ?? 0
        let instAmp = signedInt64(from: dict, key: "InstantAmperage") ?? avgAmp

        let externalConnected = boolValue(from: dict, key: "ExternalConnected") ?? ps.externalConnected ?? false
        let isCharging = boolValue(from: dict, key: "IsCharging") ?? ps.isCharging ?? false
        let fullyCharged = boolValue(from: dict, key: "FullyCharged") ?? false

        let cycleCount = intValue(from: dict, key: "CycleCount") ?? 0
        let rawTemp = intValue(from: dict, key: "Temperature") ?? 0
        let temperatureC = rawTemp > 0 ? Double(rawTemp) / 100.0 : 0.0

        var adapterWatts: Int?
        if let adapter = dict["AdapterDetails"] as? NSDictionary {
            adapterWatts = intValue(from: adapter, key: "Watts")
        }

        let computedPercent = rawMax > 0 ? Int((Double(rawCurrent) / Double(rawMax) * 100.0).rounded()) : 0
        let uiPercent = ps.uiPercent ?? max(0, min(100, computedPercent))
        let healthPercent = designMah > 0 ? (Double(rawMax) / Double(designMah) * 100.0) : 0.0
        let wearPercent = max(0.0, 100.0 - healthPercent)
        let lostMah = max(0, designMah - rawMax)
        let permFail = (intValue(from: dict, key: "PermanentFailureStatus") ?? 0) != 0
        let sysCond = ps.healthCondition
        let condition: BatteryCondition
        if permFail {
            condition = .serviceRecommended
        } else if let raw = sysCond?.lowercased(), raw.contains("service") || raw.contains("replace") || raw.contains("poor") {
            condition = .serviceRecommended
        } else if healthPercent <= 0 {
            condition = .unknown
        } else if healthPercent < 75.0 || cycleCount >= 1000 {
            condition = .serviceRecommended
        } else if healthPercent < 85.0 || cycleCount >= 700 {
            condition = .fair
        } else {
            condition = .good
        }

        // Electrical draw magnitude in Watts
        let instAmpAbs = abs(Double(instAmp))
        let avgAmpAbs = abs(Double(avgAmp))
        let activeAmpAbs = instAmpAbs > 0 ? instAmpAbs : avgAmpAbs
        let wattsInstant = (Double(voltageMv) * activeAmpAbs) / 1_000_000.0
        let remainingWh = (Double(rawCurrent) * Double(voltageMv)) / 1_000_000.0

        // Reset EMA when switching between battery & charger so estimates don't smear across modes
        if lastModeWasCharging != nil && lastModeWasCharging != isCharging {
            emaAmperageMa = nil
            emaWatts = nil
        }
        lastModeWasCharging = isCharging

        if activeAmpAbs > 10 {
            if let prev = emaAmperageMa {
                emaAmperageMa = emaAlpha * activeAmpAbs + (1.0 - emaAlpha) * prev
            } else {
                emaAmperageMa = activeAmpAbs
            }
            if let prevW = emaWatts {
                emaWatts = emaAlpha * wattsInstant + (1.0 - emaAlpha) * prevW
            } else {
                emaWatts = wattsInstant
            }
        } else if emaWatts == nil {
            emaWatts = wattsInstant
        }

        let smoothedWatts = emaWatts ?? wattsInstant
        let smoothedAmp = emaAmperageMa ?? activeAmpAbs

        // Calculate ETAs (use mAh / mA to avoid voltage-sag error)
        var etaInstant: Int?
        var etaSmoothed: Int?
        var etaSystem: Int?

        if !externalConnected && !isCharging {
            if activeAmpAbs >= 50 && rawCurrent > 0 {
                let mins = Int(((Double(rawCurrent) / activeAmpAbs) * 60.0).rounded())
                if mins > 0 && mins < 48 * 60 { etaInstant = mins }
            }
            if smoothedAmp >= 50 && rawCurrent > 0 {
                let mins = Int(((Double(rawCurrent) / smoothedAmp) * 60.0).rounded())
                if mins > 0 && mins < 48 * 60 { etaSmoothed = mins }
            }
            if let sys = intValue(from: dict, key: "AvgTimeToEmpty"), sys > 0, sys < 65535, sys < 48 * 60 {
                etaSystem = sys
            } else {
                etaSystem = ps.timeToEmpty
            }
        } else if isCharging && !fullyCharged {
            let remainingToFull = max(0, rawMax - rawCurrent)
            if activeAmpAbs >= 50 && remainingToFull > 0 {
                let mins = Int(((Double(remainingToFull) / activeAmpAbs) * 60.0).rounded())
                if mins > 0 && mins < 24 * 60 { etaInstant = mins }
            }
            if smoothedAmp >= 50 && remainingToFull > 0 {
                let mins = Int(((Double(remainingToFull) / smoothedAmp) * 60.0).rounded())
                if mins > 0 && mins < 24 * 60 { etaSmoothed = mins }
            }
            if let sys = intValue(from: dict, key: "AvgTimeToFull"), sys > 0, sys < 65535, sys < 24 * 60 {
                etaSystem = sys
            } else {
                etaSystem = ps.timeToFull
            }
        }

        let now = Date()
        if recordHistory {
            history.append(
                PowerSample(
                    timestamp: now.timeIntervalSince1970,
                    watts: wattsInstant,
                    percent: Double(uiPercent),
                    isCharging: isCharging,
                    isPluggedIn: externalConnected
                )
            )
            let cutoff = now.timeIntervalSince1970 - maxHistorySeconds
            if let firstValidIdx = history.firstIndex(where: { $0.timestamp >= cutoff }), firstValidIdx > 0 {
                history.removeFirst(firstValidIdx)
            }
        }

        return BatterySnapshot(
            timestamp: now,
            isValid: true,
            uiPercent: uiPercent,
            rawCurrentMah: rawCurrent,
            rawMaxMah: rawMax,
            designMah: designMah,
            voltageMv: voltageMv,
            amperageMa: avgAmp,
            instantAmperageMa: instAmp,
            wattsInstant: wattsInstant,
            wattsSmoothed: smoothedWatts,
            remainingWh: remainingWh,
            externalConnected: externalConnected,
            isCharging: isCharging,
            fullyCharged: fullyCharged,
            adapterWatts: adapterWatts,
            cycleCount: cycleCount,
            temperatureC: temperatureC,
            healthPercent: healthPercent,
            wearPercent: wearPercent,
            lostMah: lostMah,
            condition: condition,
            systemConditionRaw: sysCond,
            etaInstantMinutes: etaInstant,
            etaSmoothedMinutes: etaSmoothed,
            etaSystemMinutes: etaSystem
        )
    }

    func resetSmoothing() {
        emaAmperageMa = nil
        emaWatts = nil
    }

    func clearHistory() {
        history.removeAll()
    }

    private var historyFileURL: URL {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = appSupport.appendingPathComponent("BattWatch", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("history.json")
    }

    func loadHistory() {
        let url = historyFileURL
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([PowerSample].self, from: data)
        else { return }
        let cutoff = Date().timeIntervalSince1970 - maxHistorySeconds
        history = decoded.filter { $0.timestamp >= cutoff }
    }

    func saveHistory() {
        let cutoff = Date().timeIntervalSince1970 - maxHistorySeconds
        let trimmed = history.filter { $0.timestamp >= cutoff }
        guard let data = try? JSONEncoder().encode(trimmed) else { return }
        try? data.write(to: historyFileURL, options: .atomic)
    }
}
