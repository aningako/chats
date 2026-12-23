<p align="center"><img src="assets/icon-1024.png" width="128" alt="Chats icon"></p>

<h1 align="center">Chats</h1>
<p align="center">A lightweight, dark-only desktop app for your Facebook Messenger chats.<br>
<b>macOS</b> · <b>Windows</b></p>
<p align="center"><a href="https://ko-fi.com/aningako"><img src="https://img.shields.io/badge/Ko--fi-Buy%20me%20a%20coffee-FF5E5B?logo=kofi&logoColor=white" alt="Buy me a coffee on Ko-fi"></a></p>

---

The official Messenger desktop app is gone, and a Messenger tab in Chrome eats memory. **Chats** is a small native window around Messenger's own website, using the web engine your OS already has (WebKit on macOS, WebView2 on Windows). There's no bundled browser, so it starts fast and stays light: around **150–400 MB**, about half of a Chrome tab.

## Features

- 🌑 **Dark mode only**: dark window, dark chats, even a dark login page
- 💬 **Chats only**: no feed, Reels or Marketplace. Other Facebook links open in your browser.
- 🔔 **Native notifications** when a message arrives and the window isn't in front
- 🔊 **Sound effects**: a soft chime when you receive, a quick blip and a green glow when you send (toggle with ⇧⌘S), and a TV power-off / power-on with encrypt / decrypt chatter when you hide or show Chats with your shortcut
- 🎚️ **Volume**: 100 / 75 / 50 / 25% for all Chats sounds, including your own (tray / View menu → **Volume**)
- 🎵 **Your own sounds**: tray / View menu → **Open sounds folder**, drop in `receive.mp3` / `send.mp3` / `hide.mp3` / `show.mp3` / `panic-on.mp3` / `panic-off.mp3` (or `.wav`) and they're used right away. Delete them to get the built-in sounds back.
- 🔴 **Unread badge** on the Dock icon
- 🔒 **Stays logged in**. You sign in on Facebook's own page, and the app never sees your password.
- 📎 Photos, files, downloads, voice and video calls
- 🫥 **Never misses a message**: ⌘Q and the close button keep it running in the background. **⌥⌘Q** quits completely.
- 🚀 **Opens at login**, hidden in the background. Turn it off under **Chats → Open at Login**.

## Download

Get the latest version from **[Releases](../../releases/latest)**.

### macOS (12 Monterey or newer, Intel and Apple Silicon)

1. Download `Chats-mac-v1.4.11.zip` and unzip it.
2. Drag **Chats.app** into your **Applications** folder.
3. The app isn't notarized by Apple, so the first time, **right-click Chats.app → Open → Open**.
   If macOS says it's damaged, run: `xattr -dr com.apple.quarantine /Applications/Chats.app`

### Windows (10 or 11, 64-bit)

1. Download `Chats-windows-setup-v1.4.9.exe` and run it. It installs just for you, so no admin rights are needed.
2. The installer isn't code-signed. If SmartScreen shows "Windows protected your PC", click **More info → Run anyway**.
3. Tick **Start Chats when Windows starts** in the installer if you want it waiting in the tray after every boot.

Prefer no installer? Unzip `Chats-windows-portable-v1.4.9.zip` anywhere and run `Chats.exe`.

Chats uses the Microsoft Edge WebView2 Runtime, which Windows 10 and 11 already include. On Windows, the close button sends Chats to the tray (next to the clock) so notifications keep coming. Right-click the tray icon to quit.

## Tips

- **Hide your online status:** in Chats, click **⋯** next to "Chats" → **Preferences** → turn off **Active Status**.
- **Double sound on new messages?** Turn off **Message sounds** in Messenger's settings and keep the app's chime.
- **Shortcuts (macOS):** ⌘Q close (keeps notifications) · ⌥⌘Q quit completely · ⌘R reload · ⌘+ / ⌘− zoom · ⌘0 actual size · ⇧⌘S sounds on/off
- **Shortcuts (Windows):** close button = hide to tray (keeps notifications) · Ctrl+Q quit completely · Ctrl+Shift+S sounds on/off
- 🙈 **Private notifications**: pop-ups show who messaged you, not what they said (turn message text on in the menu if you want it)
- ⌨️ **Global hotkeys**: pick your own keys in **Shortcuts…** (Windows: tray menu · Mac: Chats menu) to show or hide Chats from any app, with a decrypt effect: your chats scramble into green code and power off like an old CRT, then decrypt back when you bring it up. No shortcut is set until you choose one.
- 🟩 **Panic mode**: covers your chats with Matrix rain and mutes everything, with its own alarm and all-clear sounds. Turn it on from the menu or with your own panic shortcut (set it in **Shortcuts…**), and the same way again to come back.
- 🌙 **Quiet hours**: no pop-ups or sounds at night, during work hours, or until you turn it off. The unread badge still counts.
- ⬆️ **Update check**: once a day Chats looks for a new release and lets you know
- 🎨 **Its own look**: Inter for messages, JetBrains Mono for names and times, and your bubbles in a blue→red gradient that flows down the screen. Switch to **Full mono** (green), **Console** or **Messenger default** under **Style**, and pick **Small / Normal / Large** text.
- 🖥️ **Console style**: chat like you're in a terminal session. No bubbles: your lines start with a green `>`, theirs with `<`, the date separators look like `── Wed 7:53 AM ──`, the message box is a bare `me@chats:~$` prompt (its buttons slide in when you hover it), and faint CRT scanlines run over the chat.
- 🎯 **Focus**: open a chat and the chat list shrinks to a strip of profile pictures, so the conversation gets the whole window. Hover the strip to slide the full list out. Always on, in every style.
- 🫣 **Privacy blur**: chats blur when the window isn't focused, so no one reads over your shoulder, in every style
- **Both apps:** blue→red gradient window border, calls open in their own Chats window.
- **Windows:** About Chats is in the tray menu and the title-bar menu (right-click the title bar).

## Build from source

**macOS:** needs Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/aningako/chats.git
cd chats/mac && ./build.sh      # builds a universal Chats.app, installs it to ~/Applications
```

The icon and sounds are generated from code at build time (`icon.swift`, `gen-sounds.swift`, `tools/gen-crt-sounds.py`), with no third-party assets.

## Privacy

Chats has no servers, analytics or tracking. It talks only to Facebook and Messenger, exactly like your browser does. Your login is stored by the system web engine on your own machine.

## Disclaimer

Chats is an unofficial app. It is **not affiliated with, endorsed by or sponsored by Meta Platforms, Inc.** Facebook and Messenger are trademarks of Meta Platforms, Inc.

## License

[MIT](LICENSE)

---

<p align="center">Created by aning with the help of Claude<br>
☕ Enjoying Chats? <a href="https://ko-fi.com/aningako">Buy me a coffee on Ko-fi</a></p>

## Fonts

Chats bundles [Inter](https://github.com/rsms/inter) and [JetBrains Mono](https://github.com/JetBrains/JetBrainsMono), both under the SIL Open Font License 1.1. The licenses are in `assets/fonts/`.
