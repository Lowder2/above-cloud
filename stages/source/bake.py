"""Bakes the land of the wide maps. Needs Python, NumPy, Pillow and, for speed, Numba.

    python stages/source/bake.py [islands] [highlands] [farmland] [fields]

<map>_height.exr     Heights in metres, one sample per corner of the 64 m cells.
fields.png           12 km of farmland that tiles. Red is the direction of the rows, green the
                     distance to the edge of the field, blue the distance to the road and alpha
                     what grows there. Distances are in metres, times 4.
field_spots.exr      Trees and houses on the same 12 km: X, Z, direction and kind in each row.
fields_color.png     The same seen from far away, in color.

Islands and highlands are carved by a simulation of rivers that cut into rising land, first
in cells twice as wide and then again at full detail. Without Numba that takes hours.
"""

import struct
import sys
import zlib
from pathlib import Path

import numpy as np
from PIL import Image

try:
    from numba import njit
except ImportError:
    def njit(**_options):
        return lambda function: function

OUT = Path(__file__).resolve().parent.parent
SIDE = 131072.0 # Stages set it as terrain_size.
CELLS = 2048 # Stages set it as resolution.
# Heights are rounded to this, which halves the files. Flat land shows it sooner than mountains.
STEP = {"islands": 1 / 16, "highlands": 1 / 8, "farmland": 1 / 32}


# --- Shared ---

def save_exr(path, field):
    """One 32-bit channel, which Godot reads as red."""
    height, width = field.shape
    def attribute(name, kind, data):
        return name.encode() + b"\0" + kind.encode() + b"\0" + struct.pack("<i", len(data)) + data
    window = struct.pack("<4i", 0, 0, width - 1, height - 1)
    head = struct.pack("<ii", 20000630, 2)
    head += attribute("channels", "chlist", b"Y\0" + struct.pack("<iB3xii", 2, 0, 1, 1) + b"\0")
    head += attribute("compression", "compression", b"\3") # Zip, in blocks of 16 lines.
    head += attribute("dataWindow", "box2i", window) + attribute("displayWindow", "box2i", window)
    head += attribute("lineOrder", "lineOrder", b"\0")
    head += attribute("pixelAspectRatio", "float", struct.pack("<f", 1.0))
    head += attribute("screenWindowCenter", "v2f", struct.pack("<2f", 0.0, 0.0))
    head += attribute("screenWindowWidth", "float", struct.pack("<f", 1.0)) + b"\0"
    blocks = []
    for y in range(0, height, 16):
        raw = np.frombuffer(field[y:y + 16].astype("<f4").tobytes(), np.uint8)
        split = np.concatenate([raw[0::2], raw[1::2]]).astype(np.int16)
        split[1:] = (np.diff(split) + 384) & 255
        packed = zlib.compress(split.astype(np.uint8).tobytes(), 9)
        blocks.append(packed if len(packed) < len(raw) else raw.tobytes())
    at = len(head) + len(blocks) * 8
    with open(path, "wb") as file:
        file.write(head)
        for block in blocks:
            file.write(struct.pack("<Q", at))
            at += 8 + len(block)
        for i, block in enumerate(blocks):
            file.write(struct.pack("<ii", i * 16, len(block)) + block)


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def grid(side, cells):
    axis = np.linspace(-side / 2, side / 2, cells + 1)
    return np.meshgrid(axis, axis) # X is east, the second is south.


def noise(x, z, size, seed, octaves=4, gain=0.5):
    """Smooth value noise around 0, the same at a place on any grid."""
    total = np.zeros_like(x)
    weight = 1.0
    table = np.random.default_rng(seed).uniform(-1, 1, (octaves, 256, 256))
    for octave in range(octaves):
        u, v = x / size + 31.7 * octave, z / size + 17.3 * octave
        iu, iv = np.floor(u).astype(int), np.floor(v).astype(int)
        fu, fv = u - iu, v - iv
        fu, fv = fu ** 3 * (fu * (fu * 6 - 15) + 10), fv ** 3 * (fv * (fv * 6 - 15) + 10)
        t = table[octave]
        a, b = t[iv % 256, iu % 256], t[iv % 256, (iu + 1) % 256]
        c, d = t[(iv + 1) % 256, iu % 256], t[(iv + 1) % 256, (iu + 1) % 256]
        total += weight * ((a * (1 - fu) + b * fu) * (1 - fv) + (c * (1 - fu) + d * fu) * fv)
        weight *= gain
        size /= 2
    return total


def sample(field, side, x, z):
    """Cubic interpolation of a field that covers a square of the given side."""
    cells = field.shape[0] - 1
    u, v = (x / side + 0.5) * cells, (z / side + 0.5) * cells
    iu, iv = np.clip(np.floor(u).astype(int), 0, cells - 1), np.clip(np.floor(v).astype(int), 0, cells - 1)
    fu, fv = u - iu, v - iv
    def weights(f):
        return [((-0.5 * f + 1) * f - 0.5) * f, (1.5 * f - 2.5) * f * f + 1, ((-1.5 * f + 2) * f + 0.5) * f, (0.5 * f - 0.5) * f * f]
    total = np.zeros_like(x)
    for j, wv in enumerate(weights(fv)):
        for i, wu in enumerate(weights(fu)):
            total += wv * wu * field[np.clip(iv + j - 1, 0, cells), np.clip(iu + i - 1, 0, cells)]
    return total


def save_map(name, height):
    height = np.round(height / STEP[name]) * STEP[name]
    steep = np.hypot(*np.gradient(height, SIDE / CELLS))
    print("%s: %.0f to %.0f m, %.0f%% land, half of it below %.0f m, steepest %.1f" % (name, height.min(), height.max(),
        (height > 0).mean() * 100, np.median(height[height > 0]), steep.max()), flush=True)
    save_exr(OUT / f"{name}_height.exr", height)


# --- Rivers ---

@njit(cache=True)
def sift_up(keys, cells, i):
    while i > 0:
        up = (i - 1) >> 1
        if keys[up] <= keys[i]:
            break
        keys[up], keys[i] = keys[i], keys[up]
        cells[up], cells[i] = cells[i], cells[up]
        i = up


@njit(cache=True)
def sift_down(keys, cells, count):
    i = 0
    while True:
        low = 2 * i + 1
        if low >= count:
            break
        if low + 1 < count and keys[low + 1] < keys[low]:
            low += 1
        if keys[i] <= keys[low]:
            break
        keys[low], keys[i] = keys[i], keys[low]
        cells[low], cells[i] = cells[i], cells[low]
        i = low


@njit(cache=True)
def flood(height, fixed, level, order):
    """Fill every basin just enough to drain, and list all cells from the outlets up."""
    rows, columns = height.shape
    keys = np.empty(rows * columns, np.float64)
    cells = np.empty(rows * columns, np.int64)
    seen = fixed.copy()
    count = 0
    for i in range(rows * columns):
        level.flat[i] = height.flat[i]
        if fixed.flat[i]:
            keys[count] = height.flat[i]
            cells[count] = i
            count += 1
            sift_up(keys, cells, count - 1)
    done = 0
    while count:
        low, i = keys[0], cells[0]
        count -= 1
        keys[0], cells[0] = keys[count], cells[count]
        sift_down(keys, cells, count)
        order[done] = i
        done += 1
        y, x = i // columns, i % columns
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                v, u = y + dy, x + dx
                if 0 <= v < rows and 0 <= u < columns and not seen[v, u]:
                    seen[v, u] = True
                    level[v, u] = max(height[v, u], low + 0.01)
                    keys[count] = level[v, u]
                    cells[count] = v * columns + u
                    count += 1
                    sift_up(keys, cells, count - 1)


@njit(cache=True)
def rivers(height, rise, cell, steps, dt, strength, talus, fixed):
    """Rivers cut into rising land until both balance. Slopes steeper than talus slide down."""
    np.random.seed(3)
    rows, columns = height.shape
    level = np.empty_like(height)
    order = np.empty(height.size, np.int64)
    target = np.empty(height.size, np.int64)
    reach = np.empty(height.size, np.float64)
    area = np.empty(height.size, np.float64)
    for step in range(steps):
        for i in range(height.size):
            if not fixed.flat[i]:
                height.flat[i] += rise.flat[i] * dt
        flood(height, fixed, level, order)
        for y in range(rows):
            for x in range(columns):
                i = y * columns + x
                best = 0.0
                target[i] = i
                reach[i] = cell
                area[i] = cell * cell
                for dy in (-1, 0, 1):
                    for dx in (-1, 0, 1):
                        v, u = y + dy, x + dx
                        if (dy or dx) and 0 <= v < rows and 0 <= u < columns:
                            far = cell * (1.41421356 if dy and dx else 1.0)
                            # Or valleys line up with the grid.
                            fall = (level[y, x] - level[v, u]) / far * np.random.uniform(0.6, 1.4)
                            if fall > best:
                                best = fall
                                target[i] = v * columns + u
                                reach[i] = far
        for k in range(height.size - 1, -1, -1):
            i = order[k]
            if target[i] != i:
                area[target[i]] += area[i]
        for k in range(height.size):
            i = order[k]
            j = target[i]
            if j != i and not fixed.flat[i]:
                f = strength.flat[i] * dt * np.sqrt(area[i]) / reach[i]
                height.flat[i] = min((height.flat[i] + f * height.flat[j]) / (1 + f), height.flat[j] + talus * reach[i])
    return height


def carve(plan, steps, talus):
    """plan(x, z) gives how fast the land rises, how easily it wears down, its first height and what stays at that."""
    x, z = grid(SIDE, CELLS // 2)
    rise, strength, start, fixed = plan(x, z)
    coarse = rivers(start.copy(), rise, SIDE / (CELLS // 2), steps[0], 40.0, strength, talus, edged(fixed))
    print("  first pass up to %.0f m" % coarse.max(), flush=True)
    x, z = grid(SIDE, CELLS)
    rise, strength, start, fixed = plan(x, z)
    around = sample(coarse, SIDE, x, z)
    # Rivers find their way again from bumpy ground, or they would keep the coarse courses.
    start = np.where(fixed, start, np.maximum(around * 0.55 + 45 + 40 * noise(x, z, 1100, 10, 5), start))
    return soften(rivers(start, rise, SIDE / CELLS, steps[1], 40.0, strength, talus, edged(fixed)))


def edged(fixed):
    fixed = fixed.copy()
    fixed[0, :] = fixed[-1, :] = fixed[:, 0] = fixed[:, -1] = True
    return fixed


def soften(height):
    """Round off what is as small as a cell."""
    p = np.pad(height, 1, mode="edge")
    return height * 0.5 + (p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]) * 0.125


def below(height, top, room):
    """Bend heights over so that they stay under top, starting room below it."""
    over = np.maximum(height - (top - room), 0)
    return np.where(over > 0, top - room * np.exp(-over / room), height)


# --- Islands ---

# X, Z and radius of those in the middle, as in archipelago.tres.
HOME = [(0, 1500, 2850), (-4300, -2350, 2050), (3950, -3550, 2550), (1550, -6100, 980), (-1200, 5300, 1200)]


def islands():
    rng = np.random.default_rng(20)
    spots = list(HOME)
    for size, count, gap in ((8500, 7, 9000), (5200, 16, 4200), (2900, 45, 2200), (1300, 120, 1100)):
        tries = 0
        while count and tries < 20000:
            tries += 1
            x, z = rng.uniform(-SIDE * 0.48, SIDE * 0.48, 2)
            radius = size * rng.uniform(0.75, 1.25)
            if all(np.hypot(x - ox, z - oz) > radius * 1.25 + other * 1.25 + gap * (0.25 if size < 2000 else 1) for ox, oz, other in spots):
                spots.append((x, z, radius))
                count -= 1

    def inland(x, z):
        """Metres from the coast, below 0 at sea."""
        warp = 1 + 0.26 * noise(x, z, 4200, 31, 4) + 0.10 * noise(x, z, 900, 32, 3)
        best = np.full_like(x, -4000.0)
        cells = x.shape[0] - 1
        for cx, cz, radius in spots:
            reach = radius * 1.7 + 4000
            lo, hi = (np.clip(np.array([c - reach, c + reach]) / SIDE + 0.5, 0, 1) * cells for c in (cx, cz)), None
            (x0, x1), (z0, z1) = (pair.astype(int) + [0, 1] for pair in lo)
            part = (slice(z0, z1 + 1), slice(x0, x1 + 1))
            angle = (cx * 7 + cz) % 3.14
            dx, dz = x[part] - cx, z[part] - cz
            along, across = dx * np.cos(angle) + dz * np.sin(angle), dz * np.cos(angle) - dx * np.sin(angle)
            long = 1.0 if (cx, cz, radius) in HOME else 1.25
            best[part] = np.maximum(best[part], radius * warp[part] - np.hypot(along / long, across * long))
        return best

    def plan(x, z):
        shore = inland(x, z)
        rise = smoothstep(150, 2600, shore) * (0.62 + 0.3 * noise(x, z, 6000, 33, 3)) + 0.05
        strength = 0.0060 * np.exp(0.3 * noise(x, z, 5000, 34, 3))
        return rise * 0.60, strength, np.where(shore < 0, 0.0, 4 + 0.02 * shore), shore < 0

    height = carve(plan, (30, 16), 0.75)
    shore = inland(*grid(SIDE, CELLS))
    # A beach and a coastal plain, then the hills. Off the coast the bed falls away slowly at first.
    plain = 2.5 + 0.022 * shore + 0.000035 * np.maximum(shore, 0) ** 2
    land = np.minimum(height + 3, plain)
    return np.where(shore > 0, np.maximum(land, 0.03 * np.minimum(shore, 60)), np.maximum(0.03 * shore, -65))


# --- Highlands ---

def fjord(z):
    """Where the long lake in the middle runs, which is also the way in for the player."""
    return 620 * np.sin(z / 2350 + 0.35) - 210 + 1500 * smoothstep(9000, 30000, np.abs(z)) * np.sin(z / 9000)


def highlands():
    def plan_all(x, z):
        bend = np.abs(x - fjord(z) + 160 * noise(x, z, 1500, 5, 2)) # Nothing finer than the grid can show.
        width = 430 + 170 * noise(x, z, 4200, 6, 2) + 330 * np.exp(-((z + 300) / 1500) ** 2)
        main = bend - width # Metres from the long lake.
        # Valleys wind through the rest of the range, along the lines where a smooth field is 0.
        # Dividing by its slope turns its value into metres.
        cell = x[0, 1] - x[0, 0]
        others = np.full_like(x, 1e9)
        # Turned and bent, or they would line up with the grid of the noise.
        u = x * 0.82 + z * 0.57 + 3500 * noise(x, z, 13000, 43, 3)
        v = z * 0.82 - x * 0.57 + 3500 * noise(x, z, 13000, 44, 3)
        for seed, size, broad in ((41, 15000, 260), (42, 19000, 420)):
            field = noise(u, v, size, seed, 3, 0.35)
            slope = np.maximum(np.hypot(*np.gradient(field, cell)), 0.25 / size)
            others = np.minimum(others, np.abs(field) / slope - broad * (0.35 + 0.9 * noise(x, z, 9000, seed + 5, 2)))
        # They end before the long lake, or its shore would break up.
        aside = np.minimum(main, others + 1500 * smoothstep(5500, 2500, main))
        lake = aside < 0
        room = 650 + 1500 * np.exp(-((z + 200) / 3800) ** 2 - (x / 7000) ** 2)
        rise = smoothstep(0, 1, np.maximum(aside, 0) / (room + 1900)) * (0.80 + 0.30 * noise(x, z, 5200, 8, 3))
        # Some ranges stand much higher than others.
        rise *= 0.72 + 0.55 * smoothstep(-0.3, 0.5, noise(x, z, 24000, 9, 2)) * smoothstep(6000, 16000, np.hypot(x, z))
        return lake, np.clip(rise, 0.03, None), aside

    def plan(x, z):
        lake, rise, _ = plan_all(x, z)
        strength = 0.0052 * np.exp(0.35 * noise(x, z, 9000, 12, 3) + 0.25 * noise(x, z, 900, 13, 2))
        return rise * 1.25, strength, np.where(lake, 0.0, 30 + 12 * noise(x, z, 1500, 9) + rise * 120), lake

    height = below(carve(plan, (32, 16), 1.2), 2450, 800)
    lake, _, inland = plan_all(*grid(SIDE, CELLS))
    # An even slope through the waterline keeps the shore from following the grid.
    bank = 0.09 * inland
    land = np.minimum(np.maximum(height, 1.0) + 9, np.where(inland < 300, bank + 0.0012 * np.maximum(inland, 0) ** 2, np.inf))
    return np.where(lake, np.maximum(bank, -26), land)


# --- Farmland ---

def plain(x, z):
    height = 27 + 15 * noise(x, z, 5200, 22, 2) + 7 * noise(x, z, 1700, 23, 3)
    # Wooded hills in the northwest, then whole ranges of them farther out.
    height += 105 * np.exp(-(((x + 4300) * 0.8 + (z + 4700) * 0.6) / 1500) ** 2 - (((x + 4300) * -0.6 + (z + 4700) * 0.8) / 3100) ** 2) * (1 + 0.5 * noise(x, z, 1200, 24, 3))
    # Turned and bent, or they would line up with the grid of the noise.
    u = x * 0.82 + z * 0.57 + 5200 * noise(x, z, 14000, 28, 3)
    v = z * 0.82 - x * 0.57 + 5200 * noise(x, z, 14000, 29, 3)
    ranges = smoothstep(0.10, 0.75, noise(u, v, 17000, 26, 3)) * smoothstep(9000, 17000, np.hypot(x, z))
    height += ranges * (150 + 130 * noise(x, z, 3300, 25, 5))
    height = np.maximum(height, 13)
    # The river through the middle, two more across the plain, and a few lakes.
    water = np.full_like(x, 1e9)
    for a, offset, sway, size in ((x, -500, 950, 1900), (x, 27500, 2600, 5200), (x, -33000, 3100, 6100)):
        bend = offset + sway * np.sin(a / size) + sway * 0.35 * np.sin(a / (size * 0.363) + 1.0)
        slant = sway / size * np.cos(a / size) + sway * 0.35 / (size * 0.363) * np.cos(a / (size * 0.363) + 1.0)
        away = np.abs(z - bend) / np.sqrt(1 + slant * slant)
        water = np.minimum(water, away - (80 + 18 * noise(x, z, 1300, 21, 2) + (40 if offset != -500 else 0)))
    lakes = (noise(x, z, 8500, 27, 2) + 1.02) * 5200
    water = np.minimum(water, np.where(np.hypot(x, z) > 9000, lakes, 1e9))
    # A flat valley floor, then the bank and the bed.
    height = 9 + (height - 9) * smoothstep(40, 1000, water)
    return -7 + (height + 7) * smoothstep(-45, 55, water)


def farmland():
    return plain(*grid(SIDE, CELLS))


TILE = 12288.0
PIXELS = 2048
FIELD, HEDGED, WOOD, VILLAGE = 0, 85, 170, 255 # Alpha of fields.png.
# Share of the fields, color in linear light, and how strongly the rows show.
CROPS = [
    (0.26, (0.085, 0.128, 0.030)), # Pasture.
    (0.10, (0.060, 0.105, 0.022)), # Lush grass.
    (0.20, (0.330, 0.240, 0.085)), # Wheat.
    (0.10, (0.235, 0.205, 0.070)), # Barley.
    (0.13, (0.040, 0.080, 0.018)), # Maize and beet.
    (0.08, (0.135, 0.088, 0.052)), # Ploughed.
    (0.08, (0.270, 0.215, 0.120)), # Stubble.
    (0.05, (0.420, 0.350, 0.020)), # Rapeseed.
]


def fields():
    rng = np.random.default_rng(64)
    pixel = TILE / PIXELS
    axis = (np.arange(PIXELS) + 0.5) * pixel
    x, z = np.meshgrid(axis, axis)

    # Parishes: areas whose fields share one direction, with roads between them.
    seeds = []
    while len(seeds) < 24:
        spot = rng.uniform(0, TILE, 2)
        if all(np.hypot(*((spot - other + TILE / 2) % TILE - TILE / 2)) > 1750 for other in seeds):
            seeds.append(spot)
    copies = [(i, s + np.array([dx, dz]) * TILE) for i, s in enumerate(seeds) for dx in (-1, 0, 1) for dz in (-1, 0, 1)]
    copies = [c for c in copies if np.all(c[1] > -TILE * 0.4) and np.all(c[1] < TILE * 1.4)]
    away = np.stack([np.hypot(x - s[0], z - s[1]) for _, s in copies]).astype(np.float32)
    near = away.argmin(0)
    first = np.take_along_axis(away, near[None], 0)[0]
    places = np.array([s for _, s in copies])
    road = np.full_like(first, np.inf)
    second = np.full_like(first, np.inf)
    for i in range(len(copies)):
        gap = np.hypot(places[near, 0] - places[i, 0], places[near, 1] - places[i, 1])
        line = np.where(near == i, np.inf, (away[i] ** 2 - first ** 2) / (2 * np.maximum(gap, 1)))
        second = np.where(line < road, road, np.minimum(second, line))
        road = np.minimum(road, line)

    edge = road.copy()
    rows = np.zeros_like(first)
    kind = np.zeros(first.shape, np.uint8)
    color = np.zeros(first.shape + (3,), np.float32)
    shares = np.array([c[0] for c in CROPS])
    for i, (parish, spot) in enumerate(copies):
        ys, xs = np.nonzero(near == i)
        if not len(ys):
            continue
        # The same parish looks the same on both sides of the seam.
        luck = np.random.default_rng(900 + parish)
        angle = luck.uniform(0, np.pi)
        px, pz = x[ys, xs] - spot[0], z[ys, xs] - spot[1]
        along, across = px * np.cos(angle) + pz * np.sin(angle), -px * np.sin(angle) + pz * np.cos(angle)
        pieces = [(-2600.0, -2600.0, 2600.0, 2600.0, np.arange(len(ys)), 0)]
        while pieces:
            x0, y0, x1, y1, inside, depth = pieces.pop()
            long, wide = x1 - x0, y1 - y0
            limit = luck.uniform(0.035, 0.15) * 1e6
            cut = luck.uniform(0.34, 0.66)
            if long * wide > limit or max(long, wide) > 760:
                if long * luck.uniform(0.75, 1.3) > wide:
                    middle = x0 + long * cut
                    left = along[inside] < middle
                    halves = [(x0, y0, middle, y1), (middle, y0, x1, y1)]
                else:
                    middle = y0 + wide * cut
                    left = across[inside] < middle
                    halves = [(x0, y0, x1, middle), (x0, middle, x1, y1)]
                pieces.append((*halves[0], inside[left], depth + 1))
                pieces.append((*halves[1], inside[~left], depth + 1))
                # A lane along the first cuts reaches the fields in the middle.
                if depth < 2:
                    value = along if halves[0][2] == middle and halves[0][3] == y1 else across
                    at = (ys[inside], xs[inside])
                    road[at] = np.minimum(road[at], np.abs(value[inside] - middle) + 1.5)
                continue
            crop = luck.choice(len(CROPS), p=shares / shares.sum())
            shade = luck.uniform(0.84, 1.16) * (1 + luck.uniform(-0.05, 0.05, 3))
            wooded, hedged, turned = luck.random() < 0.075, luck.random() < 0.42, luck.random() < 0.3
            if not len(inside):
                continue
            a, b = along[inside], across[inside]
            at = (ys[inside], xs[inside])
            edge[at] = np.minimum(edge[at], np.minimum(np.minimum(a - x0, x1 - a), np.minimum(b - y0, y1 - b)))
            lengthwise = angle if (long > wide) != turned else angle + np.pi / 2
            rows[at] = (lengthwise % np.pi) / np.pi
            kind[at] = WOOD if wooded else HEDGED if hedged else FIELD
            color[at] = (0.024, 0.045, 0.014) if wooded else np.array(CROPS[crop][1]) * shade

    # Villages where roads meet.
    meeting = second + road
    villages = []
    for flat in np.argsort(meeting, axis=None)[:60000]:
        v, u = divmod(int(flat), PIXELS)
        spot = np.array([axis[u], axis[v]])
        if all(np.hypot(*((spot - other + TILE / 2) % TILE - TILE / 2)) > 1900 for other in villages):
            villages.append(spot)
    for spot in villages[:13]:
        dx, dz = (x - spot[0] + TILE / 2) % TILE - TILE / 2, (z - spot[1] + TILE / 2) % TILE - TILE / 2
        size = rng.uniform(190, 330) * (1 + 0.25 * np.sin(np.arctan2(dz, dx) * 3 + rng.uniform(0, 6)))
        town = np.hypot(dx, dz) < size
        kind[town] = VILLAGE
        color[town] = (0.082, 0.112, 0.042)

    # What lines and roads add up to in a pixel, for the view from far away.
    def line(distance, half):
        return np.clip((half + pixel / 2 - distance) / pixel, 0, 1)[..., None]
    color = color * (1 - line(edge, 2.5) * 0.55) + np.array([0.030, 0.048, 0.018]) * line(edge, 2.5) * 0.55
    color = color * (1 - line(road, 3.5)) + np.array([0.190, 0.172, 0.145]) * line(road, 3.5)
    data = np.dstack([rows * 255, np.clip(edge * 4, 0, 255), np.clip(road * 4, 0, 255), kind])
    Image.fromarray((data + 0.5).astype(np.uint8), "RGBA").save(OUT / "fields.png", optimize=True)
    Image.fromarray((np.clip(color, 0, 1) ** (1 / 2.2) * 255 + 0.5).astype(np.uint8), "RGB").save(OUT / "fields_color.png", optimize=True)
    plant(kind, edge, road, rng)
    print("fields: %d villages, %.1f%% wood" % (len(villages[:13]), (kind == WOOD).mean() * 100))


TREE, HOUSE, BARN = 0, 1, 2


def plant(kind, edge, road, rng):
    """Trees in the woods and hedges, houses in the villages and farms along the roads. The game
    repeats them with the fields and hides those on ground that is not farmed."""
    pixel = TILE / PIXELS
    turn = np.arctan2(*np.gradient(road)) # Away from the road.

    def scatter(per_km2, wanted):
        spots = rng.uniform(0, TILE, (int(per_km2 * (TILE / 1000) ** 2), 2))
        at = np.floor(spots / pixel).astype(int) % PIXELS
        at = (at[:, 1], at[:, 0])
        keep = wanted(at)
        return spots[keep], turn[at][keep]

    def apart(spots, gap):
        """Indices of spots that keep their distance from those before them."""
        taken, chosen = {}, []
        for i, (x, z) in enumerate(spots.tolist()):
            cell = (int(x // gap), int(z // gap))
            near = [other for dx in (-1, 0, 1) for dz in (-1, 0, 1) for other in taken.get((cell[0] + dx, cell[1] + dz), [])]
            if all(np.hypot(x - ox, z - oz) >= gap for ox, oz in near):
                taken.setdefault(cell, []).append((x, z))
                chosen.append(i)
        return chosen

    rows = []
    def add(what, spots, turns):
        rows.append(np.column_stack([spots, turns, np.full(len(spots), what)]))
        print("  %d of kind %d" % (len(spots), what))

    add(TREE, *scatter(1700, lambda at: kind[at] == WOOD))
    add(TREE, *scatter(2600, lambda at: (kind[at] == HEDGED) & (edge[at] < 5) & (road[at] > 9)))
    add(TREE, *scatter(420, lambda at: (kind[at] == VILLAGE) & (road[at] > 24)))
    spots, turns = scatter(9000, lambda at: (kind[at] == VILLAGE) & (road[at] > 13) & (road[at] < 90))
    some = apart(spots, 27)
    add(HOUSE, spots[some], turns[some])
    spots, turns = scatter(30, lambda at: (kind[at] < WOOD) & (road[at] > 24) & (road[at] < 60))
    some = apart(spots, 420)
    add(BARN, spots[some], turns[some])
    beside = spots[some] + np.column_stack([-np.sin(turns[some]), np.cos(turns[some])]) * 34
    add(HOUSE, beside, turns[some] + np.pi / 2)
    save_exr(OUT / "field_spots.exr", np.vstack(rows))


if __name__ == "__main__":
    for task in sys.argv[1:] or ["islands", "highlands", "farmland", "fields"]:
        if task == "fields":
            fields()
        else:
            save_map(task, {"islands": islands, "highlands": highlands, "farmland": farmland}[task]())
