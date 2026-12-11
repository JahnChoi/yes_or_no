"""Synthesizes the leaderboard sounds into web/sounds/ (no dependencies).

    python tool/make_sounds.py

victory.wav  a bright rising arpeggio (C-E-G-C) that lands on a ringing chord
             with a little sparkle on top, about 1 second.
defeat.wav   a "sad trombone": four descending brassy notes, the last one
             wobbling and fading out, about 1.7 seconds.
answered.wav a single bright bell "ding" when any player locks in an answer.
changed.wav  a softer, lower two-note "bloop-bloop" when a player switches.
gasp.wav     an audience gasp ("hhuh!") at each reveal: two dozen breathy
             voices with a little voiced "oh", staggered, in a small room.
"""
import math
import os
import random
import struct
import wave

RATE = 22050
OUT = os.path.join(os.path.dirname(__file__), '..', 'web', 'sounds')


def note(buf, start, dur, freq, amp, tone, vibrato=None, glide=0.0, release=0.05):
    """Adds one note into buf. tone(t, rel) -> list of harmonic amplitudes."""
    phase = [0.0] * 16
    n0 = int(start * RATE)
    for i in range(int(dur * RATE)):
        t = i / RATE
        rel = t / dur
        f = freq * (1 + glide * math.exp(-t * 30))
        if vibrato:
            rate, depth, after = vibrato
            if t > after:
                f *= 1 + depth * math.sin(2 * math.pi * rate * (t - after))
        harmonics = tone(t, rel)
        s = 0.0
        for h, a in enumerate(harmonics, start=1):
            phase[h - 1] += 2 * math.pi * f * h / RATE
            s += a * math.sin(phase[h - 1])
        attack = min(1.0, t / 0.006)
        tail = min(1.0, (dur - t) / release)
        idx = n0 + i
        if idx < len(buf):
            buf[idx] += amp * attack * tail * s


def bell(decay):
    def tone(t, rel):
        e = math.exp(-t * decay)
        return [e, 0.35 * e * e, 0.22 * e ** 3, 0.08 * e ** 4]
    return tone


def brass(t, rel):
    # A "wah": brightness opens up then closes within each note.
    wah = math.sin(math.pi * min(1.0, rel * 1.15)) ** 0.7
    b = 0.3 + 0.45 * wah
    return [(1 / h ** 1.05) * b ** (h - 1) for h in range(1, 11)]


def write(name, buf, peak):
    m = max(abs(x) for x in buf) or 1.0
    os.makedirs(OUT, exist_ok=True)
    with wave.open(os.path.join(OUT, name), 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b''.join(struct.pack('<h', int(x / m * peak * 32767)) for x in buf))
    print('wrote', name, f'{len(buf) / RATE:.2f}s')


def victory():
    buf = [0.0] * int(1.05 * RATE)
    C5, E5, G5, C6, G6, C7 = 523.25, 659.25, 783.99, 1046.5, 1567.98, 2093.0
    for i, f in enumerate([C5, E5, G5]):
        note(buf, i * 0.09, 0.16, f, 0.8, bell(9))
    note(buf, 0.27, 0.75, C6, 0.9, bell(3.2), vibrato=(6, 0.004, 0.12), release=0.2)
    note(buf, 0.27, 0.75, G5, 0.35, bell(3.5), release=0.2)
    note(buf, 0.27, 0.75, E5, 0.3, bell(3.5), release=0.2)
    note(buf, 0.36, 0.14, G6, 0.18, bell(14))
    note(buf, 0.44, 0.30, C7, 0.14, bell(8), release=0.15)
    write('victory.wav', buf, 0.55)


def defeat():
    buf = [0.0] * int(1.75 * RATE)
    G4, Fs4, F4, E4 = 392.0, 369.99, 349.23, 329.63
    for i, f in enumerate([G4, Fs4, F4]):
        note(buf, i * 0.3, 0.27, f, 1.0, brass, glide=0.02, release=0.04)
    note(buf, 0.9, 0.82, E4, 1.0, brass, glide=0.02, vibrato=(5.5, 0.018, 0.18), release=0.5)
    write('defeat.wav', buf, 0.34)


def marimba(t, rel):
    e = math.exp(-t * 18)
    return [e, 0.0, 0.0, 0.25 * math.exp(-t * 60)]


def answered():
    buf = [0.0] * int(0.6 * RATE)
    note(buf, 0.0, 0.55, 1318.5, 1.0, bell(6.5), release=0.12)   # E6
    note(buf, 0.0, 0.30, 2637.0, 0.12, bell(14), release=0.08)   # E7 shimmer
    write('answered.wav', buf, 0.45)


def changed():
    buf = [0.0] * int(0.45 * RATE)
    note(buf, 0.0, 0.16, 783.99, 1.0, marimba, release=0.05)    # G5
    note(buf, 0.11, 0.30, 587.33, 1.0, marimba, release=0.1)    # D5
    write('changed.wav', buf, 0.45)


class Bandpass:
    """RBJ biquad band-pass (0 dB peak)."""

    def __init__(self, freq, q):
        w = 2 * math.pi * freq / RATE
        alpha = math.sin(w) / (2 * q)
        a0 = 1 + alpha
        self.b0, self.b2 = alpha / a0, -alpha / a0
        self.a1, self.a2 = -2 * math.cos(w) / a0, (1 - alpha) / a0
        self.x1 = self.x2 = self.y1 = self.y2 = 0.0

    def __call__(self, x):
        y = self.b0 * x + self.b2 * self.x2 - self.a1 * self.y1 - self.a2 * self.y2
        self.x2, self.x1, self.y2, self.y1 = self.x1, x, self.y1, y
        return y


def gasp():
    rng = random.Random(7)
    length = 1.2
    buf = [0.0] * int(length * RATE)
    for _ in range(24):
        onset = rng.uniform(0.0, 0.12)
        dur = rng.uniform(0.45, 0.8)
        peak = rng.uniform(0.07, 0.14)       # seconds to the loudest point
        f0 = rng.uniform(170, 330)           # voice pitch, rising a little ("oh!")
        voiced = rng.uniform(0.05, 0.3)
        gain = rng.uniform(0.6, 1.0)
        # Vowel between "ah" and "oh", per voice.
        formants = [Bandpass(rng.uniform(550, 800), 5), Bandpass(rng.uniform(950, 1300), 6),
                    Bandpass(rng.uniform(2300, 2800), 8)]
        fgain = [1.0, 0.7, 0.25]
        phase = 0.0
        n0 = int(onset * RATE)
        for i in range(int(dur * RATE)):
            t = i / RATE
            # Sharp inhale, then a falling tail.
            env = (t / peak) ** 1.5 if t < peak else math.exp(-(t - peak) * 6.0)
            f = f0 * (1 + 0.12 * min(1.0, t / 0.2))
            phase = (phase + f / RATE) % 1.0
            pulse = (1 - 2 * phase) * min(1.0, max(0.0, (t - 0.05) / 0.08))
            x = rng.uniform(-1, 1) + voiced * pulse
            y = sum(g * flt(x) for g, flt in zip(fgain, formants))
            idx = n0 + i
            if idx < len(buf):
                buf[idx] += gain * env * y
    # A small room: a few short feedback echoes.
    out = buf[:]
    for delay_ms, fb in ((23, 0.35), (31, 0.3), (47, 0.25)):
        d = int(delay_ms * RATE / 1000)
        for i in range(d, len(out)):
            out[i] += fb * out[i - d] * 0.5
    # Gentle fade on the very end.
    tail = int(0.15 * RATE)
    for i in range(tail):
        out[-1 - i] *= i / tail
    write('gasp.wav', out, 0.5)


if __name__ == '__main__':
    victory()
    defeat()
    answered()
    changed()
    gasp()
