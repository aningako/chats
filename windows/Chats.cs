// Chats for Windows: a lightweight, dark-only app for Facebook Messenger chats (WebView2 = the Edge engine built into Windows).
// Chats only, tray icon (close keeps it running), notifications, send/receive sounds, taskbar unread badge.
// Created by aning with the help of Claude.  Build: windows/build.sh (csc.exe from .NET Framework 4.x, C# 5).
using System;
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
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

[assembly: AssemblyTitle("Chats")]
[assembly: AssemblyProduct("Chats")]
[assembly: AssemblyDescription("Lightweight dark-only app for Facebook Messenger chats")]
[assembly: AssemblyCopyright("Created by aning with the help of Claude")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

namespace Chats {
  static class App {
    public const string Version = "1.0.0";
    public static readonly string DataDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Chats");

    [STAThread]
    static void Main(string[] args) {
      bool first;
      using (var mutex = new Mutex(true, @"Local\Chats-aning-single", out first)) {
        var showEvent = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\Chats-aning-show");
        if (!first) { showEvent.Set(); return; }          // already running: bring that window to front
        Directory.CreateDirectory(DataDir);
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        bool hidden = Array.IndexOf(args, "--hidden") >= 0;  // "start with Windows" starts in the tray
        var form = new MainForm(hidden, showEvent);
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
    readonly SoundPlayer sndReceive, sndSend;
    readonly bool startHidden;
    bool quitting;
    int lastUnread;
    DateTime lastReceive = DateTime.MinValue;
    Taskbar.ITaskbarList3 taskbar;

    public MainForm(bool hidden, EventWaitHandle showEvent) {
      startHidden = hidden;
      Text = "Chats"; Icon = App.AppIcon();
      BackColor = Color.Black; MinimumSize = new Size(420, 500);
      LoadBounds();
      web.Dock = DockStyle.Fill; web.DefaultBackgroundColor = Color.Black;
      Controls.Add(web);
      sndReceive = new SoundPlayer(App.Res("receive.wav")); sndReceive.Load();
      sndSend = new SoundPlayer(App.Res("send.wav")); sndSend.Load();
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
      int on = 1;                                           // dark title bar (Windows 10 2004+ / 11)
      if (Native.DwmSetWindowAttribute(Handle, 20, ref on, 4) != 0) Native.DwmSetWindowAttribute(Handle, 19, ref on, 4);
      try { taskbar = (Taskbar.ITaskbarList3)new Taskbar.TaskbarList(); taskbar.HrInit(); } catch { taskbar = null; }
    }

    async void InitWeb() {
      try {
        var opts = new CoreWebView2EnvironmentOptions("--autoplay-policy=no-user-gesture-required");
        var env = await CoreWebView2Environment.CreateAsync(null, Path.Combine(App.DataDir, "WebView2"), opts);
        await web.EnsureCoreWebView2Async(env);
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
      foreach (var js in new[] { "bridge.js", "chatonly.js", "dark.js", "send.js" })
        await core.AddScriptToExecuteOnDocumentCreatedAsync(App.ResText(js));
      core.WebMessageReceived += OnMessage;
      core.NavigationStarting += OnNavigating;
      core.NewWindowRequested += OnNewWindow;
      core.PermissionRequested += OnPermission;
      core.DocumentTitleChanged += (s, e) => UpdateBadge(core.DocumentTitle);
      core.Navigate(ChatHome);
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

    void OnNewWindow(object s, CoreWebView2NewWindowRequestedEventArgs e) {
      e.Handled = true;
      Uri u;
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
        Received();
        tray.ShowBalloonTip(5000, string.IsNullOrEmpty(title) ? "New message" : title, string.IsNullOrEmpty(body) ? " " : body, ToolTipIcon.None);
      }
    }

    void Received() {
      if ((DateTime.Now - lastReceive).TotalSeconds < 1.5) return;   // notification + unread bump = one chime
      lastReceive = DateTime.Now;
      Play(sndReceive);
      if (!ContainsFocus) Native.Flash(Handle);
    }

    bool SoundsOn {
      get { return !File.Exists(Path.Combine(App.DataDir, "sounds-off")); }
      set { var f = Path.Combine(App.DataDir, "sounds-off"); if (value) File.Delete(f); else File.WriteAllText(f, "off"); }
    }
    void Play(SoundPlayer p) { if (SoundsOn) try { p.Play(); } catch { } }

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
      menu.Items.Add("Open Chats", null, (s, e) => ShowMain());
      soundsItem.Checked = SoundsOn;
      soundsItem.Click += (s, e) => { SoundsOn = !SoundsOn; soundsItem.Checked = SoundsOn; if (SoundsOn) Play(sndSend); };
      menu.Items.Add(soundsItem);
      menu.Items.Add("Reload", null, (s, e) => { if (web.CoreWebView2 != null) web.CoreWebView2.Reload(); });
      menu.Items.Add("About Chats", null, (s, e) => new AboutForm().ShowDialog(this));
      menu.Items.Add(new ToolStripSeparator());
      menu.Items.Add("Quit Chats", null, (s, e) => { quitting = true; Close(); });
      tray.ContextMenuStrip = menu;
      tray.Icon = App.AppIcon(); tray.Text = "Chats"; tray.Visible = true;
      tray.MouseClick += (s, e) => { if (e.Button == MouseButtons.Left) ShowMain(); };
      tray.BalloonTipClicked += (s, e) => ShowMain();
    }

    void ShowMain() {
      Show();
      if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
      Activate(); BringToFront();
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

    string BoundsFile { get { return Path.Combine(App.DataDir, "window.txt"); } }
    void LoadBounds() {
      StartPosition = FormStartPosition.CenterScreen; Size = new Size(1100, 760);
      try {
        var p = File.ReadAllText(BoundsFile).Split(',');
        var r = new Rectangle(int.Parse(p[0]), int.Parse(p[1]), int.Parse(p[2]), int.Parse(p[3]));
        foreach (var sc in Screen.AllScreens) if (sc.WorkingArea.IntersectsWith(r)) { StartPosition = FormStartPosition.Manual; Bounds = r; break; }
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

  class AboutForm : Form {
    public AboutForm() {
      Text = "About Chats"; FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = false; MinimizeBox = false;
      StartPosition = FormStartPosition.CenterParent; ClientSize = new Size(420, 400);
      BackColor = Color.FromArgb(18, 20, 24); ForeColor = Color.Gainsboro; Icon = App.AppIcon(); ShowInTaskbar = false;
      var pic = new PictureBox { Image = Image.FromStream(App.Res("icon-256.png")), SizeMode = PictureBoxSizeMode.Zoom, Size = new Size(96, 96), Location = new Point(162, 20) };
      Controls.Add(pic);
      int y = 124;
      y = Line("Chats", 16, FontStyle.Bold, Color.White, y);
      y = Line("Version " + App.Version, 9, FontStyle.Regular, Color.Gray, y) + 8;
      y = Line("A lightweight, dark-only Windows app for your Facebook Messenger chats.", 9.5f, FontStyle.Regular, Color.Gainsboro, y);
      y = Line("WebView2 (Edge engine built into Windows) · no bundled browser", 8.5f, FontStyle.Regular, Color.Gray, y) + 6;
      y = Line("Stays logged in · notifications · taskbar unread badge\nPhotos, files and calls · links open in your browser", 8.5f, FontStyle.Regular, Color.Gray, y) + 6;
      y = Line("Close the window to keep it in the tray · Ctrl+Q to quit\nCtrl+R reload · Ctrl+Shift+S sounds on/off", 8.5f, FontStyle.Regular, Color.DimGray, y) + 10;
      y = Line("Created by aning with the help of Claude", 9.5f, FontStyle.Bold, Color.FromArgb(0, 255, 102), y);
      Line("Not affiliated with Meta. Messenger is a trademark of Meta Platforms, Inc.", 7.5f, FontStyle.Regular, Color.DimGray, y + 4);
      var ok = new Button { Text = "OK", DialogResult = DialogResult.OK, FlatStyle = FlatStyle.Flat, ForeColor = Color.White, BackColor = Color.FromArgb(40, 44, 52), Size = new Size(80, 28), Location = new Point(170, 360) };
      ok.FlatAppearance.BorderColor = Color.FromArgb(0, 200, 90);
      Controls.Add(ok); AcceptButton = ok;
    }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); int on = 1; Native.DwmSetWindowAttribute(Handle, 20, ref on, 4); }
    int Line(string text, float size, FontStyle style, Color c, int y) {
      var l = new Label { Text = text, Font = new Font("Segoe UI", size, style), ForeColor = c, AutoSize = false, TextAlign = ContentAlignment.TopCenter, Width = 400, Left = 10, Top = y };
      using (var g = CreateGraphics()) l.Height = (int)Math.Ceiling(g.MeasureString(text, l.Font, 400).Height) + 2;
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
