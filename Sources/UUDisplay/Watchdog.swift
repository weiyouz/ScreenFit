import CoreGraphics
import Darwin
import Foundation

// 仅跟随当前应用的子进程。不安装常驻服务，不点击屏幕。
// 主进程按秒发送心跳。进程崩溃时读端立即收到 EOF，超时也会独立恢复已登记的原屏。
final class Watchdog {
    private var child: Process?
    private var output: FileHandle?
    private var ack: FileHandle?
    private(set) var lastReply = Date.distantPast
    private var nonce = UUID()
    private var nextStart = Date.distantPast
    var ready: Bool { child?.isRunning == true && Date().timeIntervalSince(lastReply) < 3.5 }
    func tick() {
        if child?.isRunning != true && Date() >= nextStart { launch() }
        guard child?.isRunning == true else { return }
        do { try output?.write(contentsOf: Data([0x54])) } catch { lastReply = .distantPast }
    }
    private func launch() {
        stop()
        nextStart = Date().addingTimeInterval(10)
        guard let exe = Bundle.main.executableURL else { return }
        let p = Process()
        let input = Pipe()
        let reply = Pipe()
        let tag = UUID()
        p.executableURL = exe
        p.arguments = ["--protect", String(getpid())]
        p.standardInput = input
        p.standardOutput = reply
        p.standardError = FileHandle.nullDevice
        nonce = tag
        reply.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            DispatchQueue.main.async {
                guard self?.nonce == tag, data.contains(0x41) else { return }
                self?.lastReply = Date()
            }
        }
        do {
            try p.run()
            child = p
            output = input.fileHandleForWriting
            ack = reply.fileHandleForReading
            Log.info("已启动当前会话的恢复保护")
        } catch { Log.info("无法启动恢复保护，保留原屏") }
    }
    func stop() {
        nonce = UUID()
        try? output?.close()
        ack?.readabilityHandler = nil
        output = nil
        ack = nil
        child = nil
        lastReply = .distantPast
    }

    static func run(parent: pid_t) -> Never {
        guard getppid() == parent else { exit(3) }
        signal(SIGPIPE, SIG_IGN)
        var pfd = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
        var bytes = [UInt8](repeating: 0, count: 128)
        var ack: UInt8 = 0x41
        var reason = "伴侣已退出"
        while true {
            let n = poll(&pfd, 1, 12000)
            if n < 0 && errno == EINTR { continue }
            if n == 0 {
                reason = "伴侣心跳超时"
                break
            }
            if n < 0 || getppid() != parent { break }
            let r = read(STDIN_FILENO, &bytes, bytes.count)
            guard r > 0, bytes.prefix(r).contains(0x54) else { break }
            if write(STDOUT_FILENO, &ack, 1) != 1 { break }
        }
        if PhysicalDisplays.hasPending {
            Log.info("恢复保护触发（\(reason)）")
            for _ in 0..<5 {
                if PhysicalDisplays.restore(reason: reason) { break }
                Thread.sleep(forTimeInterval: 1.5)
            }
        }
        if getppid() != parent && !PhysicalDisplays.hasPending && PhysicalDisplays.hasSession {
            _ = PhysicalDisplays.restoreLayout()
        }
        exit(0)
    }
}
