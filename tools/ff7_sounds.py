#!/usr/bin/env python3
"""Synthesizes the FF VII theme's menu sounds into ARLExtensions/Media/Sounds.

Our own sounds, made from sine waves and envelopes here: they're written to
feel like a late-90s console RPG menu, not copied from any game (the
originals are Square Enix's and can't be shipped).

  Cursor.ogg  the cursor moves: a tiny crystal tick
  Select.ogg  confirm: a bright two-note chime
  Back.ogg    cancel / close: a soft falling blip
  Error.ogg   refused: a short low buzz

Needs numpy and ffmpeg (with libvorbis). Run from the repo root:
  python3 tools/ff7_sounds.py
"""
import os
import subprocess
import sys
import tempfile
import wave

import numpy as np

RATE = 44100


def t_of(seconds):
    return np.arange(int(RATE * seconds)) / RATE


def bell(freq, seconds, decay, ratio=2.76, index=1.2, idecay=None):
    """A small FM bell: carrier freq, modulator freq * ratio."""
    t = t_of(seconds)
    idecay = idecay or decay / 2
    mod = index * np.exp(-t / idecay) * np.sin(2 * np.pi * freq * ratio * t)
    env = np.exp(-t / decay)
    attack = np.minimum(1, t / 0.0015)  # no click at the start
    return np.sin(2 * np.pi * freq * t + mod) * env * attack


def place(out, sound, at):
    i = int(at * RATE)
    out[i:i + len(sound)] += sound[: max(0, len(out) - i)]


def cursor():
    out = np.zeros(int(RATE * 0.07))
    place(out, 0.55 * bell(2637, 0.07, 0.012, ratio=3.01, index=0.8), 0)  # E7
    place(out, 0.25 * bell(5274, 0.04, 0.006, ratio=1.5, index=0.3), 0)
    return out


def select():
    out = np.zeros(int(RATE * 0.32))
    place(out, 0.45 * bell(1568, 0.25, 0.06, ratio=2.0, index=0.9), 0)      # G6
    place(out, 0.50 * bell(2093, 0.28, 0.08, ratio=2.0, index=0.9), 0.045)  # C7
    place(out, 0.18 * bell(4186, 0.2, 0.04, ratio=1.41, index=0.4), 0.045)
    return out


def back():
    seconds = 0.12
    t = t_of(seconds)
    freq = 880 * np.exp(-t / 0.08) + 440  # falls from ~1320 to ~480 Hz
    phase = 2 * np.pi * np.cumsum(freq) / RATE
    tone = np.sin(phase) + 0.25 * np.sin(2 * phase)
    env = np.exp(-t / 0.035) * np.minimum(1, t / 0.002)
    return 0.45 * tone * env


def error():
    seconds = 0.2
    t = t_of(seconds)
    # a soft square buzz (odd harmonics, rolled off) at 110 Hz, two pulses
    tone = sum(np.sin(2 * np.pi * 110 * k * t) / k for k in (1, 3, 5, 7))
    gate = ((t < 0.08) | ((t > 0.11) & (t < 0.19))).astype(float)
    env = gate * np.minimum(1, t / 0.003)
    return 0.3 * tone * env


def write(path, samples):
    samples = samples / max(1e-9, np.max(np.abs(samples))) * 0.7  # same loudness for all
    pcm = (np.clip(samples, -1, 1) * 32767).astype("<i2")
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tmp:
        wav = tmp.name
    with wave.open(wav, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(pcm.tobytes())
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", wav, "-c:a", "libvorbis", "-q:a", "5", path],
                   check=True)
    os.unlink(wav)


def main(folder):
    os.makedirs(folder, exist_ok=True)
    for name, fn in (("Cursor", cursor), ("Select", select), ("Back", back), ("Error", error)):
        write(os.path.join(folder, name + ".ogg"), fn())


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "ARLExtensions/Media/Sounds")
