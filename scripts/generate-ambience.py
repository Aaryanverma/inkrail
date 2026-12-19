#!/usr/bin/env python3
"""Render five synthesized stereo loops and include the recorded fireplace."""

import argparse
from math import cos, exp, sin, sqrt, tan, tanh, tau
from pathlib import Path
import random
import shutil
import struct
import wave

RESOURCES = Path(__file__).resolve().parents[1] / "Sources/Inkrail/Resources"
RATE = 22050
SECONDS = 24
FRAMES = SECONDS * RATE


def swell(time, center, rise, fall):
    """A smooth, asymmetric crest that repeats across the loop boundary."""
    dt = (time - center + SECONDS / 2) % SECONDS - SECONDS / 2
    return exp(-(dt / (rise if dt < 0 else fall)) ** 2)


class Scene:
    def __init__(self, seed):
        self.rng = random.Random(seed)
        self.left = [0.] * FRAMES
        self.right = [0.] * FRAMES

    def movement(self, steps, depth):
        """Periodic wind or turbulence, sampled at audio control rate."""
        points = [self.rng.uniform(1 - depth, 1 + depth) for _ in range(steps)]

        def value(time):
            position = time * steps / SECONDS
            i = int(position)
            blend = .5 - .5 * cos(tau / 2 * (position - i))
            return points[i % steps] * (1 - blend) + points[(i + 1) % steps] * blend

        return value

    def noise(self, low, high):
        """Band-pass white noise. Warm up the filter with its own tail for cyclic playback."""
        lower, upper = tan(tau * low / (2 * RATE)), tan(tau * high / (2 * RATE))
        bandwidth = upper - lower
        product = lower * upper
        scale = 1 / (1 + bandwidth + product)
        a = 2 * (1 - product) * scale
        b = (bandwidth - 1 - product) * scale
        samples = [self.rng.random() - .5 for _ in range(FRAMES)]
        x1 = x2 = y1 = y2 = 0.
        for i in range(-RATE, FRAMES):
            x = samples[i]
            y = x - x2 + a * y1 + b * y2
            x2, x1 = x1, x
            y2, y1 = y1, y
            if i >= 0:
                samples[i] = y
        rms = sqrt(sum(x * x for x in samples) / FRAMES)
        return [x / rms for x in samples]

    def bed(self, low, high, gain, width=.6, envelope=None):
        """Blend a common sound with independent stereo detail. Interpolate level every 5 ms."""
        mid, side = self.noise(low, high), self.noise(low, high)
        if envelope is None:
            envelope = self.movement(21, .17)
        block = 105
        level = envelope(0)
        for start in range(0, FRAMES, block):
            end = envelope((start + block) / RATE)
            step = (end - level) / block
            for i in range(start, start + block):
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
        for i in range(round(7 * decay * RATE)):
            sound = sin(phase)
            if noise:
                low += cutoff * (self.rng.uniform(-1, 1) - low)
                sound += noise * low
            value = gain * min(1, i / (attack * RATE)) * sound
            j = (first + i) % FRAMES
            self.left[j] += left * value
            self.right[j] += right * value
            phase += step * (1 + bend * i / (decay * RATE))
            gain *= release

    def write(self, path, rms_db):
        for channel in (self.left, self.right):
            mean = sum(channel) / FRAMES
            for i in range(FRAMES):
                channel[i] -= mean
        rms = sqrt(sum(a * a + b * b for a, b in zip(self.left, self.right)) / (2 * FRAMES))
        scale = 10 ** (rms_db / 20) / rms
        # Round off isolated cracks, leaving headroom for typing over the ambience.
        pcm = [round(22500 * tanh(x * scale * 32768 / 22500))
               for pair in zip(self.left, self.right) for x in pair]
        with wave.open(str(path), "wb") as output:
            output.setparams((2, 2, RATE, 0, "NONE", "not compressed"))
            output.writeframes(struct.pack(f"<{len(pcm)}h", *pcm))


def rain(scene, roof=False):
    rand = scene.rng.uniform
    gust = scene.movement(9, .25)
    scene.bed(80, 450, .62, .4, gust)
    scene.bed(350, 1800, .72 if roof else .94, .75, gust)
    scene.bed(1800, 6050, .24 if roof else .57, .8)
    for _ in range(SECONDS * (150 if roof else 220)):
        time, pan = rand(0, SECONDS), rand(-.89, .89)
        size = rand(.15, 1) ** 2
        if roof:
            # Impacts on different parts of the roof excite the same wooden panels.
            gain = size * rand(.5, 3.1)
            pitch = rand(.7, 1.38)
            scene.pulse(time, pan, .69 * gain, pitch * 418, .006, 4.4)
            scene.pulse(time, pan, .44 * gain, pitch * 1240, .003, 4.8)
            scene.pulse(time, pan, .22 * gain, pitch * 190, .013)
        else:
            # Fast splashes with a rising bubble tone under the initial spray.
            scene.pulse(time, pan, size * 1.6, rand(940, 3780), rand(.002, .006),
                        noise=3.6, bend=.08)


def ocean(scene):
    # Three different breakers with a low swell ahead of the breaking foam.
    waves = [(1.5, .89), (9.8, 1.18), (16.9, .76)]
    chop = scene.movement(94, .31)

    def surf(time, lag, rise, fall):
        return .23 + sum(gain * swell(time, crest + lag, rise, fall) for crest, gain in waves)

    scene.bed(46, 210, .96, .37, lambda t: surf(t, -.65, 2.1, 2.5))
    scene.bed(188, 915, .89, .65, lambda t: surf(t, 0, .84, 3.0))
    scene.bed(760, 3400, .63, .83, lambda t: chop(t) * surf(t, .55, .42, 2.4))
    scene.bed(2100, 6540, .23, .87, lambda t: chop(t) * surf(t, 1.1, .8, 3.05))


def quiet_night(scene):
    rand = scene.rng.uniform
    scene.bed(68, 186, .63, .38, scene.movement(8, .36))
    scene.bed(345, 974, .21, .72, scene.movement(13, .54))
    scene.bed(3570, 4880, .036, .8)
    # Each cricket has its own pitch, pulse spacing and position in the grass.
    for _ in range(3):
        pitch = rand(2480, 4030)
        pan, spacing = rand(-.93, .93), rand(.024, .038)
        time = rand(0, 1)
        while time < SECONDS:
            gain = rand(.24, .57) * .68
            for k in range(scene.rng.randint(3, 6)):
                scene.pulse(time + k * spacing, pan, gain, pitch * rand(.994, 1.006),
                            .009, .38, .004, .009)
            time += rand(1.3, 3.9)


def train(scene):
    rand = scene.rng.uniform
    scene.bed(44, 133, .94, .32)
    scene.bed(168, 464, .48)
    scene.bed(560, 1780, .26, .7)
    scene.bed(1220, 1285, .156, .4, scene.movement(11, .85))
    # Paired wheels crossing rail joints. The further bogie is quieter and darker.
    for joint in range(28):
        time = joint * SECONDS / 28 + .06 * sin(tau * joint / 28)
        for offset, level, pan in [(0, 1., -.26), (.38, .52, .43)]:
            for axle in (0., .118):
                hit = time + offset + axle + rand(-.004, .004)
                gain = level * rand(1.6, 2.8)
                scene.pulse(hit, pan, gain, rand(86, 112), .046, 3.1, .003)
                scene.pulse(hit, pan, .62 * gain, rand(292, 360), .016, 3.9)
                scene.pulse(hit, pan, .39 * gain, rand(895, 1090), .012, 3.8)
                scene.pulse(hit, pan, .18 * gain, 1785, .025, 1.5)
                scene.pulse(hit + .032, -pan, .27 * gain, 158, .066, 2.4)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=RESOURCES)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    for name, render, seed, level in [
        ("rain", rain, 301, -29.5),
        ("ocean", ocean, 942, -28),
        ("train", train, 903, -27),
        ("rain-on-roof", lambda scene: rain(scene, roof=True), 723, -28),
        ("quiet-night", quiet_night, 524, -30),
    ]:
        scene = Scene(seed)
        render(scene)
        path = args.output / f"ambient-{name}.wav"
        scene.write(path, level)
        print(f"Rendered {path.name}", flush=True)

    # Fire is a field recording. See docs/DEVELOPMENT.md for the original edit.
    if args.output.resolve() != RESOURCES:
        shutil.copyfile(RESOURCES / "ambient-fire.wav", args.output / "ambient-fire.wav")
        print("Copied ambient-fire.wav", flush=True)


if __name__ == "__main__":
    main()
