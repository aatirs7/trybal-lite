// Trybal Lite's window on a Mac: a real Mac app (own name, icon, Dock and menu bar)
// that shows the Trybal Lite page. The work itself is done by the engine, the
// "TrybalLite" program next to this one, which keeps running when this window closes.
import Cocoa
import WebKit

final class AppDelegate: NSObject, NSApplicationDelegate, WKUIDelegate, WKNavigationDelegate, WKScriptMessageHandler {
  var window: NSWindow!
  var web: WKWebView!
  var startedEngine = false
  var waiting = 0

  let dataDir = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/TrybalLite", isDirectory: true)

  func applicationDidFinishLaunching(_ note: Notification) {
    buildMenu()
    let config = WKWebViewConfiguration()
    config.userContentController.add(self, name: "trybal")
    web = WKWebView(frame: .zero, configuration: config)
    web.uiDelegate = self
    web.navigationDelegate = self
    web.setValue(false, forKey: "drawsBackground")

    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1240, height: 860),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    window.title = "Trybal Lite"
    window.titlebarAppearsTransparent = true
    window.minSize = NSSize(width: 760, height: 560)
    window.contentView = web
    window.center()
    window.setFrameAutosaveName("TrybalLiteMain")
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)

    web.loadHTMLString(
      "<html><body style='margin:0;height:100vh;display:grid;place-items:center;font:15px -apple-system;color:#888;background:transparent'>Starting Trybal Lite…</body></html>",
      baseURL: nil)
    connect()
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

  func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
    window.makeKeyAndOrderFront(nil)
    return true
  }

  // MARK: the engine

  /// The page address of the running engine, if it answers.
  func liveURL(_ done: @escaping (URL?) -> Void) {
    let file = dataDir.appendingPathComponent("instance.json")
    guard let data = try? Data(contentsOf: file),
      let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let port = j["port"] as? Int, let key = j["key"] as? String,
      let url = URL(string: "http://127.0.0.1:\(port)/?k=\(key)")
    else { return done(nil) }
    var req = URLRequest(url: url)
    req.timeoutInterval = 1.5
    URLSession.shared.dataTask(with: req) { _, res, _ in
      let ok = (res as? HTTPURLResponse)?.statusCode == 200
      DispatchQueue.main.async { done(ok ? url : nil) }
    }.resume()
  }

  func startEngine() {
    let exe = Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("TrybalLite")
    let p = Process()
    p.executableURL = exe
    p.arguments = ["--background"]
    var env = ProcessInfo.processInfo.environment
    env["TRYBAL_LITE_NO_WINDOW"] = "1"
    p.environment = env
    p.standardInput = FileHandle.nullDevice
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { showError("Couldn't start Trybal Lite: \(error.localizedDescription)") }
  }

  /// Loads the page once the engine answers, starting the engine if it isn't running.
  func connect() {
    liveURL { url in
      if let url = url {
        self.waiting = 0
        self.web.load(URLRequest(url: url))
        return
      }
      if !self.startedEngine {
        self.startedEngine = true
        self.startEngine()
      }
      self.waiting += 1
      if self.waiting > 120 {  // a minute
        self.showError("Trybal Lite didn't start. Quit and open it again.")
        return
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.connect() }
    }
  }

  func showError(_ text: String) {
    web.loadHTMLString(
      "<html><body style='margin:0;height:100vh;display:grid;place-items:center;font:15px -apple-system;color:#888'>\(text)</body></html>",
      baseURL: nil)
  }

  // MARK: the page

  // Links to anything but the app itself open in the person's browser.
  func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    if let url = action.request.url, let scheme = url.scheme, scheme.hasPrefix("http"), url.host != "127.0.0.1" {
      NSWorkspace.shared.open(url)
      return decisionHandler(.cancel)
    }
    decisionHandler(.allow)
  }

  // target=_blank and window.open
  func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
    if let url = action.request.url { NSWorkspace.shared.open(url) }
    return nil
  }

  // The engine stopped or restarted (an update): find it again.
  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.connect() }
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { connect() }

  // <input type=file>
  func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = parameters.allowsMultipleSelection
    panel.canChooseDirectories = false
    panel.beginSheetModal(for: window) { r in completionHandler(r == .OK ? panel.urls : nil) }
  }

  func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
    let a = NSAlert()
    a.messageText = message
    a.beginSheetModal(for: window) { _ in completionHandler() }
  }

  func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
    let a = NSAlert()
    a.messageText = message
    a.addButton(withTitle: "OK")
    a.addButton(withTitle: "Cancel")
    a.beginSheetModal(for: window) { r in completionHandler(r == .alertFirstButtonReturn) }
  }

  // The page asks: "quit" (Settings > Quit stopped the engine, so close too).
  func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
    if (message.body as? String) == "quit" { NSApp.terminate(nil) }
  }

  // MARK: menus (the Edit menu is what makes copy and paste work)

  func buildMenu() {
    let main = NSMenu()
    let appItem = NSMenuItem()
    main.addItem(appItem)
    let app = NSMenu()
    app.addItem(withTitle: "About Trybal Lite", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
    app.addItem(.separator())
    app.addItem(withTitle: "Hide Trybal Lite", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    app.addItem(.separator())
    app.addItem(withTitle: "Close Window (keeps applying)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = app

    let editItem = NSMenuItem()
    main.addItem(editItem)
    let edit = NSMenu(title: "Edit")
    edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
    edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
    edit.addItem(.separator())
    edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    editItem.submenu = edit

    let winItem = NSMenuItem()
    main.addItem(winItem)
    let win = NSMenu(title: "Window")
    win.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
    win.addItem(withTitle: "Reload", action: #selector(reload), keyEquivalent: "r")
    winItem.submenu = win
    NSApp.mainMenu = main
    NSApp.windowsMenu = win
  }

  @objc func reload() { connect() }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
