import Foundation

enum Log {
    static let url = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent(
        "Logs/UUAdaptive.log")
    private static let lock = NSLock()
    static func info(_ text: String) {
        lock.lock()
        defer { lock.unlock() }
        let line = "[\(ISO8601DateFormatter().string(from:Date()))] \(text)\n"
        if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > 1024 * 1024 {
            try? FileManager.default.removeItem(at: url)
        }
        let fd = open(url.path, O_APPEND | O_WRONLY | O_CREAT, 0o600)
        if fd >= 0 {
            line.withCString { s in _ = Darwin.write(fd, s, strlen(s)) }
            close(fd)
        }
    }
}
