"""Builds the low-poly surface units of Endless Warfare and writes them as .glb files.

    blender -b --factory-startup --python assets/models/source/build_units.py -- assets/models

It also runs without Blender installed, after "pip install bpy":

    python assets/models/source/build_units.py assets/models

Every unit is one mesh with vertex colors, as docs/WARFARE_GUIDE.md asks for. All measures here
are in the axes of the game: x to the right, y up, and the nose along -z. The origin lies on the
ground or the waterline.
"""
import math
import os
import random
import sys

import bpy
import bmesh  # After bpy, which brings it along.
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

# Linear colors. The first block is the paint that the tank, APC and SAM already use.
SAND = (0.319, 0.216, 0.109)
SAND_LIGHT = (0.479, 0.323, 0.162)
SAND_PALE = (0.584, 0.413, 0.216)
SAND_DARK = (0.141, 0.105, 0.076)
SOIL = (0.065, 0.050, 0.036)
RUBBER = (0.017, 0.020, 0.023)
GLASS = (0.007, 0.020, 0.031)
LAMP = (0.617, 0.491, 0.287)

CANVAS = (0.165, 0.150, 0.072)
CANVAS_LIGHT = (0.215, 0.195, 0.098)

GREY = (0.205, 0.245, 0.285)
GREY_LIGHT = (0.300, 0.345, 0.385)
GREY_PALE = (0.460, 0.505, 0.530)
GREY_DARK = (0.105, 0.130, 0.155)
DECK = (0.058, 0.074, 0.088)
SOOT = (0.014, 0.016, 0.018)
KEEL = (0.130, 0.030, 0.026)
WHITE = (0.700, 0.720, 0.700)
ORANGE = (0.720, 0.140, 0.025)

SHADE = 0.50  # How dark a face gets that sees no sky at all.
RAYS = 48


def blender(p):
    """From the axes of the game to those of Blender."""
    return Vector((p[0], -p[2], p[1]))


class Unit:
    def __init__(self, name):
        self.name = name
        self.faces = []  # (points, normal, color), in the axes of the game.
        self.markers = {}

    # --- Shapes ---

    def solid(self, points, faces, colors):
        """A closed or nearly closed shape. Its faces are turned outward."""
        mesh = bmesh.new()
        corners = [mesh.verts.new(p) for p in points]
        made = []
        for face, color in zip(faces, colors):
            if color is None:
                continue
            made.append((mesh.faces.new([corners[i] for i in face]), color))
        bmesh.ops.recalc_face_normals(mesh, faces=mesh.faces[:])
        for face, color in made:
            face.normal_update()
            self.faces.append(([v.co.copy() for v in face.verts], face.normal.copy(), color))
        mesh.free()

    def flat(self, points, color, facing):
        """One face that looks toward "facing"."""
        points = [Vector(p) for p in points]
        normal = (points[1] - points[0]).cross(points[2] - points[0]).normalized()
        if normal.dot(Vector(facing)) < 0.0:
            points.reverse()
            normal = -normal
        self.faces.append((points, normal, color))

    def box(self, size, at, color, turn=None, top=(1.0, 1.0), lean=(0.0, 0.0), lid=None, hide="b"):
        """"top" scales the upper face along x and z, and "lean" moves it. "hide" leaves faces
        out: b(ottom), t(op), f(ront), r(ear), l(eft), s(tarboard)."""
        x, y, z = size[0] / 2, size[1] / 2, size[2] / 2
        points = []
        for level in (-1, 1):
            sx, sz = (1.0, 1.0) if level < 0 else top
            dx, dz = (0.0, 0.0) if level < 0 else lean
            for cx, cz in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                points.append(Vector((cx * x * sx + dx, level * y, cz * z * sz + dz)))
        if turn:
            spin = Matrix.Rotation(turn[1], 3, "Y") @ Matrix.Rotation(turn[0], 3, "X") @ Matrix.Rotation(turn[2], 3, "Z")
            points = [spin @ p for p in points]
        points = [p + Vector(at) for p in points]
        names = "btfsrl"
        faces = [(0, 1, 2, 3), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
        # Turn the faces outward before leaving some out, which needs the whole shape.
        kept = len(self.faces)
        self.solid(points, faces, [(lid or color) if n == "t" else color for n in names])
        self.faces[kept:] = [f for f, n in zip(self.faces[kept:], names) if n not in hide]

    def span(self, low, high, color, **more):
        """A box from one corner to the other."""
        size = [b - a for a, b in zip(low, high)]
        self.box(size, [(a + b) / 2 for a, b in zip(low, high)], color, **more)

    def profile(self, outline, x0, x1, color, side=None, colors=None, hide_sides="", inset=0.0):
        """An outline seen from the side, as (z, y), drawn from one x to the other. "inset" makes
        the side at x1 smaller toward the middle of the outline."""
        n = len(outline)
        mz = sum(p[0] for p in outline) / n
        my = sum(p[1] for p in outline) / n
        points = [(x0, y, z) for z, y in outline]
        points += [(x1, my + (y - my) * (1 - inset), mz + (z - mz) * (1 - inset)) for z, y in outline]
        faces = [tuple(range(n)), tuple(range(n, 2 * n))]
        tints = [side or color, side or color]
        for i in range(n):
            j = (i + 1) % n
            faces.append((i, j, n + j, n + i))
            tints.append(colors[i] if colors else color)
        kept = len(self.faces)
        self.solid(points, faces, tints)
        drop = [i for i, mark in enumerate("01") if mark in hide_sides]
        self.faces[kept:] = [f for i, f in enumerate(self.faces[kept:]) if i not in drop]

    def tube(self, a, b, r0, r1, sides, color, caps=(True, True), cap=None, spin=0.5):
        a, b = Vector(a), Vector(b)
        along = (b - a).normalized()
        across = along.cross(Vector((0, 1, 0)))
        if across.length < 0.01:
            across = Vector((1, 0, 0))
        across.normalize()
        up = across.cross(along)
        points = []
        for middle, radius in ((a, r0), (b, r1)):
            for i in range(sides):
                angle = math.tau * (i + spin) / sides
                points.append(middle + (across * math.cos(angle) + up * math.sin(angle)) * radius)
        faces = [tuple(range(sides)), tuple(range(sides, 2 * sides))]
        for i in range(sides):
            j = (i + 1) % sides
            faces.append((i, j, sides + j, sides + i))
        kept = len(self.faces)
        self.solid(points, faces, [cap or color] * 2 + [color] * sides)
        self.faces[kept:] = [f for i, f in enumerate(self.faces[kept:]) if i > 1 or caps[i]]

    def disc(self, at, facing, radius, sides, color, spin=0.5):
        facing = Vector(facing).normalized()
        across = facing.cross(Vector((0, 1, 0)))
        if across.length < 0.01:
            across = Vector((1, 0, 0))
        across.normalize()
        up = across.cross(facing)
        ring = [Vector(at) + (across * math.cos(math.tau * (i + spin) / sides) + up * math.sin(math.tau * (i + spin) / sides)) * radius for i in range(sides)]
        self.flat(ring, color, facing)

    def strips(self, rings, colors, ends=(None, None), closed=False):
        """Joins rings of points. "colors" has one entry for each strip along the rings."""
        n = len(rings[0])
        points = [p for ring in rings for p in ring]
        faces, tints = [], []
        for r in range(len(rings) - 1):
            for i in range(n if closed else n - 1):
                j = (i + 1) % n
                corners = []
                for k in (r * n + i, r * n + j, (r + 1) * n + j, (r + 1) * n + i):
                    if all((Vector(points[k]) - Vector(points[c])).length > 1e-4 for c in corners):
                        corners.append(k)
                if len(corners) > 2:
                    faces.append(tuple(corners))
                    tints.append(colors[i])
        for end, color in zip((0, len(rings) - 1), ends):
            if color:
                faces.append(tuple(range(end * n, end * n + n)))
                tints.append(color)
        self.solid(points, faces, tints)

    # --- Finish ---

    def _shaded(self, ground):
        """Darkens each face by how much of the sky it can see."""
        points, faces = [], []
        for corners, _, _ in self.faces:
            faces.append(tuple(range(len(points), len(points) + len(corners))))
            points += corners
        if ground is not None:
            faces.append(tuple(range(len(points), len(points) + 4)))
            points += [Vector((x, ground, z)) for x, z in ((-400, -400), (400, -400), (400, 400), (-400, 400))]
        normals = [normal for _, normal, _ in self.faces] + [Vector((0, 1, 0))]
        tree = BVHTree.FromPolygons(points, faces)
        chance = random.Random(7)
        rays = []
        while len(rays) < RAYS:
            ray = Vector([chance.uniform(-1, 1) for _ in range(3)])
            if 0.1 < ray.length < 1.0:
                rays.append(ray.normalized())
        size = max(max(abs(c) for c in p) for p in points[:len(points) - (4 if ground is not None else 0)])
        reach = min(size * 0.6, 14.0)
        out = []
        for corners, normal, color in self.faces:
            middle = sum(corners, Vector()) / len(corners)
            seen = []
            for spot in [middle] + [middle.lerp(c, 0.66) for c in corners]:
                start = spot + normal * 0.012
                open_sky = total = 0.0
                for ray in rays:
                    way = ray if ray.dot(normal) > 0 else -ray
                    weight = way.dot(normal)
                    hit = tree.ray_cast(start, way, reach)
                    total += weight
                    # Surfaces seen from behind are inside something, or the other half of a bent face.
                    free = hit[0] is None or normals[hit[2]].dot(way) > 0.0
                    open_sky += weight if free else weight * min(hit[3] / reach, 1.0) * 0.6
                seen.append(open_sky / total)
            bright = [s for s in seen if s > 0.12] or [0.12]
            sky = sum(bright) / len(bright)
            light = SHADE + (1.0 - SHADE) * min(sky * 1.12, 1.0)
            out.append((corners, normal, tuple(c * light for c in color)))
        return out

    def save(self, path, ground=0.0):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        mesh = bmesh.new()
        layer = mesh.loops.layers.float_color.new("Color")
        for corners, normal, color in self._shaded(ground):
            face = mesh.faces.new([mesh.verts.new(blender(p)) for p in corners])
            face.normal_update()
            if face.normal.dot(blender(normal)) < 0:
                face.normal_flip()
            for loop in face.loops:
                loop[layer] = (*color, 1.0)
        bmesh.ops.triangulate(mesh, faces=mesh.faces[:])
        triangles = len(mesh.faces)
        data = bpy.data.meshes.new(self.name + "_Silhouette")
        mesh.to_mesh(data)
        mesh.free()
        material = bpy.data.materials.new("Paint")
        material.use_nodes = True
        shader = material.node_tree.nodes["Principled BSDF"]
        shader.inputs["Base Color"].default_value = (1, 1, 1, 1)
        shader.inputs["Metallic"].default_value = 0.09
        shader.inputs["Roughness"].default_value = 0.72
        material.use_backface_culling = True
        data.materials.append(material)
        data.color_attributes.active_color_index = 0
        data.color_attributes.render_color_index = 0
        root = bpy.data.objects.new(self.name, None)
        body = bpy.data.objects.new(self.name + "_Silhouette", data)
        body.parent = root
        things = [root, body]
        for name, at in self.markers.items():
            marker = bpy.data.objects.new(name, None)
            marker.location = blender(at)
            marker.parent = root
            things.append(marker)
        for thing in things:
            bpy.context.scene.collection.objects.link(thing)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_yup=True, export_apply=True,
            export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_texcoords=False, export_animations=False)
        every = [p for corners, _, _ in self.faces for p in corners]
        low = [round(min(p[i] for p in every), 2) for i in range(3)]
        high = [round(max(p[i] for p in every), 2) for i in range(3)]
        print("UNIT %-14s %4d triangles  from %s to %s" % (self.name, triangles, low, high))


# --- Parts that several vehicles share ---

def wheel(u, x, z, radius, width, sides=10, hub=SAND_DARK):
    side = math.copysign(1, x)
    u.tube((x - side * width, radius, z), (x, radius, z), radius, radius, sides, RUBBER, caps=(False, True))
    u.tube((x - side * 0.02, radius, z), (x + side * 0.05, radius, z), radius * 0.55, radius * 0.34, 6, hub, caps=(False, True))


# --- Units ---

def truck():
    """A 6x6 with a covered bed. It carries a squad of infantry."""
    u = Unit("Truck")
    for side in (-1, 1):
        wheel(u, side * 1.24, -2.42, 0.56, 0.40)
        for z in (1.18, 2.46):
            wheel(u, side * 1.24, z, 0.56, 0.56)
    for side in (-1, 1):
        u.span((side * 0.50 - 0.09, 0.72, -3.30), (side * 0.50 + 0.09, 1.00, 3.50), SOIL, hide="")
    u.box((1.5, 0.22, 0.22), (0, 0.60, -2.42), SOIL, hide="")
    # Hood, grille, bumper and lamps.
    u.profile([(-3.46, 0.98), (-3.50, 1.66), (-3.34, 1.80), (-2.02, 1.92), (-2.02, 0.98)], -0.72, 0.72, SAND,
        colors=[SAND, SAND_LIGHT, SAND_LIGHT, SAND, SOIL])
    u.flat([(-0.50, 1.08, -3.495), (0.50, 1.08, -3.495), (0.50, 1.60, -3.525), (-0.50, 1.60, -3.525)], RUBBER, (0, 0, -1))
    for x in (-0.25, 0.0, 0.25):
        u.box((0.06, 0.50, 0.03), (x, 1.34, -3.53), SAND_DARK, hide="br")
    u.box((2.46, 0.26, 0.20), (0, 0.84, -3.60), SAND_DARK, hide="")
    for side in (-1, 1):
        # A fender over the front wheel, with the lamp on it.
        u.profile([(-3.38, 1.02), (-3.06, 1.34), (-1.86, 1.34), (-1.62, 0.92), (-1.80, 0.92), (-1.98, 1.20), (-2.94, 1.20), (-3.20, 1.02)],
            side * 0.70, side * 1.24, SAND, colors=[SAND_LIGHT, SAND_LIGHT, SAND, SOIL, SOIL, SOIL, SOIL, SOIL], hide_sides="0")
        u.tube((side * 0.98, 1.30, -3.02), (side * 0.98, 1.30, -3.34), 0.13, 0.15, 6, SAND_DARK, caps=(False, True), cap=LAMP)
    # Cab with a raked windshield.
    u.profile([(-2.06, 1.00), (-2.10, 1.94), (-1.84, 2.66), (-0.74, 2.70), (-0.66, 1.94), (-0.66, 1.00)], -1.18, 1.18, SAND,
        colors=[SAND, SAND, SAND_PALE, SAND, SAND, SOIL])
    u.box((2.10, 0.07, 1.00), (0, 2.72, -1.28), SAND_LIGHT, top=(0.94, 0.90))
    for side in (-1, 1):
        u.flat([(side * 0.07, 2.02, -2.10), (side * 1.06, 2.02, -2.10), (side * 1.02, 2.58, -1.897), (side * 0.07, 2.58, -1.897)], GLASS, (0, 0.3, -1))
        u.flat([(side * 1.205, 1.98, -1.90), (side * 1.205, 1.98, -0.92), (side * 1.205, 2.50, -0.96), (side * 1.205, 2.50, -1.72)], GLASS, (side, 0, 0))
        u.box((0.06, 0.34, 0.20), (side * 1.30, 2.18, -2.02), SAND_DARK, hide="" + ("l" if side > 0 else "s"))  # Mirror.
        u.box((0.30, 0.10, 0.62), (side * 1.06, 0.74, -1.28), SOIL, hide="")  # Step.
    u.flat([(-0.50, 2.04, -0.64), (0.50, 2.04, -0.64), (0.50, 2.46, -0.68), (-0.50, 2.46, -0.68)], GLASS, (0, 0, 1))
    # Exhaust, fuel tank and the spare wheel.
    u.tube((1.06, 1.10, -0.52), (1.06, 2.94, -0.52), 0.075, 0.075, 5, SOIL, caps=(False, True))
    u.tube((-1.12, 0.84, -0.42), (-1.12, 0.84, 0.44), 0.26, 0.26, 6, SAND_DARK)
    u.box((0.50, 0.50, 0.82), (0.98, 0.82, 0.02), SAND_DARK, hide="")
    # Bed with its stakes.
    u.span((-1.24, 1.06, -0.34), (1.24, 1.22, 3.56), SOIL, hide="")
    for side in (-1, 1):
        u.span((side * 1.20 - 0.05, 1.18, -0.34), (side * 1.20 + 0.05, 1.82, 3.56), SAND, lid=SAND_LIGHT)
        for z in (0.46, 1.30, 2.14, 2.98):
            u.box((0.05, 0.62, 0.10), (side * 1.27, 1.50, z), SAND_DARK, hide="bt" + ("l" if side > 0 else "s"))
    u.span((-1.24, 1.18, 3.50), (1.24, 1.82, 3.62), SAND, lid=SAND_LIGHT)
    u.span((-1.24, 1.18, -0.36), (1.24, 1.82, -0.26), SAND, lid=SAND_LIGHT)
    for side in (-1, 1):
        u.box((0.16, 0.14, 0.05), (side * 1.04, 1.02, 3.62), ORANGE, hide="bf")
        u.box((0.52, 0.40, 0.04), (side * 0.98, 0.72, 3.20), RUBBER, hide="btls")
    # The cover sags between its bows.
    def arch(z, swell):
        outline = [(-1.17, 1.78), (-1.19, 2.50), (-0.98, 2.92), (-0.45, 3.14), (0.45, 3.14), (0.98, 2.92), (1.19, 2.50), (1.17, 1.78)]
        return [(x * swell, 1.78 + (y - 1.78) * swell, z) for x, y in outline]
    stops = [-0.34, 0.42, 0.62, 1.50, 1.70, 2.58, 2.78, 3.54]
    bows = [1.0, 0.965, 1.0, 0.965, 1.0, 0.965, 1.0, 1.0]
    u.strips([arch(z, s) for z, s in zip(stops, bows)], [CANVAS, CANVAS, CANVAS_LIGHT, CANVAS_LIGHT, CANVAS_LIGHT, CANVAS, CANVAS], ends=(CANVAS, CANVAS))
    u.flat([(-0.62, 1.84, 3.565), (0.62, 1.84, 3.565), (0.70, 2.72, 3.565), (-0.70, 2.72, 3.565)], SOOT, (0, 0, 1))
    return u


def howitzer():
    """A self-propelled gun with its barrel raised."""
    u = Unit("Howitzer")
    for side in (-1, 1):
        # A track with its wheels, seen from the side.
        loop = [(-3.62, 0.82), (-3.34, 1.10), (2.96, 1.10), (3.30, 0.78), (2.60, 0.02), (-2.72, 0.02)]
        u.profile(loop, side * 1.06, side * 1.66, RUBBER, side=SOOT, hide_sides="0")
        for i in range(7):
            z = -2.44 + i * 0.80
            u.disc((side * 1.69, 0.40, z), (side, 0, 0), 0.37, 8, SAND)
            u.disc((side * 1.71, 0.40, z), (side, 0, 0), 0.15, 5, SAND_DARK)
        u.disc((side * 1.69, 0.76, -3.10), (side, 0, 0), 0.27, 8, SAND_DARK)
        u.disc((side * 1.69, 0.74, 2.84), (side, 0, 0), 0.25, 8, SAND_DARK)
        # Skirt along the top of the track.
        u.profile([(-3.70, 1.06), (-3.46, 1.30), (3.34, 1.30), (3.34, 0.98), (-3.30, 0.98)], side * 1.05, side * 1.74, SAND,
            colors=[SAND_LIGHT, SAND_LIGHT, SAND, SOIL, SOIL], hide_sides="0")
    # Hull: a long sloped nose, then the flat deck under the turret.
    u.profile([(-3.86, 0.86), (-3.72, 1.12), (-2.30, 1.74), (3.40, 1.74), (3.54, 1.00), (3.10, 0.42), (-3.20, 0.42)], -1.10, 1.10, SAND,
        colors=[SAND, SAND_LIGHT, SAND_LIGHT, SAND, SOIL, SOIL, SOIL])
    for side in (-1, 1):
        u.profile([(-3.30, 1.303), (-2.30, 1.74), (3.40, 1.74), (3.46, 1.303)], side * 1.10, side * 1.54, SAND,
            colors=[SAND_LIGHT, SAND_LIGHT, SAND, SAND], hide_sides="0")
        u.tube((side * 0.80, 1.32, -3.30), (side * 0.80, 1.34, -3.58), 0.12, 0.14, 6, SAND_DARK, caps=(False, True), cap=LAMP)
        u.box((0.42, 0.56, 0.12), (side * 0.66, 0.78, 3.62), SOIL, turn=(0.35, 0, 0), hide="")  # Spades.
    # Driver's hatch and the grille of the engine.
    u.tube((-0.58, 1.60, -2.20), (-0.58, 1.80, -2.20), 0.30, 0.26, 8, SAND, caps=(False, True), cap=SAND_PALE)
    u.flat([(0.14, 1.755, -2.20), (0.98, 1.755, -2.20), (0.98, 1.755, -1.14), (0.14, 1.755, -1.14)], SOOT, (0, 1, 0))
    for i in range(3):
        u.box((0.84, 0.05, 0.09), (0.56, 1.77, -1.97 + i * 0.30), SAND_DARK, hide="b")
    # Turret: a big faceted box set far back.
    low = [(-0.78, -1.24), (0.78, -1.24), (1.46, -0.38), (1.50, 2.70), (1.22, 3.24), (-1.22, 3.24), (-1.50, 2.70), (-1.46, -0.38)]
    high = [(-0.60, -0.74), (0.60, -0.74), (1.12, -0.10), (1.16, 2.60), (0.98, 2.98), (-0.98, 2.98), (-1.16, 2.60), (-1.12, -0.10)]
    u.strips([[(x, 1.72, z) for x, z in low], [(x, 2.30, z) for x, z in [(a * 1.03, b) for a, b in low]], [(x, 3.16, z) for x, z in high]],
        [SAND, SAND, SAND, SAND, SAND, SAND, SAND, SAND], ends=(None, SAND_PALE), closed=True)
    u.tube((0.56, 3.14, 0.66), (0.56, 3.34, 0.66), 0.40, 0.36, 8, SAND_DARK, caps=(False, True), cap=SAND_LIGHT)  # Cupola.
    u.tube((-0.54, 3.14, 0.90), (-0.54, 3.22, 0.90), 0.34, 0.32, 8, SAND_DARK, caps=(False, True), cap=SAND_LIGHT)
    u.box((0.12, 0.16, 0.56), (0.56, 3.50, 0.22), SOIL, hide="")
    u.tube((0.56, 3.53, -0.02), (0.56, 3.56, -0.92), 0.035, 0.03, 5, RUBBER)
    u.box((0.34, 0.20, 0.34), (-0.72, 3.25, -0.06), SAND_DARK, top=(0.85, 0.75))  # Sight.
    u.flat([(-0.85, 3.19, -0.235), (-0.59, 3.19, -0.235), (-0.60, 3.33, -0.20), (-0.84, 3.33, -0.20)], GLASS, (0, 0, -1))
    # Stowage on the sides, the rear door, and aerials.
    for side in (-1, 1):
        u.box((0.26, 0.56, 1.40), (side * 1.50, 2.36, 1.42), SAND_DARK, top=(0.7, 0.96), hide="b")
        u.tube((side * 0.94, 3.12, 2.66), (side * 0.98, 4.90, 2.92), 0.025, 0.012, 3, SOOT, caps=(False, False))
        for i in range(3):
            at = Vector((side * (1.20 + i * 0.09), 2.56, -0.44 + i * 0.16))
            u.tube(at, at + Vector((side * 0.13, 0.13, -0.20)), 0.06, 0.06, 5, SOIL, caps=(False, True))
    u.flat([(-0.46, 1.84, 3.262), (0.46, 1.84, 3.262), (0.46, 2.36, 3.262), (-0.46, 2.36, 3.262)], SAND_DARK, (0, 0, 1))
    u.box((1.70, 0.34, 0.30), (0, 2.74, 3.22), CANVAS, top=(0.94, 0.7), hide="")
    # The gun, raised by 28 degrees.
    raised = math.radians(28)
    way = Vector((0, math.sin(raised), -math.cos(raised)))
    root = Vector((0, 2.36, -0.70))
    def along(d):
        return root + way * d
    u.box((0.94, 0.84, 0.90), root + way * 0.10, SAND_DARK, turn=(raised, 0, 0), top=(0.86, 0.84), hide="")
    u.tube(along(0.45), along(1.25), 0.27, 0.21, 8, SAND, caps=(True, True))
    u.tube(along(1.20), along(5.70), 0.145, 0.115, 8, SAND_DARK, caps=(False, False))
    u.tube(along(2.90), along(3.70), 0.20, 0.20, 8, SAND, caps=(True, True))  # Fume extractor.
    u.tube(along(5.64), along(5.80), 0.14, 0.20, 8, SOIL, caps=(True, False))  # Muzzle brake.
    u.tube(along(5.80), along(6.12), 0.20, 0.20, 8, SOIL, caps=(False, False))
    u.tube(along(6.12), along(6.24), 0.20, 0.15, 8, SOIL, caps=(False, True), cap=SOOT)
    return u


def landing_craft():
    """Carries one vehicle or squad over water, whatever it is, so the load is under a cover."""
    u = Unit("LandingCraft")
    # Hull around an open well. Rings run from the bow to the stern, outside and up.
    stations = [(-11.0, 3.10, 0.35, 2.10), (-9.0, 3.45, -0.45, 1.75), (-4.0, 3.60, -1.00, 1.55), (6.0, 3.60, -1.00, 1.55), (10.0, 3.45, -0.70, 1.75)]
    for side in (-1, 1):
        rings = []
        for z, half, keel, rail in stations:
            rake = 0.55 if z < -10 else 0.0  # The bow leans forward with the ramp.
            rings.append([(side * half * 0.80, keel, z), (side * half * 0.97, max(0.30, keel + 0.10), z), (side * half, rail, z - rake)])
        u.strips(rings, [KEEL, GREY])
        u.flat([(side * 2.45, 0.40, -11.0), (side * 3.01, 0.45, -11.0), (side * 3.10, 2.10, -11.55), (side * 2.45, 2.10, -11.55)], GREY_LIGHT, (0, 0, -1))
        u.flat([(side * 2.45, 2.10, -11.55), (side * 3.10, 2.10, -11.55), (side * 3.45, 1.75, -9.0), (side * 2.45, 1.75, -9.0)], DECK, (0, 1, 0))
    u.flat([(-3.45, 1.75, 10.0), (3.45, 1.75, 10.0), (3.35, 0.30, 10.0), (-3.35, 0.30, 10.0)], GREY, (0, 0, 1))
    u.flat([(-3.35, 0.30, 10.0), (3.35, 0.30, 10.0), (2.76, -0.70, 10.0), (-2.76, -0.70, 10.0)], KEEL, (0, 0, 1))
    u.flat([(-2.50, 0.55, -10.9), (2.50, 0.55, -10.9), (2.50, 0.55, 5.4), (-2.50, 0.55, 5.4)], DECK, (0, 1, 0))  # Floor.
    for side in (-1, 1):
        # Walls of the well, thicker than a rail, with a walkway on top.
        u.profile([(-11.4, 2.55), (-9.0, 2.35), (5.4, 2.35), (5.4, 0.50), (-10.9, 0.50)], side * 2.50, side * 2.94, GREY_LIGHT,
            side=GREY, colors=[DECK, DECK, GREY, GREY, GREY])
        u.strips([[(side * 2.92, rail, z), (side * half, rail, z)] for z, half, _, rail in stations[1:]], [DECK])
        for z in (-8.4, -5.6, -2.8, 0.0, 2.8):
            u.box((0.10, 1.60, 0.18), (side * 2.47, 1.45, z), GREY_DARK, hide="bt")
        for z in (-7.2, -3.4, 0.4, 4.2):  # Tires against the quay.
            u.tube((side * 3.56, 0.98, z), (side * 3.80, 0.98, z), 0.50, 0.44, 8, RUBBER, caps=(False, True))
            u.disc((side * 3.81, 0.98, z), (side, 0, 0), 0.20, 5, GREY_DARK)
    # The ramp is the bow. It leans forward and has treads on the inside.
    u.box((5.30, 3.10, 0.26), (0, 1.66, -11.42), GREY_LIGHT, turn=(-0.26, 0, 0), hide="")
    for x in (-1.9, -0.65, 0.65, 1.9):
        u.box((0.16, 2.70, 0.16), (x, 1.66, -11.61), GREY_DARK, turn=(-0.26, 0, 0), hide="r")
    for y in (0.9, 1.6, 2.3):
        u.box((4.60, 0.10, 0.08), (0, y, -11.25 - (y - 1.66) * 0.266), GREY_DARK, turn=(-0.26, 0, 0), hide="bf")
    for side in (-1, 1):  # Winches and the cables that hold it.
        u.tube((side * 2.84, 2.50, -9.2), (side * 2.56, 3.02, -11.72), 0.04, 0.04, 3, SOOT, caps=(False, False))
        u.box((0.44, 0.50, 0.70), (side * 2.84, 2.66, -9.0), GREY_DARK)
    # The load: something long and lumpy, tied down.
    load = []
    for z, half, rise in ((-7.3, 1.25, 1.55), (-5.6, 1.62, 2.15), (-4.4, 1.66, 2.95), (-1.6, 1.66, 3.05), (-0.6, 1.62, 2.35), (0.9, 1.50, 2.05)):
        load.append([(-half, 0.55, z), (-half * 0.97, rise - 0.35, z), (-half * 0.66, rise, z), (half * 0.66, rise, z), (half * 0.97, rise - 0.35, z), (half, 0.55, z)])
    u.strips(load, [CANVAS, CANVAS_LIGHT, CANVAS_LIGHT, CANVAS_LIGHT, CANVAS], ends=(CANVAS, CANVAS))
    for z, y in ((-4.0, 2.99), (-2.0, 3.05)):  # Straps.
        u.box((2.3, 0.05, 0.10), (0, y, z), SOIL)
    for x, z in ((-1.3, 2.3), (1.2, 2.5), (1.25, 3.9)):
        u.box((1.25, 1.00, 1.25), (x, 1.05, z), SAND_DARK, lid=SAND, hide="b")
    # Engine house and wheelhouse.
    u.span((-3.16, 0.50, 5.4), (3.16, 2.60, 9.2), GREY_LIGHT, lid=DECK, top=(0.97, 0.98))
    u.flat([(-3.45, 1.745, 10.0), (3.45, 1.745, 10.0), (3.2, 1.70, 9.1), (-3.2, 1.70, 9.1)], DECK, (0, 1, 0))
    u.box((3.40, 2.00, 2.60), (0, 3.58, 7.0), GREY_LIGHT, top=(0.90, 0.84), lean=(0, 0.14), lid=GREY)
    u.box((3.52, 0.12, 2.60), (0, 4.62, 7.08), GREY_DARK, hide="")
    for x in (-1.02, 0.0, 1.02):
        u.flat([(x - 0.42, 3.62, 5.735), (x + 0.42, 3.62, 5.735), (x + 0.40, 4.30, 5.852), (x - 0.40, 4.30, 5.852)], GLASS, (0, 0, -1))
    for side in (-1, 1):
        u.flat([(side * 1.635, 3.66, 6.06), (side * 1.635, 3.66, 7.20), (side * 1.58, 4.30, 7.20), (side * 1.58, 4.30, 6.14)], GLASS, (side, 0, 0))
        u.tube((side * 2.20, 2.56, 8.7), (side * 2.20, 3.70, 8.86), 0.20, 0.18, 6, SOOT, caps=(False, True))
        u.tube((side * 2.62, 2.85, 6.2), (side * 2.74, 2.85, 6.2), 0.34, 0.34, 8, ORANGE)  # Life rings.
        u.box((0.10, 0.30, 0.10), (side * 2.66, 2.62, 6.2), GREY_DARK)
    u.tube((0, 4.60, 7.9), (0, 6.90, 8.1), 0.08, 0.05, 5, GREY_DARK)
    u.box((1.50, 0.14, 0.22), (0, 5.96, 7.84), GREY_PALE, hide="")
    u.box((1.00, 0.06, 0.06), (0, 6.54, 8.06), GREY_DARK, hide="")
    u.box((0.90, 0.60, 0.90), (-0.9, 2.86, 8.68), GREY_DARK)
    u.markers = {"WakePort": (-2.0, 0.0, 9.9), "WakeStarboard": (2.0, 0.0, 9.9)}
    return u


def destroyer():
    u = Unit("Destroyer")
    # Stations from the stem to the stern: z, half width at the keel, waterline and deck, then
    # the heights of the keel and the deck.
    stations = [
        (-59.0, 0.05, 0.05, 0.45, -0.6, 8.3),
        (-53.0, 0.25, 0.90, 2.60, -2.8, 7.7),
        (-44.0, 0.80, 2.50, 4.50, -3.0, 7.0),
        (-31.0, 2.00, 4.60, 6.10, -3.0, 6.2),
        (-16.0, 3.20, 6.10, 6.90, -3.0, 5.6),
        (14.0, 3.80, 6.60, 7.00, -3.0, 5.2),
        (38.0, 3.60, 6.30, 6.80, -3.0, 5.2),
        (58.0, 3.00, 5.50, 6.10, -1.6, 5.2),
    ]
    for side in (-1, 1):
        rings = []
        for z, keel, water, deck, low, high in stations:
            share = 0.12
            belt = water + (deck - water) * share
            stem = z if z > -58 else z + 4.5  # The stem leans forward.
            rings.append([(side * keel, low, stem), (side * water, 0.0, stem if z > -58 else z + 3.4),
                (side * belt, 0.75, stem if z > -58 else z + 3.0), (side * deck, high, z)])
        u.strips(rings, [KEEL, SOOT, GREY])
    z, keel, water, deck, low, high = stations[-1]
    belt = water + (deck - water) * 0.12
    u.flat([(-belt, 0.75, z), (belt, 0.75, z), (deck, high, z), (-deck, high, z)], GREY, (0, 0, 1))
    u.flat([(-keel, low, z), (keel, low, z), (belt, 0.75, z), (-belt, 0.75, z)], KEEL, (0, 0, 1))
    u.flat([(-0.45, 8.3, -59.0), (0.45, 8.3, -59.0), (0.05, 0.75, -56.0), (-0.05, 0.75, -56.0)], GREY, (0, 0, -1))
    for a, b in zip(stations, stations[1:]):
        u.flat([(-a[3], a[5], a[0]), (a[3], a[5], a[0]), (b[3], b[5], b[0]), (-b[3], b[5], b[0])], DECK, (0, 1, 0))
    # A low bulwark and the gear on the bow.
    for side in (-1, 1):
        u.strips([[(side * s[3], s[5], s[0]), (side * (s[3] + 0.12), s[5] + rise, s[0])] for s, rise in zip(stations, (0.95, 0.95, 0.0))], [GREY])
        u.strips([[(side * (s[3] - 0.06), s[5], s[0]), (side * (s[3] + 0.06), s[5] + rise, s[0])] for s, rise in zip(stations, (0.95, 0.95, 0.0))], [GREY_DARK])
    # The gun. Its crew house is where the catalog has the first muzzle.
    u.tube((0, 6.1, -34.0), (0, 7.0, -34.0), 2.5, 2.3, 10, GREY_DARK, caps=(False, True))
    u.box((3.7, 2.7, 5.2), (0, 8.3, -33.8), GREY_LIGHT, top=(0.62, 0.55), lean=(0, 0.75))
    u.tube((0, 8.2, -35.6), (0, 9.15, -43.4), 0.26, 0.19, 6, GREY_DARK, caps=(False, True), cap=SOOT)
    u.tube((0, 8.16, -35.2), (0, 8.42, -37.4), 0.46, 0.38, 6, GREY, caps=(False, True))
    # Launch cells.
    u.box((7.2, 0.9, 7.6), (0, 6.25, -25.0), GREY_DARK, top=(0.97, 0.97))
    for i in range(4):
        for k in range(3):
            x, z = -2.55 + i * 1.7, -27.4 + k * 2.4
            u.flat([(x - 0.62, 6.73, z - 0.95), (x + 0.62, 6.73, z - 0.95), (x + 0.62, 6.73, z + 0.95), (x - 0.62, 6.73, z + 0.95)], GREY_LIGHT, (0, 1, 0))
    # Superstructure: sloped sides from rail to rail, then the bridge.
    def block(low, high, color, lid):
        """Two outlines of half width and both ends: (y, front z, rear z, half width at each)."""
        rings = []
        for y, front, rear, wide_front, wide_rear in (low, high):
            chamfer = 1.6
            rings.append([(-wide_front + chamfer, y, front), (wide_front - chamfer, y, front), (wide_front, y, front + chamfer), (wide_rear, y, rear), (-wide_rear, y, rear), (-wide_front, y, front + chamfer)])
        u.strips(rings, [color] * 6, ends=(None, lid), closed=True)
    block((5.1, -19.5, 21.0, 6.4, 6.5), (9.7, -17.6, 20.6, 5.6, 5.7), GREY_LIGHT, DECK)
    block((9.7, -17.0, -4.5, 5.5, 5.5), (12.5, -16.2, -5.0, 5.1, 5.1), GREY_LIGHT, GREY)
    block((12.5, -16.5, -5.0, 5.9, 5.2), (13.9, -15.9, -5.0, 5.8, 5.1), SOOT, GREY)  # Windows.
    block((13.9, -16.4, -4.8, 6.0, 5.4), (14.5, -16.2, -5.0, 5.8, 5.2), GREY_LIGHT, GREY)
    for side in (-1, 1):
        u.box((0.28, 1.4, 0.10), (side * 2.2, 13.2, -16.24), GREY_LIGHT, turn=(-0.40, 0, 0), hide="bt")
    # Mast with four flat radars.
    u.strips([[(x * w, y, cz + z * w) for x, z in ((-1, -1), (1, -1), (1, 1), (-1, 1))] for y, w, cz in ((14.4, 3.3, -9.5), (20.6, 1.7, -9.0))],
        [GREY_LIGHT] * 4, ends=(None, GREY), closed=True)
    for facing, spin in (((0, 0.25, -1), 0), ((1, 0.25, 0), 1), ((0, 0.25, 1), 2), ((-1, 0.25, 0), 3)):
        normal = Vector(facing).normalized()
        flat = Vector((facing[0], 0, facing[2]))
        half = 3.3 + (1.7 - 3.3) * (17.2 - 14.4) / 6.2
        u.disc(Vector((0, 17.2, -9.5 + 0.5 * 2.8 / 6.2)) + flat * (half + 0.05), normal, 1.35, 6, GREY_DARK)
    u.tube((0, 20.5, -9.0), (0, 29.0, -8.6), 0.42, 0.16, 6, GREY_DARK)
    for y, wide in ((22.4, 6.2), (25.2, 4.0)):
        u.box((wide, 0.26, 0.42), (0, y, -8.9), GREY_DARK, hide="")
    u.box((3.6, 0.9, 0.5), (0, 21.3, -10.3), GREY_PALE, hide="")
    for side in (-1, 1):
        dome(u, (side * 3.9, 14.4, -7.0), 1.05, GREY_PALE)
    # Two funnels.
    for z, size in ((3.2, 1.0), (13.2, 0.92)):
        u.box((6.0 * size, 5.2, 6.4 * size), (0, 12.2, z), GREY, top=(0.66, 0.72), lean=(0, 0.5), lid=SOOT)
        u.box((4.3 * size, 0.7, 4.9 * size), (0, 15.0, z + 0.5), SOOT, top=(0.94, 0.94))
        u.box((2.6 * size, 0.7, 2.6 * size), (0, 15.6, z + 0.6), GREY_DARK, top=(0.9, 0.9), lid=SOOT)
    # Anti-air launchers, where the catalog has the other two muzzles.
    for side in (-1, 1):
        u.box((1.3, 1.4, 1.3), (side * 4.5, 10.3, 17.2), GREY_DARK, top=(0.8, 0.8), hide="bt")
        aim = (0.5, -side * 0.35, 0)
        u.box((1.9, 1.7, 3.4), (side * 4.6, 11.7, 16.9), GREY_LIGHT, turn=aim, hide="")
        spin = Matrix.Rotation(aim[1], 3, "Y") @ Matrix.Rotation(aim[0], 3, "X")
        for x in (-0.45, 0.45):
            for y in (-0.40, 0.40):
                hole = [Vector((side * 4.6, 11.7, 16.9)) + spin @ Vector((x + a * 0.34, y + b * 0.30, -1.73)) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
                u.flat(hole, SOOT, spin @ Vector((0, 0, -1)))
        # Boats in their bays, with a dark opening behind them.
        u.flat([(side * 6.20, 6.2, 2.0), (side * 6.20, 6.2, 11.0), (side * 5.98, 8.7, 11.0), (side * 5.98, 8.7, 2.0)], SOOT, (side, 0.2, 0))
        u.box((1.3, 0.9, 6.4), (side * 6.15, 6.9, 6.5), ORANGE, top=(1.0, 1.06), lid=GREY_DARK, hide="b" + ("l" if side > 0 else "s"))
        for z in (-12.5, -9.5, -6.5, -3.5):
            u.box((0.8, 0.8, 1.7), (side * 6.25, 6.1, z), WHITE, hide="b" + ("l" if side > 0 else "s"))
    # Hangar with two doors, a close-in gun on its roof, and the flight deck.
    block((5.1, 22.0, 37.0, 6.0, 6.0), (10.4, 22.6, 36.6, 5.3, 5.3), GREY_LIGHT, DECK)
    for x in (-2.65, 2.65):
        u.flat([(x - 2.1, 5.3, 37.03), (x + 2.1, 5.3, 37.03), (x + 2.1, 9.2, 36.74), (x - 2.1, 9.2, 36.74)], GREY_DARK, (0, 0, 1))
    u.tube((0, 10.3, 31.5), (0, 11.2, 31.5), 1.2, 1.0, 6, GREY_DARK, caps=(False, True))
    u.box((1.5, 1.5, 1.7), (0, 11.9, 31.5), GREY)
    dome(u, (0, 12.6, 31.7), 0.75, WHITE)
    u.tube((0, 12.0, 30.8), (0, 12.25, 28.6), 0.20, 0.16, 5, SOOT)
    for side in (-1, 1):
        dome(u, (side * 3.5, 10.4, 25.8), 1.15, GREY_PALE)
    y = 5.24
    middle = 47.5
    ring = [(math.cos(math.tau * i / 10), math.sin(math.tau * i / 10)) for i in range(10)]
    for i in range(10):
        a, b = ring[i], ring[(i + 1) % 10]
        u.flat([(a[0] * 4.3, y, middle + a[1] * 4.3), (b[0] * 4.3, y, middle + b[1] * 4.3), (b[0] * 3.8, y, middle + b[1] * 3.8), (a[0] * 3.8, y, middle + a[1] * 3.8)], WHITE, (0, 1, 0))
    for low, high in (((-1.5, -2.0), (-1.0, 2.0)), ((1.0, -2.0), (1.5, 2.0)), ((-1.0, -0.25), (1.0, 0.25))):
        u.flat([(low[0], y, middle + low[1]), (high[0], y, middle + low[1]), (high[0], y, middle + high[1]), (low[0], y, middle + high[1])], WHITE, (0, 1, 0))
    u.tube((0, 5.2, 57.2), (0, 8.6, 57.6), 0.09, 0.06, 4, GREY_PALE, caps=(False, False))
    u.markers = {"WakePort": (-4.0, 0.0, 57.5), "WakeStarboard": (4.0, 0.0, 57.5)}
    return u


def dome(u, at, radius, color, sides=5):
    """Half a ball on a short collar."""
    x, y, z = at
    rings = []
    for share, rise in ((1.0, -0.15), (1.0, 0.45), (0.62, 1.15)):
        rings.append([(x + math.cos(math.tau * i / sides) * radius * share, y + rise * radius, z + math.sin(math.tau * i / sides) * radius * share) for i in range(sides)])
    u.strips(rings, [color] * sides, ends=(None, color), closed=True)


UNITS = {
    "ground/Truck.glb": (truck, 0.0),
    "ground/Howitzer.glb": (howitzer, 0.0),
    "naval/LandingCraft.glb": (landing_craft, None),
    "naval/Destroyer.glb": (destroyer, None),
}

if __name__ == "__main__":
    words = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    folder = os.path.abspath(words[0])
    for file, (build, ground) in UNITS.items():
        if len(words) < 2 or any(word.lower() in file.lower() for word in words[1:]):
            build().save(os.path.join(folder, file), ground)
