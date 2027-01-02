extends RefCounted
## Top view of one aircraft for the damage display, nose up, in pixels from the nose.
## Outlines are half profiles from nose to nozzle, mirrored about the centerline.
## The newer ones are traced from their models in metres and scaled to fit.

const ICONS := {
	"f35a": {
		"scale": 1.0,
		"height": 140.0,
		"outline": [
			Vector2(0, 0), Vector2(5, 13), Vector2(8, 32), Vector2(14, 38),
			Vector2(15, 51), Vector2(53, 84), Vector2(53, 96), Vector2(49, 98),
			Vector2(16, 94), Vector2(15, 105), Vector2(31, 125), Vector2(31, 140),
			Vector2(12, 132), Vector2(9, 124), Vector2(7, 127), Vector2(6, 136), Vector2(0, 136)],
		"canopy": [Vector2(0, 20), Vector2(3, 29), Vector2(3, 39), Vector2(0, 46)],
		"spine": 126.0,
		"details": [
			[Vector2(7, 31), Vector2(10, 63), Vector2(8, 103), Vector2(5, 124)],
			[Vector2(15, 51), Vector2(16, 94)],
			[Vector2(16, 86), Vector2(53, 91)],
			[Vector2(11, 94), Vector2(23, 119), Vector2(15, 114), Vector2(11, 94)]],
	},
	"mig21bis": {
		"scale": 1.0,
		"height": 144.0,
		"outline": [
			Vector2(0, 0), Vector2(2, 6), Vector2(5, 6), Vector2(7, 26), Vector2(7, 46),
			Vector2(38, 96), Vector2(38, 103), Vector2(7, 96), Vector2(6, 111),
			Vector2(20, 131), Vector2(20, 137), Vector2(5, 132), Vector2(4, 144), Vector2(0, 144)],
		"canopy": [Vector2(0, 20), Vector2(3, 29), Vector2(3, 39), Vector2(0, 46)],
		"spine": 126.0,
		"details": [
			[Vector2(7, 46), Vector2(7, 96), Vector2(4, 132)],
			[Vector2(7, 89), Vector2(36, 96)],
			[Vector2(5, 123), Vector2(20, 132)]],
	},
	"f14a": {
		"scale": 6.9,
		"height": 131.0,
		"outline": [
			Vector2(0, 0), Vector2(0.28, 0.8), Vector2(0.55, 2.0), Vector2(0.75, 4.0), Vector2(0.78, 6.0),
			Vector2(1.45, 6.4), Vector2(2.1, 7.6), Vector2(3.27, 10.7), Vector2(3.1, 11.7), Vector2(2.35, 13.2),
			Vector2(2.3, 14.8), Vector2(4.97, 17.2), Vector2(5.0, 18.0), Vector2(4.78, 18.8), Vector2(3.2, 18.9),
			Vector2(2.05, 18.4), Vector2(1.0, 18.5), Vector2(0.9, 17.7), Vector2(0.6, 18.0), Vector2(0.45, 18.9), Vector2(0, 19.0)],
		"canopy": [Vector2(0, 3.4), Vector2(0.5, 4.6), Vector2(0.5, 6.6), Vector2(0, 7.9)],
		"spine": 17.6,
		"details": [
			[Vector2(1.45, 6.4), Vector2(1.0, 9.0), Vector2(1.0, 17.7)],
			[Vector2(1.5, 14.6), Vector2(1.6, 18.0)]],
		# Drawn spread, then turned back around the hinge.
		"wing": [
			Vector2(1.9, 10.24), Vector2(3.45, 10.8), Vector2(9.45, 13.2), Vector2(9.77, 14.0), Vector2(9.7, 14.3),
			Vector2(7.2, 14.05), Vector2(2.0, 12.9)],
		"hinge": Vector2(2.17, 11.51),
	},
	"f15c": {
		"scale": 7.3,
		"height": 141.0,
		"outline": [
			Vector2(0, 0), Vector2(0.4, 1.2), Vector2(0.6, 2.4), Vector2(0.68, 5.3), Vector2(1.5, 5.5),
			Vector2(1.7, 8.0), Vector2(1.77, 8.8), Vector2(6.45, 13.5), Vector2(6.5, 14.4), Vector2(6.0, 15.25),
			Vector2(1.95, 15.05), Vector2(1.95, 15.6), Vector2(4.33, 18.3), Vector2(4.3, 18.9), Vector2(2.65, 19.3),
			Vector2(1.75, 19.2), Vector2(1.4, 17.9), Vector2(0, 17.9)],
		"canopy": [Vector2(0, 3.4), Vector2(0.45, 4.6), Vector2(0.45, 6.2), Vector2(0, 7.2)],
		"spine": 17.0,
		"details": [
			[Vector2(0.7, 5.6), Vector2(1.1, 8.0), Vector2(1.2, 17.6)],
			[Vector2(1.9, 14.1), Vector2(6.4, 14.4)],
			[Vector2(1.7, 14.8), Vector2(1.75, 18.8)]],
	},
	"mig29a": {
		"scale": 8.1,
		"height": 140.0,
		"outline": [
			Vector2(0, 0), Vector2(0.1, 1.2), Vector2(0.42, 2.4), Vector2(0.5, 3.6), Vector2(0.62, 4.4),
			Vector2(1.0, 5.6), Vector2(1.5, 7.2), Vector2(1.73, 8.8), Vector2(5.55, 12.7), Vector2(5.7, 13.3),
			Vector2(5.6, 14.0), Vector2(5.38, 14.0), Vector2(1.93, 13.1), Vector2(1.95, 14.0), Vector2(3.88, 16.2),
			Vector2(3.88, 17.3), Vector2(1.45, 15.5), Vector2(1.3, 15.9), Vector2(0.4, 15.9), Vector2(0.3, 15.2), Vector2(0, 15.2)],
		"canopy": [Vector2(0, 4.2), Vector2(0.4, 5.0), Vector2(0.4, 5.9), Vector2(0, 6.7)],
		"spine": 15.0,
		"details": [
			[Vector2(0.62, 4.5), Vector2(0.8, 8.0), Vector2(0.4, 14.4)],
			[Vector2(1.85, 12.4), Vector2(5.5, 13.4)],
			[Vector2(1.6, 12.4), Vector2(1.7, 15.2)]],
	},
	"j20": {
		"scale": 6.9,
		"height": 141.0,
		"outline": [
			Vector2(0, 0), Vector2(0.3, 0.7), Vector2(0.6, 2.1), Vector2(0.77, 3.2), Vector2(0.87, 4.7), Vector2(1.6, 5.1),
			Vector2(1.88, 6.1), Vector2(3.6, 7.9), Vector2(3.64, 9.4), Vector2(1.9, 9.0), Vector2(1.9, 9.75), Vector2(6.75, 15.7),
			Vector2(6.77, 17.0), Vector2(2.1, 18.05), Vector2(2.26, 20.1), Vector2(1.4, 19.9), Vector2(1.3, 20.5), Vector2(0.35, 20.5),
			Vector2(0.25, 19.8), Vector2(0, 19.8)],
		"canopy": [Vector2(0, 3.3), Vector2(0.5, 4.3), Vector2(0.5, 5.5), Vector2(0, 6.6)],
		"spine": 19.5,
		"details": [
			[Vector2(1.6, 5.3), Vector2(1.45, 9.0), Vector2(1.3, 19.0)],
			[Vector2(2.1, 16.9), Vector2(6.7, 15.9)],
			[Vector2(1.7, 16.1), Vector2(2.9, 18.6), Vector2(2.9, 20.1), Vector2(1.75, 19.0)]],
	},
	"a10c": {
		"scale": 7.0,
		"height": 113.0,
		"outline": [
			Vector2(0, 0), Vector2(0.35, 0.3), Vector2(0.62, 1.2), Vector2(0.7, 3.0), Vector2(0.7, 6.2), Vector2(2.7, 6.3),
			Vector2(8.3, 6.9), Vector2(8.7, 7.3), Vector2(8.7, 9.6), Vector2(8.3, 9.9), Vector2(2.2, 9.95),
			Vector2(2.25, 11.5), Vector2(2.15, 13.4), Vector2(1.0, 13.6), Vector2(0.8, 14.0), Vector2(2.9, 14.1),
			Vector2(2.95, 15.9), Vector2(0.5, 15.9), Vector2(0.3, 16.1), Vector2(0, 16.1)],
		"canopy": [Vector2(0, 1.7), Vector2(0.45, 2.3), Vector2(0.45, 4.0), Vector2(0, 4.8)],
		"spine": 15.0,
		"details": [
			[Vector2(1.0, 8.9), Vector2(8.6, 8.9)],
			[Vector2(1.0, 11.2), Vector2(2.2, 11.2)],
			[Vector2(2.75, 13.7), Vector2(2.75, 15.9)]],
	},
	"typhoon": {
		"scale": 8.8,
		"height": 140.0,
		"outline": [
			Vector2(0, 0), Vector2(0.3, 0.8), Vector2(0.5, 2.0), Vector2(0.57, 2.5), Vector2(1.9, 3.8), Vector2(1.95, 4.1),
			Vector2(0.75, 3.95), Vector2(1.02, 4.3), Vector2(1.1, 5.9), Vector2(5.25, 11.1), Vector2(5.47, 11.3),
			Vector2(5.47, 13.2), Vector2(5.25, 13.2), Vector2(5.15, 12.9), Vector2(1.25, 13.3), Vector2(1.12, 14.8), Vector2(0, 14.8)],
		"canopy": [Vector2(0, 2.5), Vector2(0.4, 3.5), Vector2(0.4, 4.7), Vector2(0, 5.6)],
		"spine": 14.4,
		"details": [
			[Vector2(0.75, 4.3), Vector2(0.9, 9.0), Vector2(0.8, 14.4)],
			[Vector2(1.2, 12.2), Vector2(5.2, 12.2)]],
	},
}

var height: float
var canopy: PackedVector2Array
var spine: float
var details: Array[PackedVector2Array] = [] # Right side only. Mirror them when drawing.

var _outline: PackedVector2Array
var _wing: PackedVector2Array
var _hinge: Vector2
var _shown := PackedVector2Array()
var _shown_sweep := INF


## Paint schemes share the icon of the aircraft whose ID they start with.
func _init(aircraft_id: String) -> void:
	var icon: Dictionary = ICONS.f35a
	for id: String in ICONS:
		if aircraft_id.begins_with(id):
			icon = ICONS[id]
	var fit := Transform2D.IDENTITY.scaled(Vector2.ONE * icon.scale)
	height = icon.height
	spine = icon.spine * icon.scale
	canopy = fit * mirror(icon.canopy)
	_outline = fit * mirror(icon.outline)
	for line: Array in icon.details:
		details.append(fit * PackedVector2Array(line))
	if icon.has("wing"):
		_wing = fit * PackedVector2Array(icon.wing)
		_hinge = fit * (icon.hinge as Vector2)


## The hull with swing wings turned back by this many radians.
func outline(sweep: float) -> PackedVector2Array:
	if _wing.is_empty():
		return _outline
	if absf(sweep - _shown_sweep) > 0.01:
		_shown_sweep = sweep
		var turned := Transform2D(sweep, _hinge) * (Transform2D(0.0, -_hinge) * _wing)
		_shown = _joined(_joined(_outline, turned), Transform2D(Vector2.LEFT, Vector2.DOWN, Vector2.ZERO) * turned)
	return _shown


static func mirror(profile: Array) -> PackedVector2Array:
	var shape := PackedVector2Array(profile)
	for i in range(profile.size() - 2, -1, -1):
		shape.append(Vector2(-profile[i].x, profile[i].y))
	return shape


## The outer edge of both shapes together. Any gap they enclose is filled.
static func _joined(a: PackedVector2Array, b: PackedVector2Array) -> PackedVector2Array:
	var largest := a
	var most := 0.0
	for shape in Geometry2D.merge_polygons(a, b):
		var area := 0.0
		for i in shape.size():
			area += shape[i - 1].cross(shape[i])
		if absf(area) > most:
			most = absf(area)
			largest = shape
	return largest
