#!/bin/sh
# Gives a FiiO BTR5 (USB) keyboard volume and mute on macOS through Proxy Audio Device, at 48 kHz / 32 bit.
# Safe to run again: it skips what is already installed and re-applies the settings.
# Needs Homebrew, the BTR5 plugged in by USB-C, and the admin password once (Core Audio restart).
set -eu
cd "$(dirname "$0")/.."

uid_of() {  # Core Audio UID of the first output device whose name contains $1
  swift tools/coreaudio_probe.swift "$1" 2>/dev/null | awk -F': ' '/  UID:/ {print $2; exit}'
}

echo "1/4 Proxy Audio Device"
if brew list --cask proxy-audio-device >/dev/null 2>&1; then
  echo "    ya instalado"
else
  brew install --cask proxy-audio-device
  echo "    reiniciando Core Audio (pide tu clave; el sonido se corta unos segundos)"
  sudo killall coreaudiod
  sleep 3
fi

echo "2/4 Buscando el FiiO BTR5"
btr5=$(uid_of "BTR5")
[ -n "$btr5" ] || { echo "    No encuentro el BTR5. Conéctalo por USB-C y vuelve a correr este script."; exit 1; }
echo "    $btr5"

echo "3/4 Proxy -> BTR5, 48 kHz / 32 bit"
swift tools/proxy_config.swift "outputDevice=$btr5" outputDeviceHideWhenUnavailable=1 outputDeviceBufferFrameSize=512
swift tools/set_format.swift "$btr5" 48000 32
swift tools/set_format.swift ProxyAudioDevice_UID 48000

echo "4/4 Salida del Mac = Proxy Audio Device, volumen 50 %"
swift tools/set_output.swift ProxyAudioDevice_UID 0.5

echo "Listo. Usa las teclas de volumen y mute del Mac."
echo "Deja el volumen del BTR5 fijo en un nivel en que el Mac al 100 % sea lo más fuerte que usarías."
