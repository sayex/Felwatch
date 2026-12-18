#!/usr/bin/env python3
"""Draws Felwatch's own alert sounds into Felwatch/Media/Sounds.

Each sound is built here from plain tones: bells from a handful of
partials that fade at their own pace, plucks, a heartbeat. Nothing is
sampled, so the files are as free as the rest of the addon. Python's
standard library writes the samples; ffmpeg (with libvorbis) turns them
into the Ogg Vorbis files the game plays.

Run from the repository root:  python3 tools/make_sounds.py
"""

import math
import os
import random
import shutil
import struct
import subprocess
import sys
import tempfile
import wave

RATE = 44100
OUT = os.path.join("Felwatch", "Media", "Sounds")
# Loud enough to stand out in a fight, a little under the game's own
# alerts at the same volume setting.
PEAK = 0.72


def silence(seconds):
    return [0.0] * int(seconds * RATE)


def mix(into, sound, at=0.0, gain=1.0):
    start = int(at * RATE)
    if len(into) < start + len(sound):
        into.extend([0.0] * (start + len(sound) - len(into)))
    for index, value in enumerate(sound):
        into[start + index] += value * gain
    return into


def bell(frequency, seconds, partials, attack=0.002, detune=0.0):
    """Partials: (ratio of the frequency, loudness, seconds to fade to 1/e)."""
    out = []
    for index in range(int(seconds * RATE)):
        t = index / RATE
        value = 0.0
        for ratio, loudness, fade in partials:
            f = frequency * ratio
            value += loudness * math.exp(-t / fade) * math.sin(2 * math.pi * f * t)
            if detune:
                # A twin a hair out of tune: the slow shimmer of real metal.
                value += 0.5 * loudness * math.exp(-t / fade) * math.sin(2 * math.pi * (f + detune) * t)
        out.append(value * min(1.0, t / attack))
    return out


def pluck(frequency, seconds, fade):
    out = []
    for index in range(int(seconds * RATE)):
        t = index / RATE
        envelope = math.exp(-t / fade) * min(1.0, t / 0.0015)
        value = math.sin(2 * math.pi * frequency * t)
        value += 0.3 * math.sin(2 * math.pi * frequency * 2 * t) * math.exp(-t / (fade * 0.5))
        value += 0.12 * math.sin(2 * math.pi * frequency * 3 * t) * math.exp(-t / (fade * 0.3))
        out.append(value * envelope)
    return out


def thump(seconds, start, end, fade):
    """A low beat whose pitch falls from start to end, with a soft click."""
    rng = random.Random(7)
    out, phase = [], 0.0
    for index in range(int(seconds * RATE)):
        t = index / RATE
        frequency = end + (start - end) * math.exp(-t / 0.04)
        phase += 2 * math.pi * frequency / RATE
        # The octave above carries the beat on small speakers too.
        value = (math.sin(phase) + 0.4 * math.sin(2 * phase)) * math.exp(-t / fade)
        value += 0.25 * (rng.random() * 2 - 1) * math.exp(-t / 0.004)
        out.append(value * min(1.0, t / 0.002))
    return out


def lowpass(samples, cutoff):
    """One pole, to take the edge off the clicks."""
    alpha = 1 - math.exp(-2 * math.pi * cutoff / RATE)
    out, last = [], 0.0
    for value in samples:
        last += alpha * (value - last)
        out.append(last)
    return out


def finish(samples, tail=0.03):
    """Scales to the common peak and fades the very end to silence."""
    top = max(abs(value) for value in samples) or 1.0
    scaled = [value * PEAK / top for value in samples]
    fade = int(tail * RATE)
    for index in range(1, fade + 1):
        scaled[-index] *= (index - 1) / fade
    return scaled


# Bell partials: the ratios of a small struck bar, fading faster as they
# rise.
BRIGHT = [(1.0, 1.0, 0.45), (2.0, 0.32, 0.28), (2.76, 0.22, 0.18), (5.4, 0.08, 0.08)]
DEEP = [(1.0, 1.0, 0.75), (1.48, 0.42, 0.55), (2.0, 0.35, 0.45), (2.66, 0.22, 0.3), (3.9, 0.1, 0.16)]


def fel_chime():
    # Two strikes rising a fifth: the classic "look here".
    sound = silence(1.1)
    mix(sound, bell(1046.5, 1.0, BRIGHT), 0.0, 0.85)
    mix(sound, bell(1568.0, 0.95, BRIGHT), 0.11, 1.0)
    return finish(sound)


def shadow_gong():
    sound = bell(196.0, 1.6, DEEP, attack=0.004, detune=0.8)
    sound = mix(sound, bell(392.0, 0.6, BRIGHT), 0.0, 0.18)
    return finish(lowpass(sound, 5000))


def soul_spark():
    # A quick rising run of three notes, then a faint shimmer.
    sound = silence(0.75)
    for step, frequency in enumerate((659.3, 987.8, 1318.5)):
        mix(sound, pluck(frequency, 0.55, 0.16), step * 0.06, 0.8 + step * 0.1)
    mix(sound, bell(2637.0, 0.5, [(1.0, 1.0, 0.18)]), 0.15, 0.18)
    return finish(sound)


def heartbeat():
    sound = silence(0.7)
    mix(sound, thump(0.35, 140, 55, 0.09), 0.0, 1.0)
    mix(sound, thump(0.35, 120, 50, 0.08), 0.2, 0.75)
    return finish(lowpass(sound, 1800))


def crystal_ping():
    ping = bell(2093.0, 0.7, [(1.0, 1.0, 0.16), (2.4, 0.18, 0.07)])
    sound = silence(0.8)
    mix(sound, ping, 0.0, 1.0)
    mix(sound, ping, 0.16, 0.35)  # a faint echo
    return finish(sound)


SOUNDS = {
    "FelChime": fel_chime,
    "ShadowGong": shadow_gong,
    "SoulSpark": soul_spark,
    "Heartbeat": heartbeat,
    "CrystalPing": crystal_ping,
}


def write_wav(path, samples):
    with wave.open(path, "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(RATE)
        frames = b"".join(struct.pack("<h", int(max(-1.0, min(1.0, value)) * 32767)) for value in samples)
        out.writeframes(frames)


def main():
    if not shutil.which("ffmpeg"):
        sys.exit("ffmpeg is needed to write Ogg Vorbis files")
    os.makedirs(OUT, exist_ok=True)
    with tempfile.TemporaryDirectory() as work:
        for name, build in SOUNDS.items():
            wav = os.path.join(work, name + ".wav")
            write_wav(wav, build())
            ogg = os.path.join(OUT, name + ".ogg")
            subprocess.run(
                ["ffmpeg", "-loglevel", "error", "-y", "-i", wav, "-c:a", "libvorbis", "-q:a", "5",
                 "-map_metadata", "-1", ogg],
                check=True,
            )
            print("wrote", ogg)


if __name__ == "__main__":
    main()
