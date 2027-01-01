"""Bakes the animated waves. Needs Python, NumPy and Pillow.

    python assets/ocean/source/bake.py

waves.png  64 frames of 128 px, 8 x 8. RG is the slope, B is the height and alpha is how
           hard the surface folds, which is where whitecaps form.

The sea is a sum of waves with random phases, each moving at the speed that gravity gives
it in deep water. Tile and animation both wrap. One tile stands for 100 m and 16 s. Scaled
by s, waves behave the same at sqrt(s) times the length, so ocean.gdshader reuses this one
texture for everything from ripples to swell.
"""

from pathlib import Path

import numpy as np
from PIL import Image

OUT = Path(__file__).resolve().parent.parent
SIZE = 128
FRAMES = 64
METERS = 100.0
SECONDS = 16.0
SHORTEST = 40 # Waves per tile.
LONGEST = 3 # Longer ones would make the tiling obvious.
WIND = 0.35 # Radians from +X.
CHOP = 1.0 # Pulls water towards the crests, which sharpens them.
SLOPE_RANGE = 0.6 # Slope at the ends of the color range. Matches ocean.gdshaderinc.


def main():
    rng = np.random.default_rng(8)
    index = np.fft.fftfreq(SIZE) * SIZE
    kx, ky = np.meshgrid(index, index)
    count = np.sqrt(kx * kx + ky * ky)
    k = np.maximum(count, 1e-6) * 2 * np.pi / METERS
    # Equal slope in every octave, as in the wind sea behind the longest waves.
    band = np.clip((count - LONGEST + 1) / 2, 0, 1) * np.clip((SHORTEST - count) / 8, 0, 1)
    cosine = (kx * np.cos(WIND) + ky * np.sin(WIND)) / np.maximum(count, 1e-6)
    spread = np.where(cosine > 0, cosine ** 2, 0.04 * cosine ** 2) + 0.05
    size = band * np.sqrt(spread) / k ** 2
    waves = size * (rng.normal(size=k.shape) + 1j * rng.normal(size=k.shape))
    # Whole cycles per loop.
    beat = 2 * np.pi / SECONDS
    omega = np.round(np.sqrt(9.81 * k) / beat) * beat

    def field(spectrum):
        return np.fft.ifft2(spectrum).real * SIZE * SIZE

    kx, ky = kx * 2 * np.pi / METERS, ky * 2 * np.pi / METERS
    norm = 0.16 / np.sqrt((field(1j * kx * waves) ** 2 + field(1j * ky * waves) ** 2).mean())
    waves *= norm
    grid = np.arange(SIZE) * METERS / SIZE
    gx, gy = np.meshgrid(grid, grid)

    def sample(values, x, y):
        x, y = x / METERS * SIZE, y / METERS * SIZE
        x0, y0 = np.floor(x).astype(int), np.floor(y).astype(int)
        fx, fy = x - x0, y - y0
        x0, y0, x1, y1 = x0 % SIZE, y0 % SIZE, (x0 + 1) % SIZE, (y0 + 1) % SIZE
        return (values[y0, x0] * (1 - fx) + values[y0, x1] * fx) * (1 - fy) + (values[y1, x0] * (1 - fx) + values[y1, x1] * fx) * fy

    frames, tallest = [], 0.0
    for frame in range(FRAMES):
        now = waves * np.exp(-1j * omega * frame * SECONDS / FRAMES)
        height = field(now)
        dx, dy = field(-1j * kx / k * now) * -CHOP, field(-1j * ky / k * now) * -CHOP
        fold = 1 - ((1 + field(kx * kx / k * now) * -CHOP) * (1 + field(ky * ky / k * now) * -CHOP) - (field(kx * ky / k * now) * CHOP) ** 2)
        # The water at each point came from somewhere beside it.
        x, y = gx, gy
        for _ in range(12):
            x, y = gx - sample(dx, x, y), gy - sample(dy, x, y)
        moved, fold = sample(height, x, y), sample(fold, x, y)
        step = 2 * METERS / SIZE
        sx = (np.roll(moved, -1, 1) - np.roll(moved, 1, 1)) / step
        sy = (np.roll(moved, -1, 0) - np.roll(moved, 1, 0)) / step
        frames.append((sx, sy, moved, fold))
        tallest = max(tallest, np.abs(moved).max())
    sx, sy, heights, folds = (np.array(part) for part in zip(*frames))
    print("slope variance %.4f, highest %.3f, height range %.2f m, fold p95 %.2f p99 %.2f max %.2f" % (
        (sx ** 2 + sy ** 2).mean(), max(abs(sx).max(), abs(sy).max()), tallest, np.percentile(folds, 95), np.percentile(folds, 99), folds.max()))
    out = np.stack([sx / SLOPE_RANGE * 0.5 + 0.5, sy / SLOPE_RANGE * 0.5 + 0.5, heights / tallest * 0.5 + 0.5, folds], -1)
    out = (np.clip(out, 0, 1) * 255 + 0.5).astype(np.uint8)
    atlas = np.vstack([np.hstack(out[row * 8:row * 8 + 8]) for row in range(8)])
    Image.fromarray(atlas, "RGBA").save(OUT / "waves.png", optimize=True)


if __name__ == "__main__":
    main()
