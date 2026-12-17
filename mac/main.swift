// Chats — a lightweight Mac app for Facebook Messenger (messenger.com in the system WebKit).
// Stays logged in, native notifications, Dock unread badge, uploads/downloads, calls.
// Created by aning with the help of Claude.
import Cocoa
import WebKit
import UserNotifications

let HOME = URL(string: "https://www.facebook.com/messages/")!   // Messenger web now lives here; FB login shows if signed out
let INTERNAL = ["messenger.com", "facebook.com", "fbcdn.net", "fbsbx.com", "facebook.net", "fb.com", "fb.me"]
// Safari UA so the site serves its full desktop version
let UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.6.1 Safari/605.1.15"

// Chats-only: inside the app only chats + login/security screens; the rest of Facebook opens in the browser.
let CHAT_HOME = URL(string: "https://www.facebook.com/messages/")!
let CHAT_PATHS = ["/messages", "/t/", "/login", "/checkpoint", "/two_step_verification", "/two_factor", "/recover", "/auth_platform",
                  "/dialog", "/privacy/consent", "/confirmemail", "/cookie", "/ajax", "/api", "/x/", "/security", "/device-based", "/logout"]
func isCallPage(_ url: URL) -> Bool {
  return url.path.range(of: "^/(groupcall|videocall|call|calls|rtc)(/|$)", options: [.regularExpression, .caseInsensitive]) != nil
}
func isChatPage(_ url: URL) -> Bool {
  let h = url.host?.lowercased() ?? ""
  if h == "messenger.com" || h.hasSuffix(".messenger.com") { return true }
  if !(h == "facebook.com" || h.hasSuffix(".facebook.com")) { return true }        // cdn/other internal hosts: not pages
  let p = url.path.isEmpty ? "/" : url.path
  return CHAT_PATHS.contains { p.hasPrefix($0) }
}
func isHomeFeed(_ url: URL) -> Bool {
  let h = url.host?.lowercased() ?? ""
  return (h == "facebook.com" || h.hasSuffix(".facebook.com")) && ["", "/", "/home.php", "/home"].contains(url.path)
}

func isInternal(_ url: URL?) -> Bool {
  guard let h = url?.host?.lowercased() else { return true }
  return INTERNAL.contains { h == $0 || h.hasSuffix("." + $0) }
}

// Page-side bridge: web notifications -> native banners.
let bridgeJS = """
(function () {
  const post = (title, o) => { try { window.webkit.messageHandlers.notify.postMessage({ title: String(title || ''), body: String((o && o.body) || '') }); } catch (e) {} };
  function N(title, o) { post(title, o); this.title = title; this.onclick = null; this.onclose = null; }
  N.prototype.close = function () {}; N.prototype.addEventListener = function () {};
  N.permission = 'granted';
  N.requestPermission = function (cb) { if (cb) cb('granted'); return Promise.resolve('granted'); };
  window.Notification = N;
  if (window.ServiceWorkerRegistration) ServiceWorkerRegistration.prototype.showNotification = function (t, o) { post(t, o); return Promise.resolve(); };
})();
"""


// Dark mode only: keep Messenger in its dark theme, and invert the login page (it has no dark version).
let darkJS = """
(function () {
  const st = document.createElement('style');
  st.textContent = 'html.chats-invert{filter:invert(.9) hue-rotate(180deg);background:#fff}' +
    'html.chats-invert img,html.chats-invert video,html.chats-invert svg image{filter:invert(1) hue-rotate(180deg)}';
  (document.head || document.documentElement).appendChild(st);
  const fix = () => {
    const h = document.documentElement;
    if (h.classList.contains('__fb-light-mode')) { h.classList.remove('__fb-light-mode'); h.classList.add('__fb-dark-mode'); }
    const loginPage = !h.classList.contains('__fb-dark-mode') && !!document.querySelector('input[name="email"],input[name="pass"]');
    h.classList.toggle('chats-invert', loginPage);
  };
  fix();
  new MutationObserver(fix).observe(document.documentElement, { attributes: true, attributeFilter: ['class'] });
  setInterval(fix, 1000);
})();
"""

// Send detection (Enter in the composer, or the Send button) + a short green glow along the bottom.
let sendJS = """
(function () {
  const st = document.createElement('style');
  st.textContent = '@keyframes chatsGlow{0%{opacity:0;transform:scaleX(.2)}25%{opacity:1;transform:scaleX(1)}100%{opacity:0;transform:scaleX(1)}}' +
    '#chats-glow{position:fixed;left:0;right:0;bottom:0;height:90px;pointer-events:none;z-index:2147483647;opacity:0;' +
    'background:radial-gradient(ellipse at 50% 100%,rgba(0,255,102,.45),rgba(0,255,102,0) 70%)}' +
    '#chats-glow.go{animation:chatsGlow .55s ease-out}';
  (document.head || document.documentElement).appendChild(st);
  let last = 0;
  const sent = () => {
    const now = Date.now(); if (now - last < 300) return; last = now;
    try { window.webkit.messageHandlers.sent.postMessage(1); } catch (e) {}
    let g = document.getElementById('chats-glow');
    if (!g) { g = document.createElement('div'); g.id = 'chats-glow'; document.body.appendChild(g); }
    g.classList.remove('go'); void g.offsetWidth; g.classList.add('go');
  };
  document.addEventListener('keydown', e => {
    if (e.key !== 'Enter' || e.shiftKey || e.isComposing) return;
    const t = e.target;
    if (t && t.isContentEditable && (t.innerText || '').trim()) sent();
  }, true);
  document.addEventListener('click', e => {
    const b = e.target && e.target.closest && e.target.closest('[aria-label]');
    if (b && /^(send|press enter to send)/i.test(b.getAttribute('aria-label') || '')) sent();
  }, true);
})();
"""

// Privacy blur: the app toggles html.chats-blur when the window loses / gets focus
let blurJS = """
(function () {
  const st = document.createElement('style');
  st.textContent = 'html body{transition:filter .12s ease}html.chats-blur body{filter:blur(18px) brightness(.6) !important}';
  (document.head || document.documentElement).appendChild(st);
})();
"""

let chatOnlyJS = """
(function () {
  if (!/(^|\\.)facebook\\.com$/.test(location.hostname)) return;
  if (window.opener || /^\\/(groupcall|videocall|call|calls|rtc)(\\/|$)/i.test(location.pathname)) return;   // call window: leave it alone
  const st = document.createElement('style');
  // FB theme classes (.__fb-dark-mode) set --header-height again: zero it everywhere, no page-level scrollbar
  st.textContent = '*{--header-height:0px !important}html:root{overflow:hidden !important;scrollbar-width:none !important}' +
    'div[role="banner"]{display:none !important}' +
    'div[role="main"],div[role="navigation"]{top:0 !important}';
  (document.head || document.documentElement).appendChild(st);
  const OK = /^\\/(messages|t\\/|login|checkpoint|two_step_verification|two_factor|recover|auth_platform|dialog|privacy\\/consent|confirmemail|cookie|security|device-based|logout)/;
  const out = u => { try { window.webkit.messageHandlers.open.postMessage(String(u)); } catch (e) {} };
  // links to the rest of Facebook -> default browser
  document.addEventListener('click', e => {
    const a = e.target && e.target.closest && e.target.closest('a[href]');
    if (!a) return;
    let u; try { u = new URL(a.href, location.href); } catch (_) { return; }
    if (/(^|\\.)facebook\\.com$/.test(u.hostname) && !OK.test(u.pathname)) { e.preventDefault(); e.stopImmediatePropagation(); out(u.href); }
  }, true);
  // in-page navigation (pushState) away from chats -> open it outside, stay on chats
  const guard = () => {
    if (OK.test(location.pathname)) return;
    const away = location.href;
    if (location.pathname === '/' || location.pathname === '/home.php') { location.replace('/messages/'); return; }
    out(away); history.back();
    setTimeout(() => { if (!OK.test(location.pathname)) location.replace('/messages/'); }, 400);
  };
  for (const k of ['pushState', 'replaceState']) {
    const f = history[k];
    history[k] = function () { const r = f.apply(this, arguments); setTimeout(guard, 0); return r; };
  }
  window.addEventListener('popstate', () => setTimeout(guard, 0));
  guard();
})();
"""

final class Delegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler,
                      WKDownloadDelegate, NSWindowDelegate, UNUserNotificationCenterDelegate {
  var window: NSWindow!
  var web: WKWebView!
  var titleObs: NSKeyValueObservation?
  var calls: [CallWindow] = []
  var lastUnread = 0, lastReceive = Date.distantPast
  let sndReceive = Bundle.main.url(forResource: "receive", withExtension: "wav").flatMap { NSSound(contentsOf: $0, byReference: true) }
  let sndSend = Bundle.main.url(forResource: "send", withExtension: "wav").flatMap { NSSound(contentsOf: $0, byReference: true) }
  var soundsOn: Bool {
    get { UserDefaults.standard.object(forKey: "sounds") as? Bool ?? true }
    set { UserDefaults.standard.set(newValue, forKey: "sounds") }
  }
  func play(_ s: NSSound?) { guard soundsOn, let s = s else { return }; s.stop(); s.play() }
  // Incoming: chime (debounced so a notification + the unread bump don't double up), bounce the Dock if in background
  func received() {
    if Date().timeIntervalSince(lastReceive) < 1.5 { return }
    lastReceive = Date()
    play(sndReceive)
    if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
  }

  func applicationDidFinishLaunching(_ n: Notification) {
    buildMenu()
    let cfg = WKWebViewConfiguration()
    cfg.websiteDataStore = .default()                       // persistent cookies = stays logged in
    cfg.userContentController.addUserScript(WKUserScript(source: bridgeJS, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    cfg.userContentController.addUserScript(WKUserScript(source: darkJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
    cfg.userContentController.addUserScript(WKUserScript(source: sendJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
    cfg.userContentController.addUserScript(WKUserScript(source: blurJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
    cfg.userContentController.add(self, name: "notify")
    cfg.userContentController.add(self, name: "sent")
    cfg.userContentController.add(self, name: "open")
    cfg.userContentController.addUserScript(WKUserScript(source: chatOnlyJS, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    cfg.preferences.javaScriptCanOpenWindowsAutomatically = true
    cfg.mediaTypesRequiringUserActionForPlayback = []

    web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1100, height: 760), configuration: cfg)
    web.customUserAgent = UA
    web.navigationDelegate = self; web.uiDelegate = self
    web.allowsBackForwardNavigationGestures = true
    web.allowsMagnification = true

    window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 760),
                      styleMask: [.titled, .closable, .miniaturizable, .resizable],
                      backing: .buffered, defer: false)
    window.title = "Chats"
    window.minSize = NSSize(width: 420, height: 500)
    window.backgroundColor = .black; web.setValue(false, forKey: "drawsBackground")   // no white flash while loading
    window.contentView = HyperFrame(web); window.delegate = self
    if !window.setFrameUsingName("ChatsMain"), let scr = NSScreen.main {   // first run: perfect size on the main screen
      window.setFrame(perfectFrame(scr.visibleFrame), display: false)
    }
    keepOnScreen()
    window.setFrameAutosaveName("ChatsMain")
    NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.keepOnScreen() }
    let startHidden = CommandLine.arguments.contains("--hidden")   // started at login: stay in the background
    if !startHidden { window.makeKeyAndOrderFront(nil) }
    if UserDefaults.standard.object(forKey: "openAtLogin") == nil { setOpenAtLogin(true) }   // on by default, so messages are never missed

    titleObs = web.observe(\.title, options: [.new]) { [weak self] w, _ in self?.updateBadge(w.title ?? "") }
    UNUserNotificationCenter.current().delegate = self
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    web.load(URLRequest(url: HOME))
    if !startHidden { NSApp.activate(ignoringOtherApps: true) }
  }

  // "Perfect size": 70% of the screen wide, 90% tall, centred, never bigger than the screen
  func perfectFrame(_ v: NSRect) -> NSRect {
    let w = min(v.width, max(900, v.width * 0.7)), h = min(v.height, max(600, v.height * 0.9))
    return NSRect(x: v.midX - w / 2, y: v.midY - h / 2, width: w, height: h)
  }
  @objc func perfectSize() {
    guard let v = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
    window.makeKeyAndOrderFront(nil); window.setFrame(perfectFrame(v), display: true, animate: true)
  }
  func keepOnScreen() {
    guard let v = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
    var f = window.frame
    if v.contains(f) { return }
    if f.width > v.width || f.height > v.height { window.setFrame(perfectFrame(v), display: true); return }
    f.origin.x = max(v.minX, min(f.origin.x, v.maxX - f.width)); f.origin.y = max(v.minY, min(f.origin.y, v.maxY - f.height))
    window.setFrame(f, display: true)
  }

  // Privacy blur: chats are blurred whenever the main window isn't the focused one
  var blurOn: Bool {
    get { UserDefaults.standard.object(forKey: "blur") as? Bool ?? true }
    set { UserDefaults.standard.set(newValue, forKey: "blur") }
  }
  func applyBlur() {
    let on = blurOn && !(window.isKeyWindow && NSApp.isActive)
    web.evaluateJavaScript("document.documentElement.classList.toggle('chats-blur', \(on))", completionHandler: nil)
  }
  func windowDidBecomeKey(_ n: Notification) { applyBlur() }
  func windowDidResignKey(_ n: Notification) { applyBlur() }
  func webView(_ w: WKWebView, didFinish n: WKNavigation!) { if w === web { applyBlur() } }
  @objc func toggleBlur(_ i: NSMenuItem) { blurOn.toggle(); i.state = blurOn ? .on : .off; applyBlur() }
  func blurItem() -> NSMenuItem {
    let i = NSMenuItem(title: "Blur When Not Focused", action: #selector(toggleBlur(_:)), keyEquivalent: "b")
    i.keyEquivalentModifierMask = [.command, .shift]; i.state = blurOn ? .on : .off; return i
  }

  // ⌘Q only hides (keeps notifications coming); ⌥⌘Q really quits.
  @objc func softQuit() { window.orderOut(nil); NSApp.hide(nil) }

  // Open at Login = a per-user LaunchAgent that starts the app hidden.
  var agentURL: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/com.aning.chats.plist") }
  func setOpenAtLogin(_ on: Bool) {
    UserDefaults.standard.set(on, forKey: "openAtLogin")
    if on {
      let plist: [String: Any] = ["Label": "com.aning.chats", "RunAtLoad": true, "LimitLoadToSessionType": "Aqua",
                                  "ProgramArguments": ["/usr/bin/open", "-g", "-j", "-a", Bundle.main.bundlePath, "--args", "--hidden"]]
      try? FileManager.default.createDirectory(at: agentURL.deletingLastPathComponent(), withIntermediateDirectories: true)
      (plist as NSDictionary).write(to: agentURL, atomically: true)
    } else {
      try? FileManager.default.removeItem(at: agentURL)
    }
  }
  @objc func toggleOpenAtLogin(_ i: NSMenuItem) {
    let on = !(UserDefaults.standard.object(forKey: "openAtLogin") as? Bool ?? false)
    setOpenAtLogin(on); i.state = on ? .on : .off
  }

  // Closing the window only hides it, so notifications keep coming. Dock click brings it back.
  func windowShouldClose(_ s: NSWindow) -> Bool { window.orderOut(nil); return false }
  func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows f: Bool) -> Bool { window.makeKeyAndOrderFront(nil); return true }

  // Unread count from the page title, e.g. "(3) Messenger"
  func updateBadge(_ t: String) {
    var label = ""
    if t.hasPrefix("("), let end = t.firstIndex(of: ")") { label = String(t[t.index(after: t.startIndex)..<end]) }
    NSApp.dockTile.badgeLabel = label.isEmpty ? nil : label
    let n = Int(label.filter(\.isNumber)) ?? 0
    if n > lastUnread { received() }
    lastUnread = n
  }

  // Notifications from the page
  func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) {
    if m.name == "sent" { play(sndSend); return }
    if m.name == "open", let s = m.body as? String, let u = URL(string: s), u.scheme?.hasPrefix("http") == true { NSWorkspace.shared.open(u); return }
    guard m.name == "notify", let d = m.body as? [String: Any] else { return }
    if NSApp.isActive && window.isVisible { received(); return }   // you're looking at it: chime only
    let chimeAlreadyPlayed = Date().timeIntervalSince(lastReceive) < 1.5    // unread bump got there first
    lastReceive = Date()
    if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
    let c = UNMutableNotificationContent()
    c.title = d["title"] as? String ?? "New message"; c.body = d["body"] as? String ?? ""
    c.sound = soundsOn && !chimeAlreadyPlayed ? UNNotificationSound(named: UNNotificationSoundName("receive.wav")) : nil
    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
  }
  func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification,
                              withCompletionHandler h: @escaping (UNNotificationPresentationOptions) -> Void) { h([.banner, .sound]) }
  func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse, withCompletionHandler h: @escaping () -> Void) {
    window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); h()
  }

  // Links: Facebook/Messenger stay inside, everything else opens in the default browser
  func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler h: @escaping (WKNavigationActionPolicy) -> Void) {
    if a.shouldPerformDownload { h(.download); return }
    guard let u = a.request.url, u.scheme?.hasPrefix("http") == true else { h(.allow); return }
    if w !== web {                                   // a call window
      if a.navigationType == .linkActivated && !isInternal(u) { NSWorkspace.shared.open(u); h(.cancel); return }
      h(.allow); return
    }
    if a.navigationType == .linkActivated, !isInternal(u) { NSWorkspace.shared.open(u); h(.cancel); return }
    if a.targetFrame?.isMainFrame ?? true {
      if isHomeFeed(u) { h(.cancel); w.load(URLRequest(url: CHAT_HOME)); return }     // after login FB lands on the feed
      if !isChatPage(u) { NSWorkspace.shared.open(u); h(.cancel); return }
    }
    h(.allow)
  }
  func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures f: WKWindowFeatures) -> WKWebView? {
    if let u = a.request.url, isInternal(u), isCallPage(u) {      // voice / video call -> its own Chats window
      let call = CallWindow(config: c, near: window, delegate: self); calls.append(call)
      call.onClose = { [weak self, weak call] in self?.calls.removeAll { $0 === call } }
      return call.web
    }
    if let u = a.request.url { if isInternal(u) && isChatPage(u) { w.load(URLRequest(url: u)) } else { NSWorkspace.shared.open(u) } }
    return nil
  }
  func webViewDidClose(_ w: WKWebView) { calls.first { $0.web === w }?.win.close() }

  // Downloads -> ~/Downloads
  func webView(_ w: WKWebView, decidePolicyFor r: WKNavigationResponse, decisionHandler h: @escaping (WKNavigationResponsePolicy) -> Void) {
    h(r.canShowMIMEType ? .allow : .download)
  }
  func webView(_ w: WKWebView, navigationAction a: WKNavigationAction, didBecome d: WKDownload) { d.delegate = self }
  func webView(_ w: WKWebView, navigationResponse r: WKNavigationResponse, didBecome d: WKDownload) { d.delegate = self }
  func download(_ d: WKDownload, decideDestinationUsing r: URLResponse, suggestedFilename name: String, completionHandler h: @escaping (URL?) -> Void) {
    let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    var dest = dir.appendingPathComponent(name), i = 1
    while FileManager.default.fileExists(atPath: dest.path) {
      let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
      dest = dir.appendingPathComponent("\(base) (\(i))" + (ext.isEmpty ? "" : ".\(ext)")); i += 1
    }
    h(dest)
  }
  func downloadDidFinish(_ d: WKDownload) { NSSound(named: "Glass")?.play() }

  // Photo / file upload
  func webView(_ w: WKWebView, runOpenPanelWith p: WKOpenPanelParameters, initiatedByFrame f: WKFrameInfo, completionHandler h: @escaping ([URL]?) -> Void) {
    let panel = NSOpenPanel(); panel.allowsMultipleSelection = p.allowsMultipleSelection; panel.canChooseDirectories = false
    panel.beginSheetModal(for: window) { h($0 == .OK ? panel.urls : nil) }
  }

  // Camera / mic for calls (Messenger only)
  func webView(_ w: WKWebView, requestMediaCapturePermissionFor o: WKSecurityOrigin, initiatedByFrame f: WKFrameInfo,
               type: WKMediaCaptureType, decisionHandler h: @escaping (WKPermissionDecision) -> Void) {
    h(INTERNAL.contains { o.host == $0 || o.host.hasSuffix("." + $0) } ? .grant : .deny)
  }

  // JS alert/confirm
  func webView(_ w: WKWebView, runJavaScriptAlertPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo, completionHandler h: @escaping () -> Void) {
    let a = NSAlert(); a.messageText = m; a.runModal(); h()
  }
  func webView(_ w: WKWebView, runJavaScriptConfirmPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo, completionHandler h: @escaping (Bool) -> Void) {
    let a = NSAlert(); a.messageText = m; a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel"); h(a.runModal() == .alertFirstButtonReturn)
  }

  @objc func toggleSounds(_ i: NSMenuItem) { soundsOn.toggle(); i.state = soundsOn ? .on : .off; if soundsOn { play(sndSend) } }
  @objc func reload() { web.reload() }
  @objc func goHome() { web.load(URLRequest(url: CHAT_HOME)) }
  @objc func zoomIn() { web.pageZoom = min(2, web.pageZoom + 0.1) }
  @objc func zoomOut() { web.pageZoom = max(0.6, web.pageZoom - 0.1) }
  @objc func zoomReset() { web.pageZoom = 1 }
  @objc func showMain() { window.makeKeyAndOrderFront(nil) }

  @objc func showAbout() {
    let body = NSMutableParagraphStyle(); body.alignment = .center; body.paragraphSpacing = 6
    let txt = NSMutableAttributedString()
    func add(_ s: String, _ size: CGFloat, _ c: NSColor, bold: Bool = false) {
      txt.append(NSAttributedString(string: s, attributes: [.font: bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size),
                                                             .foregroundColor: c, .paragraphStyle: body]))
    }
    let green = NSColor(srgbRed: 0, green: 1, blue: 0.4, alpha: 1)
    add("A lightweight, dark-only Mac app for your Facebook Messenger chats.\n", 12, .labelColor)
    add("Native WebKit · no bundled browser · ~150–400 MB\n\n", 11, .secondaryLabelColor)
    add("Stays logged in · message banners · Dock unread badge\nPhotos, files and calls · links open in your browser\n\n", 11, .secondaryLabelColor)
    add("⌘Q or closing the window keeps notifications · ⌥⌘Q quits\n⌘R reload · ⌘+ / ⌘− zoom · ⌘0 actual size · ⌥⌘0 perfect size · ⇧⌘B blur when not focused\n\n", 11, .tertiaryLabelColor)
    add("Created by aning with the help of Claude", 11, green, bold: true)
    add("\nNot affiliated with Meta. Messenger is a trademark of Meta Platforms, Inc.", 9, .tertiaryLabelColor)
    NSApp.orderFrontStandardAboutPanel(options: [.credits: txt, .applicationName: "Chats", .applicationVersion: "1.0.0", .version: ""])
    NSApp.activate(ignoringOtherApps: true)
  }

  func loginItem() -> NSMenuItem {
    let i = NSMenuItem(title: "Open at Login", action: #selector(toggleOpenAtLogin(_:)), keyEquivalent: "")
    i.state = (UserDefaults.standard.object(forKey: "openAtLogin") as? Bool ?? true) ? .on : .off; return i
  }

  func soundsItem() -> NSMenuItem {
    let i = NSMenuItem(title: "Sounds", action: #selector(toggleSounds(_:)), keyEquivalent: "s")
    i.keyEquivalentModifierMask = [.command, .shift]; i.state = soundsOn ? .on : .off; return i
  }

  func buildMenu() {
    let main = NSMenu()
    func sub(_ title: String, _ items: [NSMenuItem]) { let m = NSMenuItem(); m.submenu = NSMenu(title: title); items.forEach { m.submenu!.addItem($0) }; main.addItem(m) }
    func item(_ t: String, _ s: Selector?, _ k: String, _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
      let i = NSMenuItem(title: t, action: s, keyEquivalent: k); i.keyEquivalentModifierMask = mods; return i
    }
    sub("Chats", [item("About Chats", #selector(showAbout), ""), .separator(), item("Hide Chats", #selector(NSApplication.hide(_:)), "h"),
                  item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
                  .separator(), loginItem(), .separator(),
                  item("Close Chats (keeps notifications)", #selector(softQuit), "q"),
                  item("Quit Chats Completely", #selector(NSApplication.terminate(_:)), "q", [.command, .option])])
    sub("Edit", [item("Undo", Selector(("undo:")), "z"), item("Redo", Selector(("redo:")), "z", [.command, .shift]), .separator(),
                 item("Cut", #selector(NSText.cut(_:)), "x"), item("Copy", #selector(NSText.copy(_:)), "c"),
                 item("Paste", #selector(NSText.paste(_:)), "v"), item("Select All", #selector(NSText.selectAll(_:)), "a")])
    sub("View", [item("Reload", #selector(reload), "r"), item("Home", #selector(goHome), "0", [.command, .shift]), .separator(),
                 item("Zoom In", #selector(zoomIn), "+"), item("Zoom Out", #selector(zoomOut), "-"), item("Actual Size", #selector(zoomReset), "0"), .separator(), soundsItem(), blurItem()])
    sub("Window", [item("Chats", #selector(showMain), "1"), item("Perfect Size", #selector(perfectSize), "0", [.command, .option]),
                   item("Minimize", #selector(NSWindow.miniaturize(_:)), "m"),
                   item("Close", #selector(NSWindow.performClose(_:)), "w")])
    NSApp.mainMenu = main
  }
}

// Hyper border: the same blue -> red gradient as the terminal (#2F6BFF -> #FF2E4D), 2 pt around the chats
final class HyperFrame: NSView {
  init(_ content: NSView) {
    super.init(frame: content.frame)
    wantsLayer = true
    let g = CAGradientLayer()
    g.colors = [NSColor(srgbRed: 0x2F/255.0, green: 0x6B/255.0, blue: 1, alpha: 1).cgColor,
                NSColor(srgbRed: 1, green: 0x2E/255.0, blue: 0x4D/255.0, alpha: 1).cgColor]
    g.startPoint = CGPoint(x: 0, y: 1); g.endPoint = CGPoint(x: 1, y: 0)      // top-left -> bottom-right
    layer = g
    content.frame = bounds.insetBy(dx: 2, dy: 2); content.autoresizingMask = [.width, .height]
    addSubview(content)
  }
  required init?(coder: NSCoder) { fatalError() }
}

// A call window: same login (shared WebKit config), camera + mic, closes = hang up
final class CallWindow: NSObject, NSWindowDelegate {
  let win: NSWindow, web: WKWebView
  var onClose: (() -> Void)?
  init(config: WKWebViewConfiguration, near main: NSWindow, delegate d: Delegate) {
    let v = (main.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
    let w = min(v.width, max(640, v.width * 0.55)), h = min(v.height, max(480, v.height * 0.75))
    let rect = NSRect(x: v.midX - w / 2, y: v.midY - h / 2, width: w, height: h)
    web = WKWebView(frame: NSRect(origin: .zero, size: rect.size), configuration: config)
    web.customUserAgent = UA; web.navigationDelegate = d; web.uiDelegate = d
    web.setValue(false, forKey: "drawsBackground")
    win = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    win.title = "Chats call"; win.backgroundColor = .black; win.minSize = NSSize(width: 360, height: 300)
    win.isReleasedWhenClosed = false
    super.init()
    win.contentView = HyperFrame(web); win.delegate = self
    win.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
  }
  func windowWillClose(_ n: Notification) {
    web.stopLoading(); web.loadHTMLString("", baseURL: nil)      // hang up: drop camera / mic
    onClose?()
  }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
app.appearance = NSAppearance(named: .darkAqua)   // dark mode only: dark title bar + page sees prefers-color-scheme: dark
let delegate = Delegate()
app.delegate = delegate
app.run()
