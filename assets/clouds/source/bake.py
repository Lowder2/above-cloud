"""Bakes the tiling noise behind the volumetric clouds. Needs Python, NumPy and Pillow.

    python assets/clouds/source/bake.py [shape] [detail] [weather]

shape.png    128^3 Perlin-Worley billows, 16 x 8 slices of 128 px
detail.png   64^3 fine Worley used to erode cloud edges, 8 x 8 slices of 64 px
weather.png  512^2 map. Red is coverage, green is cloud height and blue is an
             unrelated 64^2 blue noise tile that dithers the march.

Every axis wraps. cloud_volume.gd reads the same pixels on the CPU.
"""

import sys
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image

OUT = Path(__file__).resolve().parent.parent


def grid(size, dims):
    axis = (np.arange(size, dtype=np.float32) + 0.5) / size
    return np.meshgrid(*[axis] * dims, indexing="ij")


def perlin(rng, size, cells, dims=3):
    gradients = rng.normal(size=(cells,) * dims + (dims,)).astype(np.float32)
    gradients /= np.linalg.norm(gradients, axis=-1, keepdims=True)
    points = [axis * cells for axis in grid(size, dims)]
    base = [np.floor(p).astype(int) for p in points]
    local = [p - b for p, b in zip(points, base)]
    fade = [f * f * f * (f * (f * 6 - 15) + 10) for f in local]
    total = np.zeros_like(points[0])
    for corner in np.ndindex((2,) * dims):
        gradient = gradients[tuple((b + c) % cells for b, c in zip(base, corner))]
        dot = sum(gradient[..., i] * (local[i] - corner[i]) for i in range(dims))
        for i in range(dims):
            dot = dot * (fade[i] if corner[i] else 1 - fade[i])
        total += dot
    return total


def worley(rng, size, cells, dims=3):
    """Inverted distance to the nearest feature point, so cell centers are bright."""
    offsets = rng.random(size=(cells,) * dims + (dims,)).astype(np.float32)
    points = [axis * cells for axis in grid(size, dims)]
    base = [np.floor(p).astype(np.int32) for p in points]
    local = [p - b for p, b in zip(points, base)]
    nearest = np.full_like(points[0], 9.0)
    for step in np.ndindex((3,) * dims):
        feature = offsets[tuple((b + s - 1) % cells for b, s in zip(base, step))]
        distance = sum((feature[..., i] + (step[i] - 1) - local[i]) ** 2 for i in range(dims))
        np.minimum(nearest, distance, out=nearest)
    return 1 - np.clip(np.sqrt(nearest), 0, 1)


def fbm(rng, noise, size, cells, octaves, dims=3, gain=0.5):
    def layer(octave, own_rng):
        return noise(own_rng, size, cells * 2**octave, dims) * gain**octave

    with ThreadPoolExecutor() as pool:
        layers = list(pool.map(layer, range(octaves), rng.spawn(octaves)))
    return sum(layers) / sum(gain**i for i in range(octaves))


def equalize(values):
    """Spread values evenly over 0..1, so a coverage of 0.4 fills 40% of the space."""
    order = np.argsort(values, axis=None, kind="stable")
    ranks = np.empty(values.size, dtype=np.float32)
    ranks[order] = np.linspace(0, 1, values.size, dtype=np.float32)
    return ranks.reshape(values.shape)


def stretch(values, low=0.5, high=99.5):
    a, b = np.percentile(values, [low, high])
    return np.clip((values - a) / (b - a), 0, 1)


def blue_noise(rng, size):
    """Threshold map without low frequencies, built by filling the emptiest spot each time."""
    offset = np.minimum(np.arange(size), size - np.arange(size))
    splat = np.exp(-(offset[:, None] ** 2 + offset**2) / (2 * 1.9**2))
    crowding = rng.random((size, size)) * 1e-3
    ranks = np.empty((size, size), dtype=np.float32)
    for rank in range(size * size):
        y, x = np.unravel_index(np.argmin(crowding), crowding.shape)
        ranks[y, x] = (rank + 0.5) / (size * size)
        crowding += np.roll(splat, (y, x), (0, 1))
        crowding[y, x] = np.inf
    return ranks


def save_volume(name, values, columns):
    # Arrays are indexed z, y, x. Slices run left to right, then down.
    size = values.shape[0]
    rows = size // columns
    pixels = (values * 255 + 0.5).astype(np.uint8)
    atlas = pixels.reshape(rows, columns, size, size).swapaxes(1, 2).reshape(rows * size, columns * size)
    Image.fromarray(atlas).save(OUT / name, optimize=True)


def shape(rng):
    # Anything finer would alias at this resolution. The detail texture takes over from there.
    billows = fbm(rng, worley, 128, 4, 3, gain=0.5)
    swirl = stretch(fbm(rng, perlin, 128, 4, 3))
    save_volume("shape.png", equalize(stretch(billows) * 0.68 + swirl * 0.32), 16)


def detail(rng):
    save_volume("detail.png", stretch(fbm(rng, worley, 64, 5, 3, gain=0.6)), 8)


def weather(rng):
    clusters = stretch(fbm(rng, perlin, 512, 5, 3, dims=2))
    cells = stretch(fbm(rng, worley, 512, 13, 2, dims=2))
    coverage = equalize(clusters * 0.55 + cells * 0.45)
    height = equalize(stretch(fbm(rng, perlin, 512, 9, 2, dims=2)) * 0.6 + coverage * 0.4)
    pixels = (np.stack([coverage, height, np.tile(blue_noise(rng, 64), (8, 8))], axis=-1) * 255 + 0.5).astype(np.uint8)
    Image.fromarray(pixels).save(OUT / "weather.png", optimize=True)


BAKES = {"shape": shape, "detail": detail, "weather": weather}


def bake(name):
    # Each texture has its own seed, so baking one alone gives the same result.
    BAKES[name](np.random.default_rng([4711, list(BAKES).index(name)]))


if __name__ == "__main__":
    with ProcessPoolExecutor() as pool:
        list(pool.map(bake, sys.argv[1:] or BAKES))
