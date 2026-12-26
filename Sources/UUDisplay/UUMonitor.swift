import AppKit
import Foundation

/// 仅在连续看到已收起的「本机被控中」卡片时尝试展开。AX 调用全部留在后台队列。
final class UUMonitor {
    private let worker = DispatchQueue(label: "local.uuadaptive.distribution.reader", qos: .utility)
    private var running = false
    private var generation = 0
    private var previous: Presence = .unavailable
    private var nextReveal = 0.0
    private var nextShow = 0.0
    private var count = 0
    private var lastPoll = -Double.infinity

    func reset() {
        generation += 1
        previous = .unavailable
        count = 0
        nextReveal = 0
        nextShow = 0
        lastPoll = -Double.infinity
    }

    func poll(now: Double, expand: Bool, video: Bool, result: @escaping (Presence) -> Void) {
        guard !running, now - lastPoll >= (previous == .idle && !video ? 1.5 : 0.45) else { return }
        lastPoll = now
        running = true
        let token = generation
        let reveal = expand && previous == .collapsed && now >= nextReveal
        let focus = count == 2
        let show = expand && video && previous == .unavailable && now >= nextShow
        worker.async {
            let signal = UUReader.observe(expand: reveal, allowFront: focus)
            let shouldShow = show && signal == .unavailable && UUReader.isTrusted && !UUReader.hasMainWindow
            if shouldShow { _ = UUReader.showMainWindow() }
            DispatchQueue.main.async {
                self.running = false
                guard token == self.generation else { return }
                if signal == .collapsed && reveal {
                    self.count += 1
                    self.nextReveal = now + (self.count < 4 ? 1.35 : 20)
                } else if signal != .collapsed {
                    self.count = 0
                    self.nextReveal = now + 0.4
                }
                if shouldShow { self.nextShow = now + 25 }
                self.previous = signal
                result(signal)
            }
        }
    }
}
