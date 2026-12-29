import AppKit

final class PopoverViewController: NSViewController {
    var onIntervalChange: ((TimeInterval) -> Void)?
    var onClearHistory: (() -> Void)?
    var onQuit: (() -> Void)?

    private let statusDot = NSView()
    private let statusLabel = NSTextField(labelWithString: "От батареи")
    private let percentLabel = NSTextField(labelWithString: "—%")
    private let heroEtaLabel = NSTextField(labelWithString: "—")
    private let heroSubLabel = NSTextField(labelWithString: "расчёт времени…")
    private let progressBar = NSProgressIndicator()

    private let wattsNowLabel = NSTextField(labelWithString: "— Вт")
    private let wattsEmaLabel = NSTextField(labelWithString: "— Вт")
    private let etaMacLabel = NSTextField(labelWithString: "—")

    private let graphSummaryLabel = NSTextField(labelWithString: "мин — · ср — · пик —")
    private let graphView = PowerGraphView(frame: .zero)

    private let energyLabel = NSTextField(labelWithString: "—")
    private let currentLabel = NSTextField(labelWithString: "—")
    private let voltageLabel = NSTextField(labelWithString: "—")
    private let tempLabel = NSTextField(labelWithString: "—")
    private let healthLabel = NSTextField(labelWithString: "Здоровье: —")

    private let intervalSegment = NSSegmentedControl(labels: ["2с", "5с", "10с"], trackingMode: .selectOne, target: nil, action: nil)

    override func loadView() {
        let root = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 344, height: 424))
        root.material = .popover
        root.blendingMode = .behindWindow
        root.state = .active
        view = root

        // Header
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 4
        statusDot.layer?.backgroundColor = NSColor.systemTeal.cgColor
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        statusDot.widthAnchor.constraint(equalToConstant: 8).isActive = true
        statusDot.heightAnchor.constraint(equalToConstant: 8).isActive = true

        statusLabel.font = .systemFont(ofSize: 12, weight: .medium)
        statusLabel.textColor = .secondaryLabelColor

        percentLabel.font = .monospacedDigitSystemFont(ofSize: 13.5, weight: .semibold)
        percentLabel.textColor = .labelColor

        let headerLeft = NSStackView(views: [statusDot, statusLabel])
        headerLeft.orientation = .horizontal
        headerLeft.spacing = 6
        headerLeft.alignment = .centerY

        let header = NSStackView(views: [headerLeft, NSView(), percentLabel])
        header.orientation = .horizontal
        header.alignment = .centerY

        // Hero ETA
        heroEtaLabel.font = .monospacedDigitSystemFont(ofSize: 34, weight: .bold)
        heroEtaLabel.textColor = .labelColor
        heroSubLabel.font = .systemFont(ofSize: 11.5, weight: .regular)
        heroSubLabel.textColor = .secondaryLabelColor

        progressBar.style = .bar
        progressBar.isIndeterminate = false
        progressBar.minValue = 0
        progressBar.maxValue = 100
        progressBar.controlSize = .small

        // Trio metrics card
        let trioBox = makeCard()
        let trioRow = NSStackView(views: [
            makeMiniMetric(title: "СЕЙЧАС", valueField: wattsNowLabel),
            makeSeparatorVertical(),
            makeMiniMetric(title: "СГЛАЖЕННО", valueField: wattsEmaLabel),
            makeSeparatorVertical(),
            makeMiniMetric(title: "ПО macOS", valueField: etaMacLabel),
        ])
        trioRow.orientation = .horizontal
        trioRow.distribution = .fill
        trioRow.alignment = .centerY
        trioRow.spacing = 8
        trioRow.translatesAutoresizingMaskIntoConstraints = false
        trioBox.addSubview(trioRow)
        NSLayoutConstraint.activate([
            trioRow.topAnchor.constraint(equalTo: trioBox.topAnchor, constant: 8),
            trioRow.bottomAnchor.constraint(equalTo: trioBox.bottomAnchor, constant: -8),
            trioRow.leadingAnchor.constraint(equalTo: trioBox.leadingAnchor, constant: 10),
            trioRow.trailingAnchor.constraint(equalTo: trioBox.trailingAnchor, constant: -10),
        ])

        // Graph header + view
        let graphTitle = NSTextField(labelWithString: "Расход за последний час")
        graphTitle.font = .systemFont(ofSize: 11.5, weight: .semibold)
        graphTitle.textColor = .labelColor

        graphSummaryLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        graphSummaryLabel.textColor = .secondaryLabelColor

        let graphHeader = NSStackView(views: [graphTitle, NSView(), graphSummaryLabel])
        graphHeader.orientation = .horizontal
        graphHeader.alignment = .centerY

        graphView.translatesAutoresizingMaskIntoConstraints = false
        graphView.heightAnchor.constraint(equalToConstant: 122).isActive = true

        // Details grid
        let detailsBox = makeCard()
        let grid = NSGridView(views: [
            [makeKeyLabel("Осталось"), energyLabel, makeKeyLabel("Ток"), currentLabel],
            [makeKeyLabel("Напряжение"), voltageLabel, makeKeyLabel("Температура"), tempLabel],
        ])
        grid.rowSpacing = 5
        grid.columnSpacing = 10
        grid.translatesAutoresizingMaskIntoConstraints = false
        [energyLabel, currentLabel, voltageLabel, tempLabel].forEach {
            $0.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            $0.textColor = .labelColor
            $0.alignment = .right
        }
        detailsBox.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: detailsBox.topAnchor, constant: 8),
            grid.bottomAnchor.constraint(equalTo: detailsBox.bottomAnchor, constant: -8),
            grid.leadingAnchor.constraint(equalTo: detailsBox.leadingAnchor, constant: 10),
            grid.trailingAnchor.constraint(equalTo: detailsBox.trailingAnchor, constant: -10),
        ])

        // Health row
        healthLabel.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
        healthLabel.textColor = .secondaryLabelColor
        healthLabel.alignment = .center

        // Footer controls
        intervalSegment.selectedSegment = 0
        intervalSegment.controlSize = .small
        intervalSegment.target = self
        intervalSegment.action = #selector(intervalChanged)

        let clearBtn = NSButton(title: "Сброс", target: self, action: #selector(clearClicked))
        clearBtn.bezelStyle = .rounded
        clearBtn.controlSize = .small

        let quitBtn = NSButton(title: "Выход", target: self, action: #selector(quitClicked))
        quitBtn.bezelStyle = .rounded
        quitBtn.controlSize = .small

        let footer = NSStackView(views: [intervalSegment, NSView(), clearBtn, quitBtn])
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = 6

        let bottomLine = makeHorizontalLine()

        // Main vertical stack
        let mainStack = NSStackView(views: [
            header,
            heroEtaLabel,
            heroSubLabel,
            progressBar,
            trioBox,
            graphHeader,
            graphView,
            detailsBox,
            healthLabel,
            bottomLine,
            footer,
        ])
        mainStack.orientation = .vertical
        mainStack.alignment = .leading
        mainStack.spacing = 8
        mainStack.setCustomSpacing(2, after: heroEtaLabel)
        mainStack.setCustomSpacing(10, after: progressBar)
        mainStack.setCustomSpacing(10, after: trioBox)
        mainStack.setCustomSpacing(4, after: graphHeader)
        mainStack.setCustomSpacing(8, after: graphView)
        mainStack.setCustomSpacing(6, after: healthLabel)
        mainStack.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(mainStack)

        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            mainStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            mainStack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            mainStack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
            header.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            progressBar.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            trioBox.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            graphHeader.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            graphView.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            detailsBox.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            healthLabel.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            bottomLine.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            footer.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
        ])
    }

    func update(snapshot s: BatterySnapshot, history: [PowerSample]) {
        guard isViewLoaded else { return }
        guard s.isValid else {
            statusLabel.stringValue = "Нет доступа к датчику"
            statusDot.layer?.backgroundColor = NSColor.systemGray.cgColor
            heroEtaLabel.stringValue = "—"
            heroSubLabel.stringValue = "Не удалось прочитать AppleSmartBattery"
            return
        }

        percentLabel.stringValue = "\(s.uiPercent)%"
        progressBar.doubleValue = Double(s.uiPercent)

        if s.fullyCharged && s.externalConnected {
            statusLabel.stringValue = "Заряжен · от сети"
            statusDot.layer?.backgroundColor = NSColor.systemGreen.cgColor
            heroEtaLabel.stringValue = "100%"
            heroSubLabel.stringValue = "Подключён к адаптеру питания"
            etaMacLabel.stringValue = "AC"
        } else if s.isCharging {
            let adapt = s.adapterWatts.map { " (\($0) Вт)" } ?? ""
            statusLabel.stringValue = "Зарядка\(adapt)"
            statusDot.layer?.backgroundColor = NSColor.systemGreen.cgColor
            let eta = s.etaSmoothedMinutes ?? s.etaInstantMinutes ?? s.etaSystemMinutes
            heroEtaLabel.stringValue = formatShortDuration(eta)
            heroSubLabel.stringValue = "до 100% · сейчас \(formatRussianDuration(s.etaInstantMinutes))"
            etaMacLabel.stringValue = formatShortDuration(s.etaSystemMinutes)
        } else if s.externalConnected {
            statusLabel.stringValue = "От сети (пауза зарядки)"
            statusDot.layer?.backgroundColor = NSColor.systemBlue.cgColor
            heroEtaLabel.stringValue = "\(s.uiPercent)%"
            heroSubLabel.stringValue = "Питание от адаптера"
            etaMacLabel.stringValue = "—"
        } else {
            statusLabel.stringValue = "От батареи"
            statusDot.layer?.backgroundColor = s.wattsSmoothed < 10 ? NSColor.systemTeal.cgColor : (s.wattsSmoothed < 20 ? NSColor.systemOrange.cgColor : NSColor.systemRed.cgColor)
            let eta = s.etaSmoothedMinutes ?? s.etaInstantMinutes ?? s.etaSystemMinutes
            heroEtaLabel.stringValue = formatShortDuration(eta)
            heroSubLabel.stringValue = "осталось · мгновенно \(formatRussianDuration(s.etaInstantMinutes))"
            etaMacLabel.stringValue = formatShortDuration(s.etaSystemMinutes)
        }

        wattsNowLabel.stringValue = String(format: "%.1f Вт", s.wattsInstant)
        wattsEmaLabel.stringValue = String(format: "%.1f Вт", s.wattsSmoothed)

        energyLabel.stringValue = String(format: "%.1f Вт·ч", s.remainingWh)
        currentLabel.stringValue = "\(s.instantAmperageMa) мА"
        voltageLabel.stringValue = String(format: "%.2f В", Double(s.voltageMv) / 1000.0)
        tempLabel.stringValue = String(format: "%.1f°C", s.temperatureC)
        healthLabel.stringValue = String(
            format: "Здоровье %.1f%% (%d / %d мА·ч) · %d циклов",
            s.healthPercent, s.rawMaxMah, s.designMah, s.cycleCount
        )

        if !history.isEmpty {
            let ws = history.map(\.watts)
            let mn = ws.min() ?? 0
            let mx = ws.max() ?? 0
            let avg = ws.reduce(0, +) / Double(ws.count)
            graphSummaryLabel.stringValue = String(format: "мин %.1f · ср %.1f · пик %.1f Вт", mn, avg, mx)
        } else {
            graphSummaryLabel.stringValue = "мин — · ср — · пик —"
        }
        graphView.update(samples: history)
    }

    @objc private func intervalChanged() {
        let map: [TimeInterval] = [2.0, 5.0, 10.0]
        let idx = max(0, min(map.count - 1, intervalSegment.selectedSegment))
        onIntervalChange?(map[idx])
    }

    @objc private func clearClicked() {
        onClearHistory?()
    }

    @objc private func quitClicked() {
        onQuit?()
    }

    private func makeCard() -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.cornerRadius = 9
        v.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.055).cgColor
        v.translatesAutoresizingMaskIntoConstraints = false
        return v
    }

    private func makeMiniMetric(title: String, valueField: NSTextField) -> NSView {
        let t = NSTextField(labelWithString: title)
        t.font = .systemFont(ofSize: 9, weight: .semibold)
        t.textColor = .secondaryLabelColor
        t.alignment = .center

        valueField.font = .monospacedDigitSystemFont(ofSize: 13.5, weight: .semibold)
        valueField.textColor = .labelColor
        valueField.alignment = .center

        let st = NSStackView(views: [t, valueField])
        st.orientation = .vertical
        st.alignment = .centerX
        st.spacing = 2
        st.widthAnchor.constraint(greaterThanOrEqualToConstant: 78).isActive = true
        return st
    }

    private func makeKeyLabel(_ text: String) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.font = .systemFont(ofSize: 10.5, weight: .regular)
        l.textColor = .secondaryLabelColor
        return l
    }

    private func makeSeparatorVertical() -> NSView {
        let s = NSView()
        s.wantsLayer = true
        s.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.45).cgColor
        s.translatesAutoresizingMaskIntoConstraints = false
        s.widthAnchor.constraint(equalToConstant: 1).isActive = true
        s.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return s
    }

    private func makeHorizontalLine() -> NSView {
        let s = NSView()
        s.wantsLayer = true
        s.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
        s.translatesAutoresizingMaskIntoConstraints = false
        s.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return s
    }
}
