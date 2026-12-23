extends MeshInstance3D
## Procedurally built F/A-18 Hornet airframe. Forward is -Z, up is +Y.
## Features pointed radome, broad LERX strakes, trapezoidal main wings with
## wingtip missile rails, twin side intakes, canted swept twin tails,
## swept stabilators, dorsal spine, bubble canopy, and twin afterburners.

const LOFT_SECTIONS := [
	{"z": -9.0, "w": 0.02, "h": 0.04, "y": 0.14},
	{"z": -8.1, "w": 0.22, "h": 0.20, "y": 0.13},
	{"z": -6.9, "w": 0.44, "h": 0.36, "y": 0.11},
	{"z": -5.3, "w": 0.64, "h": 0.50, "y": 0.09},
	{"z": -3.2, "w": 0.86, "h": 0.62, "y": 0.05},
	{"z": -1.0, "w": 1.06, "h": 0.66, "y": 0.02},
	{"z": 1.2, "w": 1.22, "h": 0.68, "y": 0.00},
	{"z": 3.4, "w": 1.20, "h": 0.66, "y": 0.00},
	{"z": 5.2, "w": 1.06, "h": 0.58, "y": 0.00},
	{"z": 6.6, "w": 0.96, "h": 0.50, "y": 0.01},
	{"z": 7.25, "w": 0.90, "h": 0.46, "y": 0.01},
]

const RING_POINTS := 16

var body_material: StandardMaterial3D
var radome_material: StandardMaterial3D
var dark_material: StandardMaterial3D
var accent_material: StandardMaterial3D
var glass_material: StandardMaterial3D
var missile_material: StandardMaterial3D
var glow_material: StandardMaterial3D

var flame_meshes: Array[MeshInstance3D] = []
var burner_lights: Array[OmniLight3D] = []
var burner_materials: Array[ShaderMaterial] = []
var nozzle_glow_material: StandardMaterial3D

# Animated F/A-18 control surface hinge pivots.
var _aileron_l: Node3D
var _aileron_r: Node3D
var _flap_l: Node3D
var _flap_r: Node3D
var _slat_l: Node3D
var _slat_r: Node3D
var _stab_l: Node3D
var _stab_r: Node3D
var _rudder_l: Node3D
var _rudder_r: Node3D
var _airbrake_pivot: Node3D

var _surf_pitch := 0.0
var _surf_roll := 0.0
var _surf_yaw := 0.0
var _surf_brake := 0.0
var _surf_flap := 0.0

const TRAIL_HISTORY := 0.28
const TRAIL_STYLES := [
	{ "anchor": Vector3(1.55, 0.42, 0.45), "lifetime": 0.11, "width": Vector2(0.46, 1.30), "color": Color(0.95, 0.98, 1.0, 0.22) },
	{ "anchor": Vector3(5.64, 0.0, 4.45), "lifetime": TRAIL_HISTORY, "width": Vector2(0.15, 0.45), "color": Color(0.95, 0.98, 1.0, 0.28) },
	{ "anchor": Vector3(0.54, 0.0, 7.70), "lifetime": 0.14, "width": Vector2(0.20, 0.55), "color": Color(0.83, 0.87, 0.94, 0.14) },
]

class TrailSample:
	var pose: Transform3D
	var strength: Vector3
	var age := 0.0

var _trail_samples: Array[TrailSample] = []
var _trail_mesh := ImmediateMesh.new()


func _ready() -> void:
	_build_materials()
	_build_hull()
	_build_canopy()
	_build_control_surfaces()
	_build_wingtip_rails()
	_build_details()
	_build_afterburners()
	_build_trails()
	set_afterburner(0.0)


func _build_materials() -> void:
	# Matte F/A-18 Tactical Ghost Gray livery (low-visibility naval paint).
	body_material = StandardMaterial3D.new()
	body_material.albedo_color = Color(0.50, 0.54, 0.59)
	body_material.metallic = 0.12
	body_material.roughness = 0.78
	body_material.clearcoat_enabled = false

	radome_material = StandardMaterial3D.new()
	radome_material.albedo_color = Color(0.20, 0.23, 0.27)
	radome_material.metallic = 0.05
	radome_material.roughness = 0.86

	dark_material = StandardMaterial3D.new()
	dark_material.albedo_color = Color(0.08, 0.09, 0.11)
	dark_material.metallic = 0.40
	dark_material.roughness = 0.62

	accent_material = StandardMaterial3D.new()
	accent_material.albedo_color = Color(0.92, 0.34, 0.09)
	accent_material.metallic = 0.08
	accent_material.roughness = 0.65
	accent_material.emission_enabled = true
	accent_material.emission = Color(0.45, 0.12, 0.02)
	accent_material.emission_energy_multiplier = 0.15

	glass_material = StandardMaterial3D.new()
	glass_material.albedo_color = Color(0.08, 0.14, 0.18, 0.64)
	glass_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_material.metallic = 0.70
	glass_material.roughness = 0.10
	glass_material.emission_enabled = true
	glass_material.emission = Color(0.10, 0.22, 0.26)
	glass_material.emission_energy_multiplier = 0.20

	missile_material = StandardMaterial3D.new()
	missile_material.albedo_color = Color(0.82, 0.83, 0.84)
	missile_material.metallic = 0.12
	missile_material.roughness = 0.65

	glow_material = StandardMaterial3D.new()
	glow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	glow_material.albedo_color = Color(1.0, 0.58, 0.24, 0.55)
	glow_material.cull_mode = BaseMaterial3D.CULL_DISABLED


func _new_st() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


func _commit(st: SurfaceTool, material: Material) -> void:
	st.generate_normals()
	st.set_material(material)
	st.commit(mesh)


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)
	st.add_vertex(a)
	st.add_vertex(c)
	st.add_vertex(d)


func _quad_out(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, outward_hint: Vector3) -> void:
	# Godot 4 front faces are clockwise when viewed from outside, so
	# (b - a).cross(c - a) points inward (opposite to outward_hint).
	if (b - a).cross(c - a).dot(outward_hint) <= 0.0:
		_quad(st, a, b, c, d)
	else:
		_quad(st, a, d, c, b)


func _tri_out(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, outward_hint: Vector3) -> void:
	if (b - a).cross(c - a).dot(outward_hint) <= 0.0:
		st.add_vertex(a)
		st.add_vertex(b)
		st.add_vertex(c)
	else:
		st.add_vertex(a)
		st.add_vertex(c)
		st.add_vertex(b)


func _box(st: SurfaceTool, center: Vector3, size: Vector3, basis := Basis.IDENTITY) -> void:
	var h := size * 0.5
	var corners: Array[Vector3] = []
	for i in 8:
		var p := Vector3(h.x * (1 if i & 1 else -1), h.y * (1 if i & 2 else -1), h.z * (1 if i & 4 else -1))
		corners.append(center + basis * p)
	_quad(st, corners[0], corners[2], corners[6], corners[4])
	_quad(st, corners[1], corners[5], corners[7], corners[3])
	_quad(st, corners[0], corners[4], corners[5], corners[1])
	_quad(st, corners[2], corners[3], corners[7], corners[6])
	_quad(st, corners[0], corners[1], corners[3], corners[2])
	_quad(st, corners[4], corners[6], corners[7], corners[5])


func _add_wing_solid(st: SurfaceTool, root_a_top: Vector3, tip_a_top: Vector3, tip_b_top: Vector3, root_b_top: Vector3, root_a_bot: Vector3, tip_a_bot: Vector3, tip_b_bot: Vector3, root_b_bot: Vector3, mirrored: bool) -> void:
	var sx := -1.0 if mirrored else 1.0
	var ra_t := Vector3(root_a_top.x * sx, root_a_top.y, root_a_top.z)
	var ta_t := Vector3(tip_a_top.x * sx, tip_a_top.y, tip_a_top.z)
	var tb_t := Vector3(tip_b_top.x * sx, tip_b_top.y, tip_b_top.z)
	var rb_t := Vector3(root_b_top.x * sx, root_b_top.y, root_b_top.z)
	var ra_b := Vector3(root_a_bot.x * sx, root_a_bot.y, root_a_bot.z)
	var ta_b := Vector3(tip_a_bot.x * sx, tip_a_bot.y, tip_a_bot.z)
	var tb_b := Vector3(tip_b_bot.x * sx, tip_b_bot.y, tip_b_bot.z)
	var rb_b := Vector3(root_b_bot.x * sx, root_b_bot.y, root_b_bot.z)

	var lead_dir := (ta_t - ra_t).cross(Vector3.UP)
	if lead_dir.z > 0.0:
		lead_dir = -lead_dir
	var trail_dir := (tb_t - rb_t).cross(Vector3.UP)
	if trail_dir.z < 0.0:
		trail_dir = -trail_dir

	_quad_out(st, ra_t, ta_t, tb_t, rb_t, Vector3.UP)
	_quad_out(st, ra_b, rb_b, tb_b, ta_b, Vector3.DOWN)
	_quad_out(st, ra_t, ra_b, ta_b, ta_t, lead_dir)
	_quad_out(st, ta_t, ta_b, tb_b, tb_t, Vector3(sx, 0.0, 0.0))
	_quad_out(st, tb_t, tb_b, rb_b, rb_t, trail_dir)
	_quad_out(st, rb_t, rb_b, ra_b, ra_t, Vector3(-sx, 0.0, 0.0))


func _add_fin_solid(st: SurfaceTool, root_le: Vector3, root_te: Vector3, tip_le: Vector3, tip_te: Vector3, half_thick_root: float, half_thick_tip: float, mirrored: bool) -> void:
	var sx := -1.0 if mirrored else 1.0
	var out_dir := Vector3(sx, 0.25, 0.0).normalized()
	var in_dir := -out_dir

	var r_le_o := Vector3(root_le.x * sx, root_le.y, root_le.z) + out_dir * half_thick_root
	var r_te_o := Vector3(root_te.x * sx, root_te.y, root_te.z) + out_dir * half_thick_root
	var t_le_o := Vector3(tip_le.x * sx, tip_le.y, tip_le.z) + out_dir * half_thick_tip
	var t_te_o := Vector3(tip_te.x * sx, tip_te.y, tip_te.z) + out_dir * half_thick_tip

	var r_le_i := Vector3(root_le.x * sx, root_le.y, root_le.z) + in_dir * half_thick_root
	var r_te_i := Vector3(root_te.x * sx, root_te.y, root_te.z) + in_dir * half_thick_root
	var t_le_i := Vector3(tip_le.x * sx, tip_le.y, tip_le.z) + in_dir * half_thick_tip
	var t_te_i := Vector3(tip_te.x * sx, tip_te.y, tip_te.z) + in_dir * half_thick_tip

	# Outer and inner fin faces.
	_quad_out(st, r_le_o, t_le_o, t_te_o, r_te_o, out_dir)
	_quad_out(st, r_le_i, r_te_i, t_te_i, t_le_i, in_dir)
	# Leading edge, tip cap, trailing edge, root cap.
	_quad_out(st, r_le_o, r_le_i, t_le_i, t_le_o, Vector3.FORWARD)
	_quad_out(st, t_le_o, t_le_i, t_te_i, t_te_o, Vector3.UP)
	_quad_out(st, t_te_o, t_te_i, r_te_i, r_te_o, Vector3.BACK)
	_quad_out(st, r_te_o, r_te_i, r_le_i, r_le_o, Vector3.DOWN)


func _ring(z: float, w: float, h: float, y: float) -> PackedVector3Array:
	var points := PackedVector3Array()
	for i in RING_POINTS:
		var a := TAU * float(i) / RING_POINTS
		# Slight flat bottom & broad fuselage shaping for F-18 twin-engine body.
		var sx := cos(a) * w
		var sy := sin(a) * h
		if sy < 0.0:
			sy *= 0.82
		points.append(Vector3(sx, sy + y, z))
	return points


func _build_hull() -> void:
	mesh = ArrayMesh.new()
	var rings: Array[PackedVector3Array] = []
	for section: Dictionary in LOFT_SECTIONS:
		rings.append(_ring(section.z, section.w, section.h, section.y))

	# Split fuselage into dark nose radome (first 2 segments) and main gray airframe.
	var radome := _new_st()
	for s in 2:
		var front := rings[s]
		var back := rings[s + 1]
		for i in RING_POINTS:
			var j := (i + 1) % RING_POINTS
			var mid := (front[i] + front[j] + back[j] + back[i]) * 0.25
			var center := Vector3(0.0, (LOFT_SECTIONS[s].y + LOFT_SECTIONS[s + 1].y) * 0.5, mid.z)
			_quad_out(radome, front[i], back[i], back[j], front[j], mid - center)
	var nose_center := Vector3(0.0, LOFT_SECTIONS[0].y, LOFT_SECTIONS[0].z)
	for i in RING_POINTS:
		var j := (i + 1) % RING_POINTS
		_tri_out(radome, nose_center, rings[0][i], rings[0][j], Vector3.FORWARD)
	_commit(radome, radome_material)

	var body := _new_st()
	for s in range(2, rings.size() - 1):
		var front := rings[s]
		var back := rings[s + 1]
		for i in RING_POINTS:
			var j := (i + 1) % RING_POINTS
			var mid := (front[i] + front[j] + back[j] + back[i]) * 0.25
			var center := Vector3(0.0, (LOFT_SECTIONS[s].y + LOFT_SECTIONS[s + 1].y) * 0.5, mid.z)
			_quad_out(body, front[i], back[i], back[j], front[j], mid - center)
	var tail_center := Vector3(0.0, LOFT_SECTIONS[-1].y, LOFT_SECTIONS[-1].z)
	for i in RING_POINTS:
		var j := (i + 1) % RING_POINTS
		_tri_out(body, tail_center, rings[-1][i], rings[-1][j], Vector3.BACK)

	# Signature F/A-18 LERX (Leading-Edge Root Extensions) blending into the wings.
	for mirror in [false, true]:
		_add_wing_solid(
			body,
			Vector3(0.62, 0.22, -4.15),
			Vector3(1.18, 0.14, -1.65),
			Vector3(1.70, 0.10, 0.65),
			Vector3(0.95, 0.20, 0.85),
			Vector3(0.62, 0.08, -4.15),
			Vector3(1.18, 0.04, -1.65),
			Vector3(1.70, -0.02, 0.65),
			Vector3(0.95, 0.06, 0.85),
			mirror
		)

		# Trapezoidal F/A-18 main wings (mildly swept LE, nearly straight TE).
		_add_wing_solid(
			body,
			Vector3(1.38, 0.10, 0.35),
			Vector3(5.45, 0.02, 2.55),
			Vector3(5.45, 0.00, 4.05),
			Vector3(1.35, 0.08, 4.35),
			Vector3(1.38, -0.10, 0.35),
			Vector3(5.45, -0.06, 2.55),
			Vector3(5.45, -0.06, 4.05),
			Vector3(1.35, -0.10, 4.35),
			mirror
		)

		# Twin canted outward trapezoidal vertical stabilizers (~20 deg outward cant).
		_add_fin_solid(
			body,
			Vector3(0.98, 0.32, 3.85),
			Vector3(1.00, 0.30, 6.35),
			Vector3(1.92, 2.28, 5.55),
			Vector3(1.94, 2.24, 6.68),
			0.075,
			0.04,
			mirror
		)

	# Dorsal spine ridge between cockpit and tails.
	_box(body, Vector3(0.0, 0.60, 1.45), Vector3(0.62, 0.24, 5.4))
	_commit(body, body_material)

	# Twin side air intakes tucked beneath the LERX edges.
	var intakes := _new_st()
	for side in [1.0, -1.0]:
		_box(intakes, Vector3(1.14 * side, -0.12, -0.45), Vector3(0.56, 0.48, 2.55))
		_box(intakes, Vector3(1.22 * side, -0.12, -1.62), Vector3(0.46, 0.36, 0.35))
	_commit(intakes, dark_material)

	# Orange squadron accent bands on vertical tail tips and dorsal spine.
	var accents := _new_st()
	for mirror in [false, true]:
		_add_fin_solid(
			accents,
			Vector3(1.74, 1.90, 5.26),
			Vector3(1.76, 1.86, 6.62),
			Vector3(1.93, 2.26, 5.56),
			Vector3(1.95, 2.22, 6.68),
			0.055,
			0.044,
			mirror
		)
	_box(accents, Vector3(0.0, 0.73, 1.15), Vector3(0.28, 0.03, 3.2))
	_commit(accents, accent_material)

	# Dark anti-glare panel, ventral belly fairing, and pitot base.
	var dark := _new_st()
	_box(dark, Vector3(0.0, 0.44, -6.15), Vector3(0.42, 0.04, 1.6))
	_box(dark, Vector3(0.0, -0.52, 0.9), Vector3(1.15, 0.12, 6.4))
	_commit(dark, dark_material)


func _build_canopy() -> void:
	# Sleek F/A-18 bubble canopy.
	var canopy := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.56
	sphere.height = 1.12
	sphere.radial_segments = 24
	sphere.rings = 10
	canopy.mesh = sphere
	canopy.scale = Vector3(0.92, 0.66, 2.45)
	canopy.position = Vector3(0.0, 0.58, -3.55)
	canopy.material_override = glass_material
	canopy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(canopy)

	# Windshield and canopy bow frames.
	for z_off in [-4.25, -2.65]:
		var frame := MeshInstance3D.new()
		var frame_mesh := BoxMesh.new()
		frame_mesh.size = Vector3(0.98, 0.06, 0.08)
		frame.mesh = frame_mesh
		frame.position = Vector3(0.0, 0.80, z_off)
		frame.material_override = dark_material
		add_child(frame)


func _make_hinge_box(parent: Node3D, hinge_pos: Vector3, mesh_size: Vector3, mesh_offset: Vector3, mat: Material, hinge_rot := Vector3.ZERO) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = hinge_pos
	pivot.rotation_degrees = hinge_rot
	parent.add_child(pivot)
	var panel := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = mesh_size
	panel.mesh = box
	panel.position = mesh_offset
	panel.material_override = mat
	pivot.add_child(panel)
	return pivot


func _build_control_surfaces() -> void:
	# Outer wing ailerons (differential roll).
	_aileron_r = _make_hinge_box(self, Vector3(4.42, -0.02, 4.02), Vector3(1.75, 0.055, 0.44), Vector3(0.0, 0.0, 0.22), body_material, Vector3(0.0, 3.8, 0.0))
	_aileron_l = _make_hinge_box(self, Vector3(-4.42, -0.02, 4.02), Vector3(1.75, 0.055, 0.44), Vector3(0.0, 0.0, 0.22), body_material, Vector3(0.0, -3.8, 0.0))

	# Inner wing trailing-edge flaps (deploy downward at low speed / airbrake).
	_flap_r = _make_hinge_box(self, Vector3(2.55, -0.01, 4.24), Vector3(1.85, 0.075, 0.56), Vector3(0.0, 0.0, 0.28), body_material, Vector3(0.0, 3.8, 0.0))
	_flap_l = _make_hinge_box(self, Vector3(-2.55, -0.01, 4.24), Vector3(1.85, 0.075, 0.56), Vector3(0.0, 0.0, 0.28), body_material, Vector3(0.0, -3.8, 0.0))

	# Leading-edge flaps / slats (droop automatically with high pitch / slow speed).
	_slat_r = _make_hinge_box(self, Vector3(3.42, 0.00, 1.45), Vector3(4.35, 0.06, 0.34), Vector3(0.0, 0.0, -0.17), body_material, Vector3(0.0, -28.4, 0.0))
	_slat_l = _make_hinge_box(self, Vector3(-3.42, 0.00, 1.45), Vector3(4.35, 0.06, 0.34), Vector3(0.0, 0.0, -0.17), body_material, Vector3(0.0, 28.4, 0.0))

	# All-moving horizontal stabilators (pitch + differential "taileron" roll).
	_stab_r = _make_hinge_box(self, Vector3(0.98, -0.06, 6.20), Vector3(2.35, 0.08, 1.15), Vector3(1.12, 0.0, 0.42), body_material)
	_stab_l = _make_hinge_box(self, Vector3(-0.98, -0.06, 6.20), Vector3(2.35, 0.08, 1.15), Vector3(-1.12, 0.0, 0.42), body_material)

	# Build swept trapezoidal stabilator overlays for cleaner F/A-18 silhouette.
	for i in 2:
		var pivot: Node3D = _stab_r if i == 0 else _stab_l
		var box_child := pivot.get_child(0) as MeshInstance3D
		if box_child:
			box_child.queue_free()
		var sm := ArrayMesh.new()
		var st := _new_st()
		var mirror := (i == 1)
		_add_wing_solid(
			st,
			Vector3(0.0, 0.05, -0.95),
			Vector3(2.30, -0.01, 0.25),
			Vector3(2.30, -0.03, 1.00),
			Vector3(0.0, 0.03, 1.05),
			Vector3(0.0, -0.05, -0.95),
			Vector3(2.30, -0.07, 0.25),
			Vector3(2.30, -0.07, 1.00),
			Vector3(0.0, -0.05, 1.05),
			mirror
		)
		st.generate_normals()
		st.set_material(body_material)
		st.commit(sm)
		var stab_mesh := MeshInstance3D.new()
		stab_mesh.mesh = sm
		pivot.add_child(stab_mesh)

	# Twin canted rudders (hinged on rear edge of the twin vertical stabilizers).
	_rudder_r = _make_hinge_box(self, Vector3(1.42, 1.24, 6.45), Vector3(0.085, 1.72, 0.48), Vector3(0.0, 0.0, 0.24), body_material, Vector3(0.0, 0.0, -23.0))
	_rudder_l = _make_hinge_box(self, Vector3(-1.42, 1.24, 6.45), Vector3(0.085, 1.72, 0.48), Vector3(0.0, 0.0, 0.24), body_material, Vector3(0.0, 0.0, 23.0))

	# Signature F/A-18 dorsal speed brake panel hinged between the twin tails.
	_airbrake_pivot = _make_hinge_box(self, Vector3(0.0, 0.68, 3.65), Vector3(0.66, 0.06, 1.55), Vector3(0.0, 0.0, 0.78), dark_material)


func set_control_surfaces(pitch_in: float, roll_in: float, yaw_in: float, brake_in: float, slow_ratio: float, delta: float) -> void:
	var rate := 1.0 - exp(-12.0 * delta)
	_surf_pitch = lerpf(_surf_pitch, clampf(pitch_in, -1.0, 1.0), rate)
	_surf_roll = lerpf(_surf_roll, clampf(roll_in, -1.0, 1.0), rate)
	_surf_yaw = lerpf(_surf_yaw, clampf(yaw_in, -1.0, 1.0), rate)
	_surf_brake = lerpf(_surf_brake, clampf(brake_in, 0.0, 1.0), 1.0 - exp(-6.0 * delta))
	var target_flap := clampf(slow_ratio * 0.85 + _surf_brake * 0.55 + maxf(_surf_pitch, 0.0) * 0.25, 0.0, 1.0)
	_surf_flap = lerpf(_surf_flap, target_flap, 1.0 - exp(-5.0 * delta))

	# Right-hand rule around +X: positive rotates +Z downward (-Y), negative lifts +Z upward (+Y).
	# Ailerons: roll right (_surf_roll < 0) -> right aileron UP (-X), left aileron DOWN (+X).
	if _aileron_r and _aileron_l:
		_aileron_r.rotation_degrees.x = _surf_roll * 24.0
		_aileron_l.rotation_degrees.x = -_surf_roll * 24.0

	# Trailing-edge flaps (aft offset +Z) droop DOWN (+X).
	if _flap_r and _flap_l:
		_flap_r.rotation_degrees.x = _surf_flap * 26.0
		_flap_l.rotation_degrees.x = _surf_flap * 26.0

	# Leading-edge flaps/slats (forward offset -Z) droop DOWN (-X).
	if _slat_r and _slat_l:
		_slat_r.rotation_degrees.x = -_surf_flap * 22.0
		_slat_l.rotation_degrees.x = -_surf_flap * 22.0

	# All-moving horizontal stabilators: pitch up -> trailing edge UP (-X), plus differential taileron roll.
	if _stab_r and _stab_l:
		_stab_r.rotation_degrees.x = -_surf_pitch * 22.0 + _surf_roll * 8.0
		_stab_l.rotation_degrees.x = -_surf_pitch * 22.0 - _surf_roll * 8.0

	# Twin rudders: yaw left/right + gentle inward toe-in during airbraking.
	if _rudder_r and _rudder_l:
		var toe := _surf_brake * 14.0
		_rudder_r.rotation_degrees.y = _surf_yaw * 26.0 + toe
		_rudder_l.rotation_degrees.y = _surf_yaw * 26.0 - toe

	# Dorsal speed brake flips upward (+Y) on airbrake (negative X rotation lifts +Z tail).
	if _airbrake_pivot:
		_airbrake_pivot.rotation_degrees.x = -_surf_brake * 54.0


func _build_wingtip_rails() -> void:
	# Iconic F/A-18 wingtip Sidewinder rails and AIM-9 missiles.
	for i in 2:
		var side := 1.0 if i == 0 else -1.0
		var rail := MeshInstance3D.new()
		var rail_mesh := BoxMesh.new()
		rail_mesh.size = Vector3(0.14, 0.14, 2.25)
		rail.mesh = rail_mesh
		rail.position = Vector3(5.52 * side, -0.02, 3.25)
		rail.material_override = dark_material
		add_child(rail)

		var aim9 := MeshInstance3D.new()
		var body_cyl := CylinderMesh.new()
		body_cyl.top_radius = 0.055
		body_cyl.bottom_radius = 0.055
		body_cyl.height = 2.65
		body_cyl.radial_segments = 10
		aim9.mesh = body_cyl
		aim9.rotation_degrees.x = 90.0
		aim9.position = Vector3(5.68 * side, -0.02, 3.20)
		aim9.material_override = missile_material
		add_child(aim9)

		var seeker := MeshInstance3D.new()
		var seeker_mesh := CylinderMesh.new()
		seeker_mesh.top_radius = 0.015
		seeker_mesh.bottom_radius = 0.055
		seeker_mesh.height = 0.25
		seeker_mesh.radial_segments = 10
		seeker.mesh = seeker_mesh
		seeker.rotation_degrees.x = 90.0
		seeker.position = Vector3(5.68 * side, -0.02, 1.75)
		seeker.material_override = dark_material
		add_child(seeker)


func _build_details() -> void:
	var pitot := MeshInstance3D.new()
	var pitot_mesh := CylinderMesh.new()
	pitot_mesh.top_radius = 0.012
	pitot_mesh.bottom_radius = 0.022
	pitot_mesh.height = 1.05
	pitot.mesh = pitot_mesh
	pitot.rotation_degrees.x = 90.0
	pitot.position = Vector3(0.0, 0.14, -9.35)
	pitot.material_override = dark_material
	add_child(pitot)

	var light_material_r := StandardMaterial3D.new()
	light_material_r.albedo_color = Color(1.0, 0.18, 0.12)
	light_material_r.emission_enabled = true
	light_material_r.emission = Color(1.0, 0.1, 0.05)
	light_material_r.emission_energy_multiplier = 4.0
	light_material_r.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var light_material_g := light_material_r.duplicate()
	light_material_g.albedo_color = Color(0.15, 1.0, 0.35)
	light_material_g.emission = Color(0.05, 1.0, 0.2)

	for i in 2:
		var side := 1.0 if i == 0 else -1.0
		var bulb := SphereMesh.new()
		bulb.radius = 0.075
		bulb.height = 0.15
		var node := MeshInstance3D.new()
		node.mesh = bulb
		node.position = Vector3(5.55 * side, 0.04, 2.25)
		node.material_override = light_material_g if i == 0 else light_material_r
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)


func _build_afterburners() -> void:
	var ab_shader: Shader = preload("res://shaders/afterburner.gdshader")
	nozzle_glow_material = StandardMaterial3D.new()
	nozzle_glow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	nozzle_glow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	nozzle_glow_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	nozzle_glow_material.albedo_color = Color(1.0, 0.55, 0.22, 0.0)
	nozzle_glow_material.cull_mode = BaseMaterial3D.CULL_DISABLED

	for i in 2:
		var side := 1.0 if i == 0 else -1.0
		var housing := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.34
		cyl.bottom_radius = 0.42
		cyl.height = 0.95
		cyl.radial_segments = 16
		housing.mesh = cyl
		housing.rotation_degrees.x = 90.0
		housing.position = Vector3(0.54 * side, 0.0, 7.25)
		housing.material_override = dark_material
		add_child(housing)

		# Inner glowing exhaust disc inside each nozzle ring.
		var core_disc := MeshInstance3D.new()
		var disc := CylinderMesh.new()
		disc.top_radius = 0.30
		disc.bottom_radius = 0.30
		disc.height = 0.08
		disc.radial_segments = 16
		core_disc.mesh = disc
		core_disc.rotation_degrees.x = 90.0
		core_disc.position = Vector3(0.54 * side, 0.0, 7.68)
		core_disc.material_override = nozzle_glow_material
		core_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(core_disc)

		# Multi-layer volumetric afterburner plume (outer sheath + hot inner core).
		var outer_mat := ShaderMaterial.new()
		outer_mat.shader = ab_shader
		outer_mat.set_shader_parameter("phase_offset", float(i) * 2.1)
		outer_mat.set_shader_parameter("intensity", 2.4)
		burner_materials.append(outer_mat)

		var outer := MeshInstance3D.new()
		var outer_cone := CylinderMesh.new()
		outer_cone.top_radius = 0.02
		outer_cone.bottom_radius = 0.34
		outer_cone.height = 4.6
		outer_cone.radial_segments = 18
		outer_cone.rings = 10
		outer_cone.cap_top = false
		outer_cone.cap_bottom = false
		outer.mesh = outer_cone
		outer.rotation_degrees.x = -90.0
		outer.position = Vector3(0.54 * side, 0.0, 7.70 + 2.30)
		outer.material_override = outer_mat
		outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flame_meshes.append(outer)
		add_child(outer)

		var inner_mat := ShaderMaterial.new()
		inner_mat.shader = ab_shader
		inner_mat.set_shader_parameter("phase_offset", float(i) * 2.1 + 1.1)
		inner_mat.set_shader_parameter("outer_color", Color(0.55, 0.78, 1.0))
		inner_mat.set_shader_parameter("inner_color", Color(0.95, 0.96, 1.0))
		inner_mat.set_shader_parameter("core_color", Color(1.0, 0.98, 0.90))
		inner_mat.set_shader_parameter("intensity", 3.1)
		burner_materials.append(inner_mat)

		var inner := MeshInstance3D.new()
		var inner_cone := CylinderMesh.new()
		inner_cone.top_radius = 0.01
		inner_cone.bottom_radius = 0.21
		inner_cone.height = 2.8
		inner_cone.radial_segments = 16
		inner_cone.rings = 8
		inner_cone.cap_top = false
		inner_cone.cap_bottom = false
		inner.mesh = inner_cone
		inner.rotation_degrees.x = -90.0
		inner.position = Vector3(0.54 * side, 0.0, 7.70 + 1.40)
		inner.material_override = inner_mat
		inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flame_meshes.append(inner)
		add_child(inner)

		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.56, 0.24)
		light.omni_range = 8.5
		light.light_energy = 0.0
		light.position = Vector3(0.54 * side, 0.0, 8.6)
		light.shadow_enabled = false
		burner_lights.append(light)
		add_child(light)


func set_afterburner(level: float) -> void:
	var lv := clampf(level, 0.0, 1.0)
	var active := lv > 0.015
	for i in flame_meshes.size():
		var flame := flame_meshes[i]
		var is_inner := (i % 2 == 1)
		flame.visible = active
		var base_len := 2.8 if is_inner else 4.6
		var len_scale := lerpf(0.28, 1.0, lv)
		var width_scale := lerpf(0.75, 1.05, lv)
		flame.scale = Vector3(width_scale, len_scale, width_scale)
		flame.position.z = 7.70 + (base_len * len_scale) * 0.5
	for mat in burner_materials:
		mat.set_shader_parameter("ab_level", lv)
	for light in burner_lights:
		light.light_energy = lv * 3.4
	if nozzle_glow_material:
		nozzle_glow_material.albedo_color = Color(1.0, 0.58, 0.26, lerpf(0.18, 0.92, lv))


func _build_trails() -> void:
	var trails := MeshInstance3D.new()
	trails.mesh = _trail_mesh
	trails.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var vapor_mat := ShaderMaterial.new()
	vapor_mat.shader = preload("res://shaders/vapor_trail.gdshader")
	trails.material_override = vapor_mat
	add_child(trails)


func update_trails(body_level: float, tip_level: float, exhaust_level: float, delta: float) -> void:
	for sample in _trail_samples:
		sample.age += delta
	while not _trail_samples.is_empty() and _trail_samples.back().age >= TRAIL_HISTORY:
		_trail_samples.pop_back()

	# Keep zero-strength samples so bursts of vapor don't connect across a gap.
	var sample := TrailSample.new()
	sample.pose = global_transform
	sample.strength = Vector3(body_level, tip_level, exhaust_level)
	_trail_samples.push_front(sample)

	_trail_mesh.clear_surfaces()
	var camera := get_viewport().get_camera_3d()
	if _trail_samples.size() < 2 or camera == null:
		return

	var to_local_space := global_transform.affine_inverse()
	var eye := to_local_space * camera.global_position
	for channel in TRAIL_STYLES.size():
		var lifetime: float = TRAIL_STYLES[channel].lifetime
		if _trail_samples[1].age < lifetime and _has_visible_trail(channel, lifetime):
			_draw_trail(channel, -1.0, eye, to_local_space)
			_draw_trail(channel, 1.0, eye, to_local_space)


func _has_visible_trail(channel: int, lifetime: float) -> bool:
	for sample in _trail_samples:
		if sample.age >= lifetime:
			break
		if sample.strength[channel] > 0.0:
			return true
	return false


func _draw_trail(channel: int, side: float, eye: Vector3, to_local_space: Transform3D) -> void:
	var style: Dictionary = TRAIL_STYLES[channel]
	var lifetime: float = style.lifetime
	var anchor: Vector3 = style.anchor
	anchor.x *= side
	var width_range: Vector2 = style.width
	var tint: Color = style.color

	_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var previous_across := Vector3.ZERO
	for sample in _trail_samples:
		if sample.age >= lifetime:
			break
		var progress := sample.age / lifetime
		var pose := to_local_space * sample.pose
		var center := pose * anchor
		var across := pose.basis.z.cross(eye - center)
		if across.length_squared() < 0.0001:
			across = pose.basis.x
		across = across.normalized()
		if across.dot(previous_across) < 0.0:
			across = -across
		previous_across = across
		var width := lerpf(width_range.x, width_range.y, progress)
		var offset := across * width
		var opacity := sample.strength[channel] * (1.0 - smoothstep(0.0, 1.0, progress)) * tint.a
		_trail_mesh.surface_set_color(Color(tint, opacity))
		_trail_mesh.surface_set_uv(Vector2(0.0, 0.0))
		_trail_mesh.surface_add_vertex(center - offset)
		_trail_mesh.surface_set_uv(Vector2(1.0, 0.0))
		_trail_mesh.surface_add_vertex(center + offset)
	_trail_mesh.surface_end()


func clear_trails() -> void:
	_trail_samples.clear()
	_trail_mesh.clear_surfaces()
