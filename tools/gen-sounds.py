#!/usr/bin/env python3
"""Chats sound effects, synthesised from scratch (no samples, plain Python, no numpy):
  receive.wav  retro-IM "uh-oh": two vowel-like syllables, the second lower (additive formant synthesis)
  send.wav     soft bubble pop: a quick upward sine sweep with a fast decay
Writes both into assets/.  Created by aning with the help of Claude."""
import math, os, struct, wave

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'assets')


def save(name, a, level=0.8):
    peak = max(abs(x) for x in a) or 1
    a = [x / peak * level for x in a]                   # normalise: receive -2 dB, send quieter
    with wave.open(os.path.join(OUT, name), 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(b''.join(struct.pack('<h', int(x * 32000)) for x in a))


def syllable(a, start, dur, f0a, f0b, formants, amp):
    """Voice-like tone: harmonics of a gliding pitch, each weighted by how close it sits to the vowel's formants."""
    s0, n, ph = int(start * SR), int(dur * SR), 0.0
    for i in range(n):
        t = i / SR; k = t / dur
        f0 = f0a + (f0b - f0a) * (k * k * (3 - 2 * k))    # smooth glide
        f0 *= 1 + 0.012 * math.sin(2 * math.pi * 6 * t)   # tiny vibrato, sounds less robotic
        ph += 2 * math.pi * f0 / SR
        env = min(1, t / 0.012) * min(1, (dur - t) / 0.06) * (1 - 0.25 * k)
        v = 0.0
        for h in range(1, 14):
            fh = h * f0
            if fh > 4000: break
            g = sum(fa * math.exp(-((fh - fc) / bw) ** 2) for fc, bw, fa in formants)
            v += g * math.sin(h * ph) / h ** 0.3
        a[s0 + i] += amp * env * v


# receive: "uh" (higher, short) then "oh" (lower, longer)
rx = [0.0] * int(0.50 * SR)
UH = [(640, 160, 1.0), (1190, 220, 0.55), (2390, 300, 0.18)]
OH = [(480, 140, 1.0), (850, 180, 0.6), (2400, 300, 0.12)]
syllable(rx, 0.00, 0.15, 330, 350, UH, 1.0)
syllable(rx, 0.19, 0.28, 262, 220, OH, 1.0)
save('receive.wav', rx)

# send: bubble pop, short and quieter than receive
tx, ph = [0.0] * int(0.12 * SR), 0.0
for i in range(len(tx)):
    t = i / SR
    f = 380 + 900 * (1 - math.exp(-t / 0.018))           # fast rise 380 -> ~1280 Hz
    ph += 2 * math.pi * f / SR
    tx[i] = min(1, t / 0.002) * math.exp(-t * 38) * (math.sin(ph) + 0.15 * math.sin(2 * ph))
save('send.wav', tx, 0.5)
print('sounds ok')
