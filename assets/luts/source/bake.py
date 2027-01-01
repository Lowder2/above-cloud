"""Makes the color tables (LUTs) that looks/*.tres use. Needs Python, NumPy and Pillow.

    python assets/luts/source/bake.py                       every look below
    python assets/luts/source/bake.py high_noon             only some
    python assets/luts/source/bake.py film.cube             convert a .cube file
    python assets/luts/source/bake.py neutral               an unchanged table, to edit by hand

Each look is a function from sRGB colors to sRGB colors. The result is a PNG strip of slices: red
runs right, green down and blue from slice to slice. An import file beside it tells Godot to read
it as a 3D texture.

To grade by hand, paste the neutral strip into a screenshot taken without a look (--look=none),
change the colors of the whole image and cut the strip out again. Only use changes that treat
every pixel alike, so no sharpening, blurring or vignettes.
"""

import sys
from pathlib import Path

import numpy as np
from PIL import Image

OUT = Path(__file__).resolve().parent.parent
SIZE = 33

IMPORT = """[remap]

importer="3d_texture"
type="CompressedTexture3D"

[deps]

source_file="res://assets/luts/{name}.png"

[params]

compress/mode=0
mipmaps/generate=false
slices/horizontal={size}
slices/vertical=1
"""

TO_LMS = np.array([[0.4122214708, 0.5363325363, 0.0514459929],
                   [0.2119034982, 0.6806995451, 0.1073969566],
                   [0.0883024619, 0.2817188376, 0.6299787005]])
TO_LAB = np.array([[0.2104542553, 0.7936177850, -0.0040720468],
                   [1.9779984951, -2.4285922050, 0.4505937099],
                   [0.0259040371, 0.7827717662, -0.8086757660]])


def to_lab(srgb):
    """OKLab: lightness, green to red, blue to yellow."""
    linear = np.where(srgb <= 0.04045, srgb / 12.92, ((srgb + 0.055) / 1.055) ** 2.4)
    return np.cbrt(linear @ TO_LMS.T) @ TO_LAB.T


def to_linear(lab):
    return (lab @ np.linalg.inv(TO_LAB).T) ** 3 @ np.linalg.inv(TO_LMS).T


def to_srgb(lab):
    # A screen cannot show every color. Those beyond it lose color until they fit, since cutting
    # them off would leave flat, garish patches.
    lab = lab.copy()
    lab[..., 0] = np.clip(lab[..., 0], 0.0, 1.0)
    low, high = np.zeros(lab.shape[:-1]), np.ones(lab.shape[:-1])
    for _ in range(20):
        middle = (low + high) / 2.0
        linear = to_linear(np.stack([lab[..., 0], lab[..., 1] * middle, lab[..., 2] * middle], axis=-1))
        fits = np.all((linear >= -0.0005) & (linear <= 1.0005), axis=-1)
        low, high = np.where(fits, middle, low), np.where(fits, high, middle)
    linear = np.clip(to_linear(np.stack([lab[..., 0], lab[..., 1] * high, lab[..., 2] * high], axis=-1)), 0.0, 1.0)
    return np.where(linear <= 0.0031308, linear * 12.92, 1.055 * linear ** (1 / 2.4) - 0.055)


def smoothstep(low, high, x):
    x = np.clip((x - low) / (high - low), 0.0, 1.0)
    return x * x * (3.0 - 2.0 * x)


def around(hue, center, width):
    """1 at a hue in degrees, falling to 0 at that many degrees from it."""
    return 1.0 - smoothstep(0.0, width, np.abs((hue - center + 180.0) % 360.0 - 180.0))


def high_noon(color):
    """Clear air under a high sun: deep azure sky, blue shadows, clean white light."""
    light, a, b = np.moveaxis(to_lab(color), -1, 0)
    chroma = np.hypot(a, b)
    hue = np.degrees(np.arctan2(b, a)) % 360.0
    colorful = smoothstep(0.015, 0.06, chroma)
    blue = around(hue, 255.0, 60.0) * colorful
    fire = around(hue, 62.0, 50.0) * smoothstep(0.06, 0.14, chroma) # Flames and tracers stay warm.

    # More depth, without crushing the night or the highlights.
    light = light + 0.045 * np.sin(2.0 * np.pi * (light - 0.5)) * smoothstep(0.15, 0.45, light)
    # Skies and seas get richer and a little deeper, unless they are strong already.
    gain = 1.0 + (0.22 * blue + 0.04 * (1.0 - blue)) * (1.0 - smoothstep(0.06, 0.17, chroma))
    light = light - 0.030 * blue * smoothstep(0.35, 0.75, light)
    a, b = a * gain, b * gain
    # Cool light: most in the shadows, least in white.
    cool = (1.0 - fire) * (1.0 - smoothstep(0.05, 0.15, chroma) * blue) * smoothstep(0.02, 0.30, light) * (1.0 - 0.75 * smoothstep(0.62, 1.0, light))
    a = a - 0.0065 * cool
    b = b - 0.0200 * cool
    return to_srgb(np.stack([light, a, b], axis=-1))


LOOKS = {"high_noon": high_noon}


def grid(size):
    steps = np.linspace(0.0, 1.0, size)
    blue, green, red = np.meshgrid(steps, steps, steps, indexing="ij")
    return np.stack([red, green, blue], axis=-1)


def read_cube(path):
    size, rows = 0, []
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        words = line.split("#")[0].split()
        if not words:
            continue
        if words[0] == "LUT_3D_SIZE":
            size = int(words[1])
        elif words[0] in ("DOMAIN_MIN", "DOMAIN_MAX"):
            if [float(word) for word in words[1:]] != [float(words[0] == "DOMAIN_MAX")] * 3:
                sys.exit(f"{path.name} does not map 0 to 1, so it is not made for finished pictures.")
        elif words[0][0] in "0123456789.-+":
            rows.append([float(word) for word in words])
    if size == 0 or len(rows) != size ** 3:
        sys.exit(f"{path.name} is not a 3D LUT.")
    return np.array(rows).reshape(size, size, size, 3)


def save(name, table):
    size = len(table)
    strip = np.concatenate(list(table), axis=1)
    Image.fromarray((np.clip(strip, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)).save(OUT / f"{name}.png", optimize=True)
    settings = OUT / f"{name}.png.import"
    if not settings.exists():
        settings.write_text(IMPORT.format(name=name, size=size), encoding="utf-8", newline="\n")
    print(f"{name}.png, {size} steps")


for name in sys.argv[1:] or LOOKS:
    if name.endswith(".cube"):
        save(Path(name).stem.lower().replace(" ", "_"), read_cube(Path(name)))
    elif name == "neutral":
        save(name, grid(SIZE))
    elif name in LOOKS:
        save(name, LOOKS[name](grid(SIZE)))
    else:
        sys.exit(f"No look called {name}. Available: neutral, {', '.join(LOOKS)}")
