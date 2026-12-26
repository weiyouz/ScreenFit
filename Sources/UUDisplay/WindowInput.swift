import AppKit
import CoreGraphics
import Darwin

/// 这里只构造事件。UUReader 必须先验证 UU 的窗口、详情状态、标题和展开图标。
enum WindowInput {
    private typealias SetWindowPoint = @convention(c) (CGEvent, CGPoint) -> Void
    private typealias ReadWindowPoint = @convention(c) (CGEvent) -> CGPoint
    private static let setPoint: SetWindowPoint? = dlsym(
        UnsafeMutableRawPointer(bitPattern: -2), "CGEventSetWindowLocation"
    )
    .map { unsafeBitCast($0, to: SetWindowPoint.self) }
    private static let readPoint: ReadWindowPoint? = dlsym(
        UnsafeMutableRawPointer(bitPattern: -2), "CGEventGetWindowLocation"
    )
    .map { unsafeBitCast($0, to: ReadWindowPoint.self) }

    static func localPoint(_ event: CGEvent) -> CGPoint? { readPoint?(event) }

    static func events(number: Int, window: CGRect, target: CGRect) -> [CGEvent] {
        guard let setPoint, let readPoint, number > 0, window.contains(target), !target.isEmpty else { return [] }
        let point = CGPoint(x: target.midX, y: target.midY)
        let local = CGPoint(x: point.x - window.minX, y: window.maxY - point.y)
        // 跨进程的 CGEvent 除全局坐标外，还要写入相对窗口左上角的坐标。
        let topLeft = CGPoint(x: local.x, y: point.y - window.minY)
        let now = ProcessInfo.processInfo.systemUptime
        let events: [CGEvent] = [NSEvent.EventType.leftMouseDown, .leftMouseUp].enumerated().compactMap { idx, type in
            guard
                let e = NSEvent.mouseEvent(
                    with: type, location: local, modifierFlags: [], timestamp: now + Double(idx) * 0.01,
                    windowNumber: number, context: nil, eventNumber: 0, clickCount: 1, pressure: idx == 0 ? 1 : 0)?
                    .cgEvent
            else { return nil }
            e.location = point
            e.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(number))
            e.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(number))
            setPoint(e, topLeft)
            let check = readPoint(e)
            guard abs(check.x - topLeft.x) <= 0.5, abs(check.y - topLeft.y) <= 0.5 else { return nil }
            return e
        }
        return events.count == 2 ? events : []
    }
}
