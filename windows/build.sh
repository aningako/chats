#!/bin/bash
# Build Chats for Windows from WSL on a Windows machine: csc.exe (.NET Framework 4.x, in-box) + WebView2 SDK from NuGet,
# then the Inno Setup installer and a portable zip.  Created by aning with the help of Claude.
#   WIN_DIR  Windows-side build folder (default C:\Users\<you>\chats-build) - csc/ISCC can't use \\wsl$ paths
set -e; cd "$(dirname "$0")"
python3 ../tools/gen-theme.py
VER=1.4.10
WINUSER=$(/mnt/c/Windows/System32/cmd.exe /c "echo %USERNAME%" 2>/dev/null | tr -d '\r')
WIN=${WIN_DIR:-/mnt/c/Users/$WINUSER/chats-build}
CSC=/mnt/c/Windows/Microsoft.NET/Framework64/v4.0.30319/csc.exe
ISCC="/mnt/c/Users/$WINUSER/AppData/Local/Programs/Inno Setup 6/ISCC.exe"
[ -f "$ISCC" ] || ISCC="/mnt/c/Program Files (x86)/Inno Setup 6/ISCC.exe"

# WebView2 SDK (latest stable from NuGet, cached in packages/)
if [ ! -f packages/webview2/VERSION ]; then
  V=$(curl -s https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/index.json |
      python3 -c 'import json,sys; print([v for v in json.load(sys.stdin)["versions"] if "-" not in v][-1])')
  mkdir -p packages/webview2
  curl -sL -o packages/wv2.nupkg "https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/$V/microsoft.web.webview2.$V.nupkg"
  unzip -q -o packages/wv2.nupkg -d packages/webview2 && echo "$V" > packages/webview2/VERSION
fi
echo "WebView2 SDK $(cat packages/webview2/VERSION)"
LIB=$(ls -d packages/webview2/lib/net4* | sort | tail -1)
LOADER=packages/webview2/runtimes/win-x64/native/WebView2Loader.dll

rm -rf "$WIN"; mkdir -p "$WIN/out"
cp Chats.cs chats.iss chats.ico icon-256.png js/*.js ../assets/panic.js ../assets/crt.js ../assets/theme.js ../assets/receive.wav ../assets/send.wav ../assets/crt-off.wav ../assets/crt-on.wav ../assets/panic-on.wav ../assets/panic-off.wav "$WIN/"
cp "$LIB/Microsoft.Web.WebView2.Core.dll" "$LIB/Microsoft.Web.WebView2.WinForms.dll" "$WIN/"
cp "$LIB/Microsoft.Web.WebView2.Core.dll" "$LIB/Microsoft.Web.WebView2.WinForms.dll" "$LOADER" "$WIN/out/"
cd "$WIN"
"$CSC" /nologo /target:winexe /optimize+ /platform:x64 /out:out\\Chats.exe /win32icon:chats.ico \
  /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:Microsoft.Web.WebView2.Core.dll /r:Microsoft.Web.WebView2.WinForms.dll \
  /resource:bridge.js /resource:chatonly.js /resource:dark.js /resource:send.js \
  /resource:blur.js /resource:panic.js /resource:crt.js /resource:theme.js /resource:receive.wav /resource:send.wav /resource:crt-off.wav /resource:crt-on.wav /resource:panic-on.wav /resource:panic-off.wav /resource:icon-256.png Chats.cs
"$ISCC" /Q chats.iss
mkdir -p dist; (cd out && zip -q -r "../dist/Chats-windows-portable-v$VER.zip" .)
ls -la dist
