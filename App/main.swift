import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let monitor = BatteryMonitor()
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private let popoverVC = PopoverViewController()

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
        popover.contentViewController = popoverVC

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
            popoverVC.update(snapshot: snap, history: monitor.history)
        }
        tickCount += 1
        if tickCount % 15 == 0 {
            monitor.saveHistory()
        }
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
            removeEventMonitor()
        } else {
            let snap = monitor.sample(recordHistory: false)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popoverVC.update(snapshot: snap, history: monitor.history)
            NSApp.activate(ignoringOtherApps: true)
            installEventMonitor()
        }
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
