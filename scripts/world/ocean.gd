extends MeshInstance3D
## Continuous ocean sheet with gentle swells that snaps to its own vertex grid
## as it follows the player or a cutscene camera so waves stay seamless with zero tile borders.

const STAGE := preload("res://scripts/world/stage.gd")
const SIZE := 18000.0
const SUBDIVISIONS := 160
const GRID_STEP := SIZE / SUBDIVISIONS
const HAZE := 0.145 / 0.19 # The sea adds its own haze, at this share of the stage's fog.

@export var jet: Node3D # What to follow.
var stage: STAGE


func _ready() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(SIZE, SIZE)
	# Godot PlaneMesh creates (subdivide + 1) quads per axis.
	plane.subdivide_width = SUBDIVISIONS - 1
	plane.subdivide_depth = SUBDIVISIONS - 1
	mesh = plane
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/ocean.gdshader")
	material.set_shader_parameter("haze_color", stage.fog_color)
	material.set_shader_parameter("haze_density", stage.fog_density * HAZE)
	material_override = material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 4.0
	position.y = 0.0


func _physics_process(_delta: float) -> void:
	recenter()


func recenter() -> void:
	if is_instance_valid(jet):
		# Snap to the exact vertex grid step so world-space wave vertices never slide/jitter.
		global_position.x = roundf(jet.global_position.x / GRID_STEP) * GRID_STEP
		global_position.z = roundf(jet.global_position.z / GRID_STEP) * GRID_STEP
