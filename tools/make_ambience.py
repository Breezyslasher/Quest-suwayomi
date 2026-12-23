#!/usr/bin/env python3
"""Synthesise the library rooms' background sounds as seamless loops.

Everything is made from noise and sine waves here (no recordings), so there
is nothing to license. Each loop is built circularly (FFT-shaped noise, and
events that run past the end wrap round to the start), so it repeats without
a click.

    python3 tools/make_ambience.py          # writes assets/audio/*.ogg

Needs numpy and ffmpeg (with libvorbis).
"""
import os
import subprocess
import sys
import tempfile
import wave

import numpy as np

SR = 32000
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "audio")
rng = np.random.default_rng(7)


# ------------------------------------------------------------------ helpers

def shaped_noise(n, lo, hi, slope=0.0, edge=0.25):
    """Noise with energy between lo and hi Hz (soft edges), tilted by
    f**slope. Circular, so it loops."""
    spec = np.fft.rfft(rng.standard_normal(n))
    f = np.fft.rfftfreq(n, 1.0 / SR)
    f[0] = 1.0
    gain = np.ones_like(f)
    gain *= 1.0 / (1.0 + (lo / f) ** (2.0 / edge))
    gain *= 1.0 / (1.0 + (f / hi) ** (2.0 / edge))
    gain *= f ** slope
    gain[0] = 0.0
    out = np.fft.irfft(spec * gain, n)
    return out / (np.abs(out).max() + 1e-9)


def slow_env(n, seconds, cycles=(1, 2, 3, 5), lo=0.4, hi=1.0):
    """A slow, smooth swell (whole cycles per loop, so it loops)."""
    t = np.arange(n) / n
    e = np.zeros(n)
    for c in cycles:
        e += rng.uniform(0.5, 1.0) * np.sin(2 * np.pi * (c * t + rng.uniform()))
    e = (e - e.min()) / (e.max() - e.min() + 1e-9)
    return lo + (hi - lo) * e


def add_wrapped(buf, sound, at):
    """Mix `sound` into `buf` from sample `at`, wrapping round the end."""
    n = len(buf)
    at %= n
    end = at + len(sound)
    if end <= n:
        buf[at:end] += sound
    else:
        k = n - at
        buf[at:] += sound[:k]
        buf[: end - n] += sound[k:]


def tone(freqs, amps=(1.0,), env=None):
    """A sine following the frequency curve `freqs` (Hz per sample), with
    harmonics at `amps`."""
    phase = 2 * np.pi * np.cumsum(freqs) / SR
    s = np.zeros(len(freqs))
    for i, a in enumerate(amps):
        s += a * np.sin((i + 1) * phase)
    if env is not None:
        s *= env
    return s


def hann(n):
    return np.hanning(max(n, 3))[:n]


def adsr(n, attack=0.1, release=0.4):
    e = np.ones(n)
    a = max(1, int(n * attack))
    r = max(1, int(n * release))
    e[:a] = np.linspace(0, 1, a)
    e[-r:] = np.linspace(1, 0, r) ** 1.5
    return e


def normalise(x, peak=0.7):
    return x * (peak / (np.abs(x).max() + 1e-9))


def limit(x, over=0.995):
    """Tame the few loudest peaks (pops, clicks) so the rest carries: scale
    to a high percentile, then round off what's above it."""
    ref = np.quantile(np.abs(x), over) + 1e-9
    return np.tanh(x / ref * 0.8)


def write(name, x):
    os.makedirs(OUT, exist_ok=True)
    x = normalise(x)
    pcm = (np.clip(x, -1, 1) * 32767).astype(np.int16)
    with tempfile.TemporaryDirectory() as d:
        wav = os.path.join(d, name + ".wav")
        with wave.open(wav, "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes(pcm.tobytes())
        ogg = os.path.join(OUT, name + ".ogg")
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-c:a", "libvorbis", "-q:a", "3", ogg], check=True)
    print("wrote", name, "%.0f s" % (len(x) / SR))


# ------------------------------------------------------------------- layers

def wind(seconds, strong):
    n = SR * seconds
    body = shaped_noise(n, 60 if strong else 80, 1400 if strong else 800, slope=-0.6)
    hiss = shaped_noise(n, 900, 4000, slope=-0.5) * (0.25 if strong else 0.12)
    gust = slow_env(n, seconds, cycles=(2, 3, 5, 7, 11) if strong else (1, 2, 3, 5), lo=0.2 if strong else 0.45)
    return (body + hiss * gust) * gust


def leaves(seconds):
    n = SR * seconds
    gust = slow_env(n, seconds, cycles=(2, 3, 5, 8), lo=0.08) ** 1.6
    rustle = shaped_noise(n, 1500, 6000, slope=-0.8)
    # Leaves flutter: fast, uneven amplitude, in bursts as gusts pass.
    flutter = np.abs(shaped_noise(n, 3, 16)) ** 1.5
    air = shaped_noise(n, 90, 700, slope=-0.6) * 0.7
    return rustle * gust * (0.15 + flutter) * 0.8 + air * (0.3 + gust)


def bird_call(kind):
    """One call of one of a few made-up songbirds."""
    out = []
    if kind == "whistle":  # a falling whistle, twice
        for _ in range(rng.integers(1, 3)):
            m = int(SR * rng.uniform(0.25, 0.4))
            f = np.linspace(rng.uniform(3600, 4300), rng.uniform(2300, 2800), m)
            out += [tone(f, (1, 0.08), adsr(m, 0.15, 0.5)), np.zeros(int(SR * 0.12))]
    elif kind == "trill":  # a fast run of short notes
        base = rng.uniform(3000, 4800)
        for i in range(rng.integers(6, 14)):
            m = int(SR * 0.035)
            f = np.linspace(base * 1.15, base * 0.9, m) * (1 - 0.01 * i)
            out += [tone(f, (1, 0.15), hann(m)), np.zeros(int(SR * 0.018))]
    elif kind == "teeoo":  # two notes, up then down
        hi, lo = rng.uniform(3800, 4600), rng.uniform(2600, 3200)
        for a, b, d in [(lo, hi, 0.14), (hi, lo * 0.9, 0.22)]:
            m = int(SR * d)
            out += [tone(np.linspace(a, b, m), (1, 0.1), adsr(m, 0.2, 0.5)), np.zeros(int(SR * 0.05))]
    else:  # a warble with vibrato
        m = int(SR * rng.uniform(0.6, 1.1))
        t = np.arange(m) / SR
        f = rng.uniform(2800, 3800) + 500 * np.sin(2 * np.pi * rng.uniform(14, 22) * t) + np.linspace(0, -300, m)
        out += [tone(f, (1, 0.2, 0.05), adsr(m, 0.1, 0.3))]
    return np.concatenate(out)


def birds(seconds):
    n = SR * seconds
    buf = np.zeros(n)
    kinds = ["whistle", "trill", "teeoo", "warble"]
    for _ in range(int(seconds * 0.7)):
        call = bird_call(kinds[rng.integers(len(kinds))])
        # Nearer and further birds.
        add_wrapped(buf, call * rng.uniform(0.15, 1.0), int(rng.uniform(0, n)))
    return buf + shaped_noise(n, 100, 600, -0.6) * 0.02


def crickets(seconds):
    n = SR * seconds
    buf = np.zeros(n)
    for c in range(7):
        f = rng.uniform(4200, 5400)
        vol = rng.uniform(0.2, 1.0)
        pulses = rng.integers(2, 5)
        period = rng.uniform(0.45, 0.95)
        t = rng.uniform(0, period)
        while t < seconds:
            for p in range(pulses):
                m = int(SR * 0.016)
                add_wrapped(buf, tone(np.full(m, f), (1,), hann(m)) * vol, int((t + p * 0.03) * SR))
            t += period * rng.uniform(0.93, 1.07)
    return buf


def owl(seconds):
    n = SR * seconds
    buf = np.zeros(n)
    for start in (seconds * 0.2, seconds * 0.7):
        t = start
        for d, gap in [(0.45, 0.35), (0.22, 0.12), (0.5, 0.0)]:
            m = int(SR * d)
            f = np.linspace(395, 360, m)
            breath = shaped_noise(m * 2, 300, 900)[:m] * 0.08
            buf_call = tone(f, (1, 0.12, 0.04), adsr(m, 0.25, 0.5)) + breath * adsr(m, 0.25, 0.5)
            add_wrapped(buf, buf_call, int(t * SR))
            t += d + gap
    return buf


def car_pass(seconds_long, near):
    m = int(SR * seconds_long)
    t = np.linspace(-1, 1, m)
    swell = np.exp(-(t * (2.6 if near else 1.8)) ** 2)
    tyres = shaped_noise(m, 250, 3500 if near else 1500, -0.4)
    f0 = np.linspace(105, 82, m) if near else np.linspace(90, 80, m)
    engine = tone(f0, (1, 0.6, 0.35, 0.2)) * 0.25
    return (tyres + engine) * swell


def city(seconds):
    n = SR * seconds
    hum = shaped_noise(n, 30, 500, -1.0) * slow_env(n, seconds, lo=0.7)
    mid = shaped_noise(n, 300, 2500, -0.6) * 0.25 * slow_env(n, seconds, lo=0.5)
    buf = hum + mid
    for _ in range(14):
        add_wrapped(buf, car_pass(rng.uniform(4, 8), False) * rng.uniform(0.1, 0.35), int(rng.uniform(0, n)))
    return buf


def street(seconds):
    n = SR * seconds
    buf = shaped_noise(n, 40, 400, -1.0) * 0.12 * slow_env(n, seconds, lo=0.6)
    for _ in range(5):
        add_wrapped(buf, car_pass(rng.uniform(3.5, 5.5), True) * rng.uniform(0.5, 1.0), int(rng.uniform(0, n)))
    return buf


def fire(seconds):
    n = SR * seconds
    rumble = shaped_noise(n, 35, 260, -0.8) * 0.35 * slow_env(n, seconds, cycles=(3, 5, 8, 13), lo=0.6)
    hiss = shaped_noise(n, 2500, 7000) * 0.05 * slow_env(n, seconds, cycles=(4, 7, 11), lo=0.3)
    buf = rumble + hiss
    # Crackles: lots of tiny ones, a few loud pops.
    count = int(seconds * 9)
    for _ in range(count):
        m = int(SR * rng.uniform(0.002, 0.008))
        click = rng.standard_normal(m) * np.exp(-np.linspace(0, rng.uniform(4, 9), m))
        click = np.diff(click, prepend=0.0)  # brighter
        amp = rng.pareto(2.5) * 0.25 + 0.05
        add_wrapped(buf, click * min(amp, 1.6), int(rng.uniform(0, n)))
    for _ in range(int(seconds * 0.4)):
        m = int(SR * 0.04)
        pop = rng.standard_normal(m) * np.exp(-np.linspace(0, 7, m))
        add_wrapped(buf, pop * rng.uniform(0.8, 1.6), int(rng.uniform(0, n)))
    return limit(buf)


def hum(seconds):
    """Fluorescent lights: a mains buzz (120 Hz and its harmonics, a little
    unsteady), a thin whine above it, and the odd tick of a failing tube."""
    n = int(seconds * SR)
    t = np.arange(n) / SR
    # Whole cycles of every component over the loop, so it wraps cleanly.
    f0 = round(120.0 * seconds) / seconds
    wob = 1.0 + 0.002 * np.sin(2 * np.pi * t * (3 / seconds))
    x = tone(np.full(n, f0) * wob, amps=(1.0, 0.55, 0.42, 0.3, 0.22, 0.16, 0.1, 0.07))
    buzz = shaped_noise(n, 2000, 6000) * 0.05
    x = x * (0.85 + 0.15 * slow_env(n, seconds)) + buzz
    whine = tone(np.full(n, round(15600.0 * seconds) / seconds)) * 0.015
    x += whine
    for k in range(int(seconds / 3)):
        at = int(rng.uniform(0, n))
        m = int(SR * rng.uniform(0.02, 0.09))
        tick = shaped_noise(m, 300, 5000) * hann(m) * rng.uniform(0.3, 0.8)
        add_wrapped(x, tick, at)
    return limit(x, 0.999)


def main():
    if len(sys.argv) > 1 and sys.argv[1] in ("-h", "--help"):
        print(__doc__)
        return
    write("wind_soft", wind(40, False))
    write("wind_strong", wind(40, True))
    write("leaves", leaves(40))
    write("birds", birds(48))
    write("crickets", crickets(30))
    write("owl", owl(60))
    write("city", city(60))
    write("street", street(60))
    write("fire", fire(30))
    write("hum", hum(24))


if __name__ == "__main__":
    main()
