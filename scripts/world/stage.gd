extends Resource
## Everything that makes one map different from another. Edit stages in the inspector.
## Stages are centered on the origin with the sea at height 0. Distances are in metres.

const ISLAND := preload("res://scripts/world/island.gd")
const LOOK := preload("res://scripts/world/look.gd")
## The flight area is divided into this many squares each way: rows A to I from the north, and
## columns 1 to 9 from the west. On a 90 km map each side is 10 km long.
const SECTORS := 9

@export var title := ""

@export_group("Flight area")
## The area is a square, and its edges lie this far north, south, east and west of the center.
## Jets that cross them are turned back.
## See "Stages" in docs/PROJECT_GUIDE.md for what limits the size.
@export_range(3000.0, 50000.0, 50.0) var half_width := 6800.0
## Jets that climb past it are pushed down again, and none gets more than about 650 m higher.
@export var ceiling := 12000.0
@export var spawn := Vector3(0.0, 640.0, 5820.0)
## Compass direction the player starts in. 0 is north, along -Z.
@export_range(0.0, 360.0) var spawn_heading := 0.0
## AI pilots head here when they leave the map or have nothing else to do.
@export var return_point := Vector3(0.0, 950.0, 0.0)

## How far radar reaches and a selected target is held. Pilots look no farther than AI_RADAR
## in targeting.gd.
@export var radar_range := 6800.0

@export_group("Terrain")
## Side of the square that holds all land.
@export var terrain_size := 13600.0
## Cells along each side: 32 times a power of two.
@export_range(64, 2048, 32) var resolution := 256
## Go on with a mirror image of the land beyond the square, so that it has no end.
@export var mirrored := false
## Optional scene of hand-placed objects. StaticBody3D nodes on collision layer 1 are solid
## and must stay where they are.
@export var objects: PackedScene

@export_subgroup("Heightmap")
## Used instead of the islands when set. Red is the height, north is up. Import it as "Image".
## Prefer EXR, since 8-bit files only hold 256 heights. Keep the edges below
## the sea unless the land is mirrored there.
@export var heightmap: Image
## Heights in metres at black and white. Use 0 and 1 for an image that holds metres.
@export var heightmap_low := -65.0
@export var heightmap_high := 400.0
@export_subgroup("Islands")
@export var islands: Array[ISLAND] = []
@export var macro_seed := 1337
@export var ridge_seed := 906
@export var detail_seed := 77
@export var coast_seed := 404

@export_subgroup("Trees")
## Places for a tree in each square kilometre of forest.
@export var trees := 550.0
@export var tree_seed := 20261221
## No tree stands higher than this.
@export var tree_line := 720.0
## The forest thins out between these two slopes.
@export var forest_slope := Vector2(0.30, 0.46)
@export var broadleaf := false

@export_subgroup("Ground")
@export var snow_line := 520.0
@export var snow_blend := 120.0
## Snow thins out between these two slopes.
@export var snow_slope := Vector2(0.40, 0.75)
## Turn off for shores of grass and stone.
@export var beaches := true
## Farmland on all low and even ground. All three come from stages/source/bake.py.
@export var fields: Texture2D
@export var field_colors: Texture2D
@export var field_spots: Image

@export_group("Water")
## Steepness of the waves. Below 0.5 there is no surf, for rivers and lakes.
@export_range(0.0, 1.6, 0.05) var sea_state := 1.0
@export var water_color := Color(0.020, 0.105, 0.195)
## What shows through shallow water.
@export var bed_color := Color(0.66, 0.60, 0.46)

@export_group("Date and time")
## Hours since midnight by the sun, such as 18.5. Below 0 the sun stays at sun_angles instead.
@export_range(-1.0, 24.0, 0.05) var hour := -1.0
## Year, month and day.
@export var date := Vector3i(2026, 6, 21)
## Where on Earth the stage lies, in degrees. North and east are positive.
@export_range(-90.0, 90.0) var latitude := 32.0
@export_range(-180.0, 180.0) var longitude := 135.0

@export_group("Light and air")
## Color grading and auto exposure.
@export var look: LOOK = preload("res://looks/high_noon.tres")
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
## At a High view distance. The other levels scale it.
@export_range(0.0, 0.002, 0.00001) var fog_density := 0.00019
@export var probe_position := Vector3(0.0, 1150.0, 400.0)
@export var probe_size := Vector3(3400.0, 2800.0, 3400.0)


## The middle of the flight area. Only the battle behind the main menu moves it, to fight over a
## small part of a wide map. The sectors stay where they are.
var center := Vector2.ZERO
## So large that fights start from afar, with radar and pilots to match.
var wide: bool:
	get: return half_width > 15000.0
## How far away hostiles are marked in the view.
var marker_range: float:
	get: return 15000.0 if wide else 6500.0


## Metres to the nearest edge of the flight area, seen from above. Negative outside.
func edge_distance(at: Vector2) -> float:
	return half_width - maxf(absf(at.x - center.x), absf(at.y - center.y))


## The nearest point that keeps a distance from the edges.
func within(at: Vector2, margin: float) -> Vector2:
	var limit := Vector2.ONE * (half_width - margin)
	return at.clamp(center - limit, center + limit)


func sector_size() -> float:
	return half_width * 2.0 / SECTORS


## Column and row of the square that holds a place, counted from 0 in the northwest.
func sector_cell(at: Vector3) -> Vector2i:
	return Vector2i(((Vector2(at.x, at.z) + Vector2.ONE * half_width) / sector_size()).floor())


## The name of that square, such as "B3", or nothing outside the grid.
func sector(at: Vector3) -> String:
	var cell := sector_cell(at)
	if not Rect2i(0, 0, SECTORS, SECTORS).has_point(cell):
		return ""
	return "%s%d" % [char(65 + cell.y), cell.x + 1]


func spawn_pose() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, -deg_to_rad(spawn_heading)), spawn)
