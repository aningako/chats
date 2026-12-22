#!/usr/bin/env python3
"""Chats hide / show / panic sound effects, synthesised from scratch (no samples).

  crt-off.wav  hide: the text "encrypts" (data chatter), then an old TV powers down (whine falls, static, thump)
  crt-on.wav   show: the TV powers up (click, hum, rising whine, static), then the text "decrypts" (chatter -> chime)
  panic-on.wav   panic: two alarm hits, a glitch zap, then the Matrix rain pours down
  panic-off.wav  back to normal: the rain is pulled back up, then an "all clear" chime

Timed to assets/crt.js (off 0.5 s, on 0.6 s + decrypt 0.15-0.9 s). Writes the four wavs to assets/.
Created by aning with the help of Claude.
"""
import os
import wave
import numpy as np

SR = 44100
rng = np.random.default_rng(23)
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")


def buf(sec):
    return np.zeros(int(sec * SR))


def t_of(n):
    return np.arange(n) / SR


def add(a, start, s):
    i = int(start * SR)
    s = s[: max(0, len(a) - i)]
    a[i:i + len(s)] += s


def env(n, attack=0.003, decay=10.0):
    t = t_of(n)
    return np.minimum(1, t / attack) * np.exp(-t * decay)


def lowpass(x, cutoff):
    a = np.exp(-2 * np.pi * cutoff / SR)
    y = np.empty_like(x); p = 0.0
    for i, v in enumerate(x):
        p = (1 - a) * v + a * p; y[i] = p
    return y


def chirp(f0, f1, dur, amp, curve=3.0, decay=0.0):
    """Sine sweep f0 -> f1 (exponential-ish), with a soft attack."""
    n = int(dur * SR); t = t_of(n)
    f = f1 + (f0 - f1) * np.exp(-curve * t / dur)
    ph = 2 * np.pi * np.cumsum(f) / SR
    e = np.minimum(1, t / 0.004) * np.exp(-decay * t) * np.minimum(1, (dur - t) / 0.03)
    return amp * e * (np.sin(ph) + 0.2 * np.sin(2 * ph))


def blips(start, end, amp, sparse_end=False):
    """Data chatter: short soft square-ish beeps at random pitches."""
    out = []; t = start
    while t < end:
        k = (t - start) / (end - start)
        dur = 0.012 + 0.012 * rng.random()
        f = 900 + 2600 * rng.random()
        n = int(dur * SR); tt = t_of(n)
        sq = np.tanh(4 * np.sin(2 * np.pi * f * tt)) * 0.6
        e = np.minimum(1, tt / 0.002) * np.minimum(1, (dur - tt) / 0.004)
        out.append((t, amp * (1 - 0.5 * k if sparse_end else 1) * e * sq))
        gap = 0.004 + 0.01 * rng.random() + (0.03 * k * k if sparse_end else 0)
        t += dur + gap
    return out


def static(dur, amp, cutoff=5000, decay=6.0):
    n = int(dur * SR)
    return amp * lowpass(rng.standard_normal(n), cutoff) * env(n, 0.002, decay)


def thump(freq, dur, amp, decay=14.0):
    n = int(dur * SR); t = t_of(n)
    f = freq * (1 + 1.5 * np.exp(-t * 40))
    return amp * np.sin(2 * np.pi * np.cumsum(f) / SR) * env(n, 0.002, decay)


def click(amp):
    n = int(0.006 * SR)
    return amp * rng.standard_normal(n) * np.exp(-t_of(n) * 900)


def chime(f, dur, amp):
    n = int(dur * SR); t = t_of(n)
    return amp * env(n, 0.004, 9) * (np.sin(2 * np.pi * f * t) + 0.25 * np.sin(4 * np.pi * f * t))


def save(name, a, peak=0.55):
    a = a - np.mean(a)
    a *= peak / max(1e-9, np.max(np.abs(a)))
    fade = int(0.01 * SR); a[-fade:] *= np.linspace(1, 0, fade)
    with wave.open(os.path.join(OUT, name), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((np.clip(a, -1, 1) * 32000).astype("<i2").tobytes())
    print(name, f"{len(a) / SR:.2f}s")


# ---- hide: encrypt chatter, then power-down ----
off = buf(0.75)
for s, b in blips(0.0, 0.26, 0.16):
    add(off, s, b)
add(off, 0.16, chirp(1900, 55, 0.42, 0.42, curve=4.5))        # the whine collapsing as the picture squeezes
add(off, 0.18, static(0.36, 0.20, 6000, 7))
add(off, 0.34, thump(55, 0.32, 0.55))                         # tube drops: line -> dot
add(off, 0.34, click(0.35))
add(off, 0.42, chirp(5200, 4800, 0.3, 0.035, decay=8))         # faint flyback ring dying out
save("crt-off.wav", off)

# ---- show: power-up, then decrypt chatter ending in a small "granted" chime ----
on = buf(1.1)
add(on, 0.0, click(0.4))
add(on, 0.0, thump(48, 0.45, 0.45, decay=6))                  # degauss-ish low thunk
add(on, 0.01, static(0.3, 0.18, 7000, 9))
add(on, 0.04, chirp(70, 1700, 0.34, 0.34, curve=3.0, decay=2))  # whine rising as the line opens
for s, b in blips(0.18, 0.80, 0.14, sparse_end=True):
    add(on, s, b)
add(on, 0.84, chime(1318.5, 0.25, 0.20))                      # E6 -> B6, like the receive chime's family
add(on, 0.90, chime(1975.5, 0.2, 0.18))
save("crt-on.wav", on)


# Panic sounds come last: the generator is seeded, so new sounds above would change the ones already shipped.
def alarm(f, dur, amp):
    n = int(dur * SR); t = t_of(n)
    e = np.minimum(1, t / 0.003) * np.minimum(1, (dur - t) / 0.012)
    return amp * e * np.tanh(2.5 * np.sin(2 * np.pi * f * t))


def rain(a, start, end, f0, f1, amp0, amp1, count):
    """Digital drops: short chirps whose pitch and level drift f0 -> f1, amp0 -> amp1."""
    for i in range(count):
        k = i / (count - 1)
        f = f0 * (f1 / f0) ** k * (0.8 + 0.4 * rng.random())
        d = 0.05 + 0.03 * rng.random()
        bend = 0.6 if f1 < f0 else 1.6                        # falling drops bend down, rising ones up
        add(a, start + (end - start) * k + 0.01 * rng.random(), chirp(f, f * bend, d, amp0 + (amp1 - amp0) * k, decay=18))


# ---- panic on: alarm, zap, rain falling ----
pon = buf(1.15)
add(pon, 0.0, alarm(988, 0.075, 0.30))
add(pon, 0.085, alarm(740, 0.085, 0.30))
add(pon, 0.17, click(0.4))
add(pon, 0.17, chirp(3200, 90, 0.2, 0.34, curve=5))
add(pon, 0.17, static(0.25, 0.28, 7000, 12))
add(pon, 0.18, thump(50, 0.4, 0.5, decay=9))
rain(pon, 0.26, 1.05, 3400, 500, 0.22, 0.05, 26)
save("panic-on.wav", pon)

# ---- panic off: rain rising, all clear ----
poff = buf(0.95)
rain(poff, 0.0, 0.42, 500, 3000, 0.06, 0.20, 16)
add(poff, 0.05, chirp(120, 1500, 0.4, 0.16))
add(poff, 0.46, chime(987.8, 0.4, 0.26))                      # B5 -> E6: resolved, all clear
add(poff, 0.55, chime(1318.5, 0.4, 0.28))
save("panic-off.wav", poff)
