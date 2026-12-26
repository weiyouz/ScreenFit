import Foundation

@main struct ConnectionTests {
    static func main() {
        var s = UUConnectionState()
        s.update(.identified("Tablet B"), video: true, now: 0)
        precondition(s.name == nil)
        s.update(.identified("Tablet B"), video: true, now: 0.25)
        precondition(s.name == nil)
        s.update(.identified("Tablet B"), video: true, now: 0.5)
        precondition(s.name == "Tablet B")
        s.update(.collapsed, video: true, now: 1)
        s.update(.waiting, video: true, now: 5)
        precondition(s.name == "Tablet B")
        s.update(.identified("iPad"), video: true, now: 6)
        precondition(s.name == "Tablet B")
        s.update(.identified("Tablet A"), video: true, now: 6.5)
        s.update(.identified("Tablet A"), video: true, now: 7)
        precondition(s.name == "Tablet A")
        s.update(.unavailable, video: false, now: 8)
        s.update(.idle, video: false, now: 14.9)
        precondition(s.name == "Tablet A")
        s.update(.idle, video: false, now: 15.1)
        precondition(s.name == nil)
        for cause in [Presence.ambiguous, .waiting, .collapsed, .idle, .unavailable] {
            s.clear()
            s.update(.identified("iPad"), video: true, now: 0)
            s.update(.identified("iPad"), video: true, now: 0.8)
            s.update(cause, video: true, now: 1)
            s.update(cause, video: true, now: 14)
            precondition(s.name == "iPad")
            s.update(cause, video: true, now: 20)
            precondition(s.name == nil)
        }
        print("会话测试通过，包括识别、重连、短暂失联、多人控制和确认断开")
        var video = CaptureState()
        func event(_ msg: String, _ pid: Int = 100) { video.read(msg, process: pid, time: 20) }
        event("SCDisplay initWithDict: 0xdee displayID=1 frame=")
        event("SCStream addStreamOutput: 0xff type=1")
        event("SCStream startCaptureWithCompletionHandler: 0xff")
        precondition(video.display == nil)
        event("SCStream addStreamOutput: 0xab type=0")
        event("SCStream startCaptureWithCompletionHandler: 0xab")
        precondition(video.display == 1)
        event("SCDisplay initWithDict: 0xddd displayID=24 frame=")
        event("SCStream addStreamOutput: 0xcd type=0")
        event("SCStream startCaptureWithCompletionHandler: 0xcd")
        precondition(video.display == 24 && video.singleDisplay == nil)
        event("SCStream stopCaptureWithCompletionHandler: 0xab")
        precondition(video.singleDisplay == 24)
        event("SCStream dealloc] 0xff")
        precondition(video.display == 24)
        event("SCStream dealloc] 0xcd")
        precondition(video.display == nil)
        event("SCStream startCaptureWithCompletionHandler: 0xee")
        precondition(video.display == 24)
        event("SCDisplay initWithDict: displayID=1", 101)
        precondition(video.display == nil)
        print("视频屏测试通过，包括音频过滤、流交接、断开和服务进程重启")
        let mobile = DeviceConfig(name: "Pad", kind: .tablet, width: 2880, height: 1800)
        var bad = mobile
        bad.width = 2315
        precondition(!bad.hasSize)
        bad.hiDPI = false
        precondition(bad.hasSize)
        var other = mobile
        other.name = "Computer"
        other.kind = .computer
        let file = ProfileFile(format: 1, devices: [mobile, other, mobile])
        precondition(file.mobile == [mobile])
        let prior = try! JSONDecoder().decode(AppConfig.self, from: Data(#"{"devices":[],"paused":false,"autoExpand":true,"autoSelect":true}"#.utf8))
        precondition(prior.autoSelect && !prior.allowsMultiple)
        var enabled = prior
        enabled.autoSelectMultiple = true
        let copy = try! JSONDecoder().decode(AppConfig.self, from: JSONEncoder().encode(enabled))
        precondition(copy.autoSelect && copy.allowsMultiple)
        print("配置校验测试通过，旧版升级保留单屏选项，多屏独立授权")
    }
}
