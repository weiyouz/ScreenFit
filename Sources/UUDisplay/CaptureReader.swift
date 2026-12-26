import AppKit
import Foundation

/// 只接收 ScreenCaptureKit 在 UURemoteServer 进程内发出的抓屏启停事件。
/// 日志不可用时不执行关屏动作。用户仍能手动选屏。
final class CaptureReader {
    private let queue = DispatchQueue(label: "local.uuadaptive.capture")
    private let lock = NSLock()
    private var state = CaptureState()
    private var task: Process?
    private var nextStart = Date.distantPast
    private var watching = false
    private var closed = false
    var current: CaptureState {
        lock.lock()
        defer { lock.unlock() }
        return state
    }
    var ready: Bool {
        lock.lock()
        defer { lock.unlock() }
        return watching
    }
    private let predicate =
        "process == \"UURemoteServer\" AND ("
        + [
            "SCDisplay initWithDict:", "SCStream addStreamOutput:", "SCStream startCaptureWithCompletionHandler:",
            "SCStream stopCaptureWithCompletionHandler:", "SCStream dealloc]",
        ].map { "eventMessage CONTAINS \"\($0)\"" }.joined(separator: " OR ") + ")"

    func ensureRunning() {
        lock.lock()
        defer { lock.unlock() }
        guard !closed, task == nil, Date() >= nextStart else { return }
        nextStart = Date().addingTimeInterval(20)
        let child = Process()
        let channel = Pipe()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        child.arguments = ["stream", "--style", "ndjson", "--predicate", predicate]
        child.standardOutput = channel
        child.standardError = FileHandle.nullDevice
        do { try child.run() } catch { return }
        task = child
        queue.async { [weak self] in
            guard let self else {
                child.terminate()
                return
            }
            // 先接好实时流再回放启动前的信息，覆盖伴侣在远程中途打开的情况。
            let historical = Process()
            let history = Pipe()
            historical.executableURL = URL(fileURLWithPath: "/usr/bin/log")
            historical.arguments = ["show", "--last", "60m", "--style", "ndjson", "--predicate", self.predicate]
            historical.standardOutput = history
            historical.standardError = FileHandle.nullDevice
            if (try? historical.run()) != nil {
                let data = history.fileHandleForReading.readDataToEndOfFile()
                var prior = CaptureState()
                for row in data.split(separator: 10) {
                    guard let obj = try? JSONSerialization.jsonObject(with: row) as? [String: Any],
                        let msg = obj["eventMessage"] as? String, let pid = obj["processID"] as? Int,
                        pid > 1, pid < Int(Int32.max), kill(pid_t(pid), 0) == 0 || errno == EPERM
                    else { continue }
                    prior.read(msg, process: pid, time: ProcessInfo.processInfo.systemUptime)
                }
                self.lock.lock()
                self.state = prior
                self.watching = prior.display != nil
                self.lock.unlock()
            }
            var buffer = Data()
            let input = channel.fileHandleForReading
            while true {
                let bytes = input.availableData
                if bytes.isEmpty { break }
                buffer.append(bytes)
                while let end = buffer.firstIndex(of: 10) {
                    let data = buffer.prefix(upTo: end)
                    if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                        let msg = obj["eventMessage"] as? String, let pid = obj["processID"] as? Int
                    {
                        self.lock.lock()
                        self.state.read(msg, process: pid, time: ProcessInfo.processInfo.systemUptime)
                        self.watching = true
                        self.lock.unlock()
                    }
                    buffer.removeSubrange(...end)
                }
                if buffer.count > 131072 { buffer.removeAll() }
            }
            self.lock.lock()
            self.task = nil
            self.watching = false
            self.state = CaptureState()
            self.lock.unlock()
        }
    }
    func stop() {
        lock.lock()
        closed = true
        let child = task
        lock.unlock()
        if let child, child.isRunning { child.terminate() }
    }
}
