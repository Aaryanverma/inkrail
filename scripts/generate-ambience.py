#!/usr/bin/env python3
"""Render the six stereo sound banks and their shared playback instructions."""

import argparse
import json
from math import cos, exp, sin, sqrt, tan, tanh, tau
from pathlib import Path
import random
import struct
import wave

RESOURCES = Path(__file__).resolve().parents[1] / "Sources/Inkrail/Resources"
RATE = 22050


class Clip:
    """One continuous texture or a complete event, with shared stereo timing."""

    def __init__(self, seconds, rng):
        self.rng = rng
        self.seconds = seconds
        self.frames = round(seconds * RATE)
        self.left = [0.] * self.frames
        self.right = [0.] * self.frames

    def taper(self, seconds):
        # Events can play in any order. Bring both ends to silence within the clip.
        length = round(seconds * RATE)
        for i in range(length):
            level = .5 - .5 * cos(tau / 2 * i / length)
            for channel in (self.left, self.right):
                channel[i] *= level
                channel[-i - 1] *= level

    def movement(self, steps, depth):
        """Periodic wind or turbulence, sampled at audio control rate."""
        points = [self.rng.uniform(1 - depth, 1 + depth) for _ in range(steps)]

        def value(time):
            position = time * steps / self.seconds
            i = int(position)
            blend = .5 - .5 * cos(tau / 2 * (position - i))
            return points[i % steps] * (1 - blend) + points[(i + 1) % steps] * blend

        return value

    def noise(self, low, high):
        """Band-pass white noise. Warm up the filter before the first sample."""
        lower, upper = tan(tau * low / (2 * RATE)), tan(tau * high / (2 * RATE))
        bandwidth = upper - lower
        product = lower * upper
        scale = 1 / (1 + bandwidth + product)
        a = 2 * (1 - product) * scale
        b = (bandwidth - 1 - product) * scale
        samples = [self.rng.random() - .5 for _ in range(self.frames)]
        x1 = x2 = y1 = y2 = 0.
        for i in range(-RATE, self.frames):
            x = samples[i]
            y = x - x2 + a * y1 + b * y2
            x2, x1 = x1, x
            y2, y1 = y1, y
            if i >= 0:
                samples[i] = y
        rms = sqrt(sum(x * x for x in samples) / self.frames)
        return [x / rms for x in samples]

    def bed(self, low, high, gain, width=.6, envelope=None):
        """Blend a common sound with independent stereo detail. Interpolate level every 5 ms."""
        mid, side = self.noise(low, high), self.noise(low, high)
        if envelope is None:
            envelope = self.movement(21, .17)
        block = 105
        level = envelope(0)
        for start in range(0, self.frames, block):
            end = envelope((start + block) / RATE)
            step = (end - level) / block
            for i in range(start, min(start + block, self.frames)):
                self.left[i] += gain * level * (mid[i] + width * side[i])
                self.right[i] += gain * level * (mid[i] - width * side[i])
                level += step
            level = end

    def pulse(self, time, pan, gain, hz, decay, noise=0., attack=.0007, bend=0.):
        """A vibrating surface or call, with optional impact noise and changing pitch."""
        first = round(time * RATE)
        left, right = sqrt(1 - pan), sqrt(1 + pan)
        phase = low = 0.
        step = tau * hz / RATE
        cutoff = 1 - exp(-step * 1.9)
        release = exp(-1 / (decay * RATE))
        for i in range(min(round(7 * decay * RATE), self.frames - first)):
            sound = sin(phase)
            if noise:
                low += cutoff * (self.rng.uniform(-1, 1) - low)
                sound += noise * low
            value = gain * min(1, i / (attack * RATE)) * sound
            j = first + i
            self.left[j] += left * value
            self.right[j] += right * value
            phase += step * (1 + bend * i / (decay * RATE))
            gain *= release


class Scene:
    """Lay consecutive regions into one WAV. Metadata times are in seconds."""

    def __init__(self, seed):
        self.rng = random.Random(seed)
        self.layers = []
        self.clips = []
        self.frames = 0

    def layer(self, count, seconds, gain, **timing):
        clips = [Clip(seconds, self.rng) for _ in range(count)]
        regions = []
        for clip in clips:
            start = self.frames
            self.frames += clip.frames
            regions.append((start / RATE, self.frames / RATE))
        self.layers.append(dict(regions=regions, gain=gain, **timing))
        self.clips.append(clips)
        return clips

    def write(self, path, rms_db):
        # Match the loudness of the *mix*. Equal-power fades keep one bed at
        # unit power. Events contribute their energy at the mean trigger rate.
        power = 0.
        for layer, clips in zip(self.layers, self.clips):
            if "interval" in layer:
                for clip in clips:
                    clip.taper(.01)
            period = sum(layer["interval"]) / 2 if "interval" in layer else clips[0].seconds
            if "rest" in layer:
                period += sum(layer["rest"]) / (2 * len(clips))
            energy = sum(x * x for c in clips for ch in (c.left, c.right) for x in ch)
            lo, hi = layer["gain"]
            mean_square_gain = (lo * lo + lo * hi + hi * hi) / 3
            power += mean_square_gain * energy / (2 * len(clips) * RATE * period)
        scale = 10 ** (rms_db / 20) * 32768 / sqrt(power)
        with wave.open(str(path), "wb") as output:
            output.setparams((2, 2, RATE, 0, "NONE", "not compressed"))
            for clips in self.clips:
                for clip in clips:
                    # Gently round off isolated cracks to leave room for typing.
                    pcm = [round(22500 * tanh(x * scale / 22500))
                           for pair in zip(clip.left, clip.right) for x in pair]
                    output.writeframesraw(struct.pack(f"<{len(pcm)}h", *pcm))


def rain(scene, roof=False):
    wind, = scene.layer(1, 7, (.80, 1.20), duration=(2.8, 4.3), fade=1.15)
    rain, = scene.layer(1, 8, (.85, 1.15), duration=(3.4, 5.1), fade=1.4)
    drops, = scene.layer(1, 9, (.90, 1.10), duration=(3.1, 5.5), fade=.95)
    wind.bed(80, 450, .62, .4, wind.movement(3, .10))
    rain.bed(350, 1800, .72 if roof else .94, .75, rain.movement(5, .10))
    rain.bed(1800, 6050, .24 if roof else .57, .8, rain.movement(9, .15))
    rand = scene.rng.uniform
    for _ in range(drops.seconds * (150 if roof else 220)):
        time, pan = rand(0, drops.seconds), rand(-.89, .89)
        size = rand(.15, 1) ** 2
        if roof:
            # Impacts on different parts of the roof excite the same wooden panels.
            gain = size * rand(.5, 3.1)
            pitch = rand(.7, 1.38)
            drops.pulse(time, pan, .69 * gain, pitch * 418, .006, 4.4)
            drops.pulse(time, pan, .44 * gain, pitch * 1240, .003, 4.8)
            drops.pulse(time, pan, .22 * gain, pitch * 190, .013)
        else:
            # Fast splashes with a rising bubble tone under the initial spray.
            drops.pulse(time, pan, size * 1.6, rand(940, 3780), rand(.002, .006),
                        noise=3.6, bend=.08)


def ocean(scene):
    wash, = scene.layer(1, 6, (.88, 1.12), duration=(2.6, 4.1), fade=1.15)
    waves = scene.layer(3, 6, (.81, 1.17), interval=(6.1, 9.3), delay=(0, 1.8))
    # Low swell leads breaking foam. Each breaker has a different shape and
    # remains intact even as the gap to the next breaker changes.
    bands = [(46, 210, .96, .37, -.65, 1.7, 2.15),
             (188, 915, .89, .65, 0, .84, 2.65),
             (760, 3400, .63, .83, .55, .42, 2.10),
             (2100, 6540, .23, .87, 1.1, .8, 2.55)]
    for low, high, level, width, *_ in bands:
        wash.bed(low, high, .33 * level, width, wash.movement(9, .2))
    for clip, (crest, speed) in zip(waves, [(2.2, 1), (2.6, .83), (1.95, 1.12)]):
        chop = clip.movement(24, .31)
        for low, high, level, width, lag, rise, fall in bands:
            def surf(time):
                dt = (time - crest) / speed - lag
                wave = exp(-(dt / (rise if dt < 0 else fall)) ** 2)
                return wave * (chop(time) if low >= 760 else 1)
            clip.bed(low, high, 1.12 * level, width, surf)
        clip.taper(.85)


def quiet_night(scene):
    wind, = scene.layer(1, 15, (.85, 1.15), duration=(4.2, 8.1), fade=1.9)
    wind.bed(68, 186, .63, .38, wind.movement(6, .30))
    wind.bed(345, 974, .21, .72, wind.movement(9, .54))
    wind.bed(3570, 4880, .036, .8)
    # Three crickets in different parts of the grass, each with its own clock.
    rand = scene.rng.uniform
    for pitch, pan in [(2480, -.7), (3180, .78), (3910, .21)]:
        spacing = rand(.024, .038)
        calls = scene.layer(10, .30, (.80, 1.20), interval=(1.3, 3.9), delay=(.1, 2.5), rest=(6, 14))
        for clip in calls:
            gain = rand(.24, .57) * .68
            for k in range(scene.rng.randint(3, 6)):
                clip.pulse(.015 + k * spacing, pan, gain, pitch * rand(.994, 1.006),
                           .009, .38, .004, .009)


def train(scene):
    rail, = scene.layer(1, 14.4, (.90, 1.10), duration=(4.5, 8.2), fade=1.75)
    rail.bed(44, 133, .94, .32, rail.movement(11, .17))
    rail.bed(168, 464, .48)
    rail.bed(560, 1780, .26, .7)
    rail.bed(1220, 1285, .156, .4, rail.movement(7, .85))
    # One region per joint, including both bogies. Preserve the old beat
    # (28 joints per 24 seconds) while varying the timbre of the impacts.
    rand = scene.rng.uniform
    for clip in scene.layer(12, .8, (.92, 1.08), interval=(24 / 28, 24 / 28)):
        for offset, level, pan in [(0, 1., -.26), (.38, .52, .43)]:
            for axle in (0., .118):
                hit = .02 + offset + axle + rand(-.004, .004)
                gain = level * rand(1.6, 2.8)
                clip.pulse(hit, pan, gain, rand(86, 112), .046, 3.1, .003)
                clip.pulse(hit, pan, .62 * gain, rand(292, 360), .016, 3.9)
                clip.pulse(hit, pan, .39 * gain, rand(895, 1090), .012, 3.8)
                clip.pulse(hit, pan, .18 * gain, 1785, .025, 1.5)
                clip.pulse(hit + .032, -pan, .27 * gain, 158, .066, 2.4)


def fire(scene):
    # The CC0 source is the original Inkrail fire edit. A complementary
    # first-order crossover keeps its spectral balance after decorrelation.
    with wave.open(str(Path(__file__).parent / "fixtures/fire-source.wav"), "rb") as source:
        assert source.getparams()[:4] == (2, 2, RATE, 24 * RATE)
        pcm = struct.unpack(f"<{2 * source.getnframes()}h", source.readframes(source.getnframes()))
    rumble, = scene.layer(1, 8, (.92, 1.08), duration=(2.1, 3.6), fade=.94)
    crackles = scene.layer(6, 2, (.82, 1.18), duration=(1.35, 1.95), fade=.17)
    snaps = scene.layer(8, .5, (.72, 1.0), interval=(2.5, 6.5), delay=(.8, 3.8))
    # Isolate the loudest clusters in the high band. Keeping them out of
    # the background makes each distinct pop a separately scheduled event.
    starts = [.3, 2.55, 5.9, 10.25, 12.45, 17.1]
    accents = [5.13, 8.26, 9.34, 14.61, 15.23, 16.08, 19.71, 20.71]
    t = tan(tau * 700 / (2 * RATE))
    a, b = t / (1 + t), (1 - t) / (1 + t)
    for channel, side in enumerate(("left", "right")):
        x = pcm[channel::2]
        low = []
        prev = 0.
        for i in range(-RATE, len(x)):
            prev = a * (x[i] + x[i-1]) + b * prev
            if i >= 0:
                low.append(prev)
        setattr(rumble, side, low[:rumble.frames])
        for clip, offset in zip(crackles + snaps, starts + accents):
            first = round(offset * RATE)
            setattr(clip, side, [x[i] - low[i] for i in range(first, first + clip.frames)])
    for clip in snaps:
        clip.taper(.07)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=RESOURCES)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    manifest = {}
    for name, render, seed, level in [
        ("rain", rain, 301, -29.5),
        ("ocean", ocean, 942, -28),
        ("fire", fire, 0, -29.5),
        ("train", train, 903, -27),
        ("rain-on-roof", lambda scene: rain(scene, roof=True), 723, -28),
        ("quiet-night", quiet_night, 524, -30),
    ]:
        scene = Scene(seed)
        render(scene)
        path = args.output / f"ambient-{name}.wav"
        scene.write(path, level)
        manifest[name] = scene.layers
        print(f"Rendered {path.name}", flush=True)

    path = args.output / "ambient-scenes.json"
    path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {path.name}", flush=True)


if __name__ == "__main__":
    main()
