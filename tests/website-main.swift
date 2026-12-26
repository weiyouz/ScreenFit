import AppKit
import WebKit

// Exercise an extracted static site in the Mac's WebKit, without browser history or a server.
struct SiteFailure: Error, CustomStringConvertible {
  let description: String
}

@MainActor
final class SiteCheck {
  let root: URL
  let web: WKWebView
  let window: NSWindow

  init(at url: URL) {
    root = url.standardizedFileURL
    let frame = NSRect(x: -20000, y: -20000, width: 1240, height: 820)
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    let observe = """
      window.problems = [];
      window.addEventListener('error', e => problems.push(e.message || e.target.tagName), true);
      window.addEventListener('securitypolicyviolation', e => problems.push(e.violatedDirective));
      window.addEventListener('unhandledrejection', e => problems.push(String(e.reason)));
      """
    let script = WKUserScript(
      source: observe, injectionTime: .atDocumentStart, forMainFrameOnly: true)
    config.userContentController.addUserScript(script)
    web = WKWebView(frame: NSRect(origin: .zero, size: frame.size), configuration: config)
    window = NSWindow(
      contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.ignoresMouseEvents = true
    window.isReleasedWhenClosed = false
    window.setFrameOrigin(frame.origin)
    web.autoresizingMask = [.width, .height]
    window.contentView = web
  }

  func runJS(_ expression: String) async throws {
    _ = try await web.evaluateJavaScript("(() => { \(expression) })()")
  }

  func waitFor(_ condition: String) async throws {
    let script = "!!(\(condition)) && !window.problems.length"
    for _ in 0..<60 {
      if (try? await web.evaluateJavaScript(script)) as? Bool == true { return }
      try await Task.sleep(nanoseconds: 50_000_000)
    }
    let details = try? await web.evaluateJavaScript(
      "JSON.stringify([document.title, document.documentElement.lang, innerWidth, document.documentElement.scrollWidth, window.problems])"
    )
    throw SiteFailure(description: "Timeout checking \(condition) \(details as? String ?? "")")
  }

  func layouts(_ ready: String) async throws {
    try await waitFor("document.readyState === 'complete' && (\(ready))")
    let codes = try await web.evaluateJavaScript(
      "[...document.querySelector('#language').options].map(o=>o.value)")
    guard let languages = codes as? [String], languages.count >= 8 else {
      throw SiteFailure(description: "Missing languages")
    }
    for code in languages {
      guard code.range(of: #"^[a-zA-Z-]+$"#, options: .regularExpression) != nil else {
        throw SiteFailure(description: "Unexpected language tag")
      }
      try await runJS(
        """
        const picker = document.querySelector('#language');
        picker.value = '\(code)'; picker.dispatchEvent(new Event('change', {bubbles:true}));
        """)
      try await waitFor("document.documentElement.lang === '\(code)' && (\(ready))")
      for (width, height) in [(1240, 820), (768, 1024), (390, 844), (320, 660)] {
        window.setContentSize(NSSize(width: width, height: height))
        try await waitFor(
          "innerWidth === \(width) && document.documentElement.scrollWidth <= innerWidth")
      }
    }
  }

  func run() async throws {
    window.orderBack(nil)
    defer { window.orderOut(nil) }
    let page = root.appendingPathComponent("index.html").appending(queryItems: [
      URLQueryItem(name: "theme", value: "light"), URLQueryItem(name: "lang", value: "zh-Hans"),
    ])
    web.loadFileURL(page, allowingReadAccessTo: root)
    try await layouts("document.querySelector('#dashboard')?.naturalWidth > 0")
    try await waitFor(
      """
      document.querySelectorAll('a[data-download][download]').length === 3 &&
      document.querySelector('.buttons .github')?.href === 'https://github.com/weiyouz/ScreenFit' &&
      document.querySelector('.buttons [data-download]')?.href.endsWith('-AppleSilicon.zip') &&
      document.querySelector('.github .ghBlack')?.naturalWidth > 0 &&
      document.querySelector('.fromSource')?.open === false &&
      document.querySelector('[data-checksum]')?.hasAttribute('download')
      """)
    try await runJS(
      """
      document.querySelector('#theme').click();
      document.querySelector('.fromSource summary').click();
      document.querySelector('#formFactor [value=fold]').click();
      document.querySelector('#inset [value="6"]').click();
      document.querySelector('#screenshot').click();
      """)
    try await waitFor(
      "document.querySelector('dialog').open && document.querySelector('.zoom-area img').naturalWidth > 0"
    )
    try await runJS("document.querySelector('dialog button').click()")
    try await waitFor(
      "!document.querySelector('dialog').open && document.documentElement.dataset.theme === 'dark' && document.querySelector('.fromSource').open && document.querySelector('.github .ghWhite').naturalWidth > 0")
    guard
      let link = try await web.evaluateJavaScript(
        "document.querySelector('.demo-tail [data-library]').href") as? String,
      let page = URL(string: link), page.isFileURL,
      page.path == root.appendingPathComponent("library/index.html").path
    else { throw SiteFailure(description: "Missing local library link") }
    web.loadFileURL(page, allowingReadAccessTo: root)
    try await layouts(
      "document.querySelectorAll('.modelRow').length > 0 && document.querySelector('#stream').textContent === '2480 × 1978'"
    )
    try await waitFor(
      "document.documentElement.dataset.theme === 'dark' && document.querySelector('#withdraw').hidden"
    )
    try await runJS(
      """
      const q = document.querySelector('#query');
      q.value = 'n6'; q.dispatchEvent(new Event('input'));
      document.querySelectorAll('#side button')[1].click();
      document.querySelector('#orientation [data-value=portrait]').click();
      document.querySelector('#openShare').click();
      """)
    try await waitFor(
      """
      document.querySelector('#native').textContent === '1140 × 2616' &&
      document.querySelector('#sheet').open && !!document.querySelector('#sheet .flag') &&
      !document.querySelector('#download').disabled
      """)
    try await runJS("document.querySelector('#close').click()")
    try await waitFor("!document.querySelector('dialog').open")
    print(
      "PASS offline WebKit site and library, all languages × 4 widths, demo handoff, themes and panel selection"
    )
  }
}

@main
struct WebsiteTests {
  @MainActor static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    Task { @MainActor in
      do {
        let url = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try await SiteCheck(at: url).run()
        exit(0)
      } catch {
        print("FAIL", error)
        exit(1)
      }
    }
    app.run()
  }
}
