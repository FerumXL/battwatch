import AppKit

final class PowerGraphView: NSView {
    private var samples: [PowerSample] = []
    private var l10n = L10n(lang: .en)
    private var hoverPoint: NSPoint?
    private var trackingArea: NSTrackingArea?

    private let padLeft: CGFloat = 34
    private let padRight: CGFloat = 10
    private let padTop: CGFloat = 12
    private let padBottom: CGFloat = 20

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(samples: [PowerSample], l10n: L10n) {
        self.samples = samples
        self.l10n = l10n
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = trackingArea {
            removeTrackingArea(old)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        hoverPoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hoverPoint = nil
        needsDisplay = true
    }

    private func strokeColor(forWatts w: Double, isCharging: Bool) -> NSColor {
        if isCharging { return NSColor.systemGreen }
        if w < 10 { return NSColor.systemTeal }
        if w < 20 { return NSColor.systemOrange }
        return NSColor.systemRed
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        // Subtle card background
        let bg = NSColor.labelColor.withAlphaComponent(0.055)
        let bgPath = NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10)
        bg.setFill()
        bgPath.fill()

        let plotRect = NSRect(
            x: padLeft,
            y: padBottom,
            width: max(10, bounds.width - padLeft - padRight),
            height: max(10, bounds.height - padTop - padBottom)
        )

        guard !samples.isEmpty else {
            drawCenteredText(l10n.graphCollecting, in: plotRect)
            return
        }

        let maxRaw = samples.map(\.watts).max() ?? 10
        let maxW = max(10.0, ceil(maxRaw * 1.18 / 5.0) * 5.0)

        // Horizontal dashed grid + Y labels
        let gridLevels = [0.0, maxW * 0.5, maxW]
        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        NSColor.separatorColor.withAlphaComponent(0.35).setStroke()
        for level in gridLevels {
            let frac = CGFloat(level / maxW)
            let y = plotRect.minY + frac * plotRect.height
            let grid = NSBezierPath()
            grid.move(to: NSPoint(x: plotRect.minX, y: y))
            grid.line(to: NSPoint(x: plotRect.maxX, y: y))
            grid.lineWidth = 0.75
            let dash: [CGFloat] = level == 0 ? [] : [3, 3]
            grid.setLineDash(dash, count: dash.count, phase: 0)
            grid.stroke()

            let label = String(format: "%.0fW", level) as NSString
            let size = label.size(withAttributes: labelAttrs)
            label.draw(
                at: NSPoint(x: plotRect.minX - size.width - 5, y: y - size.height * 0.5),
                withAttributes: labelAttrs
            )
        }

        // X axis time range
        let nowTs = samples.last?.timestamp ?? Date().timeIntervalSince1970
        let earliestTs = samples.first?.timestamp ?? nowTs
        let span = max(60.0, min(3600.0, nowTs - earliestTs))
        let startTs = nowTs - span

        let xLabelStart: String
        if span >= 3540 {
            xLabelStart = l10n.graphSpan(minutes: 60)
        } else {
            xLabelStart = l10n.graphSpan(minutes: max(1, Int((span / 60.0).rounded())))
        }
        (xLabelStart as NSString).draw(at: NSPoint(x: plotRect.minX, y: 4), withAttributes: labelAttrs)
        let nowStr = l10n.graphNow as NSString
        let nowSize = nowStr.size(withAttributes: labelAttrs)
        nowStr.draw(at: NSPoint(x: plotRect.maxX - nowSize.width, y: 4), withAttributes: labelAttrs)

        // Compute plotted points
        var pts: [(point: NSPoint, sample: PowerSample)] = []
        if samples.count == 1, let s = samples.first {
            let y = plotRect.minY + CGFloat(min(1.0, max(0.0, s.watts / maxW))) * plotRect.height
            pts.append((NSPoint(x: plotRect.midX, y: y), s))
        } else {
            for s in samples {
                let tx = CGFloat((s.timestamp - startTs) / span)
                let x = plotRect.minX + min(1.0, max(0.0, tx)) * plotRect.width
                let ty = CGFloat(min(1.0, max(0.0, s.watts / maxW)))
                let y = plotRect.minY + ty * plotRect.height
                pts.append((NSPoint(x: x, y: y), s))
            }
        }

        let lastSample = samples.last!
        let accent = strokeColor(forWatts: lastSample.watts, isCharging: lastSample.isCharging)

        if pts.count >= 2 {
            // Line path
            let linePath = NSBezierPath()
            linePath.lineJoinStyle = .round
            linePath.lineCapStyle = .round
            linePath.move(to: pts[0].point)
            for i in 1..<pts.count {
                linePath.line(to: pts[i].point)
            }

            // Fill gradient under line
            if let fillPath = linePath.copy() as? NSBezierPath {
                fillPath.line(to: NSPoint(x: pts.last!.point.x, y: plotRect.minY))
                fillPath.line(to: NSPoint(x: pts.first!.point.x, y: plotRect.minY))
                fillPath.close()

                let gradient = NSGradient(
                    starting: accent.withAlphaComponent(0.32),
                    ending: accent.withAlphaComponent(0.02)
                )
                gradient?.draw(in: fillPath, angle: -90)
            }

            accent.setStroke()
            linePath.lineWidth = 1.8
            linePath.stroke()
        }

        // Latest sample dot
        if let lastPt = pts.last?.point {
            let dotRect = NSRect(x: lastPt.x - 3.2, y: lastPt.y - 3.2, width: 6.4, height: 6.4)
            let dot = NSBezierPath(ovalIn: dotRect)
            accent.setFill()
            dot.fill()
            NSColor.windowBackgroundColor.setStroke()
            dot.lineWidth = 1.2
            dot.stroke()
        }

        // Interactive hover crosshair & tooltip
        if let hp = hoverPoint, plotRect.contains(hp), !pts.isEmpty {
            let nearest = pts.min(by: { abs($0.point.x - hp.x) < abs($1.point.x - hp.x) })!
            let hx = nearest.point.x
            let hy = nearest.point.y

            NSColor.labelColor.withAlphaComponent(0.32).setStroke()
            let vLine = NSBezierPath()
            vLine.move(to: NSPoint(x: hx, y: plotRect.minY))
            vLine.line(to: NSPoint(x: hx, y: plotRect.maxY))
            vLine.lineWidth = 0.8
            vLine.stroke()

            let hDot = NSBezierPath(ovalIn: NSRect(x: hx - 3.8, y: hy - 3.8, width: 7.6, height: 7.6))
            let hc = strokeColor(forWatts: nearest.sample.watts, isCharging: nearest.sample.isCharging)
            hc.setFill()
            hDot.fill()
            NSColor.white.setStroke()
            hDot.lineWidth = 1.2
            hDot.stroke()

            let df = DateFormatter()
            df.dateFormat = "HH:mm:ss"
            let timeStr = df.string(from: Date(timeIntervalSince1970: nearest.sample.timestamp))
            let tipText = String(format: "%.1f %@ · %.0f%% · %@", nearest.sample.watts, l10n.wattsUnit, nearest.sample.percent, timeStr) as NSString
            let tipAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium),
                .foregroundColor: NSColor.labelColor,
            ]
            let tipSize = tipText.size(withAttributes: tipAttrs)
            let boxW = tipSize.width + 12
            let boxH = tipSize.height + 6
            var boxX = hx - boxW * 0.5
            boxX = max(plotRect.minX, min(plotRect.maxX - boxW, boxX))
            let boxY = min(bounds.height - boxH - 3, plotRect.maxY - boxH + 4)

            let boxRect = NSRect(x: boxX, y: boxY, width: boxW, height: boxH)
            let boxPath = NSBezierPath(roundedRect: boxRect, xRadius: 6, yRadius: 6)
            NSColor.controlBackgroundColor.withAlphaComponent(0.95).setFill()
            boxPath.fill()
            NSColor.separatorColor.withAlphaComponent(0.55).setStroke()
            boxPath.lineWidth = 0.8
            boxPath.stroke()

            tipText.draw(at: NSPoint(x: boxX + 6, y: boxY + 3), withAttributes: tipAttrs)
        }
    }

    private func drawCenteredText(_ text: String, in rect: NSRect) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11.5, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        let ns = text as NSString
        let sz = ns.size(withAttributes: attrs)
        ns.draw(
            at: NSPoint(x: rect.midX - sz.width * 0.5, y: rect.midY - sz.height * 0.5),
            withAttributes: attrs
        )
    }
}
