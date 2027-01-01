"""Synthesizes every weapon, engine and impact sound in assets/audio.

Usage: python assets/audio/source/synthesize.py [name ...]
Needs numpy only. Output is deterministic. Reopen Godot to import the results.
Warning tones and interface clicks are generated in scripts/autoload/audio_bank.gd.
"""
import struct
import sys
import wave
import zlib
from pathlib import Path

import numpy as np

RATE = 44100
OUT = Path(__file__).resolve().parent.parent
rng = np.random.default_rng()


# Building blocks

def clock(seconds):
    return np.arange(int(RATE * seconds)) / RATE


def noise(n, curve):
    """Noise with a spectrum of (Hz, dB) points. It is periodic, so it always loops cleanly."""
    freq = np.fft.rfftfreq(n, 1 / RATE)
    hz, db = zip(*curve)
    gain = 10 ** (np.interp(np.log(np.maximum(freq, 1.0)), np.log(hz), db) / 20)
    gain[freq < 14.0] = 0.0
    spectrum = gain * (rng.normal(size=freq.size) + 1j * rng.normal(size=freq.size))
    return unit(np.fft.irfft(spectrum, n))


def band(n, low, high, slope=12.0):
    """Noise between two frequencies, falling off by slope dB per octave outside them."""
    return noise(n, [(low / 16, -4 * slope), (low, 0), (high, 0), (high * 16, -4 * slope)])


def drift(n, hz):
    """Slow periodic random movement with unit RMS."""
    freq = np.fft.rfftfreq(n, 1 / RATE)
    spectrum = np.exp(-(freq / hz) ** 2) * (rng.normal(size=freq.size) + 1j * rng.normal(size=freq.size))
    spectrum[0] = 0.0
    return unit(np.fft.irfft(spectrum, n))


def unit(x):
    return x / (np.sqrt(np.mean(x * x)) + 1e-12)


def hit(t, start, attack, decay):
    """Percussive envelope: quick rise, exponential fall."""
    age = t - start
    return np.where(age > 0, (1 - np.exp(-np.maximum(age, 0) / attack)) * np.exp(-np.maximum(age, 0) / decay), 0.0)


def swell(t, peak, rise, fall):
    """Builds toward the peak, then dies away."""
    return np.where(t < peak, np.exp((t - peak) / rise), np.exp((peak - t) / fall))


def drop(t, start, top, bottom, tau):
    """Sine whose pitch falls: the pressure pulse that gives a blast its weight."""
    age = np.maximum(t - start, 0)
    return np.sin(2 * np.pi * (bottom * age + (top - bottom) * tau * (1 - np.exp(-age / tau))))


def convolve(x, y, circular=False):
    n = len(x) if circular else len(x) + len(y)
    return np.fft.irfft(np.fft.rfft(x, n) * np.fft.rfft(y, n), n)[:len(x)]


def punch(x, drive=1.7):
    """Rounds off the loudest instant for weight while the decay stays clean."""
    return np.tanh(x * drive / np.abs(x).max())


def outdoors(x, amount, seconds, high=900.0):
    """Rolling echo from terrain and cloud, with amount as its loudness relative to the direct sound."""
    t = clock(seconds)
    tail = band(len(t), 40, high) * np.exp(-t / (seconds * 0.24)) * (1 - np.exp(-t / 0.03))
    tail *= np.clip(1 + 0.5 * drift(len(t), 7), 0.1, None)
    echo = convolve(x, tail)
    return x + amount * echo * np.sqrt(np.sum(x * x) / np.sum(echo * echo))


def crackle(n, per_second, decay=0.0006):
    """Sharp-fronted pressure spikes: the tearing edge of a supersonic exhaust."""
    spikes = np.zeros(n)
    count = int(n / RATE * per_second)
    np.add.at(spikes, rng.integers(0, n, count), rng.pareto(2.6, count).clip(0, 7))
    age = clock(0.012)
    shape = np.exp(-age / decay) - 0.22 * np.exp(-age / (decay * 4.5))
    return unit(convolve(spikes, shape, circular=True))


def rain(t, start, end, per_second, low, high):
    """Separate grains of debris or water landing over a period."""
    out = np.zeros(len(t))
    for at in rng.uniform(start, end, int((end - start) * per_second)):
        size = rng.pareto(2.2) * 0.4 + 0.15
        length = int(RATE * rng.uniform(0.012, 0.06))
        i = int(at * RATE)
        grain = np.sin(2 * np.pi * rng.uniform(low, high) * np.arange(length) / RATE + rng.uniform(0, 6))
        grain = (0.5 * grain + 0.5 * rng.normal(size=length)) * np.exp(-np.arange(length) / (length * 0.2))
        fade = 1 - (at - start) / (end - start)
        grain = grain[:max(len(t) - i, 0)]
        out[i:i + len(grain)] += grain * min(size, 2.0) * fade
    return convolve(out, np.hanning(9) / 4)


def metal(t, start, modes, decay):
    out = np.zeros(len(t))
    age = np.maximum(t - start, 0)
    for i, hz in enumerate(modes):
        out += np.sin(2 * np.pi * hz * age + i) * np.exp(-age / (decay / (1 + 0.45 * i))) / (1 + 0.35 * i)
    return out * (t >= start)


def blast(t, crack, sub, body, bottom, tail):
    """Shared core: shock front, pressure pulse, burning fireball, low rolling tail."""
    n = len(t)
    x = 1.5 * crack * band(n, 900, 7000) * hit(t, 0, 0.0004, 0.026)
    x += crack * 0.8 * band(n, 180, 1500) * hit(t, 0, 0.001, 0.07)
    x += sub * 2.6 * drop(t, 0, 150, bottom, 0.055) * hit(t, 0, 0.003, 0.30)
    x += sub * 0.9 * drop(t, 0, 260, bottom * 2.1, 0.04) * hit(t, 0, 0.002, 0.16)
    x += body * band(n, 55, 420) * hit(t, 0.01, 0.02, 0.38) * (1 + 0.3 * drift(n, 13))
    x += 0.6 * tail * band(n, 32, 150) * hit(t, 0.05, 0.12, 0.85) * (1 + 0.35 * drift(n, 5))
    return x


# Aircraft

def engine():
    n = int(RATE * 6)
    x = noise(n, [(18, -26), (38, -5), (70, 0), (140, -1), (260, -5), (600, -13), (1500, -22), (5000, -34), (16000, -56)])
    x *= 1 + 0.13 * drift(n, 2.5) + 0.07 * drift(n, 14)
    x += 0.10 * crackle(n, 160)
    return np.tanh(x * 0.62)


def turbine():
    n = int(RATE * 6)
    freq = np.fft.rfftfreq(n, 1 / RATE)
    gain = np.zeros(freq.size)
    # Fan and compressor stages. A slightly blurred line sounds like a machine, a pure sine like a test tone.
    for hz, level, blur in [(196, .5, 1.4), (392, .42, 2), (1130, 1, 3.2), (1168, .3, 5), (1695, .4, 5), (2260, .42, 6), (3390, .2, 10), (4720, .12, 16)]:
        gain += level * np.exp(-((freq - hz) / blur) ** 2) / np.sqrt(blur)
    x = unit(np.fft.irfft(gain * (rng.normal(size=freq.size) + 1j * rng.normal(size=freq.size)), n))
    x += 0.35 * band(n, 1500, 5000)
    return np.tanh(x * 0.5)


def afterburner():
    n = int(RATE * 6)
    x = noise(n, [(18, -20), (34, -2), (62, 1), (120, 0), (240, -4), (520, -10), (1400, -18), (4500, -29), (16000, -50)])
    x *= 1 + 0.18 * drift(n, 5) + 0.12 * drift(n, 21)
    x += 0.34 * crackle(n, 420)
    return np.tanh(x * 0.85)


def wind():
    n = int(RATE * 8)
    low = noise(n, [(20, -16), (60, 0), (160, -1), (420, -9), (1200, -21), (5000, -40)]) * (1 + 0.24 * drift(n, 0.7))
    high = band(n, 500, 1600) * np.clip(1 + 0.45 * drift(n, 1.1), 0, None)
    return np.tanh((low + 0.16 * high) * 0.6)


def hum(t, tones):
    """Blurred machine tones of (Hz, level, blur), periodic over the length of t."""
    n = len(t)
    freq = np.fft.rfftfreq(n, 1 / RATE)
    gain = np.zeros(freq.size)
    for hz, level, blur in tones:
        gain += level * np.exp(-((freq - hz) / blur) ** 2) / np.sqrt(blur)
    return unit(np.fft.irfft(gain * (rng.normal(size=freq.size) + 1j * rng.normal(size=freq.size)), n))


def turbofan():
    # Most of the air goes around the core, so there is a smooth rush and hardly any crackle.
    n = int(RATE * 6)
    x = noise(n, [(18, -34), (45, -12), (90, -3), (190, 0), (420, -2), (900, -8), (2200, -18), (6000, -32), (16000, -56)])
    x *= 1 + 0.07 * drift(n, 1.6)
    x += 0.55 * hum(clock(6), [(118, 1, 1.2), (236, .7, 1.8), (354, .3, 2.5)])
    return np.tanh(x * 0.6)


def turbofan_fan():
    # The large fan moans: one strong tone and its overtones, slowly rising and falling.
    n = int(RATE * 6)
    x = hum(clock(6), [(287, .8, 1.3), (574, 1, 2), (861, .55, 3), (1148, .35, 4), (1722, .2, 7), (2870, .1, 14)])
    x *= 1 + 0.30 * np.sin(2 * np.pi * 0.5 * clock(6)) + 0.12 * drift(n, 2)
    x += 0.22 * band(n, 700, 2600)
    return np.tanh(x * 0.5)


def pistons(seconds, blades, loud_overtones):
    """Four engines that never run at quite the same speed, so they beat against each other."""
    t = clock(seconds)
    x = np.zeros(len(t))
    for engine_hz in (blades - 0.75, blades - 0.25, blades + 0.25, blades + 1.0):
        phase = rng.uniform(0, 2 * np.pi)
        for k, level in enumerate(loud_overtones, 1):
            # Whole numbers of cycles, so that it loops.
            hz = round(engine_hz * k * seconds) / seconds
            x += level * np.sin(2 * np.pi * hz * t + phase * k + 0.7 * k * k)
    return unit(x)


def radials():
    n = int(RATE * 8)
    x = pistons(8, 46, [1, .9, .75, .8, .5, .42, .36, .3, .22, .18, .12, .1])
    x += 0.38 * noise(n, [(25, -14), (60, -2), (200, 0), (600, -7), (1800, -18), (8000, -40)]) * (1 + 0.15 * drift(n, 9))
    return np.tanh(x * 0.6)


def propellers():
    n = int(RATE * 8)
    x = pistons(8, 92, [1, .6, .5, .35, .25, .2, .12])
    chop = np.clip(pistons(8, 46, [1, .4]) * 0.5 + 0.8, 0, None)
    return np.tanh((x + 0.5 * band(n, 300, 2200) * chop) * 0.5)


def turbofan_flyby():
    # A rising and falling moan inside a broad rush of air. It peaks 0.55 s in, like the jet's.
    t = clock(3.6)
    n = len(t)
    pitch = 430 + 420 / (1 + np.exp((t - 0.58) / 0.11))
    angle = 2 * np.pi * np.cumsum(pitch) / RATE + 0.25 * drift(n, 20)
    x = (0.55 * np.sin(angle) + 0.28 * np.sin(2 * angle) + 0.12 * np.sin(3 * angle)) * swell(t, 0.55, 0.22, 0.42)
    x += 0.8 * band(n, 500, 3200) * swell(t, 0.55, 0.13, 0.20)
    x += 1.2 * band(n, 110, 700) * swell(t, 0.62, 0.18, 0.45) * (1 + 0.15 * drift(n, 8))
    x += 0.6 * band(n, 45, 160) * swell(t, 0.72, 0.2, 0.55)
    return punch(outdoors(x, 0.2, 1.4), 2.0)


def radials_flyby():
    t = clock(4.2)
    n = len(t)
    pitch = 1.14 - 0.24 / (1 + np.exp((0.62 - t) / 0.16))
    x = np.zeros(n)
    for hz in (45.2, 45.9, 46.6, 47.3):
        angle = 2 * np.pi * np.cumsum(hz * pitch) / RATE + rng.uniform(0, 6)
        for k, level in enumerate([1, .9, .8, .8, .55, .45, .35, .3, .2, .15], 1):
            x += 0.28 * level * np.sin(k * angle + 0.7 * k * k)
    x *= swell(t, 0.6, 0.34, 0.85)
    x += 0.8 * band(n, 90, 1300) * swell(t, 0.6, 0.24, 0.6) * (1 + 0.2 * drift(n, 14))
    return punch(outdoors(x, 0.2, 1.4), 2.0)


def jet_flyby():
    # Peaks 0.55 s in. Treble brackets the pass and the exhaust thunder trails behind it.
    t = clock(3.4)
    n = len(t)
    pitch = 620 + 1500 / (1 + np.exp((t - 0.56) / 0.07))
    whine = np.sin(2 * np.pi * np.cumsum(pitch) / RATE + 0.4 * drift(n, 30))
    x = 0.30 * whine * swell(t, 0.52, 0.13, 0.16)
    x += 0.75 * band(n, 1100, 6000) * swell(t, 0.54, 0.085, 0.10)
    x += 1.0 * band(n, 280, 1300) * swell(t, 0.58, 0.12, 0.24)
    x += 1.5 * band(n, 70, 300) * swell(t, 0.68, 0.14, 0.50) * (1 + 0.25 * drift(n, 12))
    x += 1.3 * band(n, 32, 95) * swell(t, 0.78, 0.17, 0.72)
    x += 0.8 * crackle(n, 380) * swell(t, 0.72, 0.07, 0.34)
    return punch(outdoors(x, 0.25, 1.6), 2.4)


def wreck_fall():
    # Burning fuel tearing in the slipstream, with loose panels beating.
    n = int(RATE * 4)
    x = noise(n, [(20, -18), (50, 0), (170, 0), (500, -7), (1500, -15), (6000, -30)])
    x *= np.clip(1 + 0.38 * drift(n, 17) + 0.22 * drift(n, 4), 0.1, None)
    x += 0.4 * crackle(n, 70, 0.002)
    return np.tanh(x * 0.8)


# Cannon

def round_fired(seconds):
    t = clock(seconds)
    n = len(t)
    x = 1.1 * band(n, 700, 5500) * hit(t, 0, 0.0002, 0.0035)
    x += 1.3 * band(n, 150, 900) * hit(t, 0, 0.0006, 0.011)
    return x + 2.3 * drop(t, 0, 210, 72, 0.012) * hit(t, 0, 0.001, 0.022)


def gun():
    # A rotary cannon is a buzz, not separate bangs: 55 rounds a second.
    n = RATE
    x = np.zeros(n)
    for i in range(55):
        at = int((i + rng.normal(0, 0.03)) * n / 55) % n
        shot = round_fired(0.12) * rng.uniform(0.82, 1.1)
        np.add.at(x, (at + np.arange(len(shot))) % n, shot)
    x += 0.35 * noise(n, [(30, -10), (60, 0), (180, 0), (700, -16), (6000, -40)])
    return np.tanh(x * 0.55)


def gun_tail():
    t = clock(1.3)
    x = np.zeros(len(t))
    shot = round_fired(0.2)
    x[:len(shot)] += shot
    return punch(outdoors(x, 0.5, 1.2, 1400))


def avenger():
    # The gun of the A-10 fires so fast that the rounds melt into one deep, ripping growl.
    n = RATE
    x = np.zeros(n)
    for i in range(65):
        at = int((i + rng.normal(0, 0.05)) * n / 65) % n
        t = clock(0.16)
        m = len(t)
        shot = 1.0 * band(m, 400, 3200) * hit(t, 0, 0.0003, 0.005)
        shot += 2.2 * band(m, 90, 520) * hit(t, 0, 0.0008, 0.016)
        shot += 2.6 * drop(t, 0, 150, 46, 0.016) * hit(t, 0, 0.0012, 0.034)
        np.add.at(x, (at + np.arange(m)) % n, shot * rng.uniform(0.75, 1.15))
    x = unit(x)
    x += 0.55 * hum(clock(1), [(65, 1, 1.5), (130, .9, 2), (195, .5, 3), (260, .4, 4)])
    x += 0.35 * noise(n, [(30, -6), (60, 0), (240, 0), (800, -14), (6000, -36)])
    return np.tanh(x * 1.1)


def avenger_tail():
    # The echo keeps rolling over the ground long after the last round.
    t = clock(2.8)
    n = len(t)
    x = np.zeros(n)
    growl = avenger()[:int(0.10 * RATE)]
    x[:len(growl)] += growl * np.linspace(1, 0.3, len(growl))
    x += 0.5 * drop(t, 0.05, 110, 40, 0.05) * hit(t, 0.05, 0.004, 0.16)
    return punch(outdoors(x, 0.9, 2.7, 800), 2.2)


def bullet_pass():
    t = clock(0.4)
    n = len(t)
    x = 1.5 * band(n, 1500, 9000) * hit(t, 0.004, 0.0001, 0.004)
    x += 0.45 * band(n, 700, 3200) * hit(t, 0.006, 0.004, 0.05)
    return x + 0.8 * drop(t, 0.004, 320, 110, 0.02) * hit(t, 0.004, 0.0006, 0.022)


def bullet_ground():
    t = clock(0.8)
    n = len(t)
    x = 0.7 * band(n, 500, 3500) * hit(t, 0, 0.0004, 0.014)
    x += 1.7 * drop(t, 0, 170, 62, 0.02) * hit(t, 0, 0.001, 0.055)
    x += 0.8 * band(n, 100, 600) * hit(t, 0, 0.002, 0.07)
    return punch(x + 0.35 * rain(t, 0.06, 0.6, 90, 300, 1500))


def hull_hit():
    # Shell burst felt through the airframe.
    t = clock(0.9)
    n = len(t)
    x = 0.9 * band(n, 800, 6000) * hit(t, 0, 0.0002, 0.008)
    x += 2.0 * drop(t, 0, 190, 58, 0.025) * hit(t, 0, 0.001, 0.09)
    x += 0.7 * band(n, 90, 500) * hit(t, 0, 0.002, 0.08)
    x += 0.42 * metal(t, 0.001, [173, 389, 611, 1013, 1627, 2411], 0.16)
    return punch(x + 0.22 * rain(t, 0.04, 0.45, 50, 900, 3200))


def sheet(t, start, low, high, count, decay):
    """Riveted skin and ribs: so many short, uneven resonances that no single note stands out."""
    age = np.maximum(t - start, 0)
    out = np.zeros(len(t))
    for hz in np.exp(rng.uniform(np.log(low), np.log(high), count)):
        ring = decay * (low / hz) ** 0.45 * rng.uniform(0.5, 1.4)
        out += rng.normal() * np.sin(2 * np.pi * hz * age + rng.uniform(0, 6.28)) * np.exp(-age / ring)
    return out * (t >= start) / np.sqrt(count)


def armor_strike():
    # A shell punching through skin, heard through the structure: crack, dull thud, brief rattle.
    t = clock(0.55)
    n = len(t)
    x = 1.5 * band(n, 700, 5000) * hit(t, 0, 0.0001, rng.uniform(0.004, 0.007))
    x += 1.5 * band(n, 60, 260) * hit(t, 0, 0.0015, rng.uniform(0.035, 0.055))
    x += 0.9 * band(n, 260, 1100) * hit(t, 0, 0.0006, 0.022)
    x += 2.0 * sheet(t, 0.0004, rng.uniform(240, 340), 4200, 70, 0.040)
    # The fuse bursts just inside the skin, then fragments and loose fittings settle.
    burst = rng.uniform(0.012, 0.022)
    x += 0.9 * band(n, 180, 2200) * hit(t, burst, 0.0008, 0.016)
    for at in burst + np.cumsum(rng.uniform(0.02, 0.07, 4)):
        x += 0.35 * np.exp(-at / 0.12) * sheet(t, at, 600, 4500, 24, 0.014)
    return punch(x, 2.6)


def armor_strike_1():
    return armor_strike()


def armor_strike_2():
    return armor_strike()


def armor_strike_3():
    return armor_strike()


def armor_strike_4():
    return armor_strike()


def airframe_crunch():
    # A warhead felt from inside: one slam, the structure buckling under load, then loose panels.
    t = clock(2.0)
    n = len(t)
    x = 1.6 * band(n, 400, 4500) * hit(t, 0, 0.0002, 0.014)
    x += 3.0 * band(n, 28, 110) * hit(t, 0, 0.004, 0.20)
    x += 2.0 * band(n, 90, 500) * hit(t, 0, 0.002, 0.11)
    x += 2.2 * sheet(t, 0.001, 110, 2600, 110, 0.13)
    # Tearing is a dense run of small, uneven breaks.
    at = 0.04
    while at < 0.75:
        x += rng.uniform(0.2, 0.9) * np.exp(-at / 0.28) * sheet(t, at, rng.uniform(180, 700), 3600, 20, 0.018)
        at += rng.exponential(0.022) + 0.004
    x += 0.5 * band(n, 140, 1100) * hit(t, 0.03, 0.03, 0.22) * np.clip(1 + 0.8 * drift(n, 34), 0, None)
    x += 0.6 * band(n, 30, 120) * hit(t, 0.08, 0.08, 0.40) * (1 + 0.4 * drift(n, 9))
    return punch(x, 3.0)


# Missiles and flares

def flares():
    t = clock(1.3)
    n = len(t)
    x = np.zeros(n)
    for at in (0.0, 0.07):
        x += 1.6 * drop(t, at, 230, 74, 0.02) * hit(t, at, 0.001, 0.06)
        x += 0.8 * band(n, 300, 2600) * hit(t, at, 0.0005, 0.02)
    x += 0.36 * band(n, 1600, 6500) * hit(t, 0.03, 0.03, 0.26) * (1 + 0.4 * drift(n, 40))
    return punch(x + 0.4 * band(n, 120, 600) * hit(t, 0.03, 0.03, 0.2))


def missile_launch():
    t = clock(2.2)
    n = len(t)
    x = 1.7 * drop(t, 0, 190, 54, 0.035) * hit(t, 0, 0.001, 0.12)
    x += 0.9 * band(n, 500, 4500) * hit(t, 0, 0.0004, 0.018)
    x += 1.2 * band(n, 500, 4200) * hit(t, 0.03, 0.02, 0.20)
    x += 1.7 * band(n, 60, 520) * hit(t, 0.03, 0.03, 0.38) * (1 + 0.25 * drift(n, 18))
    x += 0.9 * crackle(n, 700) * hit(t, 0.03, 0.02, 0.28)
    return punch(outdoors(x, 0.35, 1.6))


def missile_motor():
    n = int(RATE * 4)
    x = noise(n, [(24, -16), (55, -1), (130, 0), (380, -2), (1000, -7), (3000, -14), (8000, -25), (16000, -40)])
    x *= 1 + 0.16 * drift(n, 19)
    return np.tanh((x + 0.5 * crackle(n, 900)) * 0.7)


def missile_flyby():
    # Shock wave first, then the ripping exhaust. Peaks 0.2 s in.
    t = clock(1.8)
    n = len(t)
    x = 2.0 * band(n, 700, 8000) * hit(t, 0.19, 0.0002, 0.009)
    x += 1.8 * drop(t, 0.19, 240, 66, 0.02) * hit(t, 0.19, 0.0006, 0.07)
    x += 1.0 * band(n, 900, 5200) * swell(t, 0.21, 0.035, 0.10)
    x += 1.4 * band(n, 90, 600) * swell(t, 0.26, 0.05, 0.27)
    x += 0.9 * crackle(n, 800) * swell(t, 0.24, 0.03, 0.2)
    return punch(outdoors(x, 0.3, 1.2))


def bomb_fall():
    # Seconds of falling whistle that end where the bomb does.
    t = clock(2.6)
    n = len(t)
    angle = 2 * np.pi * np.cumsum(1750 - 950 * (t / 2.6) ** 1.3 + 8 * drift(n, 6)) / RATE
    x = (np.sin(angle) + 0.25 * np.sin(2 * angle)) * (0.15 + 0.85 * (t / 2.6) ** 2)
    x += 0.5 * band(n, 500, 2600) * (t / 2.6) ** 2
    return x * np.clip(t / 0.3, 0, 1)


# Explosions

def missile_impact():
    # Warhead crack, then the jet's fuel catches a moment later and rolls into a long boom.
    t = clock(4.4)
    n = len(t)
    x = blast(t, 2.2, 1.5, 2.2, 40, 1.3)
    x += 1.1 * band(n, 350, 2600) * hit(t, 0, 0.0006, 0.11)
    x += 2.4 * drop(t, 0.10, 130, 44, 0.07) * hit(t, 0.10, 0.012, 0.34)
    x += 2.3 * band(n, 70, 480) * hit(t, 0.09, 0.03, 0.48) * (1 + 0.3 * drift(n, 11))
    x += 0.8 * crackle(n, 260, 0.0015) * hit(t, 0.08, 0.03, 0.5)
    x += 0.4 * metal(t, 0.004, [231, 517, 870, 1433, 2190], 0.16)
    x += 0.4 * rain(t, 0.2, 1.9, 70, 400, 2600)
    return punch(outdoors(x, 0.55, 3.4), 4.0)


def explosion():
    # Fuel-fed airburst: a softer front than a warhead, with a longer fireball.
    t = clock(4.2)
    n = len(t)
    x = blast(t, 1.7, 1.5, 2.2, 38, 1.4)
    x += 1.2 * band(n, 45, 260) * hit(t, 0.12, 0.09, 0.55) * (1 + 0.35 * drift(n, 9))
    return punch(outdoors(x, 0.6, 3.4), 3.4)


def ground_impact():
    # Soil carries the thump and swallows the crack. Thrown earth lands afterward.
    t = clock(4.2)
    n = len(t)
    x = blast(t, 1.2, 1.6, 1.7, 33, 1.5)
    x += 1.1 * band(n, 30, 85) * hit(t, 0.02, 0.03, 0.42)
    x += 0.8 * rain(t, 0.35, 2.7, 170, 160, 1500)
    x += 0.32 * band(n, 350, 2200) * hit(t, 0.25, 0.22, 0.5)
    return punch(outdoors(x, 0.6, 3.2, 700))


def water_impact():
    # Muffled boom, a heavy column of water, then falling spray.
    t = clock(4.0)
    n = len(t)
    x = blast(t, 0.65, 1.45, 1.3, 36, 1.2)
    x += 1.35 * band(n, 260, 2400) * hit(t, 0.03, 0.07, 0.33)
    x += 0.55 * band(n, 900, 5500) * hit(t, 0.35, 0.3, 0.62) * (1 + 0.3 * drift(n, 15))
    x += 0.35 * rain(t, 0.6, 2.8, 220, 350, 1800)
    return punch(outdoors(x, 0.4, 2.6))


def airframe_kill():
    # Shells walk into the tank, then the fuel goes up and the structure tears.
    t = clock(3.2)
    n = len(t)
    fire = int(0.07 * RATE)
    x = np.zeros(n)
    x[fire:] += blast(t, 1.5, 1.3, 1.9, 38, 1.1)[:n - fire]
    for at in (0.0, 0.035):
        x += 0.9 * band(n, 400, 4500) * hit(t, at, 0.0004, 0.012)
    tear = metal(t, 0.08, [147, 263, 421, 688, 1109, 1840], 0.36) * (1 + 0.6 * drift(n, 45))
    x += 0.4 * tear + 0.4 * rain(t, 0.12, 1.2, 80, 500, 2800)
    return punch(outdoors(x, 0.5, 2.8), 3.2)


# Loudness: RMS for loops, peak for one-shots, both in dBFS.
LOOPS = {
    engine: -13.5, turbine: -17, afterburner: -12, wind: -17, gun: -12, missile_motor: -13.5, wreck_fall: -14,
    avenger: -10.5, turbofan: -14.5, turbofan_fan: -17.5, radials: -13, propellers: -17,
}
SHOTS = [gun_tail, bullet_pass, bullet_ground, hull_hit, armor_strike_1, armor_strike_2, armor_strike_3, armor_strike_4,
         airframe_crunch, flares, missile_launch, missile_flyby, jet_flyby,
         avenger_tail, turbofan_flyby, radials_flyby, bomb_fall,
         missile_impact, explosion, ground_impact, water_impact, airframe_kill]


def save(name, x, loop):
    data = (np.clip(x, -1, 1) * 32767).astype("<i2").tobytes()
    path = OUT / f"{name}.wav"
    with wave.open(str(path), "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(data)
    if loop:
        # Godot reads the loop from a standard sampler chunk.
        chunk = struct.pack("<4s10I6I", b"smpl", 60, 0, 0, 1000000000 // RATE, 60, 0, 0, 0, 1, 0, 0, 0, 0, len(x) - 1, 0, 0)
        raw = path.read_bytes() + chunk
        path.write_bytes(raw[:4] + struct.pack("<I", len(raw) - 8) + raw[8:])


def main():
    wanted = sys.argv[1:]
    for build in [*LOOPS, *SHOTS]:
        name = build.__name__
        if wanted and name not in wanted:
            continue
        global rng
        rng = np.random.default_rng(zlib.crc32(name.encode()))
        x = build()
        if build in LOOPS:
            x = unit(x - x.mean()) * 10 ** (LOOPS[build] / 20)
            peak = np.abs(x).max()
            if peak > 0.97:
                x = 0.97 * np.tanh(x / 0.97)
        else:
            fade = int(RATE * min(0.4, len(x) / RATE * 0.25))
            x[-fade:] *= np.cos(np.linspace(0, np.pi / 2, fade)) ** 2
            x *= 0.94 / np.abs(x).max()
        save(name, x, build in LOOPS)
        print(f"{name:15} {len(x) / RATE:.2f} s")


if __name__ == "__main__":
    main()
