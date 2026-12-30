"""Writes the promo's music and sound effects. Every sound is computed here, so nothing needs a licence.

Usage: python soundtrack.py <out.wav>
"""
import json
import sys
from functools import lru_cache
from pathlib import Path

import numpy as np
import soundfile
from scipy.signal import butter, fftconvolve, lfilter, resample_poly, sosfilt

T = json.loads((Path(__file__).parent / "timeline.json").read_text())
SR = 44100
STEP = 60 / T["bpm"] / 4
BAR = 16
LENGTH = int(SR * STEP * BAR * T["bars"])
RNG = np.random.default_rng(7)
LOW_E = 82.41


def seconds(duration):
    return np.arange(int(SR * duration)) / SR


def band(x, low=None, high=None, order=2, rate=SR):
    if low:
        x = sosfilt(butter(order, low, "high", fs=rate, output="sos"), x)
    if high:
        x = sosfilt(butter(order, high, "low", fs=rate, output="sos"), x)
    return x


def noise(duration):
    return RNG.standard_normal(int(SR * duration))


class Track:
    """A stereo track that sounds are placed on, by step."""

    def __init__(self):
        self.audio = np.zeros((LENGTH, 2))

    def add(self, step, sound, gain=1.0, pan=0.0, offset=0.0):
        start = int((step * STEP + offset) * SR)
        if start < 0:
            sound, start = sound[-start:], 0
        end = min(LENGTH, start + len(sound))
        if end <= start:
            return
        sound = sound[: end - start]
        if sound.ndim == 1:
            angle = (pan + 1) * np.pi / 4
            sound = np.outer(sound, [np.cos(angle), np.sin(angle)]) * np.sqrt(2)
        self.audio[start:end] += sound * gain


# ---------- drums ----------

@lru_cache
def kick():
    t = seconds(0.35)
    phase = 2 * np.pi * np.cumsum(48 + 130 * np.exp(-t * 38)) / SR
    click = band(noise(0.35), 2500, 9000) * np.exp(-t * 350) * 0.5
    return np.tanh((np.sin(phase) * np.exp(-t * 11) + click) * 2.2)


@lru_cache
def snare():
    t = seconds(0.4)
    body = np.sin(2 * np.pi * np.cumsum(185 + 90 * np.exp(-t * 60)) / SR) * np.exp(-t * 22)
    wires = band(noise(0.4), 1400, 11000) * np.exp(-t * 15)
    return np.tanh((body * 0.9 + wires * 0.75) * 2)


@lru_cache
def hat(length=0.05):
    t = seconds(length * 5)
    metal = sum(np.sign(np.sin(2 * np.pi * f * t)) for f in (3170, 4219, 5333, 6791, 8210))
    return band(metal * 0.12 + noise(len(t) / SR)[: len(t)] * 0.5, 7000) * np.exp(-t / length)


@lru_cache
def crash():
    t = seconds(2.6)
    metal = sum(np.sin(2 * np.pi * f * t + f) for f in RNG.uniform(3000, 12000, 40)) * 0.06
    left, right = (band(noise(2.6), 3500) * 0.6 + metal for _ in range(2))
    return np.stack([left, right], 1) * np.exp(-t * 2.0)[:, None]


@lru_cache
def tom(pitch):
    t = seconds(0.45)
    phase = 2 * np.pi * np.cumsum(pitch + pitch * 0.9 * np.exp(-t * 25)) / SR
    return np.tanh((np.sin(phase) * np.exp(-t * 9) + band(noise(0.45), 800, 5000) * np.exp(-t * 60) * 0.3) * 2)


# ---------- strings ----------

@lru_cache(maxsize=None)
def string(pitch, duration, decay, bright, take):
    """A plucked string (Karplus-Strong), at twice the rate so the distortion stays clean."""
    rate = SR * 2
    delay = rate / pitch - 0.5
    whole = int(delay)
    part = delay - whole
    count = int(rate * duration)
    pick = np.random.default_rng(take * 1000 + int(pitch)).uniform(-1, 1, whole)
    source = np.zeros(count)
    source[:whole] = band(pick, high=bright, rate=rate)[:count]
    # Half-sample average (the string's damping) and the fractional delay, as one feedback filter.
    keep = 10 ** (-3 / (decay * pitch))
    feedback = np.zeros(whole + 3)
    feedback[0] = 1
    feedback[whole] -= keep * 0.5 * (1 - part)
    feedback[whole + 1] -= keep * 0.5
    feedback[whole + 2] -= keep * 0.5 * part
    sound = lfilter([1], feedback, source)
    fade = min(count, int(rate * 0.012))
    sound[-fade:] *= np.linspace(1, 0, fade)
    return sound / (np.abs(sound).max() + 1e-9)


def note(semitones, base=LOW_E):
    return base * 2 ** (semitones / 12)


def amp(dry, drive):
    """Distortion and a speaker cabinet; takes the double rate, returns the normal one."""
    rate = SR * 2
    x = band(dry, 110, 6500, rate=rate)
    x = np.tanh(x * drive)
    x = np.tanh(band(x, 60, rate=rate) * 2.2 + 0.15) - np.tanh(0.15)
    x = resample_poly(x, 1, 2)
    x = band(x, 85, 4800, order=3)
    return x + band(x, 1700, 3400) * 0.7


def guitar(riff, take, drive=14):
    """One guitar playing the whole riff: (step, steps long, semitones above E, muted)."""
    dry = np.zeros((LENGTH + SR) * 2)
    detune = 1 + (0.0012 if take % 2 else -0.0012)
    human = np.random.default_rng(take)
    for step, steps, semitones, muted in riff:
        start = max(0, int((step * STEP + human.uniform(0, 0.007)) * SR * 2))
        length = steps * STEP * (0.95 if not muted else 0.9)
        for interval, level in ((0, 1.0), (7, 0.8), (12, 0.55)):
            pitch = note(semitones + interval) * detune
            sound = string(pitch, length, 0.16 if muted else 3.5, 1500 if muted else 5000, take) * level
            end = min(len(dry), start + len(sound))
            dry[start:end] += sound[: end - start]
    return amp(dry, drive)[:LENGTH]


def bass(riff):
    out = np.zeros(LENGTH)
    for step, steps, semitones, muted in riff:
        t = seconds(steps * STEP * (0.7 if muted else 0.97))
        pitch = note(semitones, LOW_E / 2)
        wave = sum(np.sin(2 * np.pi * pitch * k * t) / k ** 1.1 for k in range(1, 9))
        sound = np.tanh(wave * np.exp(-t * (7 if muted else 1.6)) * 1.5)
        sound[-300:] *= np.linspace(1, 0, 300)
        start = int(step * STEP * SR)
        end = min(LENGTH, start + len(sound))
        out[start:end] += sound[: end - start]
    return band(out, 35, 2600)


def lead(melody):
    """A singing solo guitar: (step, steps long, semitones above E, bend from)."""
    rate = SR * 2
    dry = np.zeros((LENGTH + SR) * 2)
    for step, steps, semitones, bend in melody:
        t = np.arange(int(rate * steps * STEP)) / rate
        vibrato = 0.22 * np.sin(2 * np.pi * 5.6 * t) * np.clip((t - 0.18) * 5, 0, 1)
        slide = bend * np.exp(-t * 28)
        phase = np.cumsum(note(semitones + 24 + vibrato + slide)) / rate
        wave = 2 * (phase % 1) - 1
        shape = np.clip(t * 250, 0, 1) * np.exp(-t * 0.5) * np.clip((t[-1] - t) * 60, 0, 1)
        start = int(step * STEP * rate)
        end = min(len(dry), start + len(t))
        dry[start:end] += (band(wave, 200, 4500, rate=rate) * shape)[: end - start]
    out = amp(dry * 0.7, 6)[:LENGTH]
    echo = np.zeros(LENGTH)
    for repeat, level in ((3, 0.32), (6, 0.16)):
        gap = int(repeat * STEP * SR)
        echo[gap:] += out[:-gap] * level
    return out, echo


# ---------- effects ----------

@lru_cache
def shutter():
    t = seconds(0.16)
    out = np.zeros(len(t))
    for at, low, high, level in ((0, 1800, 8000, 1.0), (0.018, 900, 5000, 0.6), (0.07, 2200, 9000, 0.8), (0.085, 700, 3000, 0.5)):
        begin = int(at * SR)
        x = t[: len(t) - begin]
        out[begin:] += band(noise(0.16), low, high)[: len(x)] * np.exp(-x * 170) * level
    return out


@lru_cache
def whoosh(duration=0.4, rising=True):
    t = seconds(duration)
    x = t / duration
    shape = x ** 2.5 if rising else (1 - x) ** 2
    edge = np.clip((1 - x) * 25, 0, 1) if rising else np.clip(x * 25, 0, 1)
    source = noise(duration)
    dark, light = band(source, 200, 900), band(source, 1500, 7000)
    mix = x if rising else 1 - x
    return (dark * (1 - mix) * 1.5 + light * mix) * shape * edge


@lru_cache
def impact(size=1.0):
    t = seconds(1.3 * size)
    boom = np.sin(2 * np.pi * np.cumsum(34 + 95 * np.exp(-t * 16)) / SR) * np.exp(-t * 4 / size)
    slap = band(noise(len(t) / SR)[: len(t)], 300, 5000) * np.exp(-t * 30)
    return np.tanh((boom * 1.4 + slap * 0.9) * 1.8)


def glass():
    t = seconds(0.9)
    out = np.zeros((len(t), 2))
    burst = band(noise(0.9), 3000) * np.exp(-t * 28)
    out += burst[:, None] * 0.6
    for _ in range(55):
        start = int(RNG.exponential(0.09) * SR)
        if start >= len(t):
            continue
        x = t[: len(t) - start]
        ping = np.sin(2 * np.pi * RNG.uniform(2200, 9500) * x) * np.exp(-x * RNG.uniform(14, 45))
        pan = RNG.uniform(0, 1)
        out[start:] += np.outer(ping, [1 - pan, pan]) * RNG.uniform(0.05, 0.22)
    return out


@lru_cache
def key():
    t = seconds(0.09)
    return (band(noise(0.09), 1200, 7000) * np.exp(-t * 140) + np.sin(2 * np.pi * 210 * t) * np.exp(-t * 75) * 0.8)


@lru_cache
def bell(pitch, duration=1.6):
    t = seconds(duration)
    parts = ((1, 1, 2.2), (2.01, 0.5, 3.5), (3.02, 0.3, 5), (5.4, 0.2, 9))
    return sum(level * np.sin(2 * np.pi * pitch * ratio * t) * np.exp(-t * fall) for ratio, level, fall in parts)


def riser(steps):
    t = seconds(steps * STEP)
    x = t / t[-1]
    tone = np.sin(2 * np.pi * np.cumsum(180 * 2 ** (x * 3)) / SR) * 0.25
    return (band(noise(steps * STEP), 1500)[: len(t)] * 0.5 + tone) * x ** 2


# ---------- the song ----------

def shifted(pattern, bar):
    return [(bar * BAR + step, *rest) for step, *rest in pattern]


RIFF_A = [(0, 3, 0, False), (3, 1, 0, True), (4, 1, 0, True), (6, 1, 0, True), (7, 1, 0, True),
          (8, 2, 3, False), (10, 2, 5, False), (12, 1, 0, True), (13, 1, 0, True), (14, 1, 6, False), (15, 1, 5, False)]
RIFF_B = [(0, 3, 0, False), (3, 1, 0, True), (4, 1, 0, True), (6, 1, 0, True), (7, 1, 0, True),
          (8, 2, 10, False), (10, 1, 0, True), (11, 1, 0, True), (12, 2, 7, False), (14, 2, 5, False)]
CHUG = [(s, 1, 0, True) for s in range(8)] + [(8, 4, 0, False), (12, 2, 3, False), (14, 2, 5, False)]
CHUG_C = [(s, 1, -4 + 12, True) for s in range(8)] + [(8, 4, 8, False), (12, 4, 10, False)]
STAMP_HIT = [(0, 3, 0, False), (3, 1, 0, True), (4, 1, 0, True), (6, 2, 3, False), (8, 4, 0, False), (12, 2, 6, False), (14, 2, 5, False)]


def riffs():
    out = [(T["enough"], 2, 0, False)]
    out += shifted(RIFF_A, 4) + shifted(RIFF_B, 5)
    for bar in range(6, 11):
        out += shifted(STAMP_HIT, bar)
    out += [(176, 16, 8, False), (192, 16, 10, False)]
    out += shifted(CHUG, 13) + shifted(CHUG_C, 14) + shifted(RIFF_B, 15)
    out += [(288 + s, 1, 0, True) for s in range(0, 16)]
    out += [(304, 4, 3, False), (308, 4, 5, False), (312, 4, 7, False), (316, 3, 10, False)]
    for start in CHORUS:
        out += [(start, 8, 8, False), (start + 8, 8, 10, False), (start + 16, 8, 3, False), (start + 24, 6, 10, False)]
    out += [(T["lastChord"], 32, 0, False)]
    return out


CHORUS = (T["scenes"]["board"], T["scenes"]["finale"])
CHORUS_MELODY = [(0, 4, 12, 0), (4, 4, 15, 0), (8, 6, 17, -2), (14, 2, 19, 0), (16, 6, 22, -2), (22, 2, 19, 0), (24, 4, 17, 0), (28, 4, 22, -2)]
MELODY = [(64, 6, 12, 0), (70, 2, 15, 0), (72, 4, 17, -2), (76, 4, 15, 0), (80, 8, 19, -2), (88, 4, 17, 0), (92, 4, 15, 0),
          *((start + step, *rest) for start in CHORUS for step, *rest in CHORUS_MELODY), (T["lastChord"], 20, 24, -2)]


def drums():
    dry = Track()
    beats = {
        "rock": ([0, 3, 8, 10], [4, 12], range(0, 16, 2)),
        "stamp": ([0, 2, 6, 8, 11], [4, 12], range(0, 16, 2)),
        "half": ([0, 10], [8], range(0, 16, 4)),
        "fast": ([0, 2, 6, 8, 10, 14], [4, 12], range(0, 16, 2)),
    }
    plan = {4: "rock", 5: "rock", **{b: "stamp" for b in range(6, 11)}, 11: "half", 12: "half",
            13: "rock", 14: "fast", 15: "fast", **{b: "fast" for b in range(20, 24)}}
    for bar, name in plan.items():
        kicks, snares, hats = beats[name]
        for s in kicks:
            dry.add(bar * BAR + s, kick(), 0.68)
        for s in snares:
            dry.add(bar * BAR + s, snare(), 0.72)
        for s in hats:
            dry.add(bar * BAR + s, hat(0.09 if s % 4 == 0 else 0.04), 0.3 if s % 4 == 0 else 0.2, 0.3)
    # Quiet pulse before the drop, growing with the pile.
    for s in range(0, 48, 4):
        dry.add(s, kick(), 0.12 + s / 160)
    for s in range(48, 60):
        dry.add(s, snare(), 0.18 + (s - 48) * 0.045)
    dry.add(T["enough"], kick(), 1)
    dry.add(T["enough"], snare(), 0.8)
    # Fills into the next part.
    for bar in (5, 10, 15, 21):
        for i, pitch in enumerate((210, 170, 130, 95)):
            dry.add(bar * BAR + 12 + i, tom(pitch), 0.6, 0.5 - i * 0.33)
    # Private part: heartbeat. Figures: a roll up to the last chorus.
    for s in range(256, 288, 8):
        dry.add(s, kick(), 0.6)
        dry.add(s + 2, kick(), 0.35)
    for s in range(288, 304, 4):
        dry.add(s, kick(), 0.8)
    for s in range(304, 312, 2):
        dry.add(s, snare(), 0.4)
    for s in range(312, 319):
        dry.add(s, snare(), 0.3 + (s - 312) * 0.07)
    for s in (T["lastChord"],):
        dry.add(s, kick(), 1)
        dry.add(s, snare(), 0.8)
    for s in (64, 96, 176, 192, 208, 304, *CHORUS, *(s + 16 for s in CHORUS), T["lastChord"]):
        dry.add(s, crash(), 0.34)
    return dry


def effects():
    fx = Track()
    for i, s in enumerate(T["shutters"]):
        fx.add(s, shutter(), 2.4 if i < 14 else 1.5, 0.4 * np.sin(i * 2.4))
    fx.add(44, riser(16), 0.4)
    fx.add(T["enough"], impact(0.35), 0.6)
    fx.add(64, impact(1.6), 0.9)
    fx.add(64, glass(), 0.5)
    for stamp, crack in zip(T["stamps"], T["shatters"]):
        fx.add(stamp - 8, whoosh(0.3), 0.35, -0.4, -0.3)
        fx.add(stamp, impact(0.6), 0.75)
        fx.add(crack, glass(), 0.85)
    fx.add(T["keep"] - 6, whoosh(0.6), 0.4)
    for i, semitones in enumerate((24, 31, 36)):
        fx.add(T["keep"] + i * 0.5, bell(note(semitones)), 0.3, i * 0.3 - 0.3)
    for s in T["keys"]:
        fx.add(s, key(), 0.9, 0.25)
    # Clean notes over the heartbeat, like a quiet search.
    for i, semitones in enumerate((24, 31, 34, 36, 34, 31, 27, 31) * 2):
        fx.add(256 + i * 2, bell(note(semitones), 0.9), 0.13, 0.6 * (-1) ** i)
    fx.add(T["lock"], impact(0.5), 0.5)
    for gap in (0, 0.07):
        fx.add(T["lock"], key(), 1.0, 0, gap)
    fx.add(272, riser(16), 0.18)
    for s in range(288, 304):
        fx.add(s, key(), 0.35, 0.5 * (-1) ** s)
    fx.add(T["total"], impact(), 0.8)
    fx.add(304, riser(15), 0.35)
    for start in CHORUS:
        fx.add(start, impact(1.6), 0.8)
    # The year lands on the others.
    for i, semitones in enumerate((24, 28, 31, 36)):
        fx.add(T["scenes"]["board"] + 11 + i * 0.5, bell(note(semitones)), 0.3, i * 0.3 - 0.45)
    fx.add(T["lastChord"], impact(2), 0.8)
    return fx


def room(audio, duration, level):
    t = seconds(duration)
    wet = [fftconvolve(audio[:, c], band(noise(duration), 250, 6500) * np.exp(-t * 6.9 / duration))[:LENGTH] for c in (0, 1)]
    wet = np.stack(wet, 1)
    return audio + wet / np.sqrt(duration * SR / 8) * level


def level(audio, target):
    """Scales a part so its loud passages (95th percentile over 50 ms) reach the target."""
    mono = audio if audio.ndim == 1 else audio.mean(1)
    window = SR // 20
    blocks = np.sqrt((mono[: len(mono) // window * window].reshape(-1, window) ** 2).mean(1))
    return audio * target / np.percentile(blocks[blocks > 1e-5], 95)


def main(path):
    riff = riffs()
    left, right = (level(guitar(riff, take), 0.25) for take in (1, 2))
    guitars = np.stack([left + right * 0.12, right + left * 0.12], 1)
    solo, echo = lead(MELODY)
    peak = level(solo, 1.0) / (solo + 1e-12)
    scale = float(np.median(peak[np.abs(solo) > 1e-3])) * 0.2
    solo = np.stack([solo + echo * 0.4, solo * 0.9 + echo], 1) * scale
    low = level(bass(riff), 0.14)[:, None]

    music = room(guitars + solo, 0.7, 0.12) + low
    # The music steps back for each impact, so the hits read.
    t = np.arange(LENGTH) / SR
    duck = np.ones(LENGTH)
    for s in (*T["stamps"], T["keep"], T["total"]):
        since = t - s * STEP
        duck *= np.where(since >= 0, 1 - 0.45 * np.exp(-np.maximum(since, 0) * 9), 1)
    mix = music * duck[:, None] + room(drums().audio, 0.9, 0.16) * 0.55 + room(effects().audio, 1.2, 0.2) * 0.6

    mix = np.stack([band(mix[:, c], 28) for c in (0, 1)], 1)
    mix = np.tanh(mix * 0.95)
    fade = int(SR * 1.2)
    mix[-fade:] *= np.linspace(1, 0, fade)[:, None] ** 1.5
    mix *= 0.8 / np.abs(mix).max()
    soundfile.write(path, mix, SR, subtype="PCM_16")
    print(f"{LENGTH / SR:.1f} seconds")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
