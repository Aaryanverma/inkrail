#!/usr/bin/env python3
"""Render the shared blank wax-seal atlas with NumPy and Pillow."""
from pathlib import Path

import numpy as np
from PIL import Image


RESOURCE = Path(__file__).resolve().parents[1] / "Sources/Inkrail/Resources/letter-seal-wax.png"
# Light at twice the final resolution so glints and tiny pits survive at 3x.
SCALE = 6
WIDTH, HEIGHT = 120 * SCALE, 96 * SCALE
TILE = (360, 288)
SHAPES = ("round", "oval", "scalloped")
# Body, transmitted light and deep shadow for each pigment, in atlas order.
COLORS = {
    "oxblood": ((127, 15, 23), (255, 73, 50), (44, 4, 10)),
    "forest": ((12, 69, 49), (83, 189, 129), (5, 22, 20)),
    "navy": ((14, 42, 80), (80, 142, 221), (3, 11, 27)),
    "plum": ((85, 23, 64), (212, 85, 156), (29, 6, 24)),
}


def smooth(t):
    t = np.clip(t, 0, 1)
    return t * t * (3 - 2 * t)


def bell(distance, width):
    return np.exp(-((distance / width) ** 2))


def grain(x, y):
    """Repeatable signed noise at integer lattice points, with 32-bit wraparound."""
    x = np.atleast_1d(x).astype(np.int32).view(np.uint32)
    y = np.atleast_1d(y).astype(np.int32).view(np.uint32)
    v = x * 0x7FEB352D + y * 0x864259AD + 0x4594F331
    v = (v ^ (v >> 16)) * 0x7FEB352D
    v = (v ^ (v >> 15)) * 0x846CA68B
    return (v ^ (v >> 16)) / 2147483648.0 - 1


def variation(x, y, spacing, seed):
    """Interpolate on a rotated grid to keep the grain off the pixel axes."""
    u, v = (.8 * x + .6 * y) / spacing, (-.6 * x + .8 * y) / spacing
    i, j = np.floor(u), np.floor(v)
    a, b = smooth(u - i), smooth(v - j)
    i += seed * 51
    top = (1 - a) * grain(i, j) + a * grain(i + 1, j)
    bottom = (1 - a) * grain(i, j + 1) + a * grain(i + 1, j + 1)
    return (1 - b) * top + b * bottom


def add_pores(height, x, y, rx, ry, seed):
    # Small trapped bubbles, mostly in the thicker pool beyond the die.
    i = np.arange(70)
    angle = 2 * np.pi * grain(i, seed)
    radius = np.where(i > 26, .9 + .12 * grain(i, seed + 9), .55 + .44 * grain(i, seed + 2))
    widths = .07 + .29 * (.5 + .5 * grain(i, seed + 5)) ** 3
    for cx, cy, width in zip(rx * np.cos(angle) * radius, ry * np.sin(angle) * radius, widths):
        rows, cols = np.ix_(np.abs(y[:, 0] - cy) < 2.7 * width, np.abs(x[0] - cx) < 2.7 * width)
        r2 = ((x[0, cols] - cx) ** 2 + (y[rows, 0] - cy) ** 2) / width ** 2
        height[rows, cols] -= width * (1.15 * np.exp(-1.6 * r2) - .21 * bell(r2 - 2.5, 2))


def surface(shape, x, y, seed):
    """Height above the page and signed distances inside the wax and die, in points."""
    rx, ry = (53, 35.8) if shape == "oval" else (42.1, 41)
    phase = {"round": .25, "oval": 1.7, "scalloped": -.65}[shape]
    radius = np.hypot(x / rx, y / ry)
    a = np.arctan2(y / ry, x / rx)
    scale = np.hypot(rx * np.cos(a), ry * np.sin(a))
    cloud, mid, small, speck, fine, dust = (
        variation(x, y, spacing, seed + n)
        for n, spacing in enumerate((8.2, 3.3, 1.32, .45, .22, .115))
    )

    # The free pour has an uneven outline. The rigid die barely wavers.
    outline = (1 + .050 * np.cos(a - 2.30) + .031 * np.sin(3 * a + phase)
               + .021 * np.sin(4 * a - 1.6) + .016 * np.cos(7 * a + phase)
               + .011 * np.sin(10 * a + 1.5) + .004 * np.cos(16 * a - 1.5)
               + .003 * np.sin(21 * a + phase) + .0018 * np.cos(29 * a - 1))
    if shape == "scalloped":
        lobes = np.sin(2 * a)
        outline += .066 * np.cos(11 * a + .48 * lobes) - .005 * np.cos(22 * a + .76 * lobes)
    elif shape == "oval":
        outline -= .006 + .010 * np.cos(3 * a + .8)
    die = (.774 if shape == "scalloped" else .787) + .003 * np.cos(3 * a + .1)
    die += .0019 * np.sin(5 * a + 1) + .0005 * np.cos(17 * a)
    edge = (outline - radius) * scale + .15 * mid + .052 * small + .032 * speck
    depth = (die - radius) * scale + .027 * small + .013 * speck

    # A relatively flat pressed face and a raised, folded wave of displaced wax.
    outer = smooth((.3 - depth) / 1.7)
    t = np.clip(-depth / np.maximum(.001, edge - depth), 0, 1)
    exponent = .82 + .085 * np.sin(4 * a + phase) + .07 * np.sin(8 * a + 1.4) + .042 * mid
    crown = np.maximum(0, np.sin(np.pi * t ** exponent)) ** .60
    height = 2.32 + .17 * np.sin((x + y) / 17 + .7) - .11 * np.cos(.18 * y - .07 * x)
    height += .084 * cloud + .020 * mid + .007 * small + .003 * speck + .0017 * fine
    height += crown * (4.48 + .47 * np.sin(2 * a - .22) + .32 * np.cos(5 * a + phase)
                       + .24 * np.sin(7 * a + 1.3) + .20 * cloud + .142 * mid + .037 * small
                       + .009 * speck + .002 * fine + .044 * np.cos(1.76 * edge + .7 * mid + .33 * np.sin(9 * a)))
    ridge = 2.2 + .5 * np.sin(3 * a + phase) + .48 * np.cos(6 * a) + .43 * cloud
    fold = .44 * bell(edge - ridge, .88) - .28 * bell(edge - ridge - .9, .7)
    height += outer * ((.55 + .45 * np.cos(3 * a + .8)) * fold + .24 * bell(edge - .88, .55))
    height += (.24 * mid + .08 * small) * bell(depth + 1.75, 1.05)

    # Two slightly worn beads and the recessed channel between them.
    height += 1.30 * bell(depth - 1.56, 1.04) + .48 * bell(depth - 3.65, .55)
    height -= .28 * bell(depth - .12, .53) + .23 * bell(depth - 2.72, .64) + .105 * bell(depth - 4.25, .36)
    height += .08 * bell(depth - 1.5, .82) * mid + .044 * bell(depth - 3.45, .42) * small
    add_pores(height, x, y, rx, ry, seed)
    height *= np.sqrt(smooth(edge / 1.42))
    mottling = cloud + .42 * mid + .17 * small
    fleck = .49 * small + .39 * speck + .58 * fine + .5 * dust
    return height.astype(np.float32), edge, depth, outer, crown, mottling, fleck


def sampler(field):
    """Sample neighboring points up to 13 pt away, treating the surrounding paper as flat."""
    pad = 13 * SCALE
    image = np.pad(field, pad)

    def sample(dx, dy):
        x, y = pad + round(dx * SCALE), pad + round(dy * SCALE)
        return image[y:y + HEIGHT, x:x + WIDTH]

    return sample


def illumination(height):
    # Trace the horizon across the relief. The rim shades the die even where
    # its face is nearly flat, so normals alone cannot light the impression.
    sample = sampler(height)

    def horizon(dx, dy, distance, step, limit, bias):
        slope = np.zeros_like(height)
        while distance < limit:
            rise = sample(dx * distance, dy * distance) - height - .04
            np.maximum(slope, rise / (distance + bias), out=slope)
            distance *= step
        return slope

    occlusion = np.zeros_like(height)
    for a in np.arange(7) * (2 * np.pi / 7) + .09:
        slope = horizon(np.cos(a), np.sin(a), .52, 1.64, 12, .3)
        occlusion += slope / np.sqrt(1 + slope ** 2)
    sun = horizon(-.62, -.78, .45, 1.24, 13, 0)
    return 1 - .64 * occlusion / 7, 1 - smooth((sun - .42) / 1.05)


def contact_shadow(edge, mask, i, j):
    # Two penumbras sampled with a Gaussian spiral, plus tight contact at the lip.
    sample = sampler(mask)
    q = np.arange(64)
    r = np.sqrt(-2 * np.log((q + .5) / len(q)))
    a = q * np.pi * (3 - np.sqrt(5))
    u, v = r * np.cos(a), r * np.sin(a)
    transmission = 1 - .64 * np.exp(np.minimum(0, edge) / .86)
    for radius, dx, dy, strength in ((1.37, 1.37, 2.66, .47), (2.78, 2, 3.42, .29)):
        blur = sum(sample(-dx - radius * x, -dy - radius * y) for x, y in zip(u, v))
        transmission *= 1 - strength * blur / len(q)
    margin = np.minimum(np.minimum(i, WIDTH - 1 - i), np.minimum(j, HEIGHT - 1 - j))
    return (1 - transmission) * smooth(margin / (2.1 * SCALE))


def unit(v):
    return np.asarray(v) / np.linalg.norm(v)


def render_shape(shape):
    """Yield four colors from one surface, leaving room beneath for the shadow."""
    j, i = np.ogrid[:HEIGHT, :WIDTH]
    x, y = (i + .5) / SCALE - 60, (j + .5) / SCALE - 45.1
    row = SHAPES.index(shape)
    height, edge, d, outer, crown, cloud, fleck = surface(shape, x, y, 734 + row * 221)
    ambient, sun = illumination(height)
    dy, dx = np.gradient(height, 1 / SCALE)
    nz = 1 / np.sqrt(1 + dx ** 2 + dy ** 2)

    def facing(direction):
        return nz * (direction[2] - dx * direction[0] - dy * direction[1])

    # A broad window with a brighter center and a strip of cooler reflected light.
    eye = np.array([0, 0, 1])
    light = unit([-.58, -.73, .91])
    lit = facing(light)
    key = np.clip(facing(unit(light + eye)), 0, 1)
    fill = np.clip(facing(unit(unit([.88, .26, .34]) + eye)), 0, 1)
    back = np.clip(facing(unit([.02, -.68, .738])), 0, 1)
    window = .072 * key ** 10 + .077 * key ** 24 + .23 * key ** 70 + .51 * key ** 179 + .35 * key ** 480
    reflection = (window + .18 * back ** 110) * (.23 + .77 * sun)
    strip = .125 * fill ** 70 + .29 * fill ** 215

    falloff = np.clip(.55 - (.57 * x + .87 * y) / 86, 0, 1)
    contrast = .62 + .59 * lit
    shoulder = bell(d - 1.48, .90) + .70 * bell(d - 3.50, .55)
    glaze = .035 + .31 * crown + .20 * shoulder + .18 * (falloff - .5)
    bright = np.clip((contrast - .78) * 2.15 + .2 * cloud + .088 * fleck, 0, 1)
    highlight = (glaze * bright + .15 * np.maximum(0, lit) ** 3) * ambient * sun
    shade = .89 + .18 * falloff - .20 * bell(d, .63) - .10 * bell(d - 2.60, .57) - .05 * bell(d - 4.21, .56)
    transmitted = .18 * bell(edge - 1.32, 1.16) * (.8 - .36 * lit) + .034 * (1 - nz) ** 1.8
    polish = smooth((d - 2.8) / 3.8) * (.009 + .061 * bell(x + 15, 25) * bell(y + 18, 17))

    mask = np.clip(edge * SCALE + .5, 0, 1)
    cast = contact_shadow(edge, mask, i, j) * (1 - mask)
    alpha = mask + cast
    direct = (contrast - .15) * (.92 + .25 * falloff) * (.64 + .36 * sun) * ambient
    for column, colors in enumerate(COLORS.values()):
        body, hot, dark = np.array(colors, dtype=float)
        noise = grain(i + 84 * (row + 1), j + 16 * column)
        diffuse = direct + (.032 * cloud + .021 * fleck + .01 * noise) * (1 + .75 * outer)
        base = dark + (body - dark) * np.clip(diffuse, 0, 1)[..., None]
        base += (hot - body) * highlight[..., None]
        base *= shade[..., None]
        base += hot * transmitted[..., None]

        flake = .50 * fleck + .29 * noise
        gloss = (.48 + .41 * outer + .072 * crown + .24 * shoulder) * (1 + .19 * cloud + .11 * flake)
        patina = polish * (.8 + .15 * cloud + .13 * fleck + .11 * noise)
        sparkle = .046 * np.clip(flake * 1.15, 0, 1) ** 4 * (.34 + .8 * falloff)
        sparkle += .22 * np.clip(flake - .088, 0, 1) ** 8
        base += [246, 226, 197] * ((reflection * gloss + patina + sparkle) * ambient)[..., None]
        base += [224, 226, 246] * (strip * gloss * ambient)[..., None]
        base += [19, 17, 13] * (.16 * noise + .06 * fleck)[..., None]

        rgb = base * mask[..., None] + [47, 20, 11] * cast[..., None]
        np.divide(rgb, alpha[..., None], out=rgb, where=alpha[..., None] > 0)
        tile = Image.fromarray(np.uint8(np.clip(rgb + .5, 0, 255)))
        tile.putalpha(Image.fromarray(np.uint8(alpha * 255 + .5)))
        yield tile.resize(TILE, Image.Resampling.LANCZOS)


def main():
    width, height = TILE
    atlas = Image.new("RGBA", (width * len(COLORS), height * len(SHAPES)))
    for row, shape in enumerate(SHAPES):
        for column, seal in enumerate(render_shape(shape)):
            atlas.paste(seal, (column * width, row * height))
    atlas.save(RESOURCE, optimize=True)


if __name__ == "__main__":
    main()
