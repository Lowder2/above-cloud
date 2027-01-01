extends Resource
## Everything that makes one map different from another. Edit stages in the inspector.
## Stages are centered on the origin with the sea at height 0. Distances are in metres.

const ISLAND := preload("res://scripts/world/island.gd")

@export var title := ""

@export_group("Flight area")
## Beyond this distance from the center, jets are turned back.
## See "Stages" in docs/PROJECT_GUIDE.md for what limits the size.
@export_range(3000.0, 12000.0, 50.0) var radius := 6800.0
@export var ceiling := 4300.0
@export var spawn := Vector3(0.0, 640.0, 5820.0)
## Compass direction the player starts in. 0 is north, along -Z.
@export_range(0.0, 360.0) var spawn_heading := 0.0
## AI pilots head here when they leave the map or have nothing else to do.
@export var return_point := Vector3(0.0, 950.0, 0.0)

@export_group("Terrain")
## Side of the square that holds all land. Open sea lies beyond it.
@export var terrain_size := 13600.0
## Cells along each side. Doubling it takes four times as long to load.
@export_range(64, 512, 8) var resolution := 256
## Optional scene of hand-placed objects. StaticBody3D nodes on collision layer 1 are solid
## and must stay where they are.
@export var objects: PackedScene

@export_subgroup("Heightmap")
## Used instead of the islands when set. Red is the height, north is up. Import it as "Image".
## Prefer EXR, since 8-bit files only hold 256 heights. Keep the edges below the sea.
@export var heightmap: Image
@export var heightmap_low := -65.0
@export var heightmap_high := 400.0

@export_subgroup("Islands")
@export var islands: Array[ISLAND] = []
@export var macro_seed := 1337
@export var ridge_seed := 906
@export var detail_seed := 77
@export var coast_seed := 404

@export_subgroup("Trees")
@export var tree_count := 16000
@export var tree_seed := 20261221
## Trees grow up to this far from the center along X and Z.
@export var tree_area := 6400.0

@export_group("Date and time")
## Hours since midnight by the sun, such as 18.5. Below 0 the sun stays at sun_angles instead.
@export_range(-1.0, 24.0, 0.05) var hour := -1.0
## Year, month and day.
@export var date := Vector3i(2026, 6, 21)
## Where on Earth the stage lies, in degrees. North and east are positive.
@export_range(-90.0, 90.0) var latitude := 32.0
@export_range(-180.0, 180.0) var longitude := 135.0

@export_group("Light and air")
## Colors in this group are those of full daylight. See scripts/world/daylight.gd for the rest.
## Only used while the stage has no hour.
@export var sun_angles := Vector3(-43.0, 38.0, 0.0)
@export var sun_color := Color(1.0, 0.9, 0.76)
@export var sun_energy := 1.55
@export var sun_disc_color := Color(1.0, 0.88, 0.72)
## Sunlit cloud.
@export var cloud_color := Color(1.0, 0.93, 0.83)
@export var zenith_color := Color(0.16, 0.34, 0.66)
@export var horizon_color := Color(0.68, 0.78, 0.88)
@export var ambient_energy := 0.5
## Also colors the haze over the sea, along the horizon and on other jets.
@export var fog_color := Color(0.60, 0.70, 0.82)
## At High quality. The other presets scale it.
@export_range(0.0, 0.002, 0.00001) var fog_density := 0.00019
@export var probe_position := Vector3(0.0, 1150.0, 400.0)
@export var probe_size := Vector3(3400.0, 2800.0, 3400.0)


func spawn_pose() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, -deg_to_rad(spawn_heading)), spawn)
