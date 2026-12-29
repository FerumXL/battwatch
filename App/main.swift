import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let monitor = BatteryMonitor()
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private let popoverVC = PopoverViewController()
    private var language: AppLanguage = AppLanguage.loadInitial()

    private var timer: Timer?
    private var sampleInterval: TimeInterval = 2.0
    private var tickCount: Int = 0
    private var eventMonitor: Any?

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
        popoverVC.configure(initialLanguage: language)
        popover.contentViewController = popoverVC

        popoverVC.onLanguageChange = { [weak self] lang in
            guard let self = self else { return }
            self.language = lang
            lang.save()
        }
        popoverVC.onIntervalChange = { [weak self] interval in
            guard let self = self else { return }
            self.sampleInterval = interval
            self.restartTimer()
        }
        popoverVC.onClearHistory = { [weak self] in
            guard let self = self else { return }
            self.monitor.clearHistory()
            self.monitor.resetSmoothing()
            self.monitor.saveHistory()
            self.pollBattery()
        }
        popoverVC.onQuit = {
            NSApp.terminate(nil)
        }

        pollBattery()
        restartTimer()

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
        removeEventMonitor()
        monitor.saveHistory()
    }

    private func restartTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: sampleInterval, target: self, selector: #selector(pollBattery), userInfo: nil, repeats: true)
        t.tolerance = sampleInterval * 0.2 // friendly to CPU sleep coalescing
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    @objc private func pollBattery() {
        let snap = monitor.sample(recordHistory: true)
        if let button = statusItem.button {
            button.title = snap.menuBarTitle
        }
        if popover.isShown {
            popoverVC.update(snapshot: snap, history: monitor.history, language: language)
        }
        tickCount += 1
        if tickCount % 15 == 0 {
            monitor.saveHistory()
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
        popoverVC.update(snapshot: snap, history: monitor.history, language: language)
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
