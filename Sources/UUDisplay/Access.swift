import AppKit
import ApplicationServices

func requestAccess() {
    guard !UUReader.isTrusted else { return }
    let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
    _ = AXIsProcessTrustedWithOptions(opts as CFDictionary)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
        if !UUReader.isTrusted,
            let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        {
            NSWorkspace.shared.open(url)
        }
    }
}
