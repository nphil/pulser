import Foundation
import QuartzCore
import SwiftUI
import UIKit

/// A small in-app record of the last scrolls, shown on the Diagnostics page. Nothing leaves the phone.
@MainActor @Observable
final class ScrollLog {
    static let shared = ScrollLog()
    private static let key = "diag.scroll"

    var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: Self.key) }
    }
    /// Newest last, at most 20.
    private(set) var lines: [String] = []

    private init() { enabled = UserDefaults.standard.bool(forKey: Self.key) }

    func add(_ line: String) {
        lines.append(line)
        if lines.count > 20 { lines.removeFirst(lines.count - 20) }
    }

    func clear() { lines.removeAll() }
}

/// How evenly a page draws while it scrolls, from a CADisplayLink asking for the screen's top rate (120 Hz on ProMotion), so a
/// longer gap is the main thread stalling. While a gesture runs the link only appends to an array; sorting and the summary
/// wait until the page settles, so the measuring stays out of the frames measured.
@MainActor
final class ScrollMonitor: NSObject {
    static let shared = ScrollMonitor()

    private struct Frame { let interval: Double; let target: Double }
    private static let capacity = 72_000

    private var link: CADisplayLink?
    private var frames: [Frame] = []
    private var surface = ""
    private var lastTimestamp = 0.0
    private var maximumHz = 60

    private override init() { super.init() }

    /// The scroll view of `surface` started or stopped moving (not while a finger only rests on it).
    func moving(_ moving: Bool, surface: String) {
        guard moving else {
            guard surface == self.surface else { return }
            self.surface = ""
            if link != nil { stop() }
            return
        }
        guard ScrollLog.shared.enabled else { return }
        if link != nil, self.surface != surface { stop() }
        self.surface = surface
        if link == nil { start() }
    }

    private func start() {
        frames.removeAll(keepingCapacity: true)
        lastTimestamp = 0
        let screen = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?.screen
        maximumHz = max(60, screen?.maximumFramesPerSecond ?? 60)
        let link = screen?.displayLink(withTarget: self, selector: #selector(fire(_:)))
            ?? CADisplayLink(target: self, selector: #selector(fire(_:)))
        let maximum = Float(maximumHz)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: min(80, maximum), maximum: maximum, preferred: maximum)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func stop() {
        link?.invalidate()
        link = nil
        report()
        frames.removeAll(keepingCapacity: true)
        lastTimestamp = 0
    }

    @objc private func fire(_ link: CADisplayLink) {
        let timestamp = link.timestamp
        if lastTimestamp > 0 {
            if frames.count >= Self.capacity { frames.removeFirst(Self.capacity / 6) }
            frames.append(Frame(interval: timestamp - lastTimestamp, target: max(1 / Double(maximumHz), link.targetTimestamp - timestamp)))
        }
        lastTimestamp = timestamp
    }

    private func report() {
        guard frames.count >= 10 else { return }
        let intervals = frames.map(\.interval)
        let ordered = intervals.sorted()
        let seconds = intervals.reduce(0, +)
        let slot = 1 / Double(maximumHz)
        let hitches = frames.count { $0.interval > max($0.target, slot) * 1.5 }
        let severe = frames.count { $0.interval >= 0.05 }
        func percentile(_ fraction: Double) -> Double { ordered[min(ordered.count - 1, Int((Double(ordered.count - 1) * fraction).rounded()))] * 1000 }
        let line = String(
            format: "%@  %.1f s  %.0f fps  p95 %.1f ms  p99 %.1f ms  max %.1f ms  hitches %.1f%%  severe %d",
            surface, seconds, Double(intervals.count) / max(seconds, 0.001), percentile(0.95), percentile(0.99),
            (ordered.last ?? 0) * 1000, Double(hitches) * 100 / Double(intervals.count), severe)
        ScrollLog.shared.add(line)
    }
}

extension View {
    /// Reports this scroll view moving and resting to `ScrollMonitor`.
    func scrollTelemetry(_ surface: String) -> some View {
        onScrollPhaseChange { _, phase in
            ScrollMonitor.shared.moving(phase.isScrolling, surface: surface)
        }
        .onDisappear { ScrollMonitor.shared.moving(false, surface: surface) }
    }
}

/// The one clock the inbox's relative times follow: it ticks once a minute, and only the small leaf views that show a time read it.
@MainActor @Observable
final class MinuteTicker {
    static let shared = MinuteTicker()
    private(set) var now = Date()
    private var task: Task<Void, Never>?

    private init() {}

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                let wait = 60 - Int(Date().timeIntervalSince1970) % 60
                try? await Task.sleep(for: .seconds(wait))
                self?.now = Date()
            }
        }
    }
}
