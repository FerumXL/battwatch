import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let stableModeKey = "battwatch.stableMode"

    private let monitor = BatteryMonitor()
    private let updater = UpdateChecker()
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private let popoverVC = PopoverViewController()
    private var language: AppLanguage = AppLanguage.loadInitial()
    private var stableMode: Bool = {
        if UserDefaults.standard.object(forKey: stableModeKey) == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: stableModeKey)
    }()

    private var timer: Timer?
    private var updateTimer: Timer?
    private var sampleInterval: TimeInterval = 2.0
    private var tickCount: Int = 0
    private var eventMonitor: Any?
    private var pendingRelease: ReleaseInfo?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        monitor.loadHistory()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
            button.title = "— · —W"
            button.target = self
            button.action = #selector(togglePopover(_:))
        }

        popover.behavior = .transient
        popover.animates = true
        popoverVC.configure(initialLanguage: language, initialStableMode: stableMode)
        popover.contentViewController = popoverVC

        popoverVC.onLanguageChange = { [weak self] lang in
            guard let self = self else { return }
            self.language = lang
            lang.save()
        }
        popoverVC.onEtaModeChange = { [weak self] isStable in
            guard let self = self else { return }
            self.stableMode = isStable
            UserDefaults.standard.set(isStable, forKey: Self.stableModeKey)
            self.pollBattery(record: false)
        }
        popoverVC.onIntervalChange = { [weak self] interval in
            guard let self = self else { return }
            self.sampleInterval = interval
            self.restartTimer()
        }
        popoverVC.onCheckUpdate = { [weak self] in
            guard let self = self else { return }
            if let release = self.pendingRelease {
                self.promptForUpdate(release)
            } else {
                self.checkForUpdates(userInitiated: true)
            }
        }
        popoverVC.onQuitProcess = { [weak self] proc in
            self?.confirmAndQuitProcess(proc)
        }
        popoverVC.onClearHistory = { [weak self] in
            guard let self = self else { return }
            self.monitor.clearHistory()
            self.monitor.resetSmoothing()
            self.monitor.saveHistory()
            self.pollBattery(record: true)
        }
        popoverVC.onQuit = {
            NSApp.terminate(nil)
        }

        pollBattery(record: true)
        restartTimer()

        // Quiet background update checks (once shortly after launch, then every 6 hours)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8.0) { [weak self] in
            self?.checkForUpdates(userInitiated: false)
        }
        let ut = Timer(timeInterval: 6 * 3600, target: self, selector: #selector(periodicUpdateCheck), userInfo: nil, repeats: true)
        ut.tolerance = 300
        RunLoop.main.add(ut, forMode: .common)
        updateTimer = ut

        // Open the panel right away when the user clicks the app icon to launch
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.showPopover()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPopover()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        updateTimer?.invalidate()
        removeEventMonitor()
        monitor.saveHistory()
    }

    private func restartTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: sampleInterval, target: self, selector: #selector(timerTick), userInfo: nil, repeats: true)
        t.tolerance = sampleInterval * 0.2 // friendly to CPU sleep coalescing
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    @objc private func timerTick() {
        pollBattery(record: true)
    }

    @objc private func periodicUpdateCheck() {
        checkForUpdates(userInitiated: false)
    }

    private func updateStatusItem(with snap: BatterySnapshot) {
        guard let button = statusItem.button else { return }
        let title = snap.menuBarTitle(stableMode: stableMode)
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
        if snap.isValid && (snap.isCharging || (snap.fullyCharged && snap.externalConnected)) {
            button.attributedTitle = NSAttributedString(
                string: title,
                attributes: [
                    .font: font,
                    .foregroundColor: NSColor.systemGreen,
                ]
            )
        } else {
            button.attributedTitle = NSAttributedString(
                string: title,
                attributes: [.font: font]
            )
        }
    }

    private func pollBattery(record: Bool) {
        let snap = monitor.sample(recordHistory: record)
        updateStatusItem(with: snap)
        if popover.isShown {
            popoverVC.update(snapshot: snap, history: monitor.history, language: language, stableMode: stableMode)
            refreshTopProcesses()
        }
        if record {
            tickCount += 1
            if tickCount % 15 == 0 {
                monitor.saveHistory()
            }
        }
    }

    private var isRefreshingProcesses = false
    private var lastProcessRefreshTs: TimeInterval = 0
    private func refreshTopProcesses(force: Bool = false) {
        let now = Date().timeIntervalSince1970
        if !force && now - lastProcessRefreshTs < 4.0 { return }
        guard !isRefreshingProcesses else { return }
        isRefreshingProcesses = true
        lastProcessRefreshTs = now
        popoverVC.showLoadMeasuring()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let load = ProcessMonitor.sampleSystemLoad(limit: 3)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isRefreshingProcesses = false
                if self.popover.isShown {
                    self.popoverVC.updateSystemLoad(load)
                }
            }
        }
    }

    private func confirmAndQuitProcess(_ proc: EnergyProcess) {
        let l = L10n(lang: language)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = l.quitConfirmTitle(proc.name)
        alert.informativeText = l.quitConfirmBody
        alert.addButton(withTitle: l.quitBtn)
        alert.addButton(withTitle: l.cancelBtn)
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            ProcessMonitor.quit(proc)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.refreshTopProcesses(force: true)
            }
        }
    }

    private func checkForUpdates(userInitiated: Bool) {
        let l10n = L10n(lang: language)
        if userInitiated {
            popoverVC.setUpdateStatus(text: l10n.updateChecking, color: .secondaryLabelColor, available: pendingRelease != nil)
        }

        updater.checkForUpdates { [weak self] result in
            guard let self = self else { return }
            let l = L10n(lang: self.language)
            switch result {
            case .upToDate(let current):
                self.pendingRelease = nil
                if userInitiated {
                    self.popoverVC.setUpdateStatus(text: l.updateUpToDate(current), color: .systemGreen, available: false)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
                        if self?.pendingRelease == nil {
                            self?.popoverVC.setUpdateStatus(text: nil, available: false)
                        }
                    }
                } else {
                    self.popoverVC.setUpdateStatus(text: nil, available: false)
                }
            case .updateAvailable(let info):
                self.pendingRelease = info
                self.popoverVC.setUpdateStatus(text: l.updateAvailableInline(info.version), color: .systemGreen, available: true)
                if userInitiated {
                    self.promptForUpdate(info)
                }
            case .failed:
                if userInitiated {
                    self.popoverVC.setUpdateStatus(text: l.updateCheckFailed, color: .systemOrange, available: self.pendingRelease != nil)
                }
            }
        }
    }

    private func promptForUpdate(_ info: ReleaseInfo) {
        let l = L10n(lang: language)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = l.updateAlertTitle(info.version)
        alert.informativeText = l.updateAlertBody(UpdateChecker.currentVersion, info.version)
        alert.addButton(withTitle: l.updateAlertInstall)
        alert.addButton(withTitle: l.updateAlertOpenPage)
        alert.addButton(withTitle: l.updateAlertLater)

        NSApp.activate(ignoringOtherApps: true)
        let resp = alert.runModal()
        if resp == .alertFirstButtonReturn {
            popoverVC.setUpdateStatus(text: l.updateDownloading, color: .systemTeal, available: true)
            updater.downloadAndOpenInstaller(for: info) { [weak self] dl in
                guard let self = self else { return }
                let ll = L10n(lang: self.language)
                switch dl {
                case .success:
                    self.popoverVC.setUpdateStatus(text: ll.updateOpenedInstaller, color: .systemGreen, available: true)
                case .failure:
                    self.popoverVC.setUpdateStatus(text: ll.updateDownloadFailed, color: .systemOrange, available: true)
                    NSWorkspace.shared.open(info.htmlURL)
                }
            }
        } else if resp == .alertSecondButtonReturn {
            NSWorkspace.shared.open(info.htmlURL)
        }
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        if popover.isShown {
            popover.performClose(sender)
            removeEventMonitor()
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        let snap = monitor.sample(recordHistory: false)
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        popoverVC.update(snapshot: snap, history: monitor.history, language: language, stableMode: stableMode)
        refreshTopProcesses(force: true)
        NSApp.activate(ignoringOtherApps: true)
        installEventMonitor()
    }

    private func installEventMonitor() {
        removeEventMonitor()
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self = self, self.popover.isShown else { return }
            self.popover.performClose(nil)
            self.removeEventMonitor()
        }
    }

    private func removeEventMonitor() {
        if let m = eventMonitor {
            NSEvent.removeMonitor(m)
            eventMonitor = nil
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
