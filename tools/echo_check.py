#!/usr/bin/env python3
"""Detects a doubled (echoed) copy of the Mac's audio in a recording.

Play white noise through the Mac while recording, then run:
    python3 tools/echo_check.py recording.webm [channel]
channel: 1 = right (default, the system-audio channel of a mic-left/system-right recording), 0 = left.
White noise has no self-similarity, so any autocorrelation peak above the floor is a delayed copy.
Needs ffmpeg and numpy.
"""
import subprocess
import sys

import numpy as np

SR = 48000


def load(path):
    raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', path, '-ac', '2', '-ar', str(SR), '-f', 'f32le', '-'],
                         check=True, capture_output=True).stdout
    return np.frombuffer(raw, dtype=np.float32).reshape(-1, 2)


def loud_segment(x):
    """The span where the noise plays: 100 ms windows above 30 % of the loudest one, trimmed 300 ms each side."""
    w = SR // 10
    rms = np.array([np.sqrt(np.mean(x[i:i + w] ** 2)) for i in range(0, len(x) - w, w)])
    on = np.where(rms > rms.max() * 0.3)[0]
    a, b = (on[0] + 3) * w, (on[-1] - 3) * w
    if b - a < SR:
        sys.exit('No loud segment of at least 1 s: play white noise while recording.')
    return x[a:b].astype(np.float64)


def echo_peak(seg):
    """Normalized autocorrelation: (lag in ms, value) of the strongest peak from 5 to 500 ms, and the median floor."""
    n = 1 << int(np.ceil(np.log2(2 * len(seg))))
    f = np.fft.rfft(seg, n)
    ac = np.fft.irfft(f * np.conj(f))[:SR // 2]
    ac /= ac[0]
    lo = int(0.005 * SR)  # below 5 ms are codec artifacts, not echoes
    k = lo + int(np.argmax(np.abs(ac[lo:])))
    return k / SR * 1000, float(ac[k]), float(np.median(np.abs(ac[lo:])))


if __name__ == '__main__':
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    channel = int(sys.argv[2]) if len(sys.argv) > 2 else 1
    seg = loud_segment(load(sys.argv[1])[:, channel])
    lag, value, floor = echo_peak(seg)
    level = 20 * np.log10(np.sqrt(np.mean(seg ** 2)) + 1e-12)
    print(f'level {level:.1f} dBFS; strongest peak {value:.4f} at {lag:.1f} ms; floor {floor:.4f}')
    # shortcut: fixed 10x-floor threshold, tuned on Opus recordings (clean up to ~7x, echo at 50 % volume ~21x and up).
    print('ECHO: a delayed copy is present' if abs(value) > 10 * floor else 'OK: no delayed copy')
