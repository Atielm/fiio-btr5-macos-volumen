# 🎧 FiiO BTR5 en macOS: volumen y mute con el teclado

Con el **FiiO BTR5** conectado por **USB-C**, macOS no deja cambiar el volumen desde el teclado, la
barra de menú ni Ajustes. Solo funcionan los botones del amplificador.

Este repo lo resuelve con **una sola pieza gratuita y de código abierto**,
[Proxy Audio Device](https://github.com/briankendall/proxy-audio-device), y deja todo a
**48 kHz / 32 bit**. Probado en macOS 27.3 (Apple Silicon) con unos Sennheiser Momentum con cable.

![Flujo de audio](docs/flujo-audio.svg)

## 🤔 Por qué pasa

macOS **no aplica volumen por software a dispositivos USB**. Usa el control de volumen que el
propio dispositivo publica (el *Feature Unit* de USB Audio Class). El BTR5 no publica ninguno:
solo su reloj. Sin ese control, macOS bloquea el slider y las teclas.

```text
FiiO BTR5:              volume=none [absent]  mute=none [absent]
Altavoces del MacBook:  volume=0.375 [settable]  mute=0 [settable]
```

El firmware y la app FiiO Control no cambian esto. El manual de FiiO recomienda dejar el
computador al máximo y regular en el BTR5. Detalle y fuentes en [docs/NOTAS.md](docs/NOTAS.md).

## ✅ La solución

**Proxy Audio Device** crea una salida virtual que **sí tiene volumen y mute** y reenvía todo al
BTR5. macOS controla esa salida con las teclas de siempre. El instalador la llama
**"FiiO BTR5 · volumen"**.

| | |
|---|---|
| 🔓 Licencia | Unlicense (dominio público), notarizada, en Homebrew |
| 🧩 Qué instala | Un plugin HAL en `/Library/Audio/Plug-Ins/HAL/`, una app de ajustes y un agente de usuario |
| 🛡️ Seguridad | Sin extensiones de kernel, sin tocar SIP |
| ⚡ Consumo medido | ~0.4 % de CPU y ~12 MB de RAM mientras suena |
| 🔌 Si desconectas el BTR5 | El proxy se oculta y macOS vuelve a los altavoces |
| 🔀 Si lo cambias de puerto USB-C | Un agente apunta el proxy al BTR5 en el puerto nuevo |
| 🔁 Al reconectar o reiniciar | Mantiene 48 kHz / 32 bit, el nombre y la salida (probado) |
| 🩹 Si tras reiniciar no aparece | Desenchufa y vuelve a conectar el BTR5 |

### Por qué 48 kHz / 32 bit

- **48 kHz:** es la frecuencia de Zoom, Meet, WhatsApp y la mayoría de los videos. Si todo va a 48
  kHz, no hay conversión de frecuencia en el camino.
- **32 bit:** ahora el volumen se aplica en digital. Con 32 bit, bajar el volumen no le quita
  resolución al audio que llega al BTR5. Con 16 bit, sí.

## 🚀 Instalar

Requisitos: [Homebrew](https://brew.sh), Xcode Command Line Tools (`swift`) y el BTR5 conectado por USB-C.

```bash
git clone https://github.com/Atielm/fiio-btr5-macos-volumen.git
```

```bash
cd fiio-btr5-macos-volumen && ./scripts/instalar.sh
```

El script:

1. Instala `proxy-audio-device` con Homebrew y reinicia Core Audio. Pide tu clave una vez y el
   sonido se corta unos segundos.
2. Apunta el proxy al BTR5 y lo llama "FiiO BTR5 · volumen", con buffer de 512 y "ocultar si se
   desconecta". Lee cada ajuste de vuelta para confirmar que quedó aplicado.
3. Pone el BTR5 en 48 kHz / 32 bit, y el proxy en 48 kHz.
4. Deja el proxy como salida del Mac, al 50 %.
5. Compila e inicia un agente que sigue al BTR5 entre puertos USB-C. macOS le da otro UID en cada
   puerto, y el proxy solo lo encuentra por UID exacto. Detalle en [docs/NOTAS.md](docs/NOTAS.md).

> 💡 En Zoom, Meet o WhatsApp vas a ver dos salidas: **FiiO BTR5** y **FiiO BTR5 · volumen**.
> Elige **FiiO BTR5 · volumen**, o "Igual que el sistema". Si eliges la otra, pierdes las teclas.

Puedes correrlo de nuevo cuando quieras: lo que ya está instalado no se reinstala.

### 🔊 Nivel del BTR5

Deja el volumen del BTR5 fijo en un nivel en que el Mac al 100 % sea lo más fuerte que usarías.
Después regula solo desde el Mac. Así una tecla nunca te sube el volumen a un nivel peligroso.

## ↩️ Desinstalar

```bash
./scripts/desinstalar.sh
```

Devuelve la salida al BTR5, quita el agente, desinstala el proxy y reinicia Core Audio. El BTR5 queda en 48 kHz /
32 bit; si quieres volver a 44.1 kHz / 16 bit, el comando está en `scripts/desinstalar.sh`.

## 🎙️ Si grabas el audio del Mac (process tap)

Si usas un grabador con un *process tap* global de Core Audio (`CATapDescription`), el proxy le
causa un problema. El reenvío al BTR5 lo hace el proceso
`com.apple.audio.Core-Audio-Driver-Service.helper`, y **el tap lo capta como una segunda copia del
audio**: llega 25-30 ms tarde y sube con el volumen del Mac. Se escucha como eco.

Arreglo (macOS 26+), excluir ese proceso del tap:

```swift
let tapDescription = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
tapDescription.bundleIDs = ["com.apple.audio.Core-Audio-Driver-Service.helper"]
tapDescription.isProcessRestoreEnabled = true
```

Las apps se siguen grabando completas: la voz de una videollamada sale del proceso de la app, no de
este helper.

Para comprobarlo, reproduce ruido blanco mientras grabas y analiza el canal del sistema:

```bash
ffmpeg -f lavfi -i "anoisesrc=color=white:amplitude=0.1:duration=5" ruido.wav
```

```bash
python3 tools/echo_check.py grabacion.webm
```

| Prueba con ruido blanco | Pico de autocorrelación | Resultado |
|---|---|---|
| Sin arreglo, volumen 75 % | 0.1362 a 29.8 ms | ❌ eco |
| Con arreglo, volumen 75 % | 0.0102 | ✅ sin copia |
| Con arreglo, volumen 100 % | 0.0097 | ✅ sin copia |
| Referencia (proxy en mute) | 0.0104 | ✅ sin copia |

## 🧰 Herramientas

| Archivo | Para qué |
|---|---|
| `tools/coreaudio_probe.swift` | Solo lectura: volumen, mute, canales, frecuencias y formato de cada salida |
| `tools/set_format.swift` | Fija la frecuencia y los bits de un dispositivo |
| `tools/set_output.swift` | Elige la salida del Mac y, si quieres, su volumen |
| `tools/proxy_config.swift` | Configura el proxy sin abrir su app (destino, nombre, buffer, ocultar) y lo verifica; sin argumentos muestra la configuración |
| `tools/btr5_agent.swift` | Agente: si el BTR5 aparece en otro puerto, apunta el proxy a él y fija 48 kHz / 32 bit |
| `tools/echo_check.py` | Detecta una copia con eco en una grabación (requiere ffmpeg y numpy) |

Ejemplo:

```bash
swift tools/coreaudio_probe.swift btr5
```

## 📚 Más

- Diagnóstico completo, alternativas evaluadas (SoundSource, Background Music, eqMac) y fuentes:
  [docs/NOTAS.md](docs/NOTAS.md)
- Proxy Audio Device: <https://github.com/briankendall/proxy-audio-device>

## 📄 Licencia

[MIT](LICENSE). Proxy Audio Device tiene su propia licencia (Unlicense).
