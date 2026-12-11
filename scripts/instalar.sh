#!/bin/sh
# Gives a FiiO BTR5 (USB) keyboard volume and mute on macOS through Proxy Audio Device, at 48 kHz / 32 bit.
# Safe to run again: it skips what is already installed and re-applies the settings.
# Needs Homebrew, the BTR5 plugged in by USB-C, and the admin password once (Core Audio restart).
set -eu
cd "$(dirname "$0")/.."

uid_of() {  # UID of the first USB output whose name contains $1 (USB only: the proxy may be named after it)
  swift tools/coreaudio_probe.swift "$1" 2>/dev/null | awk -F': ' '/  UID:/ {u=$2} /  transport: usb/ && u {print u; exit}'
}

echo "1/5 Proxy Audio Device"
if brew list --cask proxy-audio-device >/dev/null 2>&1; then
  echo "    ya instalado"
else
  brew install --cask proxy-audio-device
  echo "    reiniciando Core Audio (pide tu clave; el sonido se corta unos segundos)"
  sudo killall coreaudiod
  sleep 3
fi

echo "2/5 Buscando el FiiO BTR5"
btr5=$(uid_of "BTR5")
[ -n "$btr5" ] || { echo "    No encuentro el BTR5. Conéctalo por USB-C y vuelve a correr este script."; exit 1; }
echo "    $btr5"

echo "3/5 Proxy \"FiiO BTR5 · volumen\" -> BTR5, 48 kHz / 32 bit"
swift tools/proxy_config.swift "outputDevice=$btr5" outputDeviceHideWhenUnavailable=1 outputDeviceBufferFrameSize=512 \
  "deviceName=FiiO BTR5 · volumen"
swift tools/set_format.swift "$btr5" 48000 32
swift tools/set_format.swift ProxyAudioDevice_UID 48000

echo "4/5 Salida del Mac = FiiO BTR5 · volumen, al 50 %"
swift tools/set_output.swift ProxyAudioDevice_UID 0.5

echo "5/5 Agente: sigue al BTR5 si lo cambias de puerto USB-C"
# Each USB port gives the BTR5 another UID; the agent re-targets the proxy (tools/btr5_agent.swift).
label=io.github.atielm.fiio-btr5-agent
bin="$HOME/Library/Application Support/fiio-btr5/btr5_agent"
plist="$HOME/Library/LaunchAgents/$label.plist"
mkdir -p "$(dirname "$bin")" "$(dirname "$plist")"
swiftc -O tools/btr5_agent.swift -o "$bin"
cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key><array><string>$bin</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$HOME/Library/Logs/fiio-btr5-agent.log</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/fiio-btr5-agent.log</string>
</dict>
</plist>
PLIST
launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$plist"
echo "    activo (registro en ~/Library/Logs/fiio-btr5-agent.log)"

echo "Listo. Usa las teclas de volumen y mute del Mac."
echo "Deja el volumen del BTR5 fijo en un nivel en que el Mac al 100 % sea lo más fuerte que usarías."
