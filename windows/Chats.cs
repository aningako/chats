// Chats for Windows: a lightweight, dark-only app for Facebook Messenger chats (WebView2 = the Edge engine built into Windows).
// Chats only, tray icon (close keeps it running), notifications, send/receive sounds, taskbar unread badge.
// Created by aning with the help of Claude.  Build: windows/build.sh (csc.exe from .NET Framework 4.x, C# 5).
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Media;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;
using System.Net;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

[assembly: AssemblyTitle("Chats")]
[assembly: AssemblyProduct("Chats")]
[assembly: AssemblyDescription("Lightweight dark-only app for Facebook Messenger chats")]
[assembly: AssemblyCopyright("Created by aning with the help of Claude")]
[assembly: AssemblyVersion("1.4.11.0")]
[assembly: AssemblyFileVersion("1.4.11.0")]

namespace Chats {
  static class App {
    public const string Version = "1.4.11";
    public const string KofiUrl = "https://ko-fi.com/aningako";
    public static readonly string DataDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Chats");

    [STAThread]
    static void Main(string[] args) {
      bool first;
      using (var mutex = new Mutex(true, @"Local\Chats-aning-single", out first)) {
        var showEvent = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\Chats-aning-show");
        if (!first && Array.IndexOf(args, "--restart") >= 0) {   // self-restart after standby: wait for the old copy to exit
          try { first = mutex.WaitOne(20000); } catch (AbandonedMutexException) { first = true; }
        }
        if (!first) { showEvent.Set(); return; }          // already running: bring that window to front
        Directory.CreateDirectory(DataDir);
        try { if (!Native.SetProcessDpiAwarenessContext((IntPtr)(-4))) Native.SetProcessDPIAware(); }   // per-monitor v2: sharp text
        catch { try { Native.SetProcessDPIAware(); } catch { } }
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        bool hidden = Array.IndexOf(args, "--hidden") >= 0;  // "start with Windows" starts in the tray
        var form = new MainForm(hidden, showEvent);
        if (Array.IndexOf(args, "--panic") >= 0) form.StartInPanic();
        Application.Run(form);
      }
    }

    public static Stream Res(string name) { return Assembly.GetExecutingAssembly().GetManifestResourceStream(name); }
    public static string ResText(string name) { using (var r = new StreamReader(Res(name))) return r.ReadToEnd(); }
    public static Icon AppIcon() { return Icon.ExtractAssociatedIcon(Application.ExecutablePath); }
  }

  class MainForm : Form {
    const string ChatHome = "https://www.facebook.com/messages/";
    static readonly string[] Internal = { "messenger.com", "facebook.com", "fbcdn.net", "fbsbx.com", "facebook.net", "fb.com", "fb.me" };
    static readonly Regex ChatPath = new Regex(@"^/(messages|t/|login|checkpoint|two_step_verification|two_factor|recover|auth_platform|dialog|privacy/consent|confirmemail|cookie|ajax|api|x/|security|device-based|logout)");

    readonly WebView2 web = new WebView2();
    readonly NotifyIcon tray = new NotifyIcon();
    readonly ToolStripMenuItem soundsItem = new ToolStripMenuItem("Sounds");
    bool focused;
    readonly SoundPlayer sndReceive, sndSend, sndHide, sndShow, sndPanicOn, sndPanicOff;
    readonly bool startHidden;
    bool quitting;
    int lastUnread;
    DateTime lastReceive = DateTime.MinValue;
    Taskbar.ITaskbarList3 taskbar;

    public MainForm(bool hidden, EventWaitHandle showEvent) {
      startHidden = hidden;
      Text = "Chats"; Icon = App.AppIcon();
      BackColor = Color.Black; MinimumSize = new Size(420, 500);
      SetStyle(ControlStyles.ResizeRedraw | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
      LoadBounds();
      web.Dock = DockStyle.Fill; web.DefaultBackgroundColor = Color.Black;
      Controls.Add(web);
      sndReceive = new SoundPlayer(App.Res("receive.wav")); sndReceive.Load();
      sndSend = new SoundPlayer(App.Res("send.wav")); sndSend.Load();
      sndHide = new SoundPlayer(App.Res("crt-off.wav")); sndHide.Load();   // hotkey hide: encrypt + TV power-down
      sndShow = new SoundPlayer(App.Res("crt-on.wav")); sndShow.Load();    // hotkey show: TV power-up + decrypt
      sndPanicOn = new SoundPlayer(App.Res("panic-on.wav")); sndPanicOn.Load();      // alarm + Matrix rain
      sndPanicOff = new SoundPlayer(App.Res("panic-off.wav")); sndPanicOff.Load();   // all clear
      BuildTray();
      // second launch -> show this window
      var t = new Thread(() => { while (true) { showEvent.WaitOne(); try { BeginInvoke((Action)ShowMain); } catch { } } });
      t.IsBackground = true; t.Start();
      InitWeb();
    }

    protected override void SetVisibleCore(bool value) {
      if (startHidden && !IsHandleCreated) { CreateHandle(); value = false; }
      base.SetVisibleCore(value);
    }

    protected override void OnHandleCreated(EventArgs e) {
      base.OnHandleCreated(e);
      hideTimer.Tick += (s, e2) => { hideTimer.Stop(); if (hiding) { hiding = false; Hide(); } };
      hotkeyRetry.Tick += (s, e2) => RetryHotkeys();
      repaintTimer.Tick += (s, e2) => { repaintTimer.Stop(); Repaint(); };
      var displayGuid = new Guid("6FE69556-704A-47A0-8F24-C28D936FDA47");   // GUID_CONSOLE_DISPLAY_STATE: screen off / on / dimmed
      Native.RegisterPowerSettingNotification(Handle, ref displayGuid, 0);
      RegisterHotkeys();
      var sm = Native.GetSystemMenu(Handle, false);          // title bar right-click menu
      Native.AppendMenu(sm, 0x800, IntPtr.Zero, null);
      Native.AppendMenu(sm, 0, (IntPtr)SC_ABOUT, "About Chats");
      int none = unchecked((int)0xFFFFFFFE), black = 0;      // Win11: drop the grey outline, black caption (Hyper look)
      Native.DwmSetWindowAttribute(Handle, 34, ref none, 4); Native.DwmSetWindowAttribute(Handle, 35, ref black, 4);
      int bw = Math.Max(2, (int)Math.Round(2 * DeviceDpi / 96f)); Padding = new Padding(bw);
      int on = 1;                                           // dark title bar (Windows 10 2004+ / 11)
      if (Native.DwmSetWindowAttribute(Handle, 20, ref on, 4) != 0) Native.DwmSetWindowAttribute(Handle, 19, ref on, 4);
      try { taskbar = (Taskbar.ITaskbarList3)new Taskbar.TaskbarList(); taskbar.HrInit(); } catch { taskbar = null; }
    }

    async void InitWeb() {
      try {
        var opts = new CoreWebView2EnvironmentOptions("--autoplay-policy=no-user-gesture-required");
        for (int attempt = 1; ; attempt++) {                // old copy may still be closing (self-restart): retry ~12 s
          bool ok = false;
          try {
            var env = await CoreWebView2Environment.CreateAsync(null, Path.Combine(App.DataDir, "WebView2"), opts);
            await web.EnsureCoreWebView2Async(env);
            ok = true;
          } catch { if (attempt >= 8) throw; }
          if (ok) break;
          await System.Threading.Tasks.Task.Delay(1500);
        }
      } catch (Exception ex) {
        MessageBox.Show("Chats needs the Microsoft Edge WebView2 Runtime (built into Windows 11).\n\n" + ex.Message +
          "\n\nGet it from: https://go.microsoft.com/fwlink/p/?LinkId=2124703", "Chats", MessageBoxButtons.OK, MessageBoxIcon.Error);
        quitting = true; Close(); return;
      }
      var core = web.CoreWebView2;
      core.Profile.PreferredColorScheme = CoreWebView2PreferredColorScheme.Dark;
      core.Settings.IsStatusBarEnabled = false;
      core.Settings.AreDevToolsEnabled = false;
      core.Settings.IsGeneralAutofillEnabled = true;
      core.Settings.IsPasswordAutosaveEnabled = true;
      foreach (var js in new[] { "bridge.js", "chatonly.js", "dark.js", "send.js", "blur.js", "panic.js", "crt.js", "theme.js" })
        await core.AddScriptToExecuteOnDocumentCreatedAsync(App.ResText(js));
      core.WebMessageReceived += OnMessage;
      core.NavigationStarting += OnNavigating;
      core.NewWindowRequested += OnNewWindow;
      core.PermissionRequested += OnPermission;
      core.NavigationCompleted += (s, e) => { ApplyBlur(); ApplyPanic(); ApplyLook(); };
      core.DOMContentLoaded += (s, e) => ApplyBlur();
      core.DocumentTitleChanged += (s, e) => UpdateBadge(core.DocumentTitle);
      core.Navigate(ChatHome);
      SetMemoryLevel();
      memTimer.Tick += (s2, e2) => MemoryGuard();
      memTimer.Start();
    }

    // ---------- navigation: chats only ----------
    static bool HostIs(Uri u, string d) { var h = u.Host.ToLowerInvariant(); return h == d || h.EndsWith("." + d); }
    static bool IsInternal(Uri u) { foreach (var d in Internal) if (HostIs(u, d)) return true; return false; }
    static bool IsChatPage(Uri u) {
      if (HostIs(u, "messenger.com") || !HostIs(u, "facebook.com")) return true;
      return ChatPath.IsMatch(u.AbsolutePath);
    }
    static bool IsHomeFeed(Uri u) {
      var p = u.AbsolutePath;
      return HostIs(u, "facebook.com") && (p == "/" || p == "/home.php" || p == "/home");
    }
    static void OpenInBrowser(string url) {
      Uri u;
      if (Uri.TryCreate(url, UriKind.Absolute, out u) && (u.Scheme == "http" || u.Scheme == "https"))
        try { Process.Start(new ProcessStartInfo(u.AbsoluteUri) { UseShellExecute = true }); } catch { }
    }

    void OnNavigating(object s, CoreWebView2NavigationStartingEventArgs e) {
      Uri u;
      if (!Uri.TryCreate(e.Uri, UriKind.Absolute, out u) || (u.Scheme != "http" && u.Scheme != "https")) return;
      if (!IsInternal(u)) { e.Cancel = true; OpenInBrowser(e.Uri); return; }
      if (IsHomeFeed(u)) { e.Cancel = true; web.CoreWebView2.Navigate(ChatHome); return; }
      if (!IsChatPage(u)) { e.Cancel = true; OpenInBrowser(e.Uri); }
    }

    static readonly Regex CallPath = new Regex(@"^/(groupcall|videocall|call|calls|rtc)(/|$)", RegexOptions.IgnoreCase);
    async void OnNewWindow(object s, CoreWebView2NewWindowRequestedEventArgs e) {
      Uri u;
      // Voice / video calls: Messenger opens them in a popup -> give it its own Chats window (camera + mic work there)
      if (Uri.TryCreate(e.Uri, UriKind.Absolute, out u) && IsInternal(u) && CallPath.IsMatch(u.AbsolutePath)) {
        var deferral = e.GetDeferral();
        try {
          var call = new CallForm(Bounds);
          openCalls++; call.FormClosed += (s2, e2) => openCalls--;
          call.Show();
          await call.web.EnsureCoreWebView2Async(web.CoreWebView2.Environment);
          call.web.CoreWebView2.PermissionRequested += OnPermission;
          call.web.CoreWebView2.Settings.AreDevToolsEnabled = false;
          call.web.CoreWebView2.WindowCloseRequested += (s2, e2) => call.Close();
          call.web.CoreWebView2.DocumentTitleChanged += (s2, e2) => call.Text = "Chats call - " + call.web.CoreWebView2.DocumentTitle;
          e.NewWindow = call.web.CoreWebView2;
          e.Handled = true;
        } catch { e.Handled = true; OpenInBrowser(e.Uri); }
        finally { deferral.Complete(); }
        return;
      }
      e.Handled = true;
      if (Uri.TryCreate(e.Uri, UriKind.Absolute, out u) && IsInternal(u) && IsChatPage(u)) web.CoreWebView2.Navigate(e.Uri);
      else OpenInBrowser(e.Uri);
    }

    void OnPermission(object s, CoreWebView2PermissionRequestedEventArgs e) {
      Uri u; bool fb = Uri.TryCreate(e.Uri, UriKind.Absolute, out u) && IsInternal(u);
      var k = e.PermissionKind;
      if (k == CoreWebView2PermissionKind.Camera || k == CoreWebView2PermissionKind.Microphone ||
          k == CoreWebView2PermissionKind.Notifications || k == CoreWebView2PermissionKind.ClipboardRead)
        e.State = fb ? CoreWebView2PermissionState.Allow : CoreWebView2PermissionState.Deny;
    }

    // ---------- messages from the page ----------
    void OnMessage(object s, CoreWebView2WebMessageReceivedEventArgs e) {
      string json; try { json = e.TryGetWebMessageAsString(); } catch { return; }
      var n = Json.Str(json, "n");
      if (n == "sent") { Play(sndSend); return; }
      if (n == "open") { OpenInBrowser(Json.Str(json, "d")); return; }
      if (n == "notify") {
        string title = Json.Str(json, "title"), body = Json.Str(json, "body");
        if (ContainsFocus && Visible && WindowState != FormWindowState.Minimized) { Received(); return; }   // looking at it: chime only
        if (Muted) return;                                    // quiet hours / panic: badge only
        Received();
        if (!ShowPreviews) body = "New message";              // privacy: sender only, no message text
        pendingUpdateUrl = null;
        Balloon(5000, string.IsNullOrEmpty(title) ? "New message" : title, string.IsNullOrEmpty(body) ? " " : body, ToolTipIcon.None);
      }
    }

    void Received() {
      if (Muted) return;
      if ((DateTime.Now - lastReceive).TotalSeconds < 1.5) return;   // notification + unread bump = one chime
      lastReceive = DateTime.Now;
      Play(sndReceive);
      if (!ContainsFocus) Native.Flash(Handle);
    }

    bool SoundsOn {
      get { return !File.Exists(Path.Combine(App.DataDir, "sounds-off")); }
      set { var f = Path.Combine(App.DataDir, "sounds-off"); if (value) File.Delete(f); else File.WriteAllText(f, "off"); }
    }
    // Volume of every Chats sound; 100% = the sounds as they are
    static readonly string[] VolumeKeys = { "100", "75", "50", "25" };
    static readonly string[] VolumeNames = { "100%", "75%", "50%", "25%" };
    string Volume { get { return Setting("volume.txt", VolumeKeys, "100"); } set { File.WriteAllText(Path.Combine(App.DataDir, "volume.txt"), value); } }
    static bool Flag(string name) { return File.Exists(Path.Combine(App.DataDir, name)); }
    static void SetFlag(string name, bool on) { var f = Path.Combine(App.DataDir, name); if (on) File.WriteAllText(f, "on"); else File.Delete(f); }
    bool ShowPreviews { get { return Flag("show-previews"); } set { SetFlag("show-previews", value); } }   // default: hidden

    // ---------- quiet hours: no banners / sounds / flashing, the badge still counts ----------
    static readonly string[] QuietKeys = { "off", "night", "work", "always" };
    static readonly string[] QuietNames = { "Off", "Night (10 PM - 7 AM)", "Work hours (Mon-Fri 8 AM - 5 PM)", "Always (until turned off)" };
    string Quiet {
      get { try { var v = File.ReadAllText(Path.Combine(App.DataDir, "quiet.txt")).Trim(); return Array.IndexOf(QuietKeys, v) >= 0 ? v : "off"; } catch { return "off"; } }
      set { File.WriteAllText(Path.Combine(App.DataDir, "quiet.txt"), value); }
    }
    bool QuietNow() {
      var n = DateTime.Now; var q = Quiet;
      if (q == "always") return true;
      if (q == "night") return n.Hour >= 22 || n.Hour < 7;
      if (q == "work") return n.DayOfWeek != DayOfWeek.Saturday && n.DayOfWeek != DayOfWeek.Sunday && n.Hour >= 8 && n.Hour < 17;
      return false;
    }
    bool Muted { get { return panic || QuietNow(); } }

    // ---------- panic mode: Matrix rain over the chats, everything muted ----------
    bool panic;
    readonly ToolStripMenuItem panicItem = new ToolStripMenuItem("Panic mode");
    readonly ToolStripMenuItem openItem = new ToolStripMenuItem("Open Chats");
    void TogglePanic() { panic = !panic; panicItem.Checked = panic; Play(panic ? sndPanicOn : sndPanicOff); ApplyPanic(); }
    void ApplyPanic() {
      if (web.CoreWebView2 == null) return;
      try { web.CoreWebView2.ExecuteScriptAsync("window.__chatsPanic && window.__chatsPanic(" + (panic ? "true" : "false") + ")"); } catch { }
    }

    // ---------- look: style + text size (assets/theme.js) ----------
    static readonly string[] StyleKeys = { "hyper", "mono", "console", "messenger" };
    static readonly string[] StyleNames = { "Hyper (blue-red gradient)", "Full mono (green)", "Console (chat terminal)", "Messenger default" };
    static readonly string[] SizeKeys = { "small", "normal", "large" };
    static readonly string[] SizeNames = { "Small", "Normal", "Large" };
    static string Setting(string file, string[] keys, string def) {
      try { var v = File.ReadAllText(Path.Combine(App.DataDir, file)).Trim(); return Array.IndexOf(keys, v) >= 0 ? v : def; } catch { return def; }
    }
    string Look { get { return Setting("style.txt", StyleKeys, "hyper"); } set { File.WriteAllText(Path.Combine(App.DataDir, "style.txt"), value); } }
    string TextSize { get { return Setting("size.txt", SizeKeys, "normal"); } set { File.WriteAllText(Path.Combine(App.DataDir, "size.txt"), value); } }
    void ApplyLook() {
      if (web.CoreWebView2 == null) return;
      try { web.CoreWebView2.ExecuteScriptAsync("window.__chatsTheme && window.__chatsTheme('" + Look + "','" + TextSize + "')"); } catch { }
    }
    ToolStripMenuItem Choice(string title, string[] keys, string[] names, Func<string> get, Action<string> set) {
      var m = new ToolStripMenuItem(title);
      for (int i = 0; i < keys.Length; i++) {
        var key = keys[i]; var it = new ToolStripMenuItem(names[i]) { Checked = get() == key };
        it.Click += (s, e) => { set(key); foreach (ToolStripMenuItem o in m.DropDownItems) o.Checked = o == s; ApplyLook(); };
        m.DropDownItems.Add(it);
      }
      return m;
    }

    // ---------- global hotkeys: show/hide + panic. None by default: you pick them in tray > Shortcuts… ----------
    public const int HK_SHOW = 1, HK_PANIC = 2;
    static string HotkeyFile(int id) { return Path.Combine(App.DataDir, id == HK_SHOW ? "hotkey-show.txt" : "hotkey-panic.txt"); }
    public static string GetHotkey(int id) { try { return File.ReadAllText(HotkeyFile(id)).Trim(); } catch { return ""; } }
    static void SetHotkey(int id, string v) { if (string.IsNullOrEmpty(v)) File.Delete(HotkeyFile(id)); else File.WriteAllText(HotkeyFile(id), v); }
    public static string HotkeyHint(int id) { var k = GetHotkey(id); return k == "" ? "" : " (" + k + ")"; }
    // "Ctrl+Alt+K" -> RegisterHotKey mods + virtual key. Needs Ctrl, Alt or Win (Shift alone would eat normal typing).
    public static bool ParseHotkey(string s, out int mods, out int vk) {
      mods = 0; vk = 0;
      if (string.IsNullOrEmpty(s)) return false;
      foreach (var raw in s.Split('+')) {
        var p = raw.Trim();
        if (p == "Ctrl") mods |= 2; else if (p == "Alt") mods |= 1; else if (p == "Shift") mods |= 4; else if (p == "Win") mods |= 8;
        else { Keys k; if (!Enum.TryParse(p, out k)) return false; vk = (int)k; }
      }
      return vk != 0 && (mods & 11) != 0;
    }
    // A key that is taken right now is retried every second for 10 s before the warning: after an update or a quick
    // restart the old Chats may still be closing and holding it, and the key would otherwise stay dead until the next start.
    readonly System.Windows.Forms.Timer hotkeyRetry = new System.Windows.Forms.Timer { Interval = 1000 };
    int hotkeyTries;
    void RegisterHotkeys() {
      hotkeyRetry.Stop();
      Native.UnregisterHotKey(Handle, HK_SHOW); Native.UnregisterHotKey(Handle, HK_PANIC);
      openItem.Text = "Open Chats" + HotkeyHint(HK_SHOW);
      panicItem.Text = "Panic mode" + HotkeyHint(HK_PANIC);
      hotkeyTries = 0;
      if (TryHotkeys(new[] { HK_SHOW, HK_PANIC }).Count > 0) hotkeyRetry.Start();
    }
    readonly List<int> hotkeyPending = new List<int>();
    List<int> TryHotkeys(int[] ids) {
      hotkeyPending.Clear();
      foreach (var id in ids) {
        int mods, vk;
        if (ParseHotkey(GetHotkey(id), out mods, out vk) && !Native.RegisterHotKey(Handle, id, mods | 0x4000, vk)) hotkeyPending.Add(id);   // | MOD_NOREPEAT
      }
      return hotkeyPending;
    }
    void RetryHotkeys() {
      if (TryHotkeys(hotkeyPending.ToArray()).Count == 0) { hotkeyRetry.Stop(); return; }
      if (++hotkeyTries < 10) return;
      hotkeyRetry.Stop();
      var taken = string.Join(", ", hotkeyPending.ConvertAll(id => GetHotkey(id)).ToArray());
      Balloon(5000, "Shortcut already in use", taken + " is used by another app. Pick another one in Shortcuts…", ToolTipIcon.Warning);
    }
    void ShowShortcuts() {
      Native.UnregisterHotKey(Handle, HK_SHOW); Native.UnregisterHotKey(Handle, HK_PANIC);   // so the old keys can be pressed into the boxes
      using (var f = new ShortcutsForm(GetHotkey(HK_SHOW), GetHotkey(HK_PANIC)))
        if (f.ShowDialog() == DialogResult.OK) { SetHotkey(HK_SHOW, f.ShowKey); SetHotkey(HK_PANIC, f.PanicKey); }
      RegisterHotkeys();
    }
    void ToggleShow() {
      if (hiding) { hiding = false; hideTimer.Stop(); ShowMain(); return; }   // pressed again mid power-off: turn it back on
      bool front = Visible && WindowState != FormWindowState.Minimized && Native.GetForegroundWindow() == Handle;
      if (front) PowerOff(); else { crtOff = true; ShowMain(); }
    }

    // ---------- CRT power-off / power-on for the show/hide hotkey (assets/crt.js) ----------
    readonly System.Windows.Forms.Timer hideTimer = new System.Windows.Forms.Timer { Interval = 820 };
    bool hiding, crtOff;                                   // crtOff: play power-on at the next show
    void Crt(string mode) {
      try { web.CoreWebView2.ExecuteScriptAsync("window.__chatsCRT && window.__chatsCRT('" + mode + "')"); } catch { }
    }
    void PowerOff() { hiding = true; crtOff = true; Play(sndHide); Crt("off"); hideTimer.Start(); }

    // Tray pop-up WITHOUT Windows' own notification ding (NIIF_NOSOUND): the app plays its own chime, or none
    void Balloon(int ms, string title, string text, ToolTipIcon icon) {
      try {
        var f = typeof(NotifyIcon).GetField("window", BindingFlags.NonPublic | BindingFlags.Instance);
        var idf = typeof(NotifyIcon).GetField("id", BindingFlags.NonPublic | BindingFlags.Instance);
        var win = (NativeWindow)f.GetValue(tray);
        var d = new Native.NOTIFYICONDATA();
        d.cbSize = Marshal.SizeOf(typeof(Native.NOTIFYICONDATA));
        d.hWnd = win.Handle; d.uID = (int)idf.GetValue(tray);
        d.uFlags = 0x10;                                       // NIF_INFO
        d.szInfo = text; d.szInfoTitle = title; d.uTimeoutOrVersion = ms;
        d.dwInfoFlags = 0x10;                                  // NIIF_NONE | NIIF_NOSOUND
        if (Native.Shell_NotifyIcon(1, ref d)) return;         // NIM_MODIFY
      } catch { }
      tray.ShowBalloonTip(ms, title, text, icon);              // fallback (with the system sound)
    }

    // ---------- update check: GitHub latest release, once a day ----------
    string pendingUpdateUrl;
    readonly System.Windows.Forms.Timer updateTimer = new System.Windows.Forms.Timer();
    static int[] Ver(string v) {
      var p = (v ?? "").TrimStart('v', 'V').Split('.'); var r = new int[3];
      for (int i = 0; i < 3 && i < p.Length; i++) int.TryParse(Regex.Match(p[i], @"^\d+").Value, out r[i]);
      return r;
    }
    static bool Newer(string a, string b) { var x = Ver(a); var y = Ver(b); for (int i = 0; i < 3; i++) if (x[i] != y[i]) return x[i] > y[i]; return false; }
    async void CheckUpdates(bool manual) {
      string json;
      try {
        ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
        using (var wc = new WebClient()) {
          wc.Headers[HttpRequestHeader.UserAgent] = "Chats/" + App.Version;
          wc.Headers[HttpRequestHeader.Accept] = "application/vnd.github+json";
          json = await wc.DownloadStringTaskAsync("https://api.github.com/repos/aningako/chats/releases/latest");
        }
      } catch { if (manual) Balloon(4000, "Chats", "Couldn't check for updates right now.", ToolTipIcon.None); return; }
      var tag = Json.Str(json, "tag_name"); var url = Json.Str(json, "html_url");
      // a Mac-only release isn't an update here: it must carry a Windows download for this version
      bool hasWin = Regex.IsMatch(json, "\"name\"\\s*:\\s*\"Chats-windows-[^\"]*v" + Regex.Escape(tag.TrimStart('v', 'V')), RegexOptions.IgnoreCase);
      if (Newer(tag, App.Version) && hasWin) {
        if (!manual && Flag("notified-" + tag)) return;                 // remind once per version
        SetFlag("notified-" + tag, true);
        pendingUpdateUrl = string.IsNullOrEmpty(url) ? "https://github.com/aningako/chats/releases/latest" : url;
        Balloon(8000, "Chats " + tag.TrimStart('v') + " is available", "Click here to download it.", ToolTipIcon.None);
      } else if (manual) Balloon(4000, "Chats", "You're up to date (" + App.Version + ").", ToolTipIcon.None);
    }

    // Privacy blur: chats are blurred whenever this window isn't the focused one
    void ApplyBlur() {
      if (web.CoreWebView2 == null) return;
      bool on = !focused; // always on, in every style
      try { web.CoreWebView2.ExecuteScriptAsync("document.documentElement.classList.toggle('chats-blur'," + (on ? "true" : "false") + ")"); } catch { }
    }
    protected override void OnActivated(EventArgs e) { base.OnActivated(e); focused = true; ApplyBlur(); }
    protected override void OnDeactivate(EventArgs e) { base.OnDeactivate(e); focused = false; ApplyBlur(); }

    void Play(SoundPlayer p) {
      if (!SoundsOn) return;
      string name = p == sndSend ? "send" : p == sndHide ? "hide" : p == sndShow ? "show" : p == sndPanicOn ? "panic-on" : p == sndPanicOff ? "panic-off" : "receive";
      var f = CustomSound(name);
      try {
        int vol = int.Parse(Volume);
        if (f == null) (vol == 100 ? p : Quieter(name, vol)).Play();
        else if (vol == 100 && f.EndsWith(".wav", StringComparison.OrdinalIgnoreCase)) new SoundPlayer(f).Play();
        else {                                                 // mp3 or a lower volume: SoundPlayer does neither, MCI does both
          string a = "chats_" + name.Replace('-', '_');
          Native.mciSendString("close " + a, null, 0, IntPtr.Zero);
          if (Native.mciSendString("open \"" + f + "\" type mpegvideo alias " + a, null, 0, IntPtr.Zero) != 0) throw new Exception("mci");
          Native.mciSendString("setaudio " + a + " volume to " + vol * 10, null, 0, IntPtr.Zero);   // 0-1000
          Native.mciSendString("play " + a, null, 0, IntPtr.Zero);
        }
      } catch { try { p.Play(); } catch { } }                 // bad custom file: fall back to the built-in sound
    }

    // Built-in sound at a lower volume: SoundPlayer has no volume, so scale the samples (made once per sound + volume)
    static readonly Dictionary<string, SoundPlayer> quieter = new Dictionary<string, SoundPlayer>();
    static SoundPlayer Quieter(string name, int vol) {
      SoundPlayer p; var key = name + vol;
      if (quieter.TryGetValue(key, out p)) return p;
      var ms = new MemoryStream();
      using (var r = App.Res((name == "hide" ? "crt-off" : name == "show" ? "crt-on" : name) + ".wav")) r.CopyTo(ms);
      p = new SoundPlayer(new MemoryStream(ScaleWav(ms.ToArray(), vol))); p.Load();
      return quieter[key] = p;
    }
    static byte[] ScaleWav(byte[] b, int vol) {                // 16-bit PCM; walks the chunks to the samples
      for (int i = 12; i + 8 <= b.Length; ) {
        int len = BitConverter.ToInt32(b, i + 4), at = i + 8;
        if (b[i] == 'd' && b[i + 1] == 'a' && b[i + 2] == 't' && b[i + 3] == 'a') {
          for (int j = at; j + 1 < Math.Min(b.Length, at + len); j += 2) {
            int v = BitConverter.ToInt16(b, j) * vol / 100; b[j] = (byte)v; b[j + 1] = (byte)(v >> 8);
          }
          break;
        }
        i = at + len + (len & 1);
      }
      return b;
    }

    // ---------- custom sounds: your own receive / send (.wav or .mp3) in %LOCALAPPDATA%\Chats\sounds ----------
    static string SoundsDir { get { return Path.Combine(App.DataDir, "sounds"); } }
    static string CustomSound(string name) {
      foreach (var ext in new[] { ".wav", ".mp3" }) { var f = Path.Combine(SoundsDir, name + ext); if (File.Exists(f)) return f; }
      return null;
    }
    static void OpenSoundsFolder() {
      Directory.CreateDirectory(SoundsDir);
      var readme = Path.Combine(SoundsDir, "README.txt");
      if (!File.Exists(readme)) File.WriteAllText(readme,
        "Your own Chats sounds\r\n\r\n" +
        "Put files here named:\r\n" +
        "  receive.wav  (or receive.mp3)  - new message\r\n" +
        "  send.wav     (or send.mp3)     - when you send a message\r\n" +
        "  hide.wav     (or hide.mp3)     - show/hide shortcut, hiding (TV power-off)\r\n" +
        "  show.wav     (or show.mp3)     - show/hide shortcut, showing (TV power-on)\r\n" +
        "  panic-on.wav  (or panic-on.mp3)   - panic mode on (alarm + Matrix rain)\r\n" +
        "  panic-off.wav (or panic-off.mp3)  - panic mode off (all clear)\r\n\r\n" +
        "They're used right away, no restart. Delete a file to get the built-in sound back.\r\n" +
        "Keep them short (a second or two).\r\n");
      Process.Start("explorer.exe", "\"" + SoundsDir + "\"");
    }

    // ---------- unread badge from the page title, e.g. "(3) Messenger" ----------
    void UpdateBadge(string title) {
      int n = 0;
      var m = Regex.Match(title ?? "", @"^\((\d+)\)");
      if (m.Success) int.TryParse(m.Groups[1].Value, out n);
      Text = n > 0 ? "(" + n + ") Chats" : "Chats";
      tray.Text = n > 0 ? "Chats: " + n + " unread" : "Chats";
      if (taskbar != null) {
        try {
          if (n > 0) { using (var ic = Badge(n)) taskbar.SetOverlayIcon(Handle, ic.Handle, n + " unread"); }
          else taskbar.SetOverlayIcon(Handle, IntPtr.Zero, null);
        } catch { }
      }
      if (n > lastUnread) Received();
      lastUnread = n;
    }

    static Icon Badge(int n) {
      using (var bmp = new Bitmap(16, 16))
      using (var g = Graphics.FromImage(bmp)) {
        g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
        g.FillEllipse(new SolidBrush(Color.FromArgb(0, 200, 90)), 0, 0, 15, 15);
        var txt = n > 9 ? "9+" : n.ToString();
        using (var f = new Font("Segoe UI", n > 9 ? 6.5f : 8f, FontStyle.Bold, GraphicsUnit.Point)) {
          var sz = g.MeasureString(txt, f);
          g.DrawString(txt, f, Brushes.Black, (16 - sz.Width) / 2 + 0.5f, (16 - sz.Height) / 2 + 0.5f);
        }
        return Icon.FromHandle(bmp.GetHicon());
      }
    }

    // ---------- tray, window ----------
    void BuildTray() {
      var menu = new ContextMenuStrip();
      openItem.Click += (s, e) => ShowMain();
      menu.Items.Add(openItem);
      soundsItem.Checked = SoundsOn;
      soundsItem.Click += (s, e) => { SoundsOn = !SoundsOn; soundsItem.Checked = SoundsOn; if (SoundsOn) Play(sndSend); };
      menu.Items.Add(soundsItem);
      menu.Items.Add(Choice("Volume", VolumeKeys, VolumeNames, () => Volume, v => { Volume = v; Play(sndReceive); }));   // plays a sample
      menu.Items.Add("Open sounds folder (your own sounds)…", null, (s, e) => OpenSoundsFolder());
      var prevItem = new ToolStripMenuItem("Show message text in notifications") { Checked = ShowPreviews };
      prevItem.Click += (s, e) => { ShowPreviews = !ShowPreviews; prevItem.Checked = ShowPreviews; };
      menu.Items.Add(prevItem);
      var quietMenu = new ToolStripMenuItem("Quiet hours");
      for (int i = 0; i < QuietKeys.Length; i++) {
        var key = QuietKeys[i]; var it = new ToolStripMenuItem(QuietNames[i]) { Checked = Quiet == key };
        it.Click += (s, e) => { Quiet = key; foreach (ToolStripMenuItem o in quietMenu.DropDownItems) o.Checked = o == s; };
        quietMenu.DropDownItems.Add(it);
      }
      menu.Items.Add(quietMenu);
      menu.Items.Add(Choice("Style", StyleKeys, StyleNames, () => Look, v => Look = v));
      menu.Items.Add(Choice("Text size", SizeKeys, SizeNames, () => TextSize, v => TextSize = v));
      panicItem.Click += (s, e) => TogglePanic();
      menu.Items.Add(panicItem);
      menu.Items.Add("Shortcuts (show / hide, panic)…", null, (s, e) => ShowShortcuts());
      menu.Items.Add(new ToolStripSeparator());
      menu.Items.Add("Reload", null, (s, e) => { if (web.CoreWebView2 != null) web.CoreWebView2.Reload(); });
      menu.Items.Add("Check for updates", null, (s, e) => CheckUpdates(true));
      menu.Items.Add("About Chats", null, (s, e) => ShowAbout());
      menu.Items.Add(new ToolStripSeparator());
      menu.Items.Add("Quit Chats", null, (s, e) => { quitting = true; Close(); });
      tray.ContextMenuStrip = menu;
      tray.Icon = App.AppIcon(); tray.Text = "Chats"; tray.Visible = true;
      tray.MouseClick += (s, e) => { if (e.Button == MouseButtons.Left) ShowMain(); };
      tray.BalloonTipClicked += (s, e) => {
        if (pendingUpdateUrl != null) { OpenInBrowser(pendingUpdateUrl); pendingUpdateUrl = null; } else ShowMain();
      };
      updateTimer.Interval = 30 * 1000;                                       // first check 30 s after start, then daily
      updateTimer.Tick += (s, e) => { updateTimer.Interval = 24 * 60 * 60 * 1000; CheckUpdates(false); };
      updateTimer.Start();
    }

    // ---------- memory guard ----------
    // Messenger's page can grow by gigabytes over a long day (one morning it reached 5 GB and starved the laptop).
    // Hidden: ask WebView2 to keep its memory low. Every minute: if the page's process is too big, reload Messenger
    // quietly (1.5 GB while you aren't using Chats, 3 GB even while you are). Never during a call.
    const long GuardIdleMB = 1536, GuardBusyMB = 3072;
    readonly System.Windows.Forms.Timer memTimer = new System.Windows.Forms.Timer { Interval = 60 * 1000 };
    int openCalls;
    DateTime lastGuardReload = DateTime.MinValue;
    bool InUse { get { return Visible && WindowState != FormWindowState.Minimized && Native.GetForegroundWindow() == Handle; } }
    void SetMemoryLevel() {
      try {
        if (web.CoreWebView2 == null) return;
        bool shown = Visible && WindowState != FormWindowState.Minimized;
        web.CoreWebView2.MemoryUsageTargetLevel = shown ? CoreWebView2MemoryUsageTargetLevel.Normal : CoreWebView2MemoryUsageTargetLevel.Low;
      } catch { }
    }
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); SetMemoryLevel(); }
    protected override void OnResize(EventArgs e) { base.OnResize(e); SetMemoryLevel(); }
    long PageMB() {
      long max = 0;
      try {
        foreach (var pi in web.CoreWebView2.Environment.GetProcessInfos()) {
          if (pi.Kind != CoreWebView2ProcessKind.Renderer) continue;
          try { using (var p = Process.GetProcessById(pi.ProcessId)) max = Math.Max(max, p.PrivateMemorySize64 / (1024 * 1024)); } catch { }
        }
      } catch { }
      return max;
    }
    void MemoryGuard() {
      if (web.CoreWebView2 == null || openCalls > 0 || restarting || quitting) return;
      if ((DateTime.Now - lastGuardReload).TotalMinutes < 10) return;      // never reload over and over
      long mb = PageMB(), test; bool busy = InUse;
      long limit = long.TryParse(Environment.GetEnvironmentVariable("CHATS_GUARD_MB"), out test) && test > 0 ? test : busy ? GuardBusyMB : GuardIdleMB;   // test override
      if (mb < limit) return;
      lastGuardReload = DateTime.Now;
      try { File.AppendAllText(Path.Combine(App.DataDir, "memory-guard.log"), DateTime.Now.ToString("yyyy-MM-dd HH:mm") + " reload at " + mb + " MB" + (busy ? " (in use)" : "") + Environment.NewLine); } catch { }
      try { web.CoreWebView2.Reload(); } catch { }
    }

    // After standby / screen off / lock, WebView2 can stop drawing: the page keeps working (panic, new messages) but the
    // window shows a frozen frame, so the shortcuts look dead. Hiding and re-showing the WebView makes it draw again.
    void Repaint() {
      if (web == null || web.CoreWebView2 == null || !Visible) return;
      try { web.Visible = false; web.Visible = true; } catch { }
      ApplyPanic();
    }
    // A long standby can leave WebView2 frozen for good (redraw tricks don't bring it back; a fresh start always does).
    // So after the screen was off 2+ minutes, or after real sleep, Chats restarts itself: same window, same hidden or
    // shown state, panic kept. Messenger just reloads.
    DateTime screenOffAt = DateTime.MinValue;
    bool restarting;
    public void StartInPanic() { panic = true; panicItem.Checked = true; }
    void SelfRestart() {
      if (restarting || quitting) return;
      restarting = true;
      try {
        var args = "--restart" + (Visible && WindowState != FormWindowState.Minimized ? "" : " --hidden") + (panic ? " --panic" : "");
        Process.Start(new ProcessStartInfo(Application.ExecutablePath, args) { UseShellExecute = false });
      } catch { restarting = false; LaterRepaint(); return; }
      quitting = true; Close();
    }

    void LaterRepaint() { try { BeginInvoke((Action)(() => { Repaint(); repaintTimer.Stop(); repaintTimer.Start(); })); } catch { } }
    readonly System.Windows.Forms.Timer repaintTimer = new System.Windows.Forms.Timer { Interval = 1500 };   // once more when the GPU has settled

    // Windows can refuse to let an app jump in front of the window you are typing in. Chats then stayed visible but
    // behind it, and every show/hide press counted as "show" again, so it never hid. Borrow the focus rights of the
    // window in front (AttachThreadInput), and if Windows still says no, at least pop Chats on top of the others.
    void ForceForeground() {
      if (Native.SetForegroundWindow(Handle) && Native.GetForegroundWindow() == Handle) return;
      IntPtr fg = Native.GetForegroundWindow(); int pid;
      uint fgThread = Native.GetWindowThreadProcessId(fg, out pid), me = Native.GetCurrentThreadId();
      bool attached = fgThread != 0 && fgThread != me && Native.AttachThreadInput(me, fgThread, true);
      try { Native.BringWindowToTop(Handle); Native.SetForegroundWindow(Handle); }
      finally { if (attached) Native.AttachThreadInput(me, fgThread, false); }
      if (Native.GetForegroundWindow() != Handle) { TopMost = true; TopMost = false; }
    }

    void ShowMain() {
      if (crtOff) { crtOff = false; Play(sndShow); Crt("on"); }   // before Show(): the page is never seen un-animated
      Show();
      if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
      Activate(); BringToFront();
      ForceForeground();
      Repaint();
      if (web.CoreWebView2 != null) web.Focus();
    }

    protected override void OnFormClosing(FormClosingEventArgs e) {
      SaveBounds();
      if (!quitting && e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Hide(); return; }   // close = keep running in tray
      tray.Visible = false;
      base.OnFormClosing(e);
    }

    protected override bool ProcessCmdKey(ref Message msg, Keys keyData) {
      if (keyData == (Keys.Control | Keys.Shift | Keys.S)) { soundsItem.PerformClick(); return true; }
      if (keyData == (Keys.Control | Keys.Q)) { quitting = true; Close(); return true; }
      return base.ProcessCmdKey(ref msg, keyData);
    }

    // Hyper border: same blue -> red gradient as the terminal (#2F6BFF -> #FF2E4D, 135deg)
    static readonly Color HyperBlue = Color.FromArgb(0x2F, 0x6B, 0xFF), HyperRed = Color.FromArgb(0xFF, 0x2E, 0x4D);
    protected override void OnPaintBackground(PaintEventArgs e) {
      var r = ClientRectangle; if (r.Width < 2 || r.Height < 2) return;
      using (var b = new LinearGradientBrush(r, HyperBlue, HyperRed, 45f)) e.Graphics.FillRectangle(b, r);
    }
    protected override void OnDpiChanged(DpiChangedEventArgs e) {
      base.OnDpiChanged(e); int bw = Math.Max(2, (int)Math.Round(2 * e.DeviceDpiNew / 96f)); Padding = new Padding(bw);
    }

    const int SC_ABOUT = 0xC002;
    protected override void WndProc(ref Message m) {
      if (m.Msg == 0x0218 && (int)m.WParam == 0x8013 && m.LParam != IntPtr.Zero) {   // WM_POWERBROADCAST / PBT_POWERSETTINGCHANGE
        int state = Marshal.ReadInt32(m.LParam, 20);                                     // 0 off, 1 on, 2 dimmed
        if (state == 0) { if (screenOffAt == DateTime.MinValue) screenOffAt = DateTime.Now; }
        else if (state == 1) {
          bool longOff = screenOffAt != DateTime.MinValue && (DateTime.Now - screenOffAt).TotalMinutes >= 2;
          screenOffAt = DateTime.MinValue;
          if (longOff) SelfRestart(); else LaterRepaint();
        }
      }
      if (m.Msg == 0x0312) {                                 // WM_HOTKEY
        if ((int)m.WParam == HK_SHOW) ToggleShow(); else if ((int)m.WParam == HK_PANIC) TogglePanic();
        return;
      }
      if (m.Msg == 0x112) {                                  // WM_SYSCOMMAND
        int id = (int)m.WParam;
        if (id == SC_ABOUT) { ShowAbout(); return; }
      }
      base.WndProc(ref m);
    }
    public void ShowAbout() { ShowMain(); new AboutForm().ShowDialog(this); }

    // default window size: 70% of the screen wide, 90% tall, centred, never bigger than the screen.
    static Rectangle Perfect(Rectangle wa) {
      int w = Math.Min(wa.Width, Math.Max(900, wa.Width * 70 / 100));
      int h = Math.Min(wa.Height, Math.Max(600, wa.Height * 90 / 100));
      return new Rectangle(wa.X + (wa.Width - w) / 2, wa.Y + (wa.Height - h) / 2, w, h);
    }
    // keep a saved window fully on its screen (resolution / scaling / monitor changes)
    void KeepOnScreen() {
      if (WindowState != FormWindowState.Normal) return;
      var wa = Screen.FromRectangle(Bounds).WorkingArea;
      if (wa.Contains(Bounds)) return;
      if (Width > wa.Width || Height > wa.Height) { Bounds = Perfect(wa); return; }
      Left = Math.Max(wa.Left, Math.Min(Left, wa.Right - Width));
      Top = Math.Max(wa.Top, Math.Min(Top, wa.Bottom - Height));
    }

    string BoundsFile { get { return Path.Combine(App.DataDir, "window.txt"); } }
    void LoadBounds() {
      StartPosition = FormStartPosition.Manual; Bounds = Perfect(Screen.PrimaryScreen.WorkingArea);
      Microsoft.Win32.SystemEvents.DisplaySettingsChanged += (s, e) => { try { BeginInvoke((Action)KeepOnScreen); } catch { } };
      Microsoft.Win32.SystemEvents.PowerModeChanged += (s, e) => { if (e.Mode == Microsoft.Win32.PowerModes.Resume) { try { BeginInvoke((Action)SelfRestart); } catch { } } };
      Microsoft.Win32.SystemEvents.SessionSwitch += (s, e) => { if (e.Reason == Microsoft.Win32.SessionSwitchReason.SessionUnlock) LaterRepaint(); };
      try {
        var p = File.ReadAllText(BoundsFile).Split(',');
        var r = new Rectangle(int.Parse(p[0]), int.Parse(p[1]), int.Parse(p[2]), int.Parse(p[3]));
        foreach (var sc in Screen.AllScreens) if (sc.WorkingArea.IntersectsWith(r)) { Bounds = r; KeepOnScreen(); break; }
        if (p.Length > 4 && p[4] == "max") WindowState = FormWindowState.Maximized;
      } catch { }
    }
    void SaveBounds() {
      try {
        var b = WindowState == FormWindowState.Normal ? Bounds : RestoreBounds;
        File.WriteAllText(BoundsFile, b.X + "," + b.Y + "," + b.Width + "," + b.Height + "," + (WindowState == FormWindowState.Maximized ? "max" : "normal"));
      } catch { }
    }
  }

  // A call window: same login/session as the main window (shared WebView2 environment).
  class CallForm : Form {
    public readonly WebView2 web = new WebView2();
    public CallForm(Rectangle main) {
      Text = "Chats call"; Icon = App.AppIcon(); BackColor = Color.Black; MinimumSize = new Size(360, 300);
      var wa = Screen.FromRectangle(main).WorkingArea;
      int w = Math.Min(wa.Width, Math.Max(640, wa.Width * 55 / 100)), h = Math.Min(wa.Height, Math.Max(480, wa.Height * 75 / 100));
      StartPosition = FormStartPosition.Manual; Bounds = new Rectangle(wa.X + (wa.Width - w) / 2, wa.Y + (wa.Height - h) / 2, w, h);
      web.Dock = DockStyle.Fill; web.DefaultBackgroundColor = Color.Black; Controls.Add(web);
    }
    protected override void OnHandleCreated(EventArgs e) {
      base.OnHandleCreated(e); int on = 1;
      if (Native.DwmSetWindowAttribute(Handle, 20, ref on, 4) != 0) Native.DwmSetWindowAttribute(Handle, 19, ref on, 4);
    }
    protected override void OnFormClosed(FormClosedEventArgs e) { web.Dispose(); base.OnFormClosed(e); }   // hang up
  }

  // Pick your own global shortcuts: click a box, press the keys. Backspace / Clear removes one.
  class ShortcutsForm : Form {
    public string ShowKey { get { return boxShow.Tag as string ?? ""; } }
    public string PanicKey { get { return boxPanic.Tag as string ?? ""; } }
    readonly TextBox boxShow, boxPanic;
    readonly Label hint;
    float S = 1f;
    int P(float v) { return (int)Math.Round(v * S); }
    public ShortcutsForm(string show, string panic) {
      Text = "Chats shortcuts"; FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = false; MinimizeBox = false;
      StartPosition = FormStartPosition.CenterScreen; TopMost = true; ShowInTaskbar = false; KeyPreview = false;
      using (var g0 = CreateGraphics()) S = g0.DpiX / 96f;
      BackColor = Color.FromArgb(18, 20, 24); ForeColor = Color.Gainsboro; Icon = App.AppIcon(); Font = new Font("Segoe UI", 9.5f);
      var intro = new Label { Text = "Global shortcuts work from any app. Click a box and press the keys you want\n(use Ctrl, Alt or Win with a key, e.g. Ctrl+Alt+K). Backspace clears it.",
        Location = new Point(P(16), P(14)), Size = new Size(P(440), P(40)), ForeColor = Color.Gray };
      Controls.Add(intro);
      boxShow = Row("Show / hide Chats", show, P(64));
      boxPanic = Row("Panic mode", panic, P(104));
      hint = new Label { Location = new Point(P(16), P(140)), Size = new Size(P(440), P(20)), ForeColor = Color.FromArgb(255, 120, 120) };
      Controls.Add(hint);
      var ok = Btn("Save", P(270), DialogResult.OK); var cancel = Btn("Cancel", P(368), DialogResult.Cancel);
      ok.FlatAppearance.BorderColor = Color.FromArgb(0, 200, 90);
      ok.Click += (s, e) => {
        if (ShowKey != "" && ShowKey == PanicKey) { hint.Text = "Show / hide and panic can't use the same keys."; DialogResult = DialogResult.None; }
      };
      AcceptButton = null; CancelButton = cancel;
      ClientSize = new Size(P(472), ok.Bottom + P(14));
    }
    Button Btn(string t, int x, DialogResult r) {
      var b = new Button { Text = t, DialogResult = r, FlatStyle = FlatStyle.Flat, ForeColor = Color.White, BackColor = Color.FromArgb(40, 44, 52),
        Size = new Size(P(88), P(30)), Location = new Point(x, P(168)) };
      Controls.Add(b); return b;
    }
    TextBox Row(string label, string val, int y) {
      Controls.Add(new Label { Text = label, Location = new Point(P(16), y + P(4)), Size = new Size(P(150), P(24)) });
      var box = new TextBox { Location = new Point(P(170), y), Size = new Size(P(200), P(26)), ReadOnly = true, ShortcutsEnabled = false,
        BackColor = Color.FromArgb(32, 35, 42), ForeColor = Color.FromArgb(0, 255, 102), Tag = val, Text = val == "" ? "Not set" : val, Cursor = Cursors.Hand };
      box.KeyDown += (s, e) => Record(box, e);
      box.GotFocus += (s, e) => {
        if ((box.Tag as string ?? "") == "") box.Text = "Press keys…";
        box.BeginInvoke((Action)(() => { box.SelectionStart = box.Text.Length; box.SelectionLength = 0; }));   // no blue select-all
      };
      box.LostFocus += (s, e) => { var v = box.Tag as string ?? ""; box.Text = v == "" ? "Not set" : v; };
      Controls.Add(box);
      var clear = new Button { Text = "Clear", FlatStyle = FlatStyle.Flat, ForeColor = Color.Gainsboro, BackColor = Color.FromArgb(40, 44, 52),
        Location = new Point(P(380), y - P(1)), Size = new Size(P(76), P(28)), TabStop = false };
      clear.Click += (s, e) => { box.Tag = ""; box.Text = "Not set"; hint.Text = ""; };
      Controls.Add(clear);
      return box;
    }
    void Record(TextBox box, KeyEventArgs e) {
      e.SuppressKeyPress = true; e.Handled = true;
      var k = e.KeyCode;
      if (k == Keys.Back || k == Keys.Delete) { box.Tag = ""; box.Text = "Press keys…"; return; }
      if (k == Keys.Tab || k == Keys.Escape) return;
      bool win = Native.GetKeyState(0x5B) < 0 || Native.GetKeyState(0x5C) < 0;
      string mods = (e.Control ? "Ctrl+" : "") + (e.Alt ? "Alt+" : "") + (e.Shift ? "Shift+" : "") + (win ? "Win+" : "");
      if (k == Keys.ControlKey || k == Keys.Menu || k == Keys.ShiftKey || k == Keys.LWin || k == Keys.RWin) { box.Text = mods + "…"; return; }
      if (!e.Control && !e.Alt && !win) { hint.Text = "Add Ctrl, Alt or Win, so normal typing doesn't trigger it."; return; }
      var v = mods + k.ToString(); int m, vk;
      if (!MainForm.ParseHotkey(v, out m, out vk)) { hint.Text = "That key can't be used."; return; }
      box.Tag = v; box.Text = v; hint.Text = "";
    }
    protected override bool ProcessDialogKey(Keys keyData) {      // let Alt+letter and Enter reach the box instead of the dialog
      if (ActiveControl is TextBox && keyData != Keys.Tab && keyData != (Keys.Shift | Keys.Tab) && keyData != Keys.Escape) return false;
      return base.ProcessDialogKey(keyData);
    }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); int on = 1; Native.DwmSetWindowAttribute(Handle, 20, ref on, 4); }
  }

  class AboutForm : Form {
    public AboutForm() {
      Text = "About Chats"; FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = false; MinimizeBox = false;
      StartPosition = FormStartPosition.CenterParent;
      using (var g0 = CreateGraphics()) S = g0.DpiX / 96f;
      ClientSize = new Size(P(420), P(400));
      BackColor = Color.FromArgb(18, 20, 24); ForeColor = Color.Gainsboro; Icon = App.AppIcon(); ShowInTaskbar = false;
      var pic = new PictureBox { Image = Image.FromStream(App.Res("icon-256.png")), SizeMode = PictureBoxSizeMode.Zoom, Size = new Size(P(96), P(96)), Location = new Point(P(162), P(20)) };
      Controls.Add(pic);
      int y = P(124);
      y = Line("Chats", 16, FontStyle.Bold, Color.White, y);
      y = Line("Version " + App.Version, 9, FontStyle.Regular, Color.Gray, y) + P(8);
      y = Line("A lightweight, dark-only Windows app for your Facebook Messenger chats.", 9.5f, FontStyle.Regular, Color.Gainsboro, y);
      y = Line("WebView2 (Edge engine built into Windows) · no bundled browser", 8.5f, FontStyle.Regular, Color.Gray, y) + P(6);
      y = Line("Stays logged in · notifications · taskbar unread badge\nPhotos, files and calls · links open in your browser", 8.5f, FontStyle.Regular, Color.Gray, y) + P(6);
      y = Line("Close the window to keep it in the tray · Ctrl+Q to quit\nCtrl+R reload · Ctrl+Shift+S sounds\n" + HotkeyLine(), 8.5f, FontStyle.Regular, Color.DimGray, y) + P(10);
      y = Line("Created by aning with the help of Claude", 9.5f, FontStyle.Bold, Color.FromArgb(0, 255, 102), y);
      var kofi = new LinkLabel { Text = "☕ Enjoying Chats? Buy me a coffee on Ko-fi", Font = new Font("Segoe UI", 9f), AutoSize = false,
        TextAlign = ContentAlignment.TopCenter, Width = P(400), Height = P(22), Left = P(10), Top = y + P(4),
        LinkColor = Color.FromArgb(255, 94, 91), ActiveLinkColor = Color.White, VisitedLinkColor = Color.FromArgb(255, 94, 91), LinkBehavior = LinkBehavior.HoverUnderline };
      kofi.LinkClicked += (s, e) => { try { Process.Start(new ProcessStartInfo(App.KofiUrl) { UseShellExecute = true }); } catch { } };
      Controls.Add(kofi); y = kofi.Bottom;
      y = Line("Not affiliated with Meta. Messenger is a trademark of Meta Platforms, Inc.", 7.5f, FontStyle.Regular, Color.DimGray, y + P(4));
      var ok = new Button { Text = "OK", DialogResult = DialogResult.OK, FlatStyle = FlatStyle.Flat, ForeColor = Color.White, BackColor = Color.FromArgb(40, 44, 52), Size = new Size(P(80), P(28)), Location = new Point(P(170), Math.Max(P(360), y + P(16))) };
      ClientSize = new Size(P(420), ok.Bottom + P(12));
      ok.FlatAppearance.BorderColor = Color.FromArgb(0, 200, 90);
      Controls.Add(ok); AcceptButton = ok;
    }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); int on = 1; Native.DwmSetWindowAttribute(Handle, 20, ref on, 4); }
    static string HotkeyLine() {
      string a = MainForm.GetHotkey(MainForm.HK_SHOW), b = MainForm.GetHotkey(MainForm.HK_PANIC);
      if (a == "" && b == "") return "Set show / hide and panic shortcuts in the tray menu > Shortcuts…";
      return (a == "" ? "" : a + " show / hide") + (a != "" && b != "" ? " · " : "") + (b == "" ? "" : b + " panic") + " (from any app)";
    }
    float S = 1f;
    int P(float v) { return (int)Math.Round(v * S); }
    int Line(string text, float size, FontStyle style, Color c, int y) {
      var l = new Label { Text = text, Font = new Font("Segoe UI", size, style), ForeColor = c, AutoSize = false, TextAlign = ContentAlignment.TopCenter, Width = P(400), Left = P(10), Top = y };
      using (var g = CreateGraphics()) l.Height = (int)Math.Ceiling(g.MeasureString(text, l.Font, P(400)).Height) + 2;
      Controls.Add(l); return y + l.Height;
    }
  }

  // Tiny JSON string reader for {"n":"..","d":..} messages (no extra dependency).
  static class Json {
    public static string Str(string json, string key) {
      var m = Regex.Match(json ?? "", "\"" + Regex.Escape(key) + "\"\\s*:\\s*\"((?:[^\"\\\\]|\\\\.)*)\"");
      return m.Success ? Regex.Unescape(m.Groups[1].Value) : "";
    }
  }

  static class Native {
    [DllImport("user32.dll")] public static extern IntPtr RegisterPowerSettingNotification(IntPtr h, ref Guid g, int flags);
    [DllImport("winmm.dll", CharSet = CharSet.Unicode)] public static extern int mciSendString(string cmd, System.Text.StringBuilder ret, int len, IntPtr cb);
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct NOTIFYICONDATA {
      public int cbSize; public IntPtr hWnd; public int uID; public int uFlags; public int uCallbackMessage; public IntPtr hIcon;
      [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string szTip;
      public int dwState; public int dwStateMask;
      [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string szInfo;
      public int uTimeoutOrVersion;
      [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string szInfoTitle;
      public int dwInfoFlags; public Guid guidItem; public IntPtr hBalloonIcon;
    }
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern bool Shell_NotifyIcon(int msg, ref NOTIFYICONDATA data);
    [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr ctx);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out int pid);
    [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
    [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
    [DllImport("user32.dll")] public static extern bool RegisterHotKey(IntPtr hWnd, int id, int mods, int vk);
    [DllImport("user32.dll")] public static extern bool UnregisterHotKey(IntPtr hWnd, int id);
    [DllImport("user32.dll")] public static extern short GetKeyState(int vk);
    [DllImport("user32.dll")] public static extern IntPtr GetSystemMenu(IntPtr hWnd, bool revert);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern bool AppendMenu(IntPtr hMenu, int flags, IntPtr id, string text);
    [DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);
    [StructLayout(LayoutKind.Sequential)] struct FLASHWINFO { public uint cbSize; public IntPtr hwnd; public uint dwFlags; public uint uCount; public uint dwTimeout; }
    [DllImport("user32.dll")] static extern bool FlashWindowEx(ref FLASHWINFO fi);
    public static void Flash(IntPtr h) {
      var fi = new FLASHWINFO { hwnd = h, dwFlags = 2 | 12, uCount = 3 };   // FLASHW_TRAY | FLASHW_TIMERNOFG
      fi.cbSize = (uint)Marshal.SizeOf(fi); FlashWindowEx(ref fi);
    }
  }

  static class Taskbar {
    [ComImport, Guid("56FDF344-FD6D-11d0-958A-006097C9A090")] public class TaskbarList { }
    [ComImport, Guid("ea1afb91-9e28-4b86-90e9-9e9f8a5eefaf"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface ITaskbarList3 {
      void HrInit(); void AddTab(IntPtr h); void DeleteTab(IntPtr h); void ActivateTab(IntPtr h); void SetActiveAlt(IntPtr h);
      void MarkFullscreenWindow(IntPtr h, [MarshalAs(UnmanagedType.Bool)] bool f);
      void SetProgressValue(IntPtr h, ulong done, ulong total); void SetProgressState(IntPtr h, int flags);
      void RegisterTab(IntPtr tab, IntPtr main); void UnregisterTab(IntPtr tab); void SetTabOrder(IntPtr tab, IntPtr before);
      void SetTabActive(IntPtr tab, IntPtr main, uint reserved);
      void ThumbBarAddButtons(IntPtr h, uint n, IntPtr b); void ThumbBarUpdateButtons(IntPtr h, uint n, IntPtr b); void ThumbBarSetImageList(IntPtr h, IntPtr il);
      void SetOverlayIcon(IntPtr h, IntPtr icon, [MarshalAs(UnmanagedType.LPWStr)] string desc);
      void SetThumbnailTooltip(IntPtr h, [MarshalAs(UnmanagedType.LPWStr)] string tip); void SetThumbnailClip(IntPtr h, IntPtr rect);
    }
  }
}
