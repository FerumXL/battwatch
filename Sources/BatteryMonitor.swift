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

struct HealthSample: Codable {
    let timestamp: TimeInterval
    let fccMah: Int
}

struct BatterySessionState: Codable {
    var unpluggedAt: TimeInterval?
    var startPercent: Int?
    var lastWasExternal: Bool?
    var lastRunSeconds: TimeInterval?
    var lastRunStartPercent: Int?
    var lastRunEndPercent: Int?
    var seededFromPmset: Bool?
}

struct BatterySnapshot {
    let timestamp: Date
    let isValid: Bool

    // Percentages & capacities
    let uiPercent: Int
    let rawCurrentMah: Int
    let rawMaxMah: Int
    let healthMaxMah: Int         // stabilized full-charge capacity (no ±1% bouncing)
    let designMah: Int
    let designCycleCount: Int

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
    let etaStableMinutes: Int?   // trimmed-median + slow EMA + rounded + hysteresis
    let etaSystemMinutes: Int?

    // Time running on battery since last charge
    let onBatteryMinutes: Int?
    let sessionStartPercent: Int?
    let lastBatteryRunMinutes: Int?
    let lastRunStartPercent: Int?
    let lastRunEndPercent: Int?

    // Menu bar helper text, e.g. "~1:20 · 16W" (stable) or "1:22 · 16W" (exact)
    func menuBarTitle(stableMode: Bool) -> String {
        guard isValid else { return "— · —W" }

        let w = Int(wattsSmoothed.rounded())
        if fullyCharged && externalConnected {
            return "100% · AC"
        }
        if isCharging {
            let rawEta: Int?
            if uiPercent >= 80, let sys = etaSystemMinutes {
                rawEta = sys
            } else {
                rawEta = stableMode
                    ? (etaStableMinutes ?? etaSmoothedMinutes ?? etaSystemMinutes)
                    : (etaSmoothedMinutes ?? etaInstantMinutes ?? etaSystemMinutes)
            }
            let eta = formatShortDuration(rawEta)
            if eta == "—" { return "⚡ \(uiPercent)% · +\(w)W" }
            let prefix = stableMode ? "⚡ ~" : "⚡ "
            return "\(prefix)\(eta) · +\(w)W"
        }
        if externalConnected {
            return "\(uiPercent)% · \(w)W"
        }
        let rawEta = stableMode
            ? (etaStableMinutes ?? etaSmoothedMinutes ?? etaInstantMinutes ?? etaSystemMinutes)
            : (etaSmoothedMinutes ?? etaInstantMinutes ?? etaSystemMinutes)
        let eta = formatShortDuration(rawEta)
        let prefix = (stableMode && eta != "—") ? "~" : ""
        return "\(prefix)\(eta) · \(w)W"
    }

    var menuBarTitle: String {
        menuBarTitle(stableMode: true)
    }

    static func empty() -> BatterySnapshot {
        BatterySnapshot(
            timestamp: Date(),
            isValid: false,
            uiPercent: 0,
            rawCurrentMah: 0,
            rawMaxMah: 0,
            healthMaxMah: 0,
            designMah: 0,
            designCycleCount: 1000,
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
            etaStableMinutes: nil,
            etaSystemMinutes: nil,
            onBatteryMinutes: nil,
            sessionStartPercent: nil,
            lastBatteryRunMinutes: nil,
            lastRunStartPercent: nil,
            lastRunEndPercent: nil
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

    // EMA state for responsive smoothed power & current
    private var emaAmperageMa: Double?
    private var emaWatts: Double?
    private var lastModeWasCharging: Bool?
    private let emaAlpha: Double = 0.22 // smooths brief 1–2s spikes while tracking load shifts

    // Health stability state: uses NominalChargeCapacity when available,
    // otherwise smoothed/median AppleRawMaxCapacity persisted across sessions
    private var healthSamples: [HealthSample] = []
    private let maxHealthWindowSeconds: TimeInterval = 7 * 24 * 3600 // 7 days
    private var lastHealthSampleTs: TimeInterval = 0
    private var lastDisplayedHealthPercent: Int?

    // Battery session tracker (time on battery since last unplug)
    private var session = BatterySessionState()
    private var isSeedingSession = false
    // Stable ETA state: 5-minute trimmed-median window + slow EMA + hysteresis deadband
    private var stableCurrentWindow: [(ts: TimeInterval, ampMa: Double)] = []
    private let stableWindowSeconds: TimeInterval = 300 // 5 minutes
    private var slowEmaAmperageMa: Double?
    private let slowEmaAlpha: Double = 0.045
    private var lastDisplayedStableEta: Int?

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

        let batteryData = dict["BatteryData"] as? NSDictionary

        let candidateRawCurrent = intValue(from: dict, key: "AppleRawCurrentCapacity")
        let candidateLegacyCurrent = intValue(from: dict, key: "CurrentCapacity")
        let candidateRawMax = intValue(from: dict, key: "AppleRawMaxCapacity")
        let candidateLegacyMax = intValue(from: dict, key: "MaxCapacity")

        // On Apple Silicon, CurrentCapacity/MaxCapacity are percentages (0–100),
        // while AppleRaw*Capacity and NominalChargeCapacity are in mAh.
        let nominalMax = intValue(from: dict, key: "NominalChargeCapacity")
            ?? batteryData.flatMap { intValue(from: $0, key: "NominalChargeCapacity") }

        let rawMax: Int
        if let m = candidateRawMax, m > 200 {
            rawMax = m
        } else if let m = candidateLegacyMax, m > 200 {
            rawMax = m
        } else if let n = nominalMax, n > 200 {
            rawMax = n
        } else {
            rawMax = 0
        }

        let rawCurrent: Int
        if let c = candidateRawCurrent, c > 0, (rawMax == 0 || c <= rawMax * 2) {
            rawCurrent = c
        } else if let m = candidateLegacyMax, m > 200, let c = candidateLegacyCurrent {
            rawCurrent = c
        } else if let pct = ps.uiPercent ?? candidateLegacyCurrent, rawMax > 0, pct <= 100 {
            rawCurrent = Int((Double(rawMax) * Double(pct) / 100.0).rounded())
        } else {
            rawCurrent = 0
        }

        let designMah = intValue(from: dict, key: "DesignCapacity")
            ?? batteryData.flatMap { intValue(from: $0, key: "DesignCapacity") }
            ?? rawMax
        let designCycleCount = intValue(from: dict, key: "DesignCycleCount9C") ?? 1000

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

        // Prefer NominalChargeCapacity (smoothed by hardware) when available;
        // otherwise maintain a persistent median of AppleRawMaxCapacity so Intel
        // gas-gauge drift (±30–60 mAh) doesn't bounce health between 77% and 78%.
        let liveHealthSourceMah = (nominalMax != nil && nominalMax! > 0) ? nominalMax! : rawMax
        let nowTsForHealth = Date().timeIntervalSince1970
        if recordHistory && liveHealthSourceMah > 0 && (nowTsForHealth - lastHealthSampleTs >= 60.0 || healthSamples.isEmpty) {
            healthSamples.append(HealthSample(timestamp: nowTsForHealth, fccMah: liveHealthSourceMah))
            lastHealthSampleTs = nowTsForHealth
            let cutoff = nowTsForHealth - maxHealthWindowSeconds
            healthSamples = healthSamples.filter { $0.timestamp >= cutoff }
            if healthSamples.count > 200 {
                healthSamples.removeFirst(healthSamples.count - 200)
            }
            saveHealthSamples()
        }

        let stableHealthMah: Int
        if let nom = nominalMax, nom > 0 {
            stableHealthMah = nom
        } else if healthSamples.count >= 3 {
            let sorted = healthSamples.map(\.fccMah).sorted()
            stableHealthMah = sorted[sorted.count / 2]
        } else {
            stableHealthMah = liveHealthSourceMah
        }

        let rawHealthPct = designMah > 0 ? (Double(stableHealthMah) / Double(designMah) * 100.0) : 0.0
        let clampedHealthPct = max(0.0, min(100.0, rawHealthPct))
        let displayHealthPct: Double
        if let prevInt = lastDisplayedHealthPercent, abs(clampedHealthPct - Double(prevInt)) < 0.9 {
            displayHealthPct = Double(prevInt)
        } else {
            let roundedInt = Int(clampedHealthPct.rounded())
            lastDisplayedHealthPercent = roundedInt
            displayHealthPct = Double(roundedInt)
        }

        let wearPercent = max(0.0, 100.0 - displayHealthPct)
        let lostMah = max(0, designMah - stableHealthMah)
        let permFail = (intValue(from: dict, key: "PermanentFailureStatus") ?? 0) != 0
        let sysCond = ps.healthCondition
        let condition: BatteryCondition
        if permFail {
            condition = .serviceRecommended
        } else if let raw = sysCond?.lowercased(), raw.contains("service") || raw.contains("replace") || raw.contains("poor") {
            condition = .serviceRecommended
        } else if displayHealthPct <= 0 {
            condition = .unknown
        } else if displayHealthPct < 75.0 || cycleCount >= designCycleCount {
            condition = .serviceRecommended
        } else if displayHealthPct < 85.0 || cycleCount >= Int(Double(designCycleCount) * 0.7) {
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

        // Reset smoothing state when switching between battery & charger
        if lastModeWasCharging != nil && lastModeWasCharging != isCharging {
            emaAmperageMa = nil
            emaWatts = nil
            slowEmaAmperageMa = nil
            stableCurrentWindow.removeAll()
            lastDisplayedStableEta = nil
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
            if let prevSlow = slowEmaAmperageMa {
                slowEmaAmperageMa = slowEmaAlpha * activeAmpAbs + (1.0 - slowEmaAlpha) * prevSlow
            } else {
                slowEmaAmperageMa = activeAmpAbs
            }
            if recordHistory {
                let ts = Date().timeIntervalSince1970
                stableCurrentWindow.append((ts: ts, ampMa: activeAmpAbs))
                let cut = ts - stableWindowSeconds
                if let idx = stableCurrentWindow.firstIndex(where: { $0.ts >= cut }), idx > 0 {
                    stableCurrentWindow.removeFirst(idx)
                }
            }
        } else if emaWatts == nil {
            emaWatts = wattsInstant
        }

        let smoothedWatts = emaWatts ?? wattsInstant
        let smoothedAmp = emaAmperageMa ?? activeAmpAbs
        let stableAmp = computeStableCurrent(fallback: slowEmaAmperageMa ?? smoothedAmp)

        // Calculate ETAs (use mAh / mA to avoid voltage-sag error)
        var etaInstant: Int?
        var etaSmoothed: Int?
        var etaStable: Int?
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
            if stableAmp >= 50 && rawCurrent > 0 {
                let rawMins = (Double(rawCurrent) / stableAmp) * 60.0
                etaStable = stabilizeEta(rawMinutes: rawMins)
            }
            if let sys = intValue(from: dict, key: "AvgTimeToEmpty"), sys > 0, sys < 65535, sys < 48 * 60 {
                etaSystem = sys
            } else {
                etaSystem = ps.timeToEmpty
            }
        } else if isCharging && !fullyCharged {
            if let sys = intValue(from: dict, key: "AvgTimeToFull"), sys > 0, sys < 65535, sys < 24 * 60 {
                etaSystem = sys
            } else {
                etaSystem = ps.timeToFull
            }

            let remainingToFull = max(0, rawMax - rawCurrent)
            if activeAmpAbs >= 50 && remainingToFull > 0 {
                let mins = Int(((Double(remainingToFull) / activeAmpAbs) * 60.0).rounded())
                if mins > 0 && mins < 24 * 60 { etaInstant = mins }
            }
            if smoothedAmp >= 50 && remainingToFull > 0 {
                let mins = Int(((Double(remainingToFull) / smoothedAmp) * 60.0).rounded())
                if mins > 0 && mins < 24 * 60 { etaSmoothed = mins }
            }
            // Above ~80% lithium charging enters the CV taper phase where simple
            // linear division underestimates time to full; prefer controller ETA.
            if uiPercent >= 80, let sys = etaSystem {
                etaStable = stabilizeEta(rawMinutes: Double(sys))
            } else if stableAmp >= 50 && remainingToFull > 0 {
                let rawMins = (Double(remainingToFull) / stableAmp) * 60.0
                etaStable = stabilizeEta(rawMinutes: rawMins)
            } else if let sys = etaSystem {
                etaStable = stabilizeEta(rawMinutes: Double(sys))
            }
        }

        let now = Date()
        let nowTs = now.timeIntervalSince1970

        // Track elapsed time on battery since last unplug
        var sessionDirty = false
        if let wasExt = session.lastWasExternal {
            if wasExt && !externalConnected {
                // Just unplugged!
                session.unpluggedAt = nowTs
                session.startPercent = uiPercent
                session.lastWasExternal = false
                sessionDirty = true
            } else if !wasExt && externalConnected {
                // Just plugged in — archive completed run
                if let startTs = session.unpluggedAt {
                    let elapsed = nowTs - startTs
                    if elapsed >= 60 {
                        session.lastRunSeconds = elapsed
                        session.lastRunStartPercent = session.startPercent
                        session.lastRunEndPercent = uiPercent
                    }
                }
                session.unpluggedAt = nil
                session.startPercent = nil
                session.lastWasExternal = true
                sessionDirty = true
            }
        } else {
            session.lastWasExternal = externalConnected
            if !externalConnected && session.unpluggedAt == nil {
                session.unpluggedAt = nowTs
                session.startPercent = uiPercent
                // Try seeding real unplug timestamp from pmset log once
                seedSessionFromPmsetIfNeeded()
            }
            sessionDirty = true
        }
        if !externalConnected && session.unpluggedAt == nil {
            session.unpluggedAt = nowTs
            session.startPercent = uiPercent
            sessionDirty = true
        }
        if sessionDirty && recordHistory {
            saveSessionState()
        }

        let onBatteryMins: Int? = (!externalConnected && session.unpluggedAt != nil)
            ? max(0, Int((nowTs - session.unpluggedAt!) / 60.0))
            : nil
        let lastRunMins: Int? = session.lastRunSeconds.map { max(1, Int(($0 / 60.0).rounded())) }

        if recordHistory {
            history.append(
                PowerSample(
                    timestamp: nowTs,
                    watts: wattsInstant,
                    percent: Double(uiPercent),
                    isCharging: isCharging,
                    isPluggedIn: externalConnected
                )
            )
            let cutoff = nowTs - maxHistorySeconds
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
            healthMaxMah: stableHealthMah,
            designMah: designMah,
            designCycleCount: designCycleCount,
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
            healthPercent: displayHealthPct,
            wearPercent: wearPercent,
            lostMah: lostMah,
            condition: condition,
            systemConditionRaw: sysCond,
            etaInstantMinutes: etaInstant,
            etaSmoothedMinutes: etaSmoothed,
            etaStableMinutes: etaStable,
            etaSystemMinutes: etaSystem,
            onBatteryMinutes: onBatteryMins,
            sessionStartPercent: session.startPercent,
            lastBatteryRunMinutes: lastRunMins,
            lastRunStartPercent: session.lastRunStartPercent,
            lastRunEndPercent: session.lastRunEndPercent
        )
    }

    private func computeStableCurrent(fallback: Double) -> Double {
        let count = stableCurrentWindow.count
        guard count >= 4 else { return fallback }

        let sorted = stableCurrentWindow.map(\.ampMa).sorted()
        // Drop extreme 15% top/bottom spikes so brief CPU bursts don't jerk ETA around
        let trim = count >= 8 ? max(1, Int(Double(count) * 0.15)) : 0
        let slice = Array(sorted[trim..<(count - trim)])
        let trimmedMean = slice.reduce(0.0, +) / Double(slice.count)
        let slow = slowEmaAmperageMa ?? trimmedMean
        return 0.65 * trimmedMean + 0.35 * slow
    }

    private func stabilizeEta(rawMinutes: Double) -> Int? {
        guard rawMinutes.isFinite, rawMinutes > 0, rawMinutes < 48 * 60 else { return nil }

        // Adaptive rounding: calm approximate increments
        let step: Double
        if rawMinutes < 60 {
            step = 5.0
        } else if rawMinutes < 180 {
            step = 10.0
        } else {
            step = 15.0
        }
        let rounded = max(1, Int((rawMinutes / step).rounded() * step))

        // Hysteresis deadband prevents flipping back and forth (e.g. 1:20 <-> 1:30)
        if let prev = lastDisplayedStableEta {
            let threshold = rawMinutes < 60 ? 4.0 : 8.0
            if abs(rawMinutes - Double(prev)) < threshold {
                return prev
            }
        }
        lastDisplayedStableEta = rounded
        return rounded
    }

    func resetSmoothing() {
        emaAmperageMa = nil
        emaWatts = nil
        slowEmaAmperageMa = nil
        stableCurrentWindow.removeAll()
        lastDisplayedStableEta = nil
    }

    func clearHistory() {
        history.removeAll()
    }

    private var appSupportDir: URL {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = appSupport.appendingPathComponent("BattWatch", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var historyFileURL: URL {
        appSupportDir.appendingPathComponent("history.json")
    }

    private var healthFileURL: URL {
        appSupportDir.appendingPathComponent("health.json")
    }

    private var sessionFileURL: URL {
        appSupportDir.appendingPathComponent("session.json")
    }

    private func loadSessionState() {
        guard let data = try? Data(contentsOf: sessionFileURL),
              let decoded = try? JSONDecoder().decode(BatterySessionState.self, from: data)
        else { return }
        session = decoded
    }

    private func saveSessionState() {
        guard let data = try? JSONEncoder().encode(session) else { return }
        try? data.write(to: sessionFileURL, options: .atomic)
    }

    func seedSessionFromPmsetIfNeeded() {
        guard session.seededFromPmset != true, !isSeedingSession else { return }
        isSeedingSession = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let parsed = Self.findLastUnplugFromPmset()
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isSeedingSession = false
                self.session.seededFromPmset = true
                if let p = parsed, self.session.lastWasExternal == false {
                    // Only move unpluggedAt earlier if pmset shows an earlier real unplug
                    if self.session.unpluggedAt == nil || p.timestamp < self.session.unpluggedAt! {
                        self.session.unpluggedAt = p.timestamp
                        self.session.startPercent = p.charge
                    }
                }
                self.saveSessionState()
            }
        }
    }

    private static func findLastUnplugFromPmset() -> (timestamp: TimeInterval, charge: Int)? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        proc.arguments = ["-g", "log"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do { try proc.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard let text = String(data: data, encoding: .utf8) else { return nil }

        let pattern = #"^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} [+-]\d{4}).*Using (Batt|AC)\(Charge:\s*(\d+)\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd HH:mm:ss Z"

        var lastUnplug: (timestamp: TimeInterval, charge: Int)?
        var prevWasAC = true

        for raw in text.split(separator: "\n") {
            let line = String(raw)
            let range = NSRange(line.startIndex..., in: line)
            guard let m = regex.firstMatch(in: line, range: range),
                  let rDate = Range(m.range(at: 1), in: line),
                  let rMode = Range(m.range(at: 2), in: line),
                  let rChg = Range(m.range(at: 3), in: line),
                  let date = df.date(from: String(line[rDate])),
                  let chg = Int(line[rChg])
            else { continue }

            let isBatt = line[rMode] == "Batt"
            if isBatt {
                if prevWasAC {
                    lastUnplug = (date.timeIntervalSince1970, chg)
                }
                prevWasAC = false
            } else {
                prevWasAC = true
            }
        }
        return lastUnplug
    }

    private func loadHealthSamples() {
        guard let data = try? Data(contentsOf: healthFileURL),
              let decoded = try? JSONDecoder().decode([HealthSample].self, from: data)
        else { return }
        let cutoff = Date().timeIntervalSince1970 - maxHealthWindowSeconds
        healthSamples = decoded.filter { $0.timestamp >= cutoff }
        lastHealthSampleTs = healthSamples.last?.timestamp ?? 0
    }

    private func saveHealthSamples() {
        guard let data = try? JSONEncoder().encode(healthSamples) else { return }
        try? data.write(to: healthFileURL, options: .atomic)
    }

    func loadHistory() {
        loadHealthSamples()
        loadSessionState()
        seedSessionFromPmsetIfNeeded()
        let url = historyFileURL
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([PowerSample].self, from: data)
        else { return }
        let cutoff = Date().timeIntervalSince1970 - maxHistorySeconds
        history = decoded.filter { $0.timestamp >= cutoff }

        // Seed 5-min stable window from recent history so ETA stays calm right after restart
        let windowCutoff = Date().timeIntervalSince1970 - stableWindowSeconds
        let recent = history.filter { $0.timestamp >= windowCutoff && $0.watts > 0.2 }
        if let last = recent.last {
            let matching = recent.filter { $0.isCharging == last.isCharging }
            // Approximate mA from watts using nominal ~11.4V (quickly replaced by live IOKit samples)
            stableCurrentWindow = matching.map { (ts: $0.timestamp, ampMa: ($0.watts / 11.4) * 1000.0) }
            lastModeWasCharging = last.isCharging
            let avg = stableCurrentWindow.map(\.ampMa).reduce(0.0, +) / Double(max(1, stableCurrentWindow.count))
            if avg > 10 {
                slowEmaAmperageMa = avg
            }
        }
    }

    func saveHistory() {
        let cutoff = Date().timeIntervalSince1970 - maxHistorySeconds
        let trimmed = history.filter { $0.timestamp >= cutoff }
        guard let data = try? JSONEncoder().encode(trimmed) else { return }
        try? data.write(to: historyFileURL, options: .atomic)
    }
}
