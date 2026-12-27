#!/usr/bin/env python3
"""Compile the hearth's forward-only edits and frame sheets from the silent movie.

Development only. Requires FFmpeg with libwebp. No frame matching, video seeking
or brightness sampling is needed on the user's machine.
"""
import argparse
import itertools
import math
from pathlib import Path
import random
import subprocess

ROOT = Path(__file__).resolve().parents[1]
RESOURCES = ROOT / 'Sources/Inkrail/Resources'
SOURCE = ROOT / 'scripts/fixtures/desk-fireplace.mp4'
N = 200
LENGTH = 24 * 60 * 30
WIDTH, HEIGHT = 64, 60


def ramp(x):
    x = min(1, max(0, x))
    return x * x * (3 - 2*x)


def masks(x, y):
    # The diagonal and upright logs divide two independent flames and the coals.
    # Coordinates refer to a 512 x 480 reference frame in both renderers.
    top = ramp((314 - .46*x - y)/33) * ramp((351 - x)/61)
    right = ramp((x - 256 - .22*(y - 184))/39)
    return top, (1-top)*right, (1-top)*(1-right)


def analyze(frames, zone):
    # Compare appearance and motion in a five-frame neighborhood. Prefer edits
    # where the difference is smaller than an ordinary step in this region.
    weights = [masks(8*x+4, 8*y+4)[zone] for y in range(HEIGHT) for x in range(WIDTH)]
    light = [sum(v*w for v, w in zip(frame, weights))/len(frame) for frame in frames]
    samples = [[v*math.sqrt(w) for v, w in zip(frame, weights) if w > .01] for frame in frames]
    distance = [[math.dist(a,b) for b in samples] for a in samples]
    typical = sum(distance[i][i+1] for i in range(N-1))/(N-1)
    matches = {}
    for a in range(2, N-2):
        matches[a] = {b: sum(w * distance[a+i][b+i] for i,w in
                            zip(range(-2,3), (.1,.22,.36,.22,.1))) / typical
                      for b in range(3, N-46)}
    return light, matches


def sequence(zone, matches, joins):
    rng = random.Random(19901+zone)
    first = (128,138,124)[zone]
    position = first
    reach = 3 if zone == 2 else 2
    # The last cut lands in a passage that continues into the first frame.
    # Stagger edits across zones and spread reuse over the entire source.
    best = {a: sorted(row, key=row.get)[:18] for a,row in matches.items()}
    use = [0]*N
    seen = [-1000]*N
    track = []
    while len(track) < LENGTH:
        t = len(track)
        left = LENGTH-t
        closing = left <= 130
        target = rng.randint(72,118) if zone == 2 else rng.randint(40,86)
        limit = min(N-position-4, left-(20 if closing else 50), 136 if zone == 2 else 84)
        score = math.inf
        for d in range(26,limit+1):
            a = position+d
            for b in ([first-left+d] if closing else best[a]):
                if not closing and (abs(b-a)<25 or position-15 <= b < a):
                    continue
                recent = use[b+20]*.035 + (t+d-seen[b+20] < 90)*.7
                cost = (matches[a][b] + abs(d-target)*.005 + recent +
                        (t+d in joins)*2 + rng.random()*.21)
                if cost < score:
                    score, length, dest = cost, d, b
        assert math.isfinite(score)
        cut = t+length
        joins.update(range(cut-5,cut+6))
        for i in range(length-reach):
            f = position+i
            seen[f], use[f] = t+i, use[f]+1
            track.append((f,f,0))
        for i in range(-reach, reach):
            alpha = round(255*ramp((i+reach+.5)/(2*reach)))
            track.append((position+length+i, dest+i, alpha))
        position = dest+reach
        if closing:
            track.extend((f,f,0) for f in range(position, first))
    assert len(track) == LENGTH and track[-1][0]+1 == first
    return track


def timeline():
    pixels = subprocess.check_output(['ffmpeg','-v','error','-i',str(SOURCE),
        '-vf',f'scale={WIDTH}:{HEIGHT}:flags=area','-pix_fmt','gray','-f','rawvideo','-'])
    size = WIDTH*HEIGHT
    assert len(pixels) == size*N
    frames = [pixels[i:i+size] for i in range(0,len(pixels),size)]
    joins, tracks, lights = set(), [], []
    for zone in range(3):
        light, matches = analyze(frames, zone)
        tracks.append(sequence(zone, matches, joins))
        lights.append(light)

    def brightness(frame):
        return sum(l[a]+(l[b]-l[a])*alpha/255 for l,(a,b,alpha) in zip(lights,frame))

    # For each frame, store three (from, to, opacity) triples and one 6 Hz
    # reflection sample, expressed as percent shade over the nearby masonry.
    result = bytearray()
    frames = list(zip(*tracks))
    groups = [sum(map(brightness,frames[t:t+4]))/4 for t in range(0,LENGTH,4)]
    low, high = min(groups), max(groups)
    for t, frame in enumerate(frames):
        result.extend(itertools.chain.from_iterable(frame))
        result.append(round(16*(high-groups[t//4])/(high-low)))
    return result


def check(data):
    assert len(data) == LENGTH*10
    for i in (0,3,6):
        assert max(data[i::10]) < N and max(data[i+1::10]) < N
        assert data[i-10]+1 == data[i], 'abrupt transition at wrap'
        for t in range(i+10, len(data), 10):
            if data[t+2] == 0:
                assert data[t] == data[t+1] == data[t-9]+1, 'unblended cut'
    assert max(data[9::10]) <= 16 and min(data[9::10]) == 0
    assert all(data[9+i::40] == data[9::40] for i in (10,20,30))
    # Check every four-second window of the two flame sequences, including
    # windows crossing the wrap. The coals and reflection cannot mask a repeat.
    pairs = bytes(v for i in range(0,len(data),10) for v in (data[i],data[i+3]))
    doubled = pairs + pairs[:192]
    assert len({doubled[i:i+192] for i in range(0,len(pairs),2)}) == LENGTH
    print('PASS 30 minutes at 24 fps, no repeated four-second flame sequence')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='validate the shipped edit without FFmpeg')
    args = parser.parse_args()
    path = RESOURCES / 'desk-hearth.bin'
    if args.check:
        check(path.read_bytes())
    else:
        data = timeline()
        check(data)
        path.write_bytes(data)
        # Keep all 200 decoded frames to ~49 MB at four bytes per pixel.
        # Sharpen before tiling to preserve detail in the coals.
        subprocess.run(['ffmpeg','-v','error','-y','-i',str(SOURCE),
            '-vf','scale=256:240:flags=lanczos,unsharp=3:3:0.55,tile=10x10','-c:v','libwebp',
            '-quality','88','-compression_level','4','-fps_mode','vfr',
            str(RESOURCES / 'desk-fire-%d.webp')], check=True)
