import AppKit

final class HealthBarView: NSView {
    private let fillLayer = CALayer()
    private var fraction: CGFloat = 0
    private var fillColor: NSColor = .systemGreen

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 3.5
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.12).cgColor
        fillLayer.cornerRadius = 3.5
        layer?.addSublayer(fillLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(percent: Double, color: NSColor) {
        fraction = CGFloat(max(0.0, min(100.0, percent)) / 100.0)
        fillColor = color
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    override func layout() {
        super.layout()
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.12).cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fillLayer.backgroundColor = fillColor.cgColor
        fillLayer.frame = NSRect(x: 0, y: 0, width: bounds.width * fraction, height: bounds.height)
        CATransaction.commit()
    }
}

final class PopoverViewController: NSViewController {
    var onIntervalChange: ((TimeInterval) -> Void)?
    var onLanguageChange: ((AppLanguage) -> Void)?
    var onEtaModeChange: ((Bool) -> Void)?
    var onCheckUpdate: (() -> Void)?
    var onQuitProcess: ((EnergyProcess) -> Void)?
    var onClearHistory: (() -> Void)?
    var onQuit: (() -> Void)?

    private var currentLang: AppLanguage = .en
    private var stableMode: Bool = true
    private var lastSnapshot: BatterySnapshot?
    private var lastHistory: [PowerSample] = []
    private var lastProcesses: [EnergyProcess] = []
    private var lastSystemLoad: SystemLoadSnapshot?
    private var updateAvailableFlag: Bool = false

    // Header
    private let statusDot = NSView()
    private let statusLabel = NSTextField(labelWithString: "")
    private let langSegment = NSSegmentedControl(labels: ["RU", "EN"], trackingMode: .selectOne, target: nil, action: nil)
    private let percentLabel = NSTextField(labelWithString: "—%")

    // Hero
    private let heroEtaLabel = NSTextField(labelWithString: "—")
    private let etaModeSegment = NSSegmentedControl(labels: ["~Stable", "Exact"], trackingMode: .selectOne, target: nil, action: nil)
    private let heroSubLabel = NSTextField(labelWithString: "")
    private let progressBar = NSProgressIndicator()

    // Trio metrics
    private let trioNowTitle = NSTextField(labelWithString: "")
    private let trioEmaTitle = NSTextField(labelWithString: "")
    private let trioMacTitle = NSTextField(labelWithString: "")
    private let wattsNowLabel = NSTextField(labelWithString: "—")
    private let wattsEmaLabel = NSTextField(labelWithString: "—")
    private let etaMacLabel = NSTextField(labelWithString: "—")

    // Graph
    private let graphTitleLabel = NSTextField(labelWithString: "")
    private let graphSummaryLabel = NSTextField(labelWithString: "")
    private let graphView = PowerGraphView(frame: .zero)

    // Electrical details
    private let energyKeyLabel = NSTextField(labelWithString: "")
    private let currentKeyLabel = NSTextField(labelWithString: "")
    private let voltageKeyLabel = NSTextField(labelWithString: "")
    private let tempKeyLabel = NSTextField(labelWithString: "")
    private let energyLabel = NSTextField(labelWithString: "—")
    private let currentLabel = NSTextField(labelWithString: "—")
    private let voltageLabel = NSTextField(labelWithString: "—")
    private let tempLabel = NSTextField(labelWithString: "—")
    private let sessionKeyLabel = NSTextField(labelWithString: "")
    private let sessionValueLabel = NSTextField(labelWithString: "—")

    // Battery Health section
    private let healthSectionTitle = NSTextField(labelWithString: "")
    private let healthBadgeDot = NSView()
    private let healthBadgeLabel = NSTextField(labelWithString: "")
    private let healthPercentLabel = NSTextField(labelWithString: "—%")
    private let healthBar = HealthBarView(frame: .zero)
    private let healthCapKey = NSTextField(labelWithString: "")
    private let healthWearKey = NSTextField(labelWithString: "")
    private let healthCyclesKey = NSTextField(labelWithString: "")
    private let healthCapVal = NSTextField(labelWithString: "—")
    private let healthWearVal = NSTextField(labelWithString: "—")
    private let healthCyclesVal = NSTextField(labelWithString: "—")
    private let healthTipLabel = NSTextField(labelWithString: "")

    // Top Energy Impact section
    private let topAppsTitleLabel = NSTextField(labelWithString: "")
    private let systemLoadSummaryLabel = NSTextField(labelWithString: "")
    private let topAppsRowsStack = NSStackView()

    // Footer
    private let updateStatusLabel = NSTextField(labelWithString: "")
    private let intervalSegment = NSSegmentedControl(labels: ["2s", "5s", "10s"], trackingMode: .selectOne, target: nil, action: nil)
    private let updateBtn = NSButton(title: "", target: nil, action: nil)
    private let clearBtn = NSButton(title: "", target: nil, action: nil)
    private let quitBtn = NSButton(title: "", target: nil, action: nil)

    func configure(initialLanguage: AppLanguage, initialStableMode: Bool) {
        currentLang = initialLanguage
        stableMode = initialStableMode
    }

    override func loadView() {
        let root = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 358, height: 682))
        root.material = .popover
        root.blendingMode = .behindWindow
        root.state = .active
        view = root

        // Header
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 4
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        statusDot.widthAnchor.constraint(equalToConstant: 8).isActive = true
        statusDot.heightAnchor.constraint(equalToConstant: 8).isActive = true

        statusLabel.font = .systemFont(ofSize: 12, weight: .medium)
        statusLabel.textColor = .secondaryLabelColor

        langSegment.selectedSegment = currentLang == .ru ? 0 : 1
        langSegment.controlSize = .mini
        langSegment.target = self
        langSegment.action = #selector(languageChanged)

        percentLabel.font = .monospacedDigitSystemFont(ofSize: 13.5, weight: .semibold)
        percentLabel.textColor = .labelColor

        let headerLeft = NSStackView(views: [statusDot, statusLabel])
        headerLeft.orientation = .horizontal
        headerLeft.spacing = 6
        headerLeft.alignment = .centerY

        let headerRight = NSStackView(views: [langSegment, percentLabel])
        headerRight.orientation = .horizontal
        headerRight.spacing = 8
        headerRight.alignment = .centerY

        let header = NSStackView(views: [headerLeft, NSView(), headerRight])
        header.orientation = .horizontal
        header.alignment = .centerY

        // Hero ETA + Stable/Exact mode switch
        heroEtaLabel.font = .monospacedDigitSystemFont(ofSize: 34, weight: .bold)
        heroEtaLabel.textColor = .labelColor

        etaModeSegment.selectedSegment = stableMode ? 0 : 1
        etaModeSegment.controlSize = .mini
        etaModeSegment.target = self
        etaModeSegment.action = #selector(etaModeChanged)

        let heroRow = NSStackView(views: [heroEtaLabel, NSView(), etaModeSegment])
        heroRow.orientation = .horizontal
        heroRow.alignment = .centerY

        heroSubLabel.font = .systemFont(ofSize: 11, weight: .regular)
        heroSubLabel.textColor = .secondaryLabelColor

        progressBar.style = .bar
        progressBar.isIndeterminate = false
        progressBar.minValue = 0
        progressBar.maxValue = 100
        progressBar.controlSize = .small

        // Trio metrics card
        let trioBox = makeCard()
        let trioRow = NSStackView(views: [
            makeMiniMetric(titleField: trioNowTitle, valueField: wattsNowLabel),
            makeSeparatorVertical(),
            makeMiniMetric(titleField: trioEmaTitle, valueField: wattsEmaLabel),
            makeSeparatorVertical(),
            makeMiniMetric(titleField: trioMacTitle, valueField: etaMacLabel),
        ])
        trioRow.orientation = .horizontal
        trioRow.distribution = .fillEqually
        trioRow.alignment = .centerY
        trioRow.spacing = 6
        trioRow.translatesAutoresizingMaskIntoConstraints = false
        trioBox.addSubview(trioRow)
        NSLayoutConstraint.activate([
            trioRow.topAnchor.constraint(equalTo: trioBox.topAnchor, constant: 8),
            trioRow.bottomAnchor.constraint(equalTo: trioBox.bottomAnchor, constant: -8),
            trioRow.leadingAnchor.constraint(equalTo: trioBox.leadingAnchor, constant: 8),
            trioRow.trailingAnchor.constraint(equalTo: trioBox.trailingAnchor, constant: -8),
        ])

        // Graph header + view
        graphTitleLabel.font = .systemFont(ofSize: 11.5, weight: .semibold)
        graphTitleLabel.textColor = .labelColor

        graphSummaryLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        graphSummaryLabel.textColor = .secondaryLabelColor

        let graphHeader = NSStackView(views: [graphTitleLabel, NSView(), graphSummaryLabel])
        graphHeader.orientation = .horizontal
        graphHeader.alignment = .centerY

        graphView.translatesAutoresizingMaskIntoConstraints = false
        graphView.heightAnchor.constraint(equalToConstant: 118).isActive = true

        // Electrical details card
        let detailsBox = makeCard()
        [energyKeyLabel, currentKeyLabel, voltageKeyLabel, tempKeyLabel].forEach {
            $0.font = .systemFont(ofSize: 10.5, weight: .regular)
            $0.textColor = .secondaryLabelColor
        }
        [energyLabel, currentLabel, voltageLabel, tempLabel].forEach {
            $0.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            $0.textColor = .labelColor
            $0.alignment = .right
        }
        let grid = NSGridView(views: [
            [energyKeyLabel, energyLabel, currentKeyLabel, currentLabel],
            [voltageKeyLabel, voltageLabel, tempKeyLabel, tempLabel],
        ])
        grid.rowSpacing = 5
        grid.columnSpacing = 12
        grid.translatesAutoresizingMaskIntoConstraints = false

        let sessionLine = makeHorizontalLine()
        sessionKeyLabel.font = .systemFont(ofSize: 10.5, weight: .regular)
        sessionKeyLabel.textColor = .secondaryLabelColor
        sessionValueLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        sessionValueLabel.textColor = .labelColor
        sessionValueLabel.alignment = .right
        let sessionRow = NSStackView(views: [sessionKeyLabel, NSView(), sessionValueLabel])
        sessionRow.orientation = .horizontal
        sessionRow.alignment = .centerY

        let detailsStack = NSStackView(views: [grid, sessionLine, sessionRow])
        detailsStack.orientation = .vertical
        detailsStack.alignment = .leading
        detailsStack.spacing = 6
        detailsStack.translatesAutoresizingMaskIntoConstraints = false
        detailsBox.addSubview(detailsStack)
        NSLayoutConstraint.activate([
            detailsStack.topAnchor.constraint(equalTo: detailsBox.topAnchor, constant: 8),
            detailsStack.bottomAnchor.constraint(equalTo: detailsBox.bottomAnchor, constant: -8),
            detailsStack.leadingAnchor.constraint(equalTo: detailsBox.leadingAnchor, constant: 10),
            detailsStack.trailingAnchor.constraint(equalTo: detailsBox.trailingAnchor, constant: -10),
            grid.widthAnchor.constraint(equalTo: detailsStack.widthAnchor),
            sessionLine.widthAnchor.constraint(equalTo: detailsStack.widthAnchor),
            sessionRow.widthAnchor.constraint(equalTo: detailsStack.widthAnchor),
        ])

        // Battery Health card
        let healthBox = makeCard()
        healthSectionTitle.font = .systemFont(ofSize: 11.5, weight: .semibold)
        healthSectionTitle.textColor = .labelColor

        healthBadgeDot.wantsLayer = true
        healthBadgeDot.layer?.cornerRadius = 3.5
        healthBadgeDot.translatesAutoresizingMaskIntoConstraints = false
        healthBadgeDot.widthAnchor.constraint(equalToConstant: 7).isActive = true
        healthBadgeDot.heightAnchor.constraint(equalToConstant: 7).isActive = true

        healthBadgeLabel.font = .systemFont(ofSize: 10.5, weight: .semibold)
        let badgeStack = NSStackView(views: [healthBadgeDot, healthBadgeLabel])
        badgeStack.orientation = .horizontal
        badgeStack.spacing = 5
        badgeStack.alignment = .centerY

        let healthTop = NSStackView(views: [healthSectionTitle, NSView(), badgeStack])
        healthTop.orientation = .horizontal
        healthTop.alignment = .centerY

        healthPercentLabel.font = .monospacedDigitSystemFont(ofSize: 17, weight: .bold)
        healthPercentLabel.textColor = .labelColor

        healthBar.translatesAutoresizingMaskIntoConstraints = false
        healthBar.heightAnchor.constraint(equalToConstant: 7).isActive = true

        let healthMeterRow = NSStackView(views: [healthBar, healthPercentLabel])
        healthMeterRow.orientation = .horizontal
        healthMeterRow.alignment = .centerY
        healthMeterRow.spacing = 10

        [healthCapKey, healthWearKey, healthCyclesKey].forEach {
            $0.font = .systemFont(ofSize: 10, weight: .regular)
            $0.textColor = .secondaryLabelColor
        }
        [healthCapVal, healthWearVal, healthCyclesVal].forEach {
            $0.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
            $0.textColor = .labelColor
            $0.alignment = .right
        }
        let hGrid = NSGridView(views: [
            [healthCapKey, healthCapVal],
            [healthWearKey, healthWearVal],
            [healthCyclesKey, healthCyclesVal],
        ])
        hGrid.rowSpacing = 3
        hGrid.columnSpacing = 8
        hGrid.translatesAutoresizingMaskIntoConstraints = false

        healthTipLabel.font = .systemFont(ofSize: 10, weight: .regular)
        healthTipLabel.textColor = .secondaryLabelColor
        healthTipLabel.lineBreakMode = .byWordWrapping
        healthTipLabel.maximumNumberOfLines = 2

        let healthStack = NSStackView(views: [healthTop, healthMeterRow, hGrid, healthTipLabel])
        healthStack.orientation = .vertical
        healthStack.alignment = .leading
        healthStack.spacing = 6
        healthStack.translatesAutoresizingMaskIntoConstraints = false
        healthBox.addSubview(healthStack)
        NSLayoutConstraint.activate([
            healthStack.topAnchor.constraint(equalTo: healthBox.topAnchor, constant: 9),
            healthStack.bottomAnchor.constraint(equalTo: healthBox.bottomAnchor, constant: -9),
            healthStack.leadingAnchor.constraint(equalTo: healthBox.leadingAnchor, constant: 10),
            healthStack.trailingAnchor.constraint(equalTo: healthBox.trailingAnchor, constant: -10),
            healthTop.widthAnchor.constraint(equalTo: healthStack.widthAnchor),
            healthMeterRow.widthAnchor.constraint(equalTo: healthStack.widthAnchor),
            hGrid.widthAnchor.constraint(equalTo: healthStack.widthAnchor),
            healthTipLabel.widthAnchor.constraint(equalTo: healthStack.widthAnchor),
        ])

        // Top Energy Impact card (overall CPU + wakeups + RAM + sleep assertions)
        let topAppsBox = makeCard()
        topAppsTitleLabel.font = .systemFont(ofSize: 11.5, weight: .semibold)
        topAppsTitleLabel.textColor = .labelColor

        systemLoadSummaryLabel.font = .monospacedDigitSystemFont(ofSize: 9.5, weight: .regular)
        systemLoadSummaryLabel.textColor = .secondaryLabelColor

        let topAppsHeader = NSStackView(views: [topAppsTitleLabel, NSView(), systemLoadSummaryLabel])
        topAppsHeader.orientation = .horizontal
        topAppsHeader.alignment = .centerY

        topAppsRowsStack.orientation = .vertical
        topAppsRowsStack.alignment = .leading
        topAppsRowsStack.spacing = 4
        topAppsRowsStack.translatesAutoresizingMaskIntoConstraints = false

        let topAppsStack = NSStackView(views: [topAppsHeader, topAppsRowsStack])
        topAppsStack.orientation = .vertical
        topAppsStack.alignment = .leading
        topAppsStack.spacing = 5
        topAppsStack.translatesAutoresizingMaskIntoConstraints = false
        topAppsBox.addSubview(topAppsStack)
        NSLayoutConstraint.activate([
            topAppsStack.topAnchor.constraint(equalTo: topAppsBox.topAnchor, constant: 8),
            topAppsStack.bottomAnchor.constraint(equalTo: topAppsBox.bottomAnchor, constant: -8),
            topAppsStack.leadingAnchor.constraint(equalTo: topAppsBox.leadingAnchor, constant: 10),
            topAppsStack.trailingAnchor.constraint(equalTo: topAppsBox.trailingAnchor, constant: -10),
            topAppsHeader.widthAnchor.constraint(equalTo: topAppsStack.widthAnchor),
            topAppsRowsStack.widthAnchor.constraint(equalTo: topAppsStack.widthAnchor),
        ])

        // Update status line (hidden until check/available/downloading)
        updateStatusLabel.font = .systemFont(ofSize: 10.5, weight: .medium)
        updateStatusLabel.textColor = .secondaryLabelColor
        updateStatusLabel.alignment = .center
        updateStatusLabel.isHidden = true

        // Footer controls
        intervalSegment.selectedSegment = 0
        intervalSegment.controlSize = .small
        intervalSegment.target = self
        intervalSegment.action = #selector(intervalChanged)

        updateBtn.bezelStyle = .rounded
        updateBtn.controlSize = .small
        updateBtn.target = self
        updateBtn.action = #selector(updateClicked)

        clearBtn.bezelStyle = .rounded
        clearBtn.controlSize = .small
        clearBtn.target = self
        clearBtn.action = #selector(clearClicked)

        quitBtn.bezelStyle = .rounded
        quitBtn.controlSize = .small
        quitBtn.target = self
        quitBtn.action = #selector(quitClicked)

        let footer = NSStackView(views: [intervalSegment, NSView(), updateBtn, clearBtn, quitBtn])
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = 5

        let bottomLine = makeHorizontalLine()

        // Main stack
        let mainStack = NSStackView(views: [
            header,
            heroRow,
            heroSubLabel,
            progressBar,
            trioBox,
            graphHeader,
            graphView,
            detailsBox,
            healthBox,
            topAppsBox,
            updateStatusLabel,
            bottomLine,
            footer,
        ])
        mainStack.orientation = .vertical
        mainStack.alignment = .leading
        mainStack.spacing = 8
        mainStack.setCustomSpacing(2, after: heroRow)
        mainStack.setCustomSpacing(10, after: progressBar)
        mainStack.setCustomSpacing(10, after: trioBox)
        mainStack.setCustomSpacing(4, after: graphHeader)
        mainStack.setCustomSpacing(8, after: graphView)
        mainStack.setCustomSpacing(8, after: detailsBox)
        mainStack.setCustomSpacing(8, after: healthBox)
        mainStack.setCustomSpacing(6, after: topAppsBox)
        mainStack.setCustomSpacing(6, after: updateStatusLabel)
        mainStack.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(mainStack)
        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: root.topAnchor, constant: 13),
            mainStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            mainStack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            mainStack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
            header.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            heroRow.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            progressBar.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            trioBox.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            graphHeader.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            graphView.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            detailsBox.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            healthBox.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            topAppsBox.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            updateStatusLabel.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            bottomLine.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
            footer.widthAnchor.constraint(equalTo: mainStack.widthAnchor),
        ])

        applyStaticStrings()
    }

    private func applyStaticStrings() {
        let l10n = L10n(lang: currentLang)
        trioNowTitle.stringValue = l10n.nowTitle
        trioEmaTitle.stringValue = l10n.smoothedTitle
        trioMacTitle.stringValue = l10n.macOSTitle
        graphTitleLabel.stringValue = l10n.graphTitle
        energyKeyLabel.stringValue = l10n.energyLeftKey
        currentKeyLabel.stringValue = l10n.currentKey
        voltageKeyLabel.stringValue = l10n.voltageKey
        tempKeyLabel.stringValue = l10n.tempKey

        healthSectionTitle.stringValue = l10n.healthSectionTitle
        healthCapKey.stringValue = l10n.healthCapacityKey
        healthWearKey.stringValue = l10n.healthWearKey
        healthCyclesKey.stringValue = l10n.healthCyclesKey
        topAppsTitleLabel.stringValue = l10n.topAppsTitle

        let etaLabels = l10n.etaModeLabels
        for i in 0..<etaLabels.count {
            etaModeSegment.setLabel(etaLabels[i], forSegment: i)
        }
        etaModeSegment.selectedSegment = stableMode ? 0 : 1

        let labels = l10n.intervalLabels
        for i in 0..<labels.count {
            intervalSegment.setLabel(labels[i], forSegment: i)
        }
        updateBtn.title = updateAvailableFlag ? "● \(l10n.updateBtnCheck)" : l10n.updateBtnCheck
        clearBtn.title = l10n.resetBtn
        quitBtn.title = l10n.quitBtn
    }

    func setUpdateStatus(text: String?, color: NSColor = .secondaryLabelColor, available: Bool = false) {
        updateAvailableFlag = available
        guard isViewLoaded else { return }
        if let text = text, !text.isEmpty {
            updateStatusLabel.stringValue = text
            updateStatusLabel.textColor = color
            updateStatusLabel.isHidden = false
        } else {
            updateStatusLabel.stringValue = ""
            updateStatusLabel.isHidden = true
        }
        let l10n = L10n(lang: currentLang)
        updateBtn.title = available ? "● \(l10n.updateBtnCheck)" : l10n.updateBtnCheck
        updateBtn.toolTip = "v\(UpdateChecker.currentVersion)"
    }

    private func colorForCondition(_ cond: BatteryCondition) -> NSColor {
        switch cond {
        case .good: return .systemGreen
        case .fair: return .systemOrange
        case .serviceRecommended: return .systemRed
        case .unknown: return .systemGray
        }
    }

    func update(snapshot s: BatterySnapshot, history: [PowerSample], language: AppLanguage, stableMode: Bool) {
        currentLang = language
        self.stableMode = stableMode
        lastSnapshot = s
        lastHistory = history

        guard isViewLoaded else { return }
        langSegment.selectedSegment = language == .ru ? 0 : 1
        etaModeSegment.selectedSegment = stableMode ? 0 : 1
        applyStaticStrings()

        let l10n = L10n(lang: language)

        guard s.isValid else {
            statusLabel.stringValue = l10n.noSensor
            statusDot.layer?.backgroundColor = NSColor.systemGray.cgColor
            heroEtaLabel.stringValue = "—"
            heroSubLabel.stringValue = l10n.noSensorSub
            graphSummaryLabel.stringValue = l10n.graphSummaryEmpty
            graphView.update(samples: history, l10n: l10n)
            return
        }

        percentLabel.stringValue = "\(s.uiPercent)%"
        progressBar.doubleValue = Double(s.uiPercent)

        if s.fullyCharged && s.externalConnected {
            statusLabel.stringValue = l10n.chargedAC
            statusDot.layer?.backgroundColor = NSColor.systemGreen.cgColor
            heroEtaLabel.stringValue = "100%"
            heroEtaLabel.textColor = .systemGreen
            heroSubLabel.stringValue = l10n.pluggedInFullSub
            etaMacLabel.stringValue = "AC"
        } else if s.isCharging {
            statusLabel.stringValue = l10n.charging(s.adapterWatts)
            statusDot.layer?.backgroundColor = NSColor.systemGreen.cgColor
            let rawEta: Int?
            if s.uiPercent >= 80, let sys = s.etaSystemMinutes {
                rawEta = sys
            } else {
                rawEta = stableMode
                    ? (s.etaStableMinutes ?? s.etaSmoothedMinutes ?? s.etaInstantMinutes ?? s.etaSystemMinutes)
                    : (s.etaSmoothedMinutes ?? s.etaInstantMinutes ?? s.etaSystemMinutes)
            }
            let formatted = formatShortDuration(rawEta)
            heroEtaLabel.stringValue = (stableMode && formatted != "—") ? "~\(formatted)" : (formatted == "—" ? "⚡ \(s.uiPercent)%" : formatted)
            heroEtaLabel.textColor = .systemGreen
            heroSubLabel.stringValue = l10n.toFullSub(s.etaInstantMinutes, stable: stableMode, hasAnyEta: formatted != "—")
            etaMacLabel.stringValue = formatShortDuration(s.etaSystemMinutes)
        } else if s.externalConnected {
            statusLabel.stringValue = l10n.onACNotCharging
            statusDot.layer?.backgroundColor = NSColor.systemBlue.cgColor
            heroEtaLabel.stringValue = "\(s.uiPercent)%"
            heroEtaLabel.textColor = .labelColor
            heroSubLabel.stringValue = l10n.poweredByAdapter
            etaMacLabel.stringValue = "—"
        } else {
            statusLabel.stringValue = l10n.onBattery
            let dotColor: NSColor = s.wattsSmoothed < 10 ? .systemTeal : (s.wattsSmoothed < 20 ? .systemOrange : .systemRed)
            statusDot.layer?.backgroundColor = dotColor.cgColor
            let rawEta = stableMode ? (s.etaStableMinutes ?? s.etaSmoothedMinutes ?? s.etaInstantMinutes ?? s.etaSystemMinutes) : (s.etaSmoothedMinutes ?? s.etaInstantMinutes ?? s.etaSystemMinutes)
            let formatted = formatShortDuration(rawEta)
            heroEtaLabel.stringValue = (stableMode && formatted != "—") ? "~\(formatted)" : formatted
            heroEtaLabel.textColor = .labelColor
            heroSubLabel.stringValue = l10n.remainingSub(s.etaInstantMinutes, stable: stableMode)
            etaMacLabel.stringValue = formatShortDuration(s.etaSystemMinutes)
        }

        let chargePrefix = s.isCharging ? "+" : ""
        wattsNowLabel.stringValue = chargePrefix + l10n.fmtWatts(s.wattsInstant)
        wattsEmaLabel.stringValue = chargePrefix + l10n.fmtWatts(s.wattsSmoothed)

        energyLabel.stringValue = l10n.fmtWh(s.remainingWh)
        currentLabel.stringValue = l10n.fmtMa(s.instantAmperageMa)
        voltageLabel.stringValue = l10n.fmtVolts(s.voltageMv)
        tempLabel.stringValue = String(format: "%.1f°C", s.temperatureC)

        if !s.externalConnected, let mins = s.onBatteryMinutes {
            sessionKeyLabel.stringValue = l10n.sinceLastChargeKey
            sessionValueLabel.stringValue = l10n.sessionValue(minutes: mins, startPercent: s.sessionStartPercent)
            sessionValueLabel.textColor = .labelColor
        } else if let prevMins = s.lastBatteryRunMinutes {
            sessionKeyLabel.stringValue = l10n.lastBatteryRunKey
            sessionValueLabel.stringValue = l10n.lastRunValue(minutes: prevMins, startPct: s.lastRunStartPercent, endPct: s.lastRunEndPercent)
            sessionValueLabel.textColor = .secondaryLabelColor
        } else {
            sessionKeyLabel.stringValue = l10n.sinceLastChargeKey
            sessionValueLabel.stringValue = l10n.onChargeNowValue
            sessionValueLabel.textColor = .secondaryLabelColor
        }

        // Battery Health card (stable integer % + median FCC to avoid ±1% jitter)
        let condColor = colorForCondition(s.condition)
        healthBadgeDot.layer?.backgroundColor = condColor.cgColor
        healthBadgeLabel.stringValue = l10n.conditionText(s.condition)
        healthBadgeLabel.textColor = condColor
        healthPercentLabel.stringValue = "\(Int(s.healthPercent.rounded()))%"
        healthBar.update(percent: s.healthPercent, color: condColor)

        healthCapVal.stringValue = "\(s.healthMaxMah) / \(s.designMah) \(l10n.mahUnit)"
        healthWearVal.stringValue = "\(Int(s.wearPercent.rounded()))% (−\(s.lostMah) \(l10n.mahUnit))"
        healthCyclesVal.stringValue = "\(s.cycleCount) / \(s.designCycleCount)"
        healthTipLabel.stringValue = l10n.conditionTip(s.condition, rawFccMah: s.rawMaxMah)

        if !history.isEmpty {
            let ws = history.map(\.watts)
            let mn = ws.min() ?? 0
            let mx = ws.max() ?? 0
            let avg = ws.reduce(0, +) / Double(ws.count)
            graphSummaryLabel.stringValue = l10n.graphSummary(min: mn, avg: avg, peak: mx)
        } else {
            graphSummaryLabel.stringValue = l10n.graphSummaryEmpty
        }
        graphView.update(samples: history, l10n: l10n)
    }

    func updateSystemLoad(_ load: SystemLoadSnapshot) {
        lastSystemLoad = load
        lastProcesses = load.topProcesses
        guard isViewLoaded else { return }

        let l10n = L10n(lang: currentLang)
        systemLoadSummaryLabel.stringValue = l10n.systemSummary(
            cpu: load.totalCPUPercent,
            usedGB: load.usedRAMGB,
            totalGB: load.totalRAMGB
        )
        renderProcessRows()
    }

    func showLoadMeasuring() {
        guard isViewLoaded, lastSystemLoad == nil else { return }
        let l10n = L10n(lang: currentLang)
        topAppsRowsStack.arrangedSubviews.forEach {
            topAppsRowsStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        let msg = NSTextField(labelWithString: l10n.topAppsLoading)
        msg.font = .systemFont(ofSize: 10.5, weight: .regular)
        msg.textColor = .secondaryLabelColor
        topAppsRowsStack.addArrangedSubview(msg)
    }

    private func renderProcessRows() {
        guard isViewLoaded else { return }

        topAppsRowsStack.arrangedSubviews.forEach {
            topAppsRowsStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        let l10n = L10n(lang: currentLang)
        if lastProcesses.isEmpty {
            let empty = NSTextField(labelWithString: l10n.topAppsEmpty)
            empty.font = .systemFont(ofSize: 10.5, weight: .regular)
            empty.textColor = .secondaryLabelColor
            topAppsRowsStack.addArrangedSubview(empty)
            return
        }

        for (idx, p) in lastProcesses.enumerated() {
            let nameField = NSTextField(labelWithString: p.name)
            nameField.font = .systemFont(ofSize: 11, weight: .medium)
            nameField.textColor = .labelColor
            nameField.lineBreakMode = .byTruncatingTail
            nameField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            nameField.setContentHuggingPriority(.defaultLow, for: .horizontal)

            let memText: String
            if p.memoryMB >= 1024 {
                memText = String(format: "%.1fG", p.memoryMB / 1024.0)
            } else {
                memText = String(format: "%.0fM", p.memoryMB)
            }

            var metaParts: [String] = []
            if p.preventsDisplaySleep {
                metaParts.append("☀")
            } else if p.preventsSystemSleep {
                metaParts.append("☕")
            }
            metaParts.append(memText)
            metaParts.append(String(format: "%.0f%%", p.cpuPercent))

            let metaField = NSTextField(labelWithString: metaParts.joined(separator: " · "))
            metaField.font = .monospacedDigitSystemFont(ofSize: 9.5, weight: .regular)
            metaField.textColor = .secondaryLabelColor

            // Overall Energy Impact score badge
            let scoreText = String(format: "%.0f", p.impactScore)
            let scoreField = NSTextField(labelWithString: scoreText)
            scoreField.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .bold)
            if p.impactScore >= 45 {
                scoreField.textColor = .systemRed
            } else if p.impactScore >= 20 {
                scoreField.textColor = .systemOrange
            } else {
                scoreField.textColor = .labelColor
            }
            scoreField.alignment = .right
            scoreField.widthAnchor.constraint(greaterThanOrEqualToConstant: 26).isActive = true

            var views: [NSView] = [nameField, NSView(), metaField, scoreField]
            if p.canQuit {
                let qBtn = NSButton(title: "✕", target: self, action: #selector(quitProcessClicked(_:)))
                qBtn.tag = idx
                qBtn.bezelStyle = .inline
                qBtn.isBordered = false
                qBtn.font = .systemFont(ofSize: 10, weight: .semibold)
                qBtn.contentTintColor = .secondaryLabelColor
                qBtn.toolTip = l10n.quitAppTooltip
                qBtn.widthAnchor.constraint(equalToConstant: 16).isActive = true
                views.append(qBtn)
            } else {
                let spacer = NSView()
                spacer.translatesAutoresizingMaskIntoConstraints = false
                spacer.widthAnchor.constraint(equalToConstant: 16).isActive = true
                views.append(spacer)
            }

            let row = NSStackView(views: views)
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 6
            row.toolTip = l10n.processTooltip(p)
            topAppsRowsStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: topAppsRowsStack.widthAnchor).isActive = true
        }
    }

    @objc private func quitProcessClicked(_ sender: NSButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < lastProcesses.count else { return }
        let proc = lastProcesses[idx]
        onQuitProcess?(proc)
    }

    @objc private func languageChanged() {
        let lang: AppLanguage = langSegment.selectedSegment == 0 ? .ru : .en
        currentLang = lang
        onLanguageChange?(lang)
        if let snap = lastSnapshot {
            update(snapshot: snap, history: lastHistory, language: lang, stableMode: stableMode)
        } else {
            applyStaticStrings()
        }
        if let load = lastSystemLoad {
            updateSystemLoad(load)
        } else {
            renderProcessRows()
        }
    }

    @objc private func etaModeChanged() {
        stableMode = etaModeSegment.selectedSegment == 0
        onEtaModeChange?(stableMode)
        if let snap = lastSnapshot {
            update(snapshot: snap, history: lastHistory, language: currentLang, stableMode: stableMode)
        }
    }

    @objc private func updateClicked() {
        onCheckUpdate?()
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

    private func makeMiniMetric(titleField: NSTextField, valueField: NSTextField) -> NSView {
        titleField.font = .systemFont(ofSize: 9, weight: .semibold)
        titleField.textColor = .secondaryLabelColor
        titleField.alignment = .center

        valueField.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        valueField.textColor = .labelColor
        valueField.alignment = .center

        let st = NSStackView(views: [titleField, valueField])
        st.orientation = .vertical
        st.alignment = .centerX
        st.spacing = 2
        return st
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
