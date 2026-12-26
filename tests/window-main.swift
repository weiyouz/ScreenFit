import AppKit

@main struct InputTests {
    static func main() {
        for origin in [CGPoint.zero, CGPoint(x: 2840, y: 590), CGPoint(x: -1550, y: -90)] {
            let window = CGRect(origin: origin, size: CGSize(width: 920, height: 680))
            let label = CGRect(x: origin.x + 60, y: origin.y + 80, width: 90, height: 24)
            let events = WindowInput.events(number: 101, window: window, target: label)
            precondition(events.count == 2)
            for e in events {
                precondition(e.location == CGPoint(x: label.midX, y: label.midY))
                precondition(WindowInput.localPoint(e) == CGPoint(x: 105, y: 92))
                precondition(e.getIntegerValueField(.mouseEventWindowUnderMousePointer) == 101)
            }
            precondition(WindowInput.events(number: 0, window: window, target: label).isEmpty)
            precondition(
                WindowInput.events(number: 101, window: window, target: label.offsetBy(dx: -80, dy: 0)).isEmpty)
        }
        print("跨屏坐标测试通过，未发送任何输入事件")
    }
}
