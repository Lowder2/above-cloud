"""Bakes ambient occlusion into the aircraft models, because the Mobile renderer has none of its own.

    blender -b --factory-startup --python assets/models/source/bake_ao.py -- assets/models/aircraft/F14A/F14A.glb

Painted surfaces get a second texture layout without overlaps (TEXCOORD_1) and an occlusion
texture. Landing gear without textures gets darker vertex colors instead, with the occlusion
kept in their alpha. Gear with textures gets a layout and an occlusion texture of its own,
because it is baked with its doors open. Everything else in the file stays as it is. Running
it again replaces the earlier bake. Let Godot reimport afterwards.
"""
import json
import os
import struct
import sys
import zlib

import bpy
import numpy as np

SIZE = 1024
SAMPLES = 256
REACH = 2.5  # Metres. Surfaces farther away than this hide no light.
GEAR_FLOOR = 0.25  # The darkest a vertex of the gear gets.
IMAGE = "Occlusion"
GEAR_IMAGE = "Gear_Occlusion"
GEAR_MATERIAL = " | Gear"  # Ends the name of the copy of a material that textured gear gets.
TYPES = {5121: "<u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}
WIDTHS = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


class Model:
    """A binary glTF file whose vertex data can be replaced."""

    def __init__(self, path):
        data = open(path, "rb").read()
        length = struct.unpack("<I", data[12:16])[0]
        self.json = json.loads(data[20:20 + length])
        blob = data[28 + length:]
        self.views = [blob[v.get("byteOffset", 0):v.get("byteOffset", 0) + v["byteLength"]] for v in self.json["bufferViews"]]

    def read(self, index):
        accessor = self.json["accessors"][index]
        assert "byteStride" not in self.json["bufferViews"][accessor["bufferView"]] and not accessor.get("normalized")
        width = WIDTHS[accessor["type"]]
        return np.frombuffer(self.views[accessor["bufferView"]], TYPES[accessor["componentType"]],
                             accessor["count"] * width, accessor.get("byteOffset", 0)).reshape(-1, width)

    def view(self, data, **extra):
        self.views.append(bytes(data))
        self.json["bufferViews"].append({"buffer": 0, **extra})
        return len(self.views) - 1

    def add(self, values, kind, target, bounds=False):
        code = {"f4": 5126, "u4": 5125, "u2": 5123}[values.dtype.str[1:]]
        accessor = {"bufferView": self.view(values.tobytes(), target=target), "componentType": code, "count": len(values), "type": kind}
        if bounds:
            accessor["min"], accessor["max"] = values.min(0).tolist(), values.max(0).tolist()
        self.json["accessors"].append(accessor)
        return len(self.json["accessors"]) - 1

    def nodes(self):
        """Every node with a mesh, as its name, the names above it, its mesh and its pose."""
        def walk(index, above, pose):
            node = self.json["nodes"][index]
            local = np.eye(4)
            x, y, z, w = node.get("rotation", [0, 0, 0, 1])
            turn = np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                             [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                             [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])
            local[:3, :3] = turn * np.array(node.get("scale", [1, 1, 1]))
            local[:3, 3] = node.get("translation", [0, 0, 0])
            pose = pose @ local
            path = above + [node["name"]]
            if "mesh" in node:
                yield path, self.json["meshes"][node["mesh"]], pose
            for child in node.get("children", []):
                yield from walk(child, path, pose)
        for root in self.json["scenes"][self.json.get("scene", 0)]["nodes"]:
            yield from walk(root, [], np.eye(4))

    def save(self, path):
        """Writes only what is still in use."""
        accessors = self.json["accessors"]
        used = []
        for mesh in self.json["meshes"]:
            for primitive in mesh["primitives"]:
                used += list(primitive["attributes"].values()) + [primitive["indices"]]
        for animation in self.json.get("animations", []):
            for sampler in animation["samplers"]:
                used += [sampler["input"], sampler["output"]]
        keep = sorted(set(used))
        renamed = {old: new for new, old in enumerate(keep)}
        for mesh in self.json["meshes"]:
            for primitive in mesh["primitives"]:
                primitive["attributes"] = {k: renamed[v] for k, v in primitive["attributes"].items()}
                primitive["indices"] = renamed[primitive["indices"]]
        for animation in self.json.get("animations", []):
            for sampler in animation["samplers"]:
                sampler["input"], sampler["output"] = renamed[sampler["input"]], renamed[sampler["output"]]
        self.json["accessors"] = [accessors[i] for i in keep]

        holders = self.json["accessors"] + self.json.get("images", [])
        keep = sorted({holder["bufferView"] for holder in holders})
        renamed = {old: new for new, old in enumerate(keep)}
        for holder in holders:
            holder["bufferView"] = renamed[holder["bufferView"]]
        blob = bytearray()
        views = []
        for old in keep:
            blob += b"\0" * (-len(blob) % 4)
            views.append({**self.json["bufferViews"][old], "byteOffset": len(blob), "byteLength": len(self.views[old])})
            blob += self.views[old]
        blob += b"\0" * (-len(blob) % 4)
        self.json["bufferViews"] = views
        self.json["buffers"] = [{"byteLength": len(blob)}]
        text = json.dumps(self.json, separators=(",", ":"), ensure_ascii=False).encode()
        text += b" " * (-len(text) % 4)
        with open(path, "wb") as file:
            file.write(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(blob)))
            file.write(struct.pack("<I4s", len(text), b"JSON") + text)
            file.write(struct.pack("<I4s", len(blob), b"BIN\0") + blob)


def build(name, pieces):
    """One mesh of several primitives. Faces keep their number, and seams are welded within a node."""
    points, faces, normals, count = [], [], [], 0
    for piece in pieces:
        pose = piece["pose"]
        position = piece["position"] @ pose[:3, :3].T + pose[:3, 3]
        normal = piece["normal"] @ np.linalg.inv(pose[:3, :3])
        welded, where = np.unique(position.round(5), axis=0, return_inverse=True)
        points.append(welded)
        faces.append(where.reshape(-1)[piece["faces"]] + count)
        normals.append(normal[piece["faces"]].reshape(-1, 3))
        count += len(welded)
    faces = np.concatenate(faces)
    # Blender rejects faces that use a point twice. They have no area, so nothing is lost.
    sound = (faces[:, 0] != faces[:, 1]) & (faces[:, 1] != faces[:, 2]) & (faces[:, 0] != faces[:, 2])
    # glTF is Y up, Blender Z up. Nothing here depends on it, so the axes stay as they are.
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(np.concatenate(points).tolist(), [], faces[sound].tolist())
    mesh.attributes.new("number", "INT", "FACE").data.foreach_set("value", np.flatnonzero(sound).astype(np.int32))
    mesh.shade_smooth()
    mesh.normals_split_custom_set(np.concatenate(normals).reshape(-1, 3, 3)[sound].reshape(-1, 3).tolist())
    thing = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(thing)
    thing["faces"] = len(faces)
    return thing


def by_corner(thing, values):
    """Values of a mesh's corners in the order of the faces it was built from."""
    mesh = thing.data
    number = np.empty(len(mesh.polygons), np.int32)
    mesh.attributes["number"].data.foreach_get("value", number)
    full = np.zeros((thing["faces"], 3, values.shape[-1]), np.float32)
    full[number] = values.reshape(-1, 3, values.shape[-1])
    return full


def gray_png(values):
    """Row 0 is the top."""
    rows = (values * 255 + 0.5).astype(np.uint8)
    lines = b"".join(b"\x02" + row.tobytes() for row in np.diff(rows, axis=0, prepend=np.zeros((1, rows.shape[1]), np.uint8)))
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", rows.shape[1], rows.shape[0], 8, 0, 0, 0, 0)) \
        + chunk(b"IDAT", zlib.compress(lines, 9)) + chunk(b"IEND", b"")


def select(thing):
    bpy.ops.object.select_all(action="DESELECT")
    thing.select_set(True)
    bpy.context.view_layer.objects.active = thing


def bake_texture(thing, size, samples):
    """The occlusion as rows of pixels from the top, and the place of every corner in them."""
    bpy.context.scene.cycles.samples = samples
    select(thing)
    thing.data.uv_layers.new(name="occlusion")
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=np.radians(60.0), island_margin=1.5 / size, margin_method="FRACTION", area_weight=0.0, scale_to_bounds=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    image = bpy.data.images.new(IMAGE, size, size, float_buffer=True)
    image.colorspace_settings.name = "Non-Color"
    image.generated_color = (1, 1, 1, 1)
    surface = bpy.data.materials.new("target")
    target = surface.node_tree.nodes.new("ShaderNodeTexImage")
    target.image = image
    surface.node_tree.nodes.active = target
    thing.data.materials.append(surface)
    bpy.ops.object.bake(type="AO", margin=4, margin_type="EXTEND", use_clear=False)
    light = np.empty(size * size * 4, np.float32)
    image.pixels.foreach_get(light)
    light = np.clip(light.reshape(size, size, 4)[::-1, :, 0], 0, 1)
    layout = np.empty(len(thing.data.loops) * 2, np.float32)
    thing.data.uv_layers["occlusion"].data.foreach_get("uv", layout)
    layout = by_corner(thing, layout.reshape(-1, 2))
    layout[..., 1] = 1.0 - layout[..., 1]
    return light, layout


def is_painted(material):
    return "baseColorTexture" in material.get("pbrMetallicRoughness", {})


def set_layout(model, pieces, layout):
    """Gives the pieces the second texture layout, which lists their corners one after another."""
    first = 0
    for piece in pieces:
        faces = piece["faces"]
        corners = layout[first:first + len(faces)].reshape(-1, 2)
        first += len(faces)
        if not is_painted(model.json["materials"][piece["primitive"]["material"]]):
            continue
        attributes = {k: model.read(v) for k, v in piece["primitive"]["attributes"].items() if k != "TEXCOORD_1"}
        # A vertex on a seam of the new layout becomes several.
        rows = np.concatenate([values[faces.reshape(-1)] for values in attributes.values()] + [corners.round(6)], 1).astype(np.float32)
        _, chosen, where = np.unique(rows, axis=0, return_index=True, return_inverse=True)
        order = np.argsort(chosen)  # Keeps neighbours close in memory.
        rank = np.empty_like(order)
        rank[order] = np.arange(len(order))
        chosen = chosen[order]
        kinds = {2: "VEC2", 3: "VEC3", 4: "VEC4"}
        fresh = {k: model.add(v[faces.reshape(-1)][chosen].astype("<f4"), kinds[v.shape[1]], 34962, k == "POSITION") for k, v in attributes.items()}
        fresh["TEXCOORD_1"] = model.add(corners[chosen].astype("<f4"), "VEC2", 34962)
        piece["primitive"]["attributes"] = fresh
        piece["primitive"]["indices"] = model.add(rank[where.reshape(-1)].astype("<u4").reshape(-1, 1), "SCALAR", 34963)


def set_image(model, name, png):
    """Adds an image, or replaces the one from an earlier bake, and returns its texture."""
    images = model.json["images"]
    textures = model.json["textures"]
    found = [i for i, entry in enumerate(images) if entry["name"] == name]
    if found:
        images[found[0]]["bufferView"] = model.view(png)
        return next(i for i, entry in enumerate(textures) if entry["source"] == found[0])
    images.append({"name": name, "mimeType": "image/png", "bufferView": model.view(png)})
    textures.append({"sampler": textures[0].get("sampler", 0), "source": len(images) - 1})
    return len(textures) - 1


def gear_material(model, index):
    """A copy of a material for the gear, whose occlusion is in another texture."""
    materials = model.json["materials"]
    if materials[index]["name"].endswith(GEAR_MATERIAL):
        return index
    name = materials[index]["name"] + GEAR_MATERIAL
    for i, material in enumerate(materials):
        if material["name"] == name:
            return i
    materials.append({**materials[index], "name": name})
    return len(materials) - 1


def bake(path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.use_denoising = False
    scene.world = bpy.data.worlds.new("World")
    scene.world.light_settings.distance = REACH

    model = Model(path)
    materials = model.json["materials"]
    painted, gear, rest = [], [], []
    for names, mesh, pose in model.nodes():
        for primitive in mesh["primitives"]:
            material = materials[primitive["material"]]
            attributes = primitive["attributes"]
            if material.get("alphaMode") == "BLEND":
                continue  # Glass lets the light in.
            piece = {"primitive": primitive, "pose": pose, "names": names, "faces": model.read(primitive["indices"]).reshape(-1, 3).astype(np.int64),
                     "position": model.read(attributes["POSITION"]), "normal": model.read(attributes["NORMAL"])}
            if "Gear_Down" in names:
                gear.append(piece)
            elif is_painted(material):
                painted.append(piece)
            else:
                rest.append(piece)

    # The painted aircraft as it flies, with its gear doors closed.
    hull = build("hull", painted)
    others = build("others", rest) if rest else None
    light, layout = bake_texture(hull, SIZE, SAMPLES)
    png = gray_png(light)

    set_layout(model, painted, layout)
    texture = set_image(model, IMAGE, png)
    for material in materials:
        if is_painted(material):
            material["occlusionTexture"] = {"index": texture, "texCoord": 1}

    if gear:
        hull.hide_render = True
        body = build("body", [piece for piece in painted if "Gear_Up" not in piece["names"]])
        legs = build("legs", gear)
        textured = [piece for piece in gear if is_painted(materials[piece["primitive"]["material"]])]
        light, places = bake_texture(legs, SIZE, SAMPLES if textured else SAMPLES // 4)
        if textured:
            set_layout(model, gear, places)
            texture = set_image(model, GEAR_IMAGE, gray_png(light))
            for piece in textured:
                index = gear_material(model, piece["primitive"]["material"])
                piece["primitive"]["material"] = index
                materials[index]["occlusionTexture"] = {"index": texture, "texCoord": 1}
        # The ends of a strut are buried in other parts and would darken all of it, so look
        # at the middle of the faces around a vertex instead.
        shade = np.zeros(places.shape[:2])
        for pull in (0.35, 0.6, 0.85):
            spots = ((places + (places.mean(1, keepdims=True) - places) * pull) * SIZE).astype(int).clip(0, SIZE - 1)
            shade += light[spots[..., 1], spots[..., 0]] / 3
        sides = np.concatenate([piece["position"][piece["faces"]] for piece in gear])
        size = np.linalg.norm(np.cross(sides[:, 1] - sides[:, 0], sides[:, 2] - sides[:, 0]), axis=1) + 1e-9
        first = 0
        for piece in gear:
            faces = piece["faces"]
            corners = (shade * size[:, None])[first:first + len(faces)].reshape(-1)
            weights = np.repeat(size[first:first + len(faces)], 3)
            first += len(faces)
            if is_painted(materials[piece["primitive"]["material"]]):
                continue
            color = model.read(piece["primitive"]["attributes"]["COLOR_0"]).astype(np.float32)
            color = np.concatenate([color, np.ones((len(color), 4 - color.shape[1]), np.float32)], 1)
            plain = color[:, :3] / np.maximum(color[:, 3:], 0.01)
            total = np.bincount(faces.reshape(-1), corners, len(color))
            uses = np.maximum(np.bincount(faces.reshape(-1), weights, len(color)), 1e-9)
            open_sky = np.clip(total / uses, GEAR_FLOOR, 1.0)[:, None]
            piece["primitive"]["attributes"]["COLOR_0"] = model.add(np.concatenate([plain * open_sky, open_sky], 1).astype("<f4"), "VEC4", 34962)
        print("BAKED gear mean %.2f" % shade.mean())

    sides = layout[:, 1:] - layout[:, :1]
    used = np.abs(sides[:, 0, 0] * sides[:, 1, 1] - sides[:, 0, 1] * sides[:, 1, 0]).sum() / 2
    print("BAKED %s: %.0f%% of the texture used, %d kB" % (os.path.basename(path), 100 * used, len(png) // 1024))
    model.save(path)


for argument in sys.argv[sys.argv.index("--") + 1:]:
    bake(argument)
