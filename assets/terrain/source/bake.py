"""Bakes the ground textures. Needs Python, NumPy and Pillow.

    python assets/terrain/source/bake.py [ground] [relief]

ground_color.webp    Four layers of 1024 px, 2 x 2. RGB is color, alpha is height.
ground_surface.webp  The same layers. RG is the normal, B is roughness, alpha is occlusion.
                     Meadow, forest canopy, rock and sand, in that order.
relief.png           512^2 of eroded hills over one tile. RG is the slope, B is the height
                     and alpha is where water gathers.

Meadow, rock and sand are aerial scans from Poly Haven (CC0). They are downloaded to
"scans" beside this script when missing. The canopy and the relief are generated.
Every texture tiles.
"""

import sys
import urllib.request
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
OUT = HERE.parent
SCANS = HERE / "scans"
SIZE = 1024
RELIEF = 512
URL = "https://dl.polyhaven.org/file/ph-assets/Textures/jpg/2k/{0}/{0}_{1}_2k.jpg"


def scan(name, channel):
    path = SCANS / f"{name}_{channel}.jpg"
    if not path.exists():
        SCANS.mkdir(exist_ok=True)
        request = urllib.request.Request(URL.format(name, channel), headers={"User-Agent": "texture-fetch/1.0"})
        path.write_bytes(urllib.request.urlopen(request, timeout=120).read())
    image = Image.open(path).convert("RGB").resize((SIZE, SIZE), Image.LANCZOS)
    return np.asarray(image, dtype=np.float32) / 255


def blur(field, sigma):
    """Gaussian blur that wraps."""
    out = np.fft.rfft2(field, axes=(0, 1))
    fy = np.fft.fftfreq(field.shape[0])[:, None]
    fx = np.fft.rfftfreq(field.shape[1])[None, :]
    return np.fft.irfft2(out * np.exp(-2 * (np.pi * sigma) ** 2 * (fx * fx + fy * fy)), s=field.shape, axes=(0, 1))


def spread(field, low=1, high=99):
    a, b = np.percentile(field, [low, high])
    return np.clip((field - a) / (b - a), 0, 1)


def graded(color, target, contrast=1.0, saturation=1.0):
    """Flatten uneven exposure, which would show up as a grid from the air, and move the
    average to a target in linear light."""
    linear = color ** 2.2
    even = np.stack([blur(linear[..., i], 170) for i in range(3)], -1)
    linear = linear / np.maximum(even, 0.02)
    gray = linear.mean(-1, keepdims=True)
    linear = gray + (linear - gray) * saturation
    linear = np.maximum(1 + (linear - 1) * contrast, 0.05) * np.array(target)
    return np.clip(linear, 0, 1) ** (1 / 2.2)


def scanned(name, target, contrast=1.0, saturation=1.0):
    color = graded(scan(name, "diff"), target, contrast, saturation)
    height = spread(scan(name, "disp")[..., 0])
    normal = scan(name, "nor_gl")
    rough = scan(name, "rough")[..., 0]
    shade = scan(name, "ao")[..., 0]
    return np.dstack([color, height]), np.dstack([normal[..., 0], normal[..., 1], rough, shade])


def canopy(rng):
    """Tree crowns from straight above, 60 m of forest per tile."""
    meters = 60.0
    pixel = meters / SIZE
    height = np.zeros((SIZE, SIZE), np.float32)
    owner = np.zeros((SIZE, SIZE, 3), np.float32) + np.array([0.011, 0.018, 0.007], np.float32)
    lumps = sum(blur(rng.normal(size=(SIZE, SIZE)), s) * s * w for s, w in [(2.2, 1.0), (5, 1.0), (11, 0.8)])
    lumps /= lumps.std()
    crowns = sorted(((rng.uniform(5, 15), rng.uniform(1.0, 2.5)) for _ in range(1500)), key=lambda c: c[0])
    for top, radius in crowns:
        cx, cy = rng.uniform(0, SIZE, 2)
        reach = int(radius * 1.35 / pixel)
        ys = np.arange(int(cy) - reach, int(cy) + reach + 1)
        xs = np.arange(int(cx) - reach, int(cx) + reach + 1)
        dy, dx = np.meshgrid((ys - cy) * pixel, (xs - cx) * pixel, indexing="ij")
        angle = np.arctan2(dy, dx)
        edge = radius * (1 + 0.10 * np.sin(angle * 3 + top * 7) + 0.07 * np.sin(angle * 7 + top * 3))
        d = np.sqrt(dx * dx + dy * dy) / edge
        cell = np.ix_(ys % SIZE, xs % SIZE)
        crown = top * 0.35 + radius * 2.0 * np.sqrt(np.clip(1 - d * d, 0, 1)) + lumps[cell] * 0.30
        wins = (d < 1) & (crown > height[cell])
        height[cell] = np.where(wins, crown, height[cell])
        hue = rng.uniform(0, 1)
        tint = np.array([0.026, 0.050, 0.015]) * (1 - hue) + np.array([0.056, 0.080, 0.021]) * hue
        if rng.random() < 0.06:
            tint = np.array([0.085, 0.085, 0.030])
        owner[cell] = np.where(wins[..., None], tint * rng.uniform(0.75, 1.2), owner[cell])
    # Deep gaps between crowns are dark, and the light catches the tops.
    shade = np.clip(0.5 + (height - blur(height, 12)) * 0.16, 0.10, 1.0)
    light = np.clip(0.75 + (height - blur(height, 7)) * 0.55 + lumps * 0.10, 0.12, 2.2)
    color = np.clip(owner * light[..., None] * (0.55 + 0.6 * shade[..., None]), 0, 1) ** (1 / 2.2)
    smooth = blur(height, 1.0)
    gx = (np.roll(smooth, -1, 1) - np.roll(smooth, 1, 1)) / (2 * pixel)
    gy = (np.roll(smooth, -1, 0) - np.roll(smooth, 1, 0)) / (2 * pixel)
    normal = np.dstack([-gx * 0.6, gy * 0.6, np.ones_like(gx)]) # Green points up the image.
    normal /= np.linalg.norm(normal, axis=-1, keepdims=True)
    surface = np.dstack([normal[..., 0] * 0.5 + 0.5, normal[..., 1] * 0.5 + 0.5, np.full_like(height, 0.86), shade])
    return np.dstack([color, spread(height)]), surface


def ground():
    rng = np.random.default_rng(41)
    layers = [
        scanned("rocky_terrain_02", (0.068, 0.088, 0.027), 0.95, 1.0),
        canopy(rng),
        scanned("aerial_rocks_02", (0.112, 0.108, 0.094), 0.85, 0.45),
        scanned("aerial_beach_01", (0.50, 0.41, 0.28), 0.8, 0.8),
    ]
    for index, name in enumerate(["ground_color", "ground_surface"]):
        parts = [layer[index] for layer in layers]
        atlas = np.vstack([np.hstack(parts[:2]), np.hstack(parts[2:])])
        image = Image.fromarray((np.clip(atlas, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA")
        # Lossy compression halves the resolution of color differences, which ruins normals.
        if name == "ground_color":
            image.save(OUT / f"{name}.webp", quality=93, method=4, exact=True)
        else:
            image.save(OUT / f"{name}.webp", lossless=True, method=3, exact=True)


def erode(height, cell, steps):
    """Rain on a wrapping landscape: shallow water that carries sediment downhill."""
    dt, gravity, rain = 0.02 * cell, 9.81, 0.012
    height = height.astype(np.float32)
    water = np.zeros_like(height)
    sediment = np.zeros_like(height)
    pipes = [np.zeros_like(height) for _ in range(4)]
    ways = [(1, 1), (1, -1), (0, 1), (0, -1)] # Axis and roll that brings the neighbor here.
    flow = np.zeros_like(height)
    for step in range(steps):
        water += rain * dt
        level = height + water
        for i, (axis, way) in enumerate(ways):
            pipes[i] = np.maximum(0, pipes[i] * 0.995 + dt * cell * gravity * (level - np.roll(level, way, axis)))
        out = sum(pipes)
        limit = np.minimum(1, water * cell * cell / np.maximum(out * dt, 1e-6))
        pipes = [p * limit for p in pipes]
        # What the neighbor on each side sends this way.
        into = [np.roll(pipes[i ^ 1], way, axis) for i, (axis, way) in enumerate(ways)]
        before = water
        water = np.maximum(water + dt * (sum(into) - sum(pipes)) / (cell * cell), 0)
        depth = np.maximum((before + water) * 0.5, 0.02)
        u = (into[0] - pipes[0] + pipes[1] - into[1]) / (2 * cell * depth)
        v = (into[2] - pipes[2] + pipes[3] - into[3]) / (2 * cell * depth)
        speed = np.minimum(np.sqrt(u * u + v * v), 8.0)
        gx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) / (2 * cell)
        gy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) / (2 * cell)
        slope = np.sqrt(gx * gx + gy * gy)
        capacity = 0.35 * np.maximum(slope / np.sqrt(1 + slope * slope), 0.03) * speed * np.minimum(depth * 4, 1)
        moved = np.where(capacity > sediment, 0.5 * (capacity - sediment), 0.6 * (capacity - sediment)) * dt
        height = height - moved
        sediment = np.maximum(sediment + moved, 0)
        # Follow the water back one step to see what it carried here.
        reach = 1.0 / cell * dt
        ys, xs = np.meshgrid(np.arange(RELIEF, dtype=np.float32), np.arange(RELIEF, dtype=np.float32), indexing="ij")
        px, py = xs - np.clip(u, -8, 8) * reach, ys - np.clip(v, -8, 8) * reach
        x0, y0 = np.floor(px).astype(int), np.floor(py).astype(int)
        fx, fy = px - x0, py - y0
        x0, y0, x1, y1 = x0 % RELIEF, y0 % RELIEF, (x0 + 1) % RELIEF, (y0 + 1) % RELIEF
        sediment = (sediment[y0, x0] * (1 - fx) + sediment[y0, x1] * fx) * (1 - fy) + (sediment[y1, x0] * (1 - fx) + sediment[y1, x1] * fx) * fy
        water *= 1 - 0.015 * dt
        if step % 4 == 0:
            # Loose ground slides until it rests.
            for axis, way in ways:
                excess = np.maximum(height - np.roll(height, way, axis) - 0.85 * cell, 0) * 0.12
                height = height - excess + np.roll(excess, -way, axis)
        if step > steps * 0.6:
            flow += depth * speed
        if step % 100 == 0:
            print("relief", step, flush=True)
    return height, flow


def relief():
    meters = 1600.0
    rng = np.random.default_rng(23)
    cell = meters / RELIEF
    fy = np.fft.fftfreq(RELIEF)[:, None] * RELIEF
    fx = np.fft.fftfreq(RELIEF)[None, :] * RELIEF
    k = np.sqrt(fx * fx + fy * fy)

    def noise(low, high, falloff):
        band = np.where((k >= low) & (k <= high), np.maximum(k, 1) ** -falloff, 0)
        field = np.fft.ifft2(np.fft.fft2(rng.normal(size=(RELIEF, RELIEF))) * band).real
        return field / field.std()

    ridges = 1 - np.abs(noise(2, 7, 1.0)) * 0.8
    height = (noise(1, 40, 2.1) * 0.55 + ridges * 0.5 + noise(6, 60, 1.9) * 0.16) * 30
    height, flow = erode(height, cell, 700)
    height -= blur(height, 110) # The islands supply the large shapes.
    gx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) / (2 * cell)
    gy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) / (2 * cell)
    print("slope rms", np.sqrt((gx * gx + gy * gy).mean()), "height", height.min(), height.max())
    out = np.dstack([gx * 0.5 + 0.5, gy * 0.5 + 0.5, spread(height, 0.2, 99.8), spread(np.log1p(flow), 20, 99.7)])
    Image.fromarray((np.clip(out, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA").save(OUT / "relief.png", optimize=True)


if __name__ == "__main__":
    wanted = sys.argv[1:] or ["ground", "relief"]
    for task in wanted:
        {"ground": ground, "relief": relief}[task]()
