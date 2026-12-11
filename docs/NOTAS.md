# Notas técnicas: FiiO BTR5 por USB-C en macOS

Equipo de prueba: MacBook Pro con Apple Silicon y macOS 27.3; FiiO BTR5 por USB-C, no por
Bluetooth; Sennheiser Momentum con cable. Fecha: 2026-12-10.

## 1. Diagnóstico

**Causa:** el BTR5 no publica ningún control de volumen ni de mute (*Feature Unit* de USB Audio
Class) hacia macOS. macOS no aplica volumen por software a dispositivos USB: si el dispositivo no
expone el control, el slider y las teclas quedan bloqueados. No es una falla de macOS ni del cable.

Evidencia:

- `system_profiler SPUSBHostDataType`: Vendor ID `0x2972`, Product ID `0x0047`,
  Product Version `0x002e`, 480 Mb/s.
- `swift tools/coreaudio_probe.swift`, antes de instalar nada:

  ```text
  === FiiO BTR5   (DEFAULT OUTPUT)
    transport: usb
    available rates: 44100, 48000, 88200, 96000, 176400, 192000, 352800, 384000
    stream physical format: 44100 Hz, 16 bit, 2 ch, fmt lpcm
    element 0: volume=none [absent], dB=none, mute=none [absent]
    element 1: volume=none [absent], dB=none, mute=none [absent]
    element 2: volume=none [absent], dB=none, mute=none [absent]
    control: class=clck scope=glob
    control: class=evis scope=outp
  ```

  Los altavoces del MacBook sí publican `class=vlme` (volumen) y `class=mute`, los dos `settable`.
  El BTR5 solo publica su reloj (`clck`).
- Frecuencias hasta 384 kHz: el BTR5 está en modo USB Audio 2.0.

## 2. Ajustes del propio BTR5

- El menú **U-AUDIO** permite elegir USB1.0 (sin driver) o USB2.0 (alta resolución). Después de
  cambiarlo hay que desconectar y reconectar.
  ([manual p.6](https://www.manualslib.com/manual/2560136/Fiio-Btr5.html?page=6),
  [p.7](https://www.manualslib.com/manual/2560136/Fiio-Btr5.html?page=7))
- El manual recomienda dejar el volumen del computador al máximo y regular en el BTR5.
- No hay fuente oficial que diga que USB1.0 exponga volumen a macOS. Un usuario de Head-Fi cuenta
  que un Mac no reconoció el BTR5 en USB1.0.
  ([Head-Fi](https://www.head-fi.org/threads/fiio-btr15-btr5-2021-btr5-bluetooth-dac-and-headphone-amplifier-discussion-impressions-thread.918298/post-16484022))
- Firmware: el último publicado que encontré es FW2.0, sin cambios en el volumen USB.
  ([Head-Fi](https://www.head-fi.org/threads/fiio-releases-the-new-firmware-fw2-0-for-btr5.921860/))
- FiiO Control (EQ, códecs Bluetooth, función de cable) no tiene ajuste de volumen USB hacia el host.

## 3. Alternativas evaluadas (diciembre 2026)

| Opción | Qué hace | Estado | Qué instala |
|---|---|---|---|
| **Proxy Audio Device** ([GitHub](https://github.com/briankendall/proxy-audio-device)) | Salida virtual con volumen que reenvía a otro dispositivo | v1.1.0.1 (2026-10-18), notarizada, Unlicense | Plugin HAL + app de ajustes; sin kext ni SIP |
| SoundSource 6 ([notas](https://rogueamoeba.com/soundsource/releasenotes.php)) | Audio por app y por dispositivo; "Super Volume Keys" | 6.3.0 (2026-12-09), soporte macOS 27, de pago | Plugin de captura ARK, ítem en segundo plano, permiso de captura de audio |
| Background Music ([GitHub](https://github.com/kyleneideck/BackgroundMusic)) | Volumen por app y volumen maestro | v0.5.0 (2026-06-10) | Driver HAL + helper XPC; captura todo el audio |
| eqMac ([GitHub](https://github.com/bitgapp/eqMac)) | Ecualizador de sistema | v1.9.2 (2026-09-19) | Driver HAL; hay un issue abierto de driver que no carga |
| Multi-Output Device (nativo) | — | — | No sirve: macOS también bloquea el volumen ahí |

Se eligió Proxy Audio Device porque hace una sola cosa, es gratis, se desinstala borrando una
carpeta y no captura el audio de otras apps.

En Reddit, r/MacOS (`1eo7uf2`) recomienda proxy-audio-device para interfaces USB sin volumen, y un
usuario confirma que funciona en macOS 26.2 con Apple Silicon. En r/FiiO (`h05dtj`, 2020) aparece el
mismo problema con el BTR5. Una regresión de macOS 26.4 que pone gris el slider *a ratos*
(r/plugable `1skelsq`) **no es este caso**: al BTR5 le falta el control siempre.

## 4. Configuración aplicada

| Ajuste | Valor | Por qué |
|---|---|---|
| Destino del proxy | FiiO BTR5 | — |
| Nombre del proxy | FiiO BTR5 · volumen | Aparece junto al BTR5 en las listas de salida y dice cuál es la que tiene volumen |
| Buffer | 512 frames (10.7 ms a 48 kHz) | Valor por defecto; sin cortes |
| Activo | "When user is not idle" (defecto) | Se detiene cuando no suena nada |
| Ocultar si no está el BTR5 | Sí | Al desconectarlo, macOS vuelve a los altavoces |
| BTR5 | 48 kHz, 32 bit | Sin conversión de frecuencia en llamadas; volumen digital sin perder resolución |
| Proxy | 48 kHz (float 32 bit interno) | Igual que el BTR5 |
| Salida del Mac | Proxy Audio Device, 50 % | — |

Configuración sin la app de ajustes: el driver solo acepta cambios de un proceso que primero
escribe su pid en la propiedad *identify* del box `ProxyAudioBox_UID`. Si otro proceso escribe
`clave=valor` en el nombre del box, solo renombra el box y no cambia nada (ver
`SetBoxPropertyData` en `ProxyAudioDevice.cpp`). `tools/proxy_config.swift` sigue ese protocolo y
lee cada ajuste de vuelta.

### Cambio de puerto USB-C

macOS arma el UID del BTR5 con el *location ID* del puerto USB, porque el BTR5 no publica número de
serie. Cada puerto da otro UID (MacBook Pro, diciembre 2026):

| Puerto | UID |
|---|---|
| Izquierdo, junto al jack 3.5 | `AppleUSBAudioEngine:FiiO:FiiO BTR5:1100000:1` |
| Izquierdo, junto al MagSafe | `AppleUSBAudioEngine:FiiO:FiiO BTR5:100000:1` |
| Derecho, entre HDMI y SD | `AppleUSBAudioEngine:FiiO:FiiO BTR5:2100000:1` |

El proxy busca su destino por UID exacto (`findTargetOutputAudioDevice` en `ProxyAudioDevice.cpp`):
en otro puerto no lo encuentra y se oculta. Core Audio también guarda el formato por UID, así que en
un puerto nuevo el BTR5 parte en 44.1 kHz / 16 bit. El *model UID* sí es igual en los tres puertos:
`FiiO BTR5:2972:0047` (nombre, vendor ID y product ID).

`tools/btr5_agent.swift` corre como LaunchAgent (`io.github.atielm.fiio-btr5-agent`). Escucha los
cambios de la lista de dispositivos, sin polling. Si el proxy apunta a un UID viejo, pone el BTR5 en
48 kHz / 32 bit, cambia el destino del proxy y lo deja como salida. Registro en
`~/Library/Logs/fiio-btr5-agent.log`.

El arreglo de fondo está en el driver y espera revisión:
[proxy-audio-device#71](https://github.com/briankendall/proxy-audio-device/pull/71). Busca el
dispositivo ignorando el location ID y reintenta cada 5 s si no está. Si se integra, el agente solo
haría falta para el formato.

Después de instalar, el probe muestra en el proxy `class=vlme` (L y R) y `class=mute`, los dos
`settable`. Consumo medido del proceso del proxy: 0.4 % de CPU y ~12 MB de RAM.

## 5. Grabadores con process tap

### Problema

Un grabador con `CATapDescription(stereoGlobalTapButExcludeProcesses: [])` capta todos los
procesos que reproducen audio. Con el proxy, uno de ellos es
`com.apple.audio.Core-Audio-Driver-Service.helper`, que reenvía el audio al BTR5. Ese reenvío
pasa ya por el volumen del proxy, así que la grabación queda con una **segunda copia retrasada
25-30 ms**, más fuerte mientras más alto está el volumen del Mac.

### Método

Se reprodujo ruido blanco (`anoisesrc`, amplitud 0.1, 5 s) con `afplay` mientras se grababa, y se
calculó la autocorrelación del canal del sistema. El ruido blanco no se parece a sí mismo, así que
cualquier pico es una copia. La voz no sirve para esto, porque la reverberación de la sala ya da
picos propios.

| Condición | Pico (5-500 ms) | Piso | Resultado |
|---|---|---|---|
| Volumen 0.5 | 0.0572 a 24.5 ms; 0.0344 y 0.0356 a ~29.7 ms | 0.0016 | ❌ copia |
| Volumen 0.75 | 0.1362 a 29.8 ms | 0.0017 | ❌ copia |
| Volumen 0.25 | 0.0107 a 28.8 ms | 0.0016 | bajo el umbral |
| Proxy en mute | 0.0104 | 0.0016 | ✅ sin copia |

### Arreglo

```swift
tapDescription.bundleIDs = ["com.apple.audio.Core-Audio-Driver-Service.helper"]
tapDescription.isProcessRestoreEnabled = true
```

`bundleIDs` y `processRestoreEnabled` están en `CATapDescription.h` desde macOS 26. Con un tap
"exclude", `bundleIDs` lista los procesos que se excluyen. Excluir por bundle ID, y no por el ID
de objeto del proceso, hace que la exclusión siga valiendo si el helper se reinicia.

| Con el arreglo | Pico (5-500 ms) | Resultado |
|---|---|---|
| Volumen 0.75 | 0.0102 | ✅ |
| Volumen 1.0 | 0.0097 | ✅ |
| Volumen 0.5, después del cambio a 48 kHz / 32 bit | 0.0105 | ✅ |
| YouTube + voz por los altavoces | mic -32.8 dB al hablar; sistema -25.1 dB | ✅ ambos canales graban |

El nivel del canal del sistema con ruido fue el mismo antes y después del arreglo (-28.9 dBFS): no
se pierde audio de las apps.

## 6. Pendiente y límites

- Reconectar el BTR5: **probado**. Mantiene 48 kHz / 32 bit y el proxy vuelve a ser la salida.
- Cambiar de puerto USB-C con el agente: **probado** en los tres puertos. En 1 a 3 s el proxy apunta al
  UID nuevo y vuelve a ser la salida; en un puerto nuevo el BTR5 pasa de 44.1 kHz / 16 bit a 48 kHz / 32 bit.
- Reiniciar el Mac: **probado**. Se mantienen la configuración del proxy, el nombre, los 48 kHz / 32 bit
  del BTR5 y la salida al 50 %. La exclusión del helper en el grabador sigue funcionando: con ruido
  al 75 %, el pico queda en 0.0090 y el piso en 0.0015.
- Después de ese reinicio, macOS no detectó el BTR5 por USB hasta desenchufarlo y volver a
  conectarlo. No apareció ningún aviso de accesorio y el log del sistema no muestra un bloqueo:
  la causa es desconocida.
- `tools/echo_check.py` usa un umbral fijo de 10× el piso, ajustado con grabaciones en Opus.
