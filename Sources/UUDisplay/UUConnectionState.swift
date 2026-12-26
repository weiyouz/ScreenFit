import Foundation

enum Presence: Equatable {
    case idle, unavailable, collapsed, waiting
    case identified(String)
    case ambiguous
    var connected: Bool {
        switch self {
        case .idle, .unavailable: return false
        default: return true
        }
    }
}

/// 设备名只能来自 UU 本机被控详情。视频流只能维持会话，不能用来猜设备名。
struct UUConnectionState {
    private(set) var name: String?
    private var candidate: String?
    private var firstCandidate = -Double.infinity
    private var missing: TimeInterval?
    private var unresolved: TimeInterval?
    private(set) var lastPositive = -Double.infinity
    var grace: TimeInterval = 7
    mutating func update(_ signal: Presence, video: Bool, now: TimeInterval) {
        switch signal {
        case .identified(let id):
            lastPositive = now
            missing = nil
            unresolved = nil
            if candidate != id {
                candidate = id
                firstCandidate = now
            }
            if now - firstCandidate >= 0.28 { name = id }
        case .collapsed, .waiting, .ambiguous:
            lastPositive = now
            missing = nil
            candidate = nil
            if unresolved == nil { unresolved = now }
            if now - (unresolved ?? now) >= 14 { name = nil }
        case .idle, .unavailable:
            candidate = nil
            if missing == nil { missing = now }
            let lost = now - (missing ?? now)
            // 断流或 UU 窗口切换时留出缓冲。在仍有视频的短暂过渡中，优先保持旧屏。
            if lost >= (video ? 18 : grace) {
                name = nil
                unresolved = nil
            }
        }
    }
    mutating func clear() { self = UUConnectionState() }
}

/// 只保存 UU 自身的屏幕编号与视频流关联。不记录窗口、画面、设备凭证或原始日志。
struct CaptureState {
    private var pid: Int?
    private var lastScreen: UInt32?
    private var audio = Set<String>()
    private var video: [String: UInt32] = [:]
    private(set) var display: UInt32?
    var singleDisplay: UInt32? {
        guard let display, video.values.allSatisfy({ $0 == display }) else { return nil }
        return display
    }
    private(set) var lastActivity = -Double.infinity

    mutating func read(_ line: String, process: Int, time: Double) {
        if process != pid {
            self = CaptureState()
            pid = process
        }
        if line.contains("SCDisplay initWithDict:"), let r = line.range(of: "displayID="),
            let id = UInt32(line[r.upperBound...].prefix(while: { $0.isNumber }))
        {
            lastScreen = id
            return
        }
        guard line.contains("SCStream "), let a = line.range(of: "0x") else { return }
        let key = String(line[a.upperBound...].prefix(while: { $0.isHexDigit }))
        guard !key.isEmpty else { return }
        if line.contains("addStreamOutput:") {
            if line.contains("type=1") || line.contains("type=2") {
                audio.insert(key)
            } else if line.contains("type=0") {
                audio.remove(key)
            }
        } else if line.contains("startCaptureWithCompletionHandler:"), !audio.contains(key), let id = lastScreen {
            video[key] = id
            display = id
            lastActivity = time
        } else if line.contains("stopCaptureWithCompletionHandler:") || line.contains("SCStream dealloc]") {
            audio.remove(key)
            if let stopped = video.removeValue(forKey: key) {
                if display == stopped { display = video.values.first }
                lastActivity = time
            }
        }
    }
}
