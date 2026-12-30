import Foundation

enum AppLanguage: String {
    case ru
    case en

    static let defaultsKey = "battwatch.language"

    static func loadInitial() -> AppLanguage {
        if let saved = UserDefaults.standard.string(forKey: defaultsKey),
           let lang = AppLanguage(rawValue: saved) {
            return lang
        }
        let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
        return preferred.hasPrefix("ru") ? .ru : .en
    }

    func save() {
        UserDefaults.standard.set(rawValue, forKey: Self.defaultsKey)
    }
}

struct L10n {
    let lang: AppLanguage

    private func t(_ ru: String, _ en: String) -> String {
        lang == .ru ? ru : en
    }

    // Status
    var noSensor: String { t("Нет доступа к датчику", "Sensor unavailable") }
    var noSensorSub: String { t("Не удалось прочитать AppleSmartBattery", "Could not read AppleSmartBattery") }
    var chargedAC: String { t("Заряжен · от сети", "Charged · AC") }
    var pluggedInFullSub: String { t("Подключён к адаптеру питания", "Connected to power adapter") }
    func charging(_ watts: Int?) -> String {
        if let w = watts { return t("Зарядка (\(w) Вт)", "Charging (\(w) W)") }
        return t("Зарядка", "Charging")
    }
    var onACNotCharging: String { t("От сети (пауза зарядки)", "On AC (not charging)") }
    var poweredByAdapter: String { t("Питание от адаптера", "Running on power adapter") }
    var onBattery: String { t("От батареи", "On Battery") }

    // Hero subtitle
    func remainingSub(_ instMins: Int?, stable: Bool) -> String {
        if stable {
            return t("примерно (5-мин окно) · сейчас \(duration(instMins))", "approx. (5-min window) · now \(duration(instMins))")
        }
        return t("осталось · мгновенно \(duration(instMins))", "remaining · instant \(duration(instMins))")
    }
    func toFullSub(_ instMins: Int?, stable: Bool, hasAnyEta: Bool) -> String {
        if !hasAnyEta {
            return t("до полного заряда: расчёт (идёт дозарядка)…", "to full charge: calculating (finishing)…")
        }
        if stable {
            return t("до полного заряда (~5-мин окно) · сейчас \(duration(instMins))", "to full charge (5-min window) · now \(duration(instMins))")
        }
        return t("до полного заряда · мгновенно \(duration(instMins))", "to full charge · instant \(duration(instMins))")
    }
    var etaModeLabels: [String] {
        lang == .ru ? ["~Стаб.", "Точно"] : ["~Stable", "Exact"]
    }

    // Updates
    var updateBtnCheck: String { t("↻ Обновить", "↻ Update") }
    var updateChecking: String { t("Проверка обновлений на GitHub…", "Checking GitHub for updates…") }
    func updateUpToDate(_ v: String) -> String { t("Актуальная версия v\(v)", "Up to date (v\(v))") }
    func updateAvailableInline(_ v: String) -> String { t("Доступна новая версия v\(v) — нажми «Обновить»", "Update v\(v) available — click Update") }
    var updateDownloading: String { t("Скачиваю установщик…", "Downloading installer…") }
    var updateOpenedInstaller: String { t("Установщик открыт из «Загрузок»", "Installer opened from Downloads") }
    var updateCheckFailed: String { t("Не удалось проверить обновления", "Could not check for updates") }
    var updateDownloadFailed: String { t("Ошибка загрузки — открываю страницу релиза", "Download failed — opening release page") }
    func updateAlertTitle(_ v: String) -> String { t("Доступно обновление BattWatch v\(v)", "BattWatch v\(v) is available") }
    func updateAlertBody(_ current: String, _ latest: String) -> String {
        t("У тебя установлена v\(current). Скачать установщик v\(latest) и открыть его автоматически?",
          "You're running v\(current). Download the v\(latest) installer and open it automatically?")
    }
    var updateAlertInstall: String { t("Скачать и установить", "Download & Install") }
    var updateAlertOpenPage: String { t("Открыть GitHub", "Open GitHub") }
    var updateAlertLater: String { t("Позже", "Later") }

    // Trio metrics
    var nowTitle: String { t("СЕЙЧАС", "NOW") }
    var smoothedTitle: String { t("СГЛАЖЕННО", "SMOOTHED") }
    var macOSTitle: String { t("ПО macOS", "macOS EST.") }

    // Units
    var wattsUnit: String { t("Вт", "W") }
    var whUnit: String { t("Вт·ч", "Wh") }
    var mahUnit: String { t("мА·ч", "mAh") }
    var maUnit: String { t("мА", "mA") }
    var vUnit: String { t("В", "V") }

    func fmtWatts(_ w: Double) -> String { String(format: "%.1f %@", w, wattsUnit) }
    func fmtWh(_ wh: Double) -> String { String(format: "%.1f %@", wh, whUnit) }
    func fmtMa(_ ma: Int64) -> String { "\(ma) \(maUnit)" }
    func fmtVolts(_ mv: Int) -> String { String(format: "%.2f %@", Double(mv) / 1000.0, vUnit) }

    func duration(_ minutes: Int?) -> String {
        guard let m = minutes, m > 0, m < 48 * 60 else {
            return t("расчёт…", "calculating…")
        }
        let h = m / 60
        let rem = m % 60
        if lang == .ru {
            return h == 0 ? "\(rem) мин" : "\(h) ч \(rem) мин"
        } else {
            return h == 0 ? "\(rem) min" : "\(h)h \(rem)m"
        }
    }

    // Graph
    var graphTitle: String { t("Расход за последний час", "Power draw (last hour)") }
    var graphCollecting: String { t("Собираю данные для графика…", "Collecting power samples…") }
    var graphNow: String { t("сейчас", "now") }
    func graphSpan(minutes: Int) -> String {
        lang == .ru ? "−\(minutes) мин" : "−\(minutes)m"
    }
    var graphSummaryEmpty: String {
        t("мин — · ср — · пик —", "min — · avg — · peak —")
    }
    func graphSummary(min: Double, avg: Double, peak: Double) -> String {
        if lang == .ru {
            return String(format: "мин %.1f · ср %.1f · пик %.1f Вт", min, avg, peak)
        } else {
            return String(format: "min %.1f · avg %.1f · peak %.1f W", min, avg, peak)
        }
    }

    // Electrical details
    var energyLeftKey: String { t("Осталось", "Energy left") }
    var currentKey: String { t("Ток", "Current") }
    var voltageKey: String { t("Напряжение", "Voltage") }
    var tempKey: String { t("Температура", "Temperature") }
    var sinceLastChargeKey: String { t("От АКБ с зарядки", "On battery since charge") }
    var lastBatteryRunKey: String { t("Прошлая сессия АКБ", "Last battery run") }
    var onChargeNowValue: String { t("на зарядке", "plugged in") }
    func sessionValue(minutes: Int, startPercent: Int?) -> String {
        let dur = minutes == 0 ? t("< 1 мин", "< 1 min") : duration(minutes)
        if let p = startPercent {
            return dur + t(" · с \(p)%", " · from \(p)%")
        }
        return dur
    }
    func lastRunValue(minutes: Int, startPct: Int?, endPct: Int?) -> String {
        let dur = duration(minutes)
        if let s = startPct, let e = endPct {
            return "\(dur) · \(s)%→\(e)%"
        }
        return dur
    }

    // Battery Health section
    var healthSectionTitle: String { t("Состояние батареи", "Battery Health") }
    var healthCapacityKey: String { t("Ёмкость", "Capacity") }
    var healthWearKey: String { t("Износ", "Wear") }
    var healthCyclesKey: String { t("Циклы", "Cycles") }
    var healthDesignKey: String { t("Паспорт", "Design") }

    func conditionText(_ cond: BatteryCondition) -> String {
        switch cond {
        case .good:
            return t("Нормальное", "Good")
        case .fair:
            return t("Умеренный износ", "Fair")
        case .serviceRecommended:
            return t("Нужна замена", "Service Recommended")
        case .unknown:
            return t("Неизвестно", "Unknown")
        }
    }

    func conditionTip(_ cond: BatteryCondition, rawFccMah: Int) -> String {
        let note: String
        switch cond {
        case .good:
            note = t("Батарея в отличной форме.", "Battery is in great shape.")
        case .fair:
            note = t("Ёмкость снижена, но работать можно комфортно.", "Reduced capacity, still fine for daily use.")
        case .serviceRecommended:
            note = t("Сильный износ — лучше держать зарядку рядом или заменить.", "Noticeable wear — consider servicing or keeping plugged in.")
        case .unknown:
            note = t("Ожидание данных от контроллера.", "Waiting for battery controller data.")
        }
        if rawFccMah > 0 {
            return note + t(" (датчик сейчас: \(rawFccMah) мА·ч)", " (live sensor: \(rawFccMah) mAh)")
        }
        return note
    }

    // Top overall energy load
    var topAppsTitle: String { t("Главная нагрузка", "Top Energy Impact") }
    var topAppsLoading: String { t("Анализирую нагрузку…", "Measuring load…") }
    var topAppsEmpty: String { t("Тихо — сильной нагрузки нет", "All quiet — low load") }
    var keepsDisplayAwakeBadge: String { t("не гасит экран", "keeps display on") }
    var keepsSystemAwakeBadge: String { t("не даёт спать", "prevents sleep") }
    func systemSummary(cpu: Double, usedGB: Double, totalGB: Double) -> String {
        if usedGB > 0.1 && totalGB > 0.1 {
            return String(format: "CPU %.0f%% · RAM %.1f/%.0f GB", cpu, usedGB, totalGB)
        }
        return String(format: "CPU %.0f%%", cpu)
    }
    func processTooltip(_ p: EnergyProcess) -> String {
        var parts = [
            t("Индекс нагрузки: \(Int(p.impactScore.rounded()))", "Impact score: \(Int(p.impactScore.rounded()))"),
            String(format: "Energy %.1f", p.powerScore),
            String(format: "CPU %.1f%%", p.cpuPercent),
            p.memoryMB >= 1024 ? String(format: "RAM %.1f GB", p.memoryMB / 1024.0) : String(format: "RAM %.0f MB", p.memoryMB),
        ]
        if p.idleWakeups > 0 {
            parts.append(t("пробуждений: \(p.idleWakeups)", "wakeups: \(p.idleWakeups)"))
        }
        if p.preventsDisplaySleep {
            parts.append(keepsDisplayAwakeBadge)
        } else if p.preventsSystemSleep {
            parts.append(keepsSystemAwakeBadge)
        }
        return parts.joined(separator: " · ")
    }
    var quitAppTooltip: String { t("Закрыть приложение", "Quit app") }
    func quitConfirmTitle(_ name: String) -> String { t("Закрыть «\(name)»?", "Quit \"\(name)\"?") }
    var quitConfirmBody: String {
        t("Приложение получит команду завершения. Несохранённые данные могут быть потеряны.",
          "The app will be asked to quit gracefully. Unsaved changes may be lost.")
    }
    var cancelBtn: String { t("Отмена", "Cancel") }

    // Footer controls
    var intervalLabels: [String] {
        lang == .ru ? ["2с", "5с", "10с"] : ["2s", "5s", "10s"]
    }
    var resetBtn: String { t("Сброс", "Reset") }
    var quitBtn: String { t("Выход", "Quit") }
}
