import AppKit
import Foundation

enum UUReader {
    static var isTrusted: Bool { true }
    static var hasMainWindow = false
    static var value: Presence = .collapsed
    static var requests = 0, focus = 0, window = 0
    static func observe(expand: Bool, allowFront: Bool) -> Presence {
        if expand { requests += 1 }
        if expand && allowFront { focus += 1 }
        return value
    }
    static func showMainWindow() -> Bool {
        window += 1
        return true
    }
}
@main struct MonitorTests {
    static func main() {
        let monitor = UUMonitor()
        func tick(_ time: Double, enabled: Bool = true, video: Bool = true) {
            var got = false
            monitor.poll(now: time, expand: enabled, video: video) { result in
                precondition(result == UUReader.value)
                got = true
            }
            let end = Date().addingTimeInterval(0.4)
            while !got && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
            precondition(got)
        }
        tick(1)
        precondition(UUReader.requests == 0)
        for t in stride(from: 1.5, through: 12, by: 0.5) { tick(t) }
        precondition(UUReader.requests == 4 && UUReader.focus == 1)
        UUReader.value = .identified("Pad")
        tick(13)
        tick(14)
        precondition(UUReader.requests == 4)
        monitor.reset()
        UUReader.value = .unavailable
        tick(15, video: false)
        tick(16, enabled: false)
        precondition(UUReader.window == 0)
        tick(17)
        tick(18)
        precondition(UUReader.window == 1)
        print("被控卡片测试通过，包括限频、手动关闭自动展开、窗口丢失和无视频")
    }
}
