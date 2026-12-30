import Foundation

let monitor = BatteryMonitor()
let watchMode = CommandLine.arguments.contains("--watch")

func printSnapshot(_ s: BatterySnapshot) {
    guard s.isValid else {
        print("Не удалось прочитать AppleSmartBattery (пустой ответ IOKit).")
        print("Если запускаешь в песочнице — проверь запуск из обычного Терминала.")
        return
    }

    let stateText: String
    if s.fullyCharged && s.externalConnected {
        stateText = "Полностью заряжен (от сети)"
    } else if s.isCharging {
        let adapt = s.adapterWatts.map { " (\($0) Вт адаптер)" } ?? ""
        stateText = "Зарядка\(adapt)"
    } else if s.externalConnected {
        stateText = "От сети (не заряжается)"
    } else {
        stateText = "От батареи"
    }

    let tf = DateFormatter()
    tf.dateFormat = "HH:mm:ss"

    print("────────────────────────────────────────")
    print("Время замера:     \(tf.string(from: s.timestamp))")
    print("Режим:            \(stateText)")
    print("Строка меню:      \(s.menuBarTitle)")
    print(String(format: "Заряд:            %d%% (%d / %d мА·ч, осталось %.1f Вт·ч)",
                 s.uiPercent, s.rawCurrentMah, s.rawMaxMah, s.remainingWh))
    print(String(format: "Напряжение / ток: %.2f В  /  %lld мА (inst: %lld мА)",
                 Double(s.voltageMv) / 1000.0, s.amperageMa, s.instantAmperageMa))
    print(String(format: "Мощность:         %.1f Вт (сейчас)  |  %.1f Вт (сглаженно)",
                 s.wattsInstant, s.wattsSmoothed))

    if !s.externalConnected && !s.isCharging {
        print("Осталось (~стаб): \(formatRussianDuration(s.etaStableMinutes))")
        print("Осталось (inst):  \(formatRussianDuration(s.etaInstantMinutes))")
        print("Осталось (EMA):   \(formatRussianDuration(s.etaSmoothedMinutes))")
        print("Осталось (macOS): \(formatRussianDuration(s.etaSystemMinutes))")
    } else if s.isCharging && !s.fullyCharged {
        print("До полного (~стаб): \(formatRussianDuration(s.etaStableMinutes))")
        print("До полного (inst):  \(formatRussianDuration(s.etaInstantMinutes))")
        print("До полного (EMA):   \(formatRussianDuration(s.etaSmoothedMinutes))")
        print("До полного (macOS): \(formatRussianDuration(s.etaSystemMinutes))")
    }

    if let onBatt = s.onBatteryMinutes {
        let start = s.sessionStartPercent.map { " (с \($0)%)" } ?? ""
        print("От АКБ с зарядки: \(formatRussianDuration(onBatt))\(start)")
    }
    print(String(format: "Здоровье:         %.0f%% (%d / %d мА·ч, датчик: %d мА·ч, циклов: %d/%d, темп.: %.1f°C)",
                 s.healthPercent, s.healthMaxMah, s.designMah, s.rawMaxMah, s.cycleCount, s.designCycleCount, s.temperatureC))
}

if watchMode {
    print("BattWatch CLI — живой мониторинг (Ctrl+C для выхода)\n")
    while true {
        print("\u{001B}[2J\u{001B}[H", terminator: "")
        printSnapshot(monitor.sample())
        fflush(stdout)
        sleep(2)
    }
} else {
    printSnapshot(monitor.sample())
}
