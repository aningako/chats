// Chats — a lightweight Mac app for Facebook Messenger (messenger.com in the system WebKit).
// Stays logged in, native notifications, Dock unread badge, uploads/downloads, calls.
// Created by aning with the help of Claude.
import Cocoa
import WebKit
import UserNotifications
import Carbon

let VERSION = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.0"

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
  st.textContent = 'html.chats-blur body{filter:blur(18px) brightness(.6) !important}';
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
  let sndHide = Bundle.main.url(forResource: "crt-off", withExtension: "wav").flatMap { NSSound(contentsOf: $0, byReference: true) }   // hotkey hide: encrypt + TV power-down
  let sndShow = Bundle.main.url(forResource: "crt-on", withExtension: "wav").flatMap { NSSound(contentsOf: $0, byReference: true) }    // hotkey show: TV power-up + decrypt
  let sndPanicOn = Bundle.main.url(forResource: "panic-on", withExtension: "wav").flatMap { NSSound(contentsOf: $0, byReference: true) }     // alarm + Matrix rain
  let sndPanicOff = Bundle.main.url(forResource: "panic-off", withExtension: "wav").flatMap { NSSound(contentsOf: $0, byReference: true) }   // all clear
  var soundsOn: Bool {
    get { UserDefaults.standard.object(forKey: "sounds") as? Bool ?? true }
    set { UserDefaults.standard.set(newValue, forKey: "sounds") }
  }
  // Volume of every Chats sound; 100% = the sounds as they are
  static let volumeKeys = ["100", "75", "50", "25"]
  static let volumeNames = ["100%", "75%", "50%", "25%"]
  var volume: String {
    get { let v = UserDefaults.standard.string(forKey: "volume") ?? "100"; return Delegate.volumeKeys.contains(v) ? v : "100" }
    set { UserDefaults.standard.set(newValue, forKey: "volume") }
  }
  @objc func setVolume(_ i: NSMenuItem) { volume = Delegate.volumeKeys[i.tag]; i.menu?.items.forEach { $0.state = $0 === i ? .on : .off }; play(sndReceive) }   // plays a sample
  func play(_ s: NSSound?) {
    guard soundsOn else { return }
    let name = s === sndSend ? "send" : s === sndHide ? "hide" : s === sndShow ? "show" : s === sndPanicOn ? "panic-on" : s === sndPanicOff ? "panic-off" : "receive"
    if name == "hide" || name == "show" { sndHide?.stop(); sndShow?.stop() }   // pressed again mid-animation: only the newest plays
    if name.hasPrefix("panic") { sndPanicOn?.stop(); sndPanicOff?.stop(); customPlaying["panic-on"]?.stop(); customPlaying["panic-off"]?.stop() }
    let vol = (Float(volume) ?? 100) / 100
    if let c = customSound(name) { c.volume = vol; customPlaying[name]?.stop(); customPlaying[name] = c; c.play(); return }   // yours wins
    guard let s = s else { return }; s.stop(); s.volume = vol; s.play()
  }

  // ---------- custom sounds: your own receive / send in ~/Library/Application Support/Chats/sounds ----------
  var customPlaying: [String: NSSound] = [:]              // keep a playing custom sound alive
  var soundsDir: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Chats/sounds") }
  func customSound(_ name: String) -> NSSound? {
    for ext in ["wav", "mp3", "m4a", "aiff", "caf"] {
      let u = soundsDir.appendingPathComponent("\(name).\(ext)")
      if FileManager.default.fileExists(atPath: u.path), let s = NSSound(contentsOf: u, byReference: false) { return s }
    }
    return nil
  }
  @objc func openSoundsFolder() {
    try? FileManager.default.createDirectory(at: soundsDir, withIntermediateDirectories: true)
    let readme = soundsDir.appendingPathComponent("README.txt")
    if !FileManager.default.fileExists(atPath: readme.path) {
      try? """
      Your own Chats sounds

      Put files here named:
        receive.wav (or .mp3 / .m4a / .aiff / .caf)  - new message
        send.wav    (or .mp3 / .m4a / .aiff / .caf)  - when you send a message
        hide.wav    (or .mp3 / .m4a / .aiff / .caf)  - show/hide shortcut, hiding (TV power-off)
        show.wav    (or .mp3 / .m4a / .aiff / .caf)  - show/hide shortcut, showing (TV power-on)
        panic-on.wav  (or .mp3 / .m4a / .aiff / .caf)  - panic mode on (alarm + Matrix rain)
        panic-off.wav (or .mp3 / .m4a / .aiff / .caf)  - panic mode off (all clear)

      They're used right away, no restart. Delete a file to get the built-in sound back.
      Keep them short (a second or two).

      """.write(to: readme, atomically: true, encoding: .utf8)
    }
    NSWorkspace.shared.open(soundsDir)
  }
  // Incoming: chime (debounced so a notification + the unread bump don't double up), bounce the Dock if in background
  func received() {
    if muted { return }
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
    if let u = Bundle.main.url(forResource: "panic", withExtension: "js"), let js = try? String(contentsOf: u) {
      cfg.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
    }
    if let u = Bundle.main.url(forResource: "crt", withExtension: "js"), let js = try? String(contentsOf: u) {     // hotkey power-off / on
      cfg.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
    }
    if let u = Bundle.main.url(forResource: "theme", withExtension: "js"), let js = try? String(contentsOf: u) {   // fonts, colours, gradient
      cfg.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }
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
    if !window.setFrameUsingName("ChatsMain"), let scr = NSScreen.main {   // first run: default size on the main screen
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
    setupHotkeys()
    Timer.scheduledTimer(withTimeInterval: 30, repeats: false) { [weak self] _ in      // update check: 30 s after start, then daily
      self?.checkUpdates(manual: false)
      Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { _ in self?.checkUpdates(manual: false) }
    }
    if !startHidden { NSApp.activate(ignoringOtherApps: true) }
  }

  // default window size: 70% of the screen wide, 90% tall, centred, never bigger than the screen
  func perfectFrame(_ v: NSRect) -> NSRect {
    let w = min(v.width, max(900, v.width * 0.7)), h = min(v.height, max(600, v.height * 0.9))
    return NSRect(x: v.midX - w / 2, y: v.midY - h / 2, width: w, height: h)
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
  func applyBlur() {
    let on = !(window.isKeyWindow && NSApp.isActive) // always on, in every style
    web.evaluateJavaScript("document.documentElement.classList.toggle('chats-blur', \(on))", completionHandler: nil)
  }
  func windowDidBecomeKey(_ n: Notification) {
    // hidden with the hotkey, back some other way (Dock, a banner, ⌘-Tab): the page is still powered off, turn it on
    if crtOff && !hiding { crtOff = false; play(sndShow); crt("on") }
    applyBlur()
  }
  // ⌘-Tab to Chats while its window is hidden: show it instead of an empty app
  func applicationDidBecomeActive(_ n: Notification) {
    if !window.isVisible && !window.isMiniaturized && !calls.contains(where: { $0.win.isVisible }) && shortcutsPanel?.isVisible != true { showMain() }
  }
  func windowDidResignKey(_ n: Notification) { applyBlur() }
  func webView(_ w: WKWebView, didFinish n: WKNavigation!) { if w === web { applyBlur(); applyPanic(); applyLook(); makeOpaque() } }

  // Messenger's page process can crash inside macOS 12's JavaScriptCore (GC). WebKit then leaves a half-alive page:
  // sending still works but the history never loads. Reload the chat it was on; back off if it keeps crashing.
  var crashTimes: [Date] = []
  func webViewWebContentProcessDidTerminate(_ w: WKWebView) {
    guard w === web else { w.reload(); return }
    let now = Date()
    crashTimes = crashTimes.filter { now.timeIntervalSince($0) < 300 } + [now]
    let host = w.url?.host ?? ""
    let url = (host.hasSuffix("facebook.com") || host.hasSuffix("messenger.com")) ? w.url! : CHAT_HOME
    NSLog("Chats: web content process died (%d in 5 min), reloading %@", crashTimes.count, url.absoluteString)
    DispatchQueue.main.asyncAfter(deadline: .now() + (crashTimes.count >= 3 ? 30 : 1)) { [weak self] in
      self?.web.load(URLRequest(url: url))
    }
  }
  // The page is dark once loaded: draw the web view opaque again. A transparent web view makes the window server
  // blend the whole page on every frame, which made scrolling and typing lag on older Intel Macs.
  func makeOpaque() {
    guard (web.value(forKey: "drawsBackground") as? Bool) == false else { return }
    web.underPageBackgroundColor = .black; web.setValue(true, forKey: "drawsBackground")
  }

  // ---------- look: style + text size (assets/theme.js) ----------
  static let styleKeys = ["hyper", "mono", "console", "messenger"]
  static let styleNames = ["Hyper (Blue–Red Gradient)", "Full Mono (Green)", "Console (Chat Terminal)", "Messenger Default"]
  static let sizeKeys = ["small", "normal", "large"]
  static let sizeNames = ["Small", "Normal", "Large"]
  var look: String {
    get { let v = UserDefaults.standard.string(forKey: "style") ?? "hyper"; return Delegate.styleKeys.contains(v) ? v : "hyper" }
    set { UserDefaults.standard.set(newValue, forKey: "style") }
  }
  var textSize: String {
    get { let v = UserDefaults.standard.string(forKey: "textSize") ?? "normal"; return Delegate.sizeKeys.contains(v) ? v : "normal" }
    set { UserDefaults.standard.set(newValue, forKey: "textSize") }
  }
  func applyLook() { web.evaluateJavaScript("window.__chatsTheme && window.__chatsTheme('\(look)','\(textSize)')", completionHandler: nil) }
  @objc func setStyle(_ i: NSMenuItem) { look = Delegate.styleKeys[i.tag]; i.menu?.items.forEach { $0.state = $0 === i ? .on : .off }; applyLook() }
  @objc func setTextSize(_ i: NSMenuItem) { textSize = Delegate.sizeKeys[i.tag]; i.menu?.items.forEach { $0.state = $0 === i ? .on : .off }; applyLook() }
  func choiceItem(_ title: String, _ names: [String], _ keys: [String], _ current: String, _ action: Selector) -> NSMenuItem {
    let i = NSMenuItem(title: title, action: nil, keyEquivalent: ""); let m = NSMenu(title: title)
    for (n, name) in names.enumerated() {
      let o = NSMenuItem(title: name, action: action, keyEquivalent: ""); o.tag = n; o.state = keys[n] == current ? .on : .off; m.addItem(o)
    }
    i.submenu = m; return i
  }

  // ---------- notification privacy, quiet hours, panic ----------
  var showPreviews: Bool {                                   // default: sender only, no message text
    get { UserDefaults.standard.bool(forKey: "showPreviews") }
    set { UserDefaults.standard.set(newValue, forKey: "showPreviews") }
  }
  static let quietKeys = ["off", "night", "work", "always"]
  static let quietNames = ["Off", "Night (10 PM – 7 AM)", "Work Hours (Mon–Fri 8 AM – 5 PM)", "Always (until turned off)"]
  var quiet: String {
    get { let v = UserDefaults.standard.string(forKey: "quiet") ?? "off"; return Delegate.quietKeys.contains(v) ? v : "off" }
    set { UserDefaults.standard.set(newValue, forKey: "quiet") }
  }
  func quietNow() -> Bool {
    let c = Calendar.current.dateComponents([.hour, .weekday], from: Date()), h = c.hour ?? 0, wd = c.weekday ?? 1
    switch quiet {
    case "always": return true
    case "night": return h >= 22 || h < 7
    case "work": return wd != 1 && wd != 7 && h >= 8 && h < 17
    default: return false
    }
  }
  var panic = false
  var muted: Bool { panic || quietNow() }
  var panicMenuItem: NSMenuItem?
  @objc func togglePanic() { panic.toggle(); panicMenuItem?.state = panic ? .on : .off; play(panic ? sndPanicOn : sndPanicOff); applyPanic() }
  func applyPanic() { web.evaluateJavaScript("window.__chatsPanic && window.__chatsPanic(\(panic))", completionHandler: nil) }
  @objc func togglePreviews(_ i: NSMenuItem) { showPreviews.toggle(); i.state = showPreviews ? .on : .off }
  @objc func setQuiet(_ i: NSMenuItem) {
    quiet = Delegate.quietKeys[i.tag]; i.menu?.items.forEach { $0.state = $0 === i ? .on : .off }
  }

  // ---------- global hotkeys: show / hide + panic (Carbon, no extra permission needed) ----------
  // None by default: you pick them in Chats > Shortcuts…  Stored as ["code": keyCode, "mods": Carbon mods, "label": "⌃⌥K"].
  var hotKeyRefs: [EventHotKeyRef?] = []
  static let hotkeyNames = [UInt32(1): "hotkey.show", UInt32(2): "hotkey.panic"]
  func hotkey(_ id: UInt32) -> (code: UInt32, mods: UInt32, label: String)? {
    guard let d = UserDefaults.standard.dictionary(forKey: Delegate.hotkeyNames[id]!),
          let c = d["code"] as? Int, let m = d["mods"] as? Int, let l = d["label"] as? String else { return nil }
    return (UInt32(c), UInt32(m), l)
  }
  func hotkeyHint(_ id: UInt32) -> String { hotkey(id).map { " (\($0.label))" } ?? "" }
  // A key that is taken right now is retried every second for 10 s before the alert: after an update or a quick
  // restart the old Chats may still be closing and holding it, and the key would otherwise stay dead until the next start.
  var hotkeyRetry: Timer?
  func registerHotkeys() {
    hotkeyRetry?.invalidate(); hotkeyRetry = nil
    hotKeyRefs.forEach { if let r = $0 { UnregisterEventHotKey(r) } }; hotKeyRefs = []
    panicMenuItem?.title = "Panic Mode" + hotkeyHint(2)
    var pending = tryHotkeys([1, 2]), tries = 0
    if pending.isEmpty { return }
    hotkeyRetry = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
      guard let self = self else { t.invalidate(); return }
      pending = self.tryHotkeys(pending); tries += 1
      if pending.isEmpty { t.invalidate(); return }
      if tries < 10 { return }
      t.invalidate()
      let a = NSAlert(); a.messageText = "Shortcut already in use"
      a.informativeText = pending.compactMap { self.hotkey($0)?.label }.joined(separator: ", ") + " is used by another app. Pick another one in Chats > Shortcuts…"
      a.runModal()
    }
  }
  /// Registers the given hotkeys, returns the ids that are taken.
  func tryHotkeys(_ ids: [UInt32]) -> [UInt32] {
    var taken: [UInt32] = []
    for id in ids {
      guard let k = hotkey(id) else { continue }
      var ref: EventHotKeyRef?
      let err = RegisterEventHotKey(k.code, k.mods, EventHotKeyID(signature: OSType(0x43485453), id: id), GetApplicationEventTarget(), 0, &ref)
      if err == noErr { hotKeyRefs.append(ref) } else { taken.append(id) }
    }
    return taken
  }
  func setupHotkeys() {
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetApplicationEventTarget(), { _, ev, _ in
      var hk = EventHotKeyID()
      GetEventParameter(ev, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                        MemoryLayout<EventHotKeyID>.size, nil, &hk)
      let id = hk.id
      DispatchQueue.main.async { (NSApp.delegate as? Delegate)?.hotKey(id) }
      return noErr
    }, 1, &spec, nil, nil)
    registerHotkeys()
  }

  // Shortcuts window: click a button, press the keys (needs ⌃, ⌥ or ⌘). ⌫ clears, Esc cancels.
  var shortcutsPanel: NSPanel?
  var recordButtons: [UInt32: NSButton] = [:]
  var recordMonitor: Any?
  var shortcutsHint: NSTextField?
  func buttonTitle(_ id: UInt32) -> String { hotkey(id)?.label ?? "Not set — click to set" }
  @objc func showShortcuts() {
    if let p = shortcutsPanel { p.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); return }
    let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 170), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    p.title = "Chats Shortcuts"; p.isReleasedWhenClosed = false
    let v = p.contentView!
    let intro = NSTextField(wrappingLabelWithString: "Global shortcuts work from any app. Click a button and press the keys you want (use ⌃, ⌥ or ⌘ with a key). ⌫ clears it, Esc cancels.")
    intro.frame = NSRect(x: 16, y: 112, width: 388, height: 44); intro.textColor = .secondaryLabelColor; intro.font = .systemFont(ofSize: 11); v.addSubview(intro)
    for (id, name, y) in [(UInt32(1), "Show / hide Chats", CGFloat(74)), (UInt32(2), "Panic mode", CGFloat(40))] {
      let l = NSTextField(labelWithString: name); l.frame = NSRect(x: 16, y: y + 4, width: 140, height: 20); v.addSubview(l)
      let b = NSButton(title: buttonTitle(id), target: self, action: #selector(recordShortcut(_:)))
      b.bezelStyle = .rounded; b.tag = Int(id); b.frame = NSRect(x: 160, y: y, width: 244, height: 28); v.addSubview(b)
      recordButtons[id] = b
    }
    let hint = NSTextField(labelWithString: ""); hint.frame = NSRect(x: 16, y: 10, width: 388, height: 18)
    hint.textColor = .systemRed; hint.font = .systemFont(ofSize: 11); v.addSubview(hint); shortcutsHint = hint
    for name in [NSWindow.willCloseNotification, NSWindow.didResignKeyNotification] {   // closed / left while waiting for keys: put the shortcuts back
      NotificationCenter.default.addObserver(forName: name, object: p, queue: .main) { [weak self] _ in
        if self?.recordMonitor != nil { self?.stopRecording() }
      }
    }
    shortcutsPanel = p; p.center(); p.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
  }
  @objc func recordShortcut(_ b: NSButton) {
    stopRecording()
    let id = UInt32(b.tag)
    hotkeyRetry?.invalidate(); hotkeyRetry = nil
    hotKeyRefs.forEach { if let r = $0 { UnregisterEventHotKey(r) } }; hotKeyRefs = []   // so the old keys can be pressed again
    b.title = "Press keys…"; shortcutsHint?.stringValue = ""
    recordMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
      guard let self = self else { return e }
      if e.window !== self.shortcutsPanel || self.shortcutsPanel?.isVisible != true { self.stopRecording(); return e }   // panel closed / other window
      let f = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
      if e.keyCode == UInt16(kVK_Escape) { self.stopRecording(); return nil }
      if e.keyCode == UInt16(kVK_Delete) || e.keyCode == UInt16(kVK_ForwardDelete) {
        UserDefaults.standard.removeObject(forKey: Delegate.hotkeyNames[id]!); self.stopRecording(); return nil
      }
      guard !f.intersection([.control, .option, .command]).isEmpty else {
        self.shortcutsHint?.stringValue = "Add ⌃, ⌥ or ⌘, so normal typing doesn't trigger it."; return nil
      }
      var mods = 0, label = ""
      if f.contains(.control) { mods |= controlKey; label += "⌃" }
      if f.contains(.option) { mods |= optionKey; label += "⌥" }
      if f.contains(.shift) { mods |= shiftKey; label += "⇧" }
      if f.contains(.command) { mods |= cmdKey; label += "⌘" }
      let key = (e.charactersIgnoringModifiers ?? "").uppercased(), v = key.unicodeScalars.first?.value ?? 0
      let arrows: [UInt32: String] = [0xF700: "↑", 0xF701: "↓", 0xF702: "←", 0xF703: "→"]
      if let a = arrows[v] { label += a }
      else if (0xF704...0xF726).contains(v) { label += "F\(v - 0xF703)" }                       // F1…F35
      else if e.keyCode == UInt16(kVK_Space) { label += "Space" }
      else { label += key.isEmpty || key.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 || (0xF700...0xF8FF).contains($0.value) }) ? "key \(e.keyCode)" : key }
      let other = Delegate.hotkeyNames[id == 1 ? 2 : 1]!
      if let o = UserDefaults.standard.dictionary(forKey: other), o["code"] as? Int == Int(e.keyCode), o["mods"] as? Int == mods {
        self.shortcutsHint?.stringValue = "Show / hide and panic can't use the same keys."; return nil
      }
      UserDefaults.standard.set(["code": Int(e.keyCode), "mods": mods, "label": label], forKey: Delegate.hotkeyNames[id]!)
      self.stopRecording(); return nil
    }
  }
  func stopRecording() {
    if let m = recordMonitor { NSEvent.removeMonitor(m); recordMonitor = nil }
    for (id, b) in recordButtons { b.title = buttonTitle(id) }
    registerHotkeys()
  }
  func hotKey(_ id: UInt32) {
    if id == 2 { togglePanic(); return }
    if hiding { hiding = false; showMain(); return }       // pressed again mid power-off: turn it back on
    if NSApp.isActive && window.isVisible && window.isKeyWindow { powerOff() }
    else { crtOff = true; showMain() }
  }

  // ---------- CRT power-off / power-on for the show/hide hotkey (assets/crt.js) ----------
  var hiding = false, crtOff = false, hideGen = 0       // crtOff: play power-on at the next show
  func crt(_ mode: String) { web.evaluateJavaScript("window.__chatsCRT && window.__chatsCRT('\(mode)')", completionHandler: nil) }
  func powerOff() {
    hiding = true; crtOff = true; hideGen += 1; let gen = hideGen
    play(sndHide); crt("off")
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.82) {
      guard self.hiding, gen == self.hideGen else { return }
      self.hiding = false; self.window.orderOut(nil); NSApp.hide(nil)
    }
  }

  // ---------- update check: GitHub latest release ----------
  func newer(_ a: String, _ b: String) -> Bool {
    func parts(_ s: String) -> [Int] {
      s.trimmingCharacters(in: CharacterSet(charactersIn: "vV")).split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 } + [0, 0, 0]
    }
    let x = parts(a), y = parts(b)
    for i in 0..<3 where x[i] != y[i] { return x[i] > y[i] }
    return false
  }
  @objc func checkUpdatesNow() { checkUpdates(manual: true) }
  func checkUpdates(manual: Bool) {
    var req = URLRequest(url: URL(string: "https://api.github.com/repos/aningako/chats/releases/latest")!)
    req.setValue("Chats/\(VERSION)", forHTTPHeaderField: "User-Agent")
    req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
    URLSession.shared.dataTask(with: req) { data, _, _ in
      DispatchQueue.main.async {
        guard let d = data, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let tag = j["tag_name"] as? String else {
          if manual { self.alert("Couldn't check for updates right now.", "") }; return
        }
        let url = j["html_url"] as? String ?? "https://github.com/aningako/chats/releases/latest"
        let ver = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        let assets = (j["assets"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
        let hasMac = assets.contains { $0.lowercased().hasPrefix("chats-mac-v\(ver.lowercased())") }   // a Windows-only release isn't an update here
        if self.newer(tag, VERSION) && hasMac {
          if manual {
            let a = NSAlert(); a.messageText = "Chats \(ver) is available"; a.informativeText = "You have \(VERSION)."
            a.addButton(withTitle: "Download"); a.addButton(withTitle: "Later")
            NSApp.activate(ignoringOtherApps: true)
            if a.runModal() == .alertFirstButtonReturn, let u = URL(string: url) { NSWorkspace.shared.open(u) }
            return
          }
          let key = "notified-" + tag
          if UserDefaults.standard.bool(forKey: key) { return }              // remind once per version
          UserDefaults.standard.set(true, forKey: key)
          let c = UNMutableNotificationContent()
          c.title = "Chats \(ver) is available"; c.body = "Click to download it."; c.userInfo = ["url": url]
          UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "update-" + tag, content: c, trigger: nil))
        } else if manual { self.alert("You're up to date", "Chats \(VERSION) is the latest version.") }
      }
    }.resume()
  }
  func alert(_ title: String, _ text: String) {
    let a = NSAlert(); a.messageText = title; a.informativeText = text; NSApp.activate(ignoringOtherApps: true); a.runModal()
  }
  func previewsItem() -> NSMenuItem {
    let i = NSMenuItem(title: "Show Message Text in Notifications", action: #selector(togglePreviews(_:)), keyEquivalent: "")
    i.state = showPreviews ? .on : .off; return i
  }
  func quietItem() -> NSMenuItem {
    let i = NSMenuItem(title: "Quiet Hours", action: nil, keyEquivalent: ""); let m = NSMenu(title: "Quiet Hours")
    for (n, name) in Delegate.quietNames.enumerated() {
      let o = NSMenuItem(title: name, action: #selector(setQuiet(_:)), keyEquivalent: ""); o.tag = n
      o.state = Delegate.quietKeys[n] == quiet ? .on : .off; m.addItem(o)
    }
    i.submenu = m; return i
  }
  func panicItem() -> NSMenuItem {
    let i = NSMenuItem(title: "Panic Mode" + hotkeyHint(2), action: #selector(togglePanic), keyEquivalent: ""); panicMenuItem = i; return i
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
  func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows f: Bool) -> Bool { showMain(); return true }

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
    if muted { return }                                             // quiet hours / panic: badge only
    let chimeAlreadyPlayed = Date().timeIntervalSince(lastReceive) < 1.5    // unread bump got there first
    lastReceive = Date()
    if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
    let c = UNMutableNotificationContent()
    c.title = d["title"] as? String ?? "New message"; c.body = showPreviews ? (d["body"] as? String ?? "") : "New message"
    let custom = customSound("receive") != nil || volume != "100"   // banners can't play your file or a lower volume: play it ourselves
    if custom && soundsOn && !chimeAlreadyPlayed { play(sndReceive) }
    c.sound = soundsOn && !chimeAlreadyPlayed && !custom ? UNNotificationSound(named: UNNotificationSoundName("receive.wav")) : nil
    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
  }
  func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification,
                              withCompletionHandler h: @escaping (UNNotificationPresentationOptions) -> Void) { h([.banner, .sound]) }
  func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse, withCompletionHandler h: @escaping () -> Void) {
    if let s = r.notification.request.content.userInfo["url"] as? String, let u = URL(string: s) { NSWorkspace.shared.open(u); h(); return }
    showMain(); h()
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
  @objc func showMain() {
    if crtOff { crtOff = false; play(sndShow); crt("on") }
    window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
  }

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
    add("⌘Q or closing the window keeps notifications · ⌥⌘Q quits\n⌘R reload · ⌘+ / ⌘− zoom · ⌘0 actual size\n" + hotkeyLine() + "\n\n", 11, .tertiaryLabelColor)
    add("Created by aning with the help of Claude", 11, green, bold: true)
    txt.append(NSAttributedString(string: "\n☕ Enjoying Chats? Buy me a coffee on Ko-fi", attributes: [
      .font: NSFont.systemFont(ofSize: 11), .link: URL(string: "https://ko-fi.com/aningako")!, .paragraphStyle: body]))
    add("\nNot affiliated with Meta. Messenger is a trademark of Meta Platforms, Inc.", 9, .tertiaryLabelColor)
    NSApp.orderFrontStandardAboutPanel(options: [.credits: txt, .applicationName: "Chats", .applicationVersion: VERSION, .version: ""])
    NSApp.activate(ignoringOtherApps: true)
  }

  func hotkeyLine() -> String {
    let a = hotkey(1)?.label, b = hotkey(2)?.label
    if a == nil && b == nil { return "Set show / hide and panic shortcuts in Chats > Shortcuts…" }
    return [a.map { "\($0) show / hide" }, b.map { "\($0) panic" }].compactMap { $0 }.joined(separator: " · ") + " (from any app)"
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
    func hidden(_ i: NSMenuItem) -> NSMenuItem { i.isHidden = true; i.allowsKeyEquivalentWhenHidden = true; return i }
    func item(_ t: String, _ s: Selector?, _ k: String, _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
      let i = NSMenuItem(title: t, action: s, keyEquivalent: k); i.keyEquivalentModifierMask = mods; return i
    }
    sub("Chats", [item("About Chats", #selector(showAbout), ""), item("Check for Updates…", #selector(checkUpdatesNow), ""), .separator(), item("Hide Chats", #selector(NSApplication.hide(_:)), "h"),
                  item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
                  .separator(), loginItem(), item("Shortcuts…", #selector(showShortcuts), ""), .separator(),
                  item("Close Chats (keeps notifications)", #selector(softQuit), "q"),
                  item("Quit Chats Completely", #selector(NSApplication.terminate(_:)), "q", [.command, .option])])
    sub("Edit", [item("Undo", Selector(("undo:")), "z"), item("Redo", Selector(("redo:")), "z", [.command, .shift]), .separator(),
                 item("Cut", #selector(NSText.cut(_:)), "x"), item("Copy", #selector(NSText.copy(_:)), "c"),
                 item("Paste", #selector(NSText.paste(_:)), "v"), item("Select All", #selector(NSText.selectAll(_:)), "a")])
    sub("View", [item("Reload", #selector(reload), "r"), item("Home", #selector(goHome), "0", [.command, .shift]), .separator(),
                 item("Zoom In", #selector(zoomIn), "+"), hidden(item("Zoom In", #selector(zoomIn), "=")), item("Zoom Out", #selector(zoomOut), "-"), item("Actual Size", #selector(zoomReset), "0"), .separator(), soundsItem(), choiceItem("Volume", Delegate.volumeNames, Delegate.volumeKeys, volume, #selector(setVolume(_:))), item("Open Sounds Folder (your own sounds)…", #selector(openSoundsFolder), ""), previewsItem(), quietItem(), .separator(),
                 choiceItem("Style", Delegate.styleNames, Delegate.styleKeys, look, #selector(setStyle(_:))),
                 choiceItem("Text Size", Delegate.sizeNames, Delegate.sizeKeys, textSize, #selector(setTextSize(_:))), .separator(), panicItem()])
    sub("Window", [item("Chats", #selector(showMain), "1"),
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
