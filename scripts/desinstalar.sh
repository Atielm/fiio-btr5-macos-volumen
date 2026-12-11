#!/bin/sh
# Undoes instalar.sh: sends audio straight to the BTR5 again and removes Proxy Audio Device.
# The BTR5 keeps 48 kHz / 32 bit; to go back: swift tools/set_format.swift "<UID>" 44100 16
set -eu
cd "$(dirname "$0")/.."

btr5=$(swift tools/coreaudio_probe.swift "BTR5" 2>/dev/null | awk -F': ' '/  UID:/ {u=$2} /  transport: usb/ && u {print u; exit}')
if [ -n "$btr5" ]; then
  swift tools/set_output.swift "$btr5"
else
  echo "BTR5 no conectado: macOS elegirá otra salida."
fi

label=io.github.atielm.fiio-btr5-agent
launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$label.plist"
rm -rf "$HOME/Library/Application Support/fiio-btr5"

if brew list --cask proxy-audio-device >/dev/null 2>&1; then
  brew uninstall --cask proxy-audio-device
fi
echo "Reiniciando Core Audio (pide tu clave; el sonido se corta unos segundos)"
sudo killall coreaudiod
echo "Listo. El volumen vuelve a controlarse solo desde el BTR5."
