import AppKit

struct RawClick {
    let host: CFTimeInterval
    let x: Double
    let y: Double

    init?(point: CGPoint, frame: CGRect, host: CFTimeInterval = CACurrentMediaTime()) {
        // NSEvent.mouseLocation reports maxY for the top row of a display, which
        // CGRect.contains excludes. Menu bar clicks at the very top must count.
        guard frame.width > 1, frame.height > 1, point.x >= frame.minX, point.x < frame.maxX,
              point.y >= frame.minY, point.y <= frame.maxY else { return nil }
        self.host = host
        x = (point.x - frame.minX) / frame.width
        y = (frame.maxY - point.y) / frame.height
    }
}

/// The screen, camera, microphone and mouse all use host-clock timestamps.
struct CaptureClock {
    private(set) var pausedAt: Double?
    private var removed = 0.0
    private var resumedAt = -Double.infinity

    mutating func setPaused(_ value: Bool, at host: Double) {
        if value, pausedAt == nil { pausedAt = host }
        if !value, let start = pausedAt {
            removed += max(0, host - start)
            resumedAt = host
            pausedAt = nil
        }
    }

    func timestamp(_ host: Double) -> Double? {
        guard pausedAt == nil, host >= resumedAt else { return nil }
        return host - removed
    }

    func end(_ host: Double) -> Double { (pausedAt ?? host) - removed }
}

@MainActor
final class ClickTracker {
    private(set) var frame: CGRect
    private let windowID: CGWindowID?
    private let editable: Bool
    private var monitor: Any?
    private var timer: Timer?
    private var clock = CaptureClock()
    private var lastRefresh = 0.0
    private(set) var events: [RawClick] = []
    private(set) var samples: [PointerSample] = []
    private var lastInside: RawClick?

    init(screenFrame: CGRect, windowID: CGWindowID?, editable: Bool) {
        frame = screenFrame
        self.windowID = windowID
        self.editable = editable
    }

    func setPaused(_ paused: Bool, at time: Double) {
        clock.setPaused(paused, at: time)
        if !paused { sample() }
    }

    func manual() -> RawClick? {
        guard let time = clock.timestamp(CACurrentMediaTime()) else { return nil }
        if let lastInside, time - lastInside.host < 2.5 {
            return RawClick(point: CGPoint(x: frame.minX + lastInside.x * frame.width,
                                           y: frame.maxY - lastInside.y * frame.height), frame: frame, host: time)
        }
        return RawClick(point: frame.centerPoint, frame: frame, host: time)
    }

    func start() {
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.sample(clicked: true)
        }
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        sample()
    }

    private func sample(clicked: Bool = false) {
        let now = CACurrentMediaTime()
        guard let time = clock.timestamp(now) else { return }
        if let windowID, now - lastRefresh > 0.15 {
            lastRefresh = now
            if let entries = CGWindowListCopyWindowInfo(.optionIncludingWindow, windowID) as? [[String: Any]],
               let rect = entries.first?[kCGWindowBounds as String] as? [String: Any],
               let bounds = CGRect(dictionaryRepresentation: rect as CFDictionary) {
                frame = CaptureTarget.appKitFrame(bounds)
            }
        }
        let point = NSEvent.mouseLocation
        let onHUD = NSApp.windows.contains { $0.isVisible && $0.level >= .statusBar && $0.frame.contains(point) }
        guard !onHUD, let click = RawClick(point: point, frame: frame, host: time) else {
            if samples.last?.visible == true { samples.append(PointerSample(t: time, x: 0, y: 0, visible: false)) }
            return
        }
        lastInside = click
        if clicked { events.append(click) }
        guard editable else { return }
        if !clicked, let last = samples.last, last.visible, last.x == click.x, last.y == click.y { return }
        samples.append(PointerSample(t: time, x: click.x, y: click.y, click: clicked))
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

private extension CGRect {
    var centerPoint: CGPoint { CGPoint(x: midX, y: midY) }
}
