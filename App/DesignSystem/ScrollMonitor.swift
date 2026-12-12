import Foundation
import os
import InboxCore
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
    private(set) var runs: [ScrollSummary] = []

    private init() { enabled = UserDefaults.standard.bool(forKey: Self.key) }

    func add(_ run: ScrollSummary) {
        runs.append(run)
        if runs.count > 20 { runs.removeFirst(runs.count - 20) }
    }

    func clear() { runs.removeAll() }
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
        // A gap over a second is the phone being suspended, not a slow frame (HomeLabber PerfMonitor).
        if lastTimestamp > 0, timestamp - lastTimestamp < 1 {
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
        ScrollLog.shared.add(ScrollSummary(
            surface: surface, seconds: seconds, fps: Double(intervals.count) / max(seconds, 0.001), p95: percentile(0.95),
            p99: percentile(0.99), worst: (ordered.last ?? 0) * 1000, hitchFrames: hitches,
            hitchPercent: Double(hitches) * 100 / Double(intervals.count), severe: severe, hz: maximumHz))
    }
}

/// Whether a list is moving right now. A plain value behind a lock, deliberately not observable: reading it never makes a view
/// re-evaluate, and nothing re-renders when it flips. Deferred work (the minute ticker, background publishing) reads it and waits.
final class ScrollFlag: @unchecked Sendable {
    static let shared = ScrollFlag()
    private let state = OSAllocatedUnfairLock(initialState: false)
    private init() {}

    var isScrolling: Bool {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }
}

/// The scroll offset in 4 pt steps, capped. Chrome that follows a scroll (a title fading in, a header shrinking) reads this, so it
/// updates at most once per step and not at all past the cap, instead of on every frame of the scroll.
struct ScrollStep: Equatable {
    static let size: CGFloat = 4
    let value: Int

    init(offset: CGFloat, cap: CGFloat) {
        value = Int((min(max(0, offset), cap) / Self.size).rounded(.down))
    }

    /// 0 at the top, 1 once `value` reaches `steps`.
    func progress(over steps: Int) -> Double { min(1, Double(value) / Double(max(1, steps))) }
}

extension View {
    /// Calls `change` with the scroll offset quantised to `ScrollStep`s, capped at `cap` points.
    func scrollStep(cap: CGFloat, _ change: @escaping (ScrollStep) -> Void) -> some View {
        onScrollGeometryChange(for: ScrollStep.self) { geometry in
            ScrollStep(offset: geometry.contentOffset.y + geometry.contentInsets.top, cap: cap)
        } action: { _, step in
            change(step)
        }
    }

    /// Reports this scroll view moving and resting to `ScrollMonitor` and the shared `ScrollFlag`.
    func scrollTelemetry(_ surface: String) -> some View {
        onScrollPhaseChange { _, phase in
            ScrollFlag.shared.isScrolling = phase.isScrolling
            ScrollMonitor.shared.moving(phase.isScrolling, surface: surface)
        }
        .onDisappear {
            ScrollFlag.shared.isScrolling = false
            ScrollMonitor.shared.moving(false, surface: surface)
        }
    }
}

/// The one clock the inbox's relative times follow (after Marquee's shared ticker): it ticks once a minute, waits for a moving list to
/// settle, and only the small leaf views that show a time read it.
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
                // Republishing re-evaluates every visible time; do it once the list has stopped, never mid-fling.
                while ScrollFlag.shared.isScrolling { try? await Task.sleep(for: .milliseconds(250)) }
                self?.now = Date()
            }
        }
    }
}
