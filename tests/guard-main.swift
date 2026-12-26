import Darwin
import Foundation

enum PhysicalDisplays {
    static var hasPending: Bool { true }
    static var hasSession: Bool { false }
    static func restoreLayout() -> Bool { false }
    static func restore(reason: String) -> Bool {
        let path = CommandLine.arguments.last!
        try! reason.write(toFile: path, atomically: true, encoding: .utf8)
        return true
    }
}
enum Log { static func info(_ s: String) {} }

@main struct GuardTests {
    static func main() throws {
        if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--protect" {
            Watchdog.run(parent: Int32(CommandLine.arguments[2])!)
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tmp) }
        for timeout in [false, true] {
            let p = Process()
            let echo = Pipe()
            let output = Pipe()
            p.standardInput = echo
            p.standardOutput = output
            p.executableURL = Bundle.main.executableURL
            p.arguments = ["--protect", String(getpid()), tmp.path]
            try p.run()
            for _ in 0..<3 {
                try echo.fileHandleForWriting.write(contentsOf: Data([0x54]))
                let reply = output.fileHandleForReading.readData(ofLength: 1)
                precondition(reply == Data([0x41]))
            }
            precondition(!FileManager.default.fileExists(atPath: tmp.path))
            if !timeout { try echo.fileHandleForWriting.close() }
            let until = Date().addingTimeInterval(16)
            while p.isRunning && Date() < until { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
            if p.isRunning {
                p.terminate()
                fatalError("guard did not trigger")
            }
            let result = try String(contentsOf: tmp, encoding: .utf8)
            precondition(result == (timeout ? "伴侣心跳超时" : "伴侣已退出"))
            try FileManager.default.removeItem(at: tmp)
            print("恢复模拟通过", result)
        }
    }
}
