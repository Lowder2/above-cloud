extends RefCounted
## The layout of an airfield with one to four parallel runways, and the ways that jets take on it.
##
## Everything is in the space of the airfield: jets land and take off toward -Z, X is to the right
## and Y is 0 on the ground. Seen from above, from left to right: hangars, apron, taxiway, runways.
## All traffic on the taxiway moves toward +Z, so nobody ever meets head-on, and nobody crosses a
## runway. airfield.gdshaderinc paints the ground with the same measures.

const MOST_RUNWAYS := 4
const RUNWAY_HALF := 30.0
const RUNWAY_GAP := 190.0
const RUNWAY_END := 1000.0
const TAXIWAY_BESIDE := 170.0
const TAXIWAY_END := 1045.0
const HALF_LENGTH := 1110.0
const FIRST_RUNWAY := 410.0 # From the left edge.
const RIGHT_MARGIN := 70.0

const HANGARS := 6
const HANGAR_GAP := 82.0
const HANGAR_SIZE := Vector3(56.0, 17.0, 56.0) # Long enough for a bomber.
const HANGAR_BESIDE := 372.0 # From the first runway to the middle of a hangar.
const TOWER := Vector3(-320.0, 0.0, -310.0) # From the first runway, like the next one.
const STAND := Vector3(-262.0, 0.0, 330.0) # Where the jet of the player is serviced.

const TOUCHDOWN := 700.0 # Along Z, where landing jets meet the runway.
const LINE_UP := 950.0 # And where departing ones begin to roll.
const GATE := 3500.0 # Metres before the runway where the straight approach begins.
const GLIDE := 0.07 # Metres to sink for each metre ahead, 4 degrees.
const FIX := 7500.0 # Where jets wait for their turn, and how high.
const FIX_HEIGHT := 620.0
const CLIMB := 0.15
const CLIMB_END := 2600.0 # Metres beyond the runway where the pilot takes over.
const CORNER := 26.0


static func half_size(runways: int) -> Vector2:
	return Vector2((FIRST_RUNWAY + (runways - 1) * RUNWAY_GAP + RIGHT_MARGIN) * 0.5, HALF_LENGTH)


static func first_runway(runways: int) -> float:
	return FIRST_RUNWAY - half_size(runways).x


static func runway_x(runways: int, index: int) -> float:
	return first_runway(runways) + index * RUNWAY_GAP


static func hangar(runways: int, index: int) -> Vector3:
	return Vector3(first_runway(runways) - HANGAR_BESIDE, 0.0, (index - (HANGARS - 1) * 0.5) * HANGAR_GAP)


## From a hangar to the place where jets wait for a runway.
static func way_out(runways: int, from: int) -> Curve3D:
	var taxiway := first_runway(runways) - TAXIWAY_BESIDE
	var start := hangar(runways, from)
	return _rounded([start, Vector3(taxiway, 0.0, start.z), Vector3(taxiway, 0.0, TAXIWAY_END - 50.0)])


## From there to the place where the jet begins to roll.
static func line_up(runways: int, runway: int) -> Curve3D:
	var taxiway := first_runway(runways) - TAXIWAY_BESIDE
	var x := runway_x(runways, runway)
	return _rounded([Vector3(taxiway, 0.0, TAXIWAY_END - 50.0), Vector3(taxiway, 0.0, TAXIWAY_END), Vector3(x, 0.0, TAXIWAY_END), Vector3(x, 0.0, LINE_UP)])


## Along the runway and up into the air. "roll" is how long the jet stays on the ground.
static func departure(runways: int, runway: int, roll: float) -> Curve3D:
	var x := runway_x(runways, runway)
	var lift := LINE_UP - roll
	var end := -RUNWAY_END - CLIMB_END
	var curve := Curve3D.new()
	curve.bake_interval = 10.0
	curve.add_point(Vector3(x, 0.0, LINE_UP))
	curve.add_point(Vector3(x, 0.0, lift), Vector3.ZERO, Vector3(0.0, 0.0, -350.0))
	var climb := Vector3(0.0, CLIMB, -1.0)
	curve.add_point(Vector3(x, (lift - end - 350.0) * CLIMB, end), -climb * 700.0)
	return curve


## From anywhere in the air to the touchdown. "course" is the direction of flight.
static func approach(runways: int, runway: int, from: Vector3, course: Vector3) -> Curve3D:
	var x := runway_x(runways, runway)
	var gate := Vector3(x, (GATE + RUNWAY_END - TOUCHDOWN) * GLIDE, RUNWAY_END + GATE)
	var handle := clampf(from.distance_to(gate) * 0.42, 300.0, 1800.0)
	var sink := Vector3(0.0, -GLIDE, -1.0)
	var curve := Curve3D.new()
	curve.bake_interval = 15.0
	curve.add_point(from, Vector3.ZERO, course.normalized() * handle)
	curve.add_point(gate, -sink * handle, sink * 500.0)
	curve.add_point(Vector3(x, 260.0 * GLIDE, TOUCHDOWN + 260.0), -sink * 500.0, sink * 120.0)
	curve.add_point(Vector3(x, 0.0, TOUCHDOWN), Vector3(0.0, 0.0, 130.0))
	return curve


## From the touchdown to a hangar.
static func way_in(runways: int, runway: int, to: int) -> Curve3D:
	var x := runway_x(runways, runway)
	var taxiway := first_runway(runways) - TAXIWAY_BESIDE
	var end := hangar(runways, to)
	return _rounded([Vector3(x, 0.0, TOUCHDOWN), Vector3(x, 0.0, -TAXIWAY_END), Vector3(taxiway, 0.0, -TAXIWAY_END),
		Vector3(taxiway, 0.0, end.z), end])


## The points that jets circle through until it is their turn. The last leg leads to the runway.
static func holding(runways: int, runway: int) -> Array[Vector3]:
	var x := runway_x(runways, runway)
	var beside := 3400.0
	return [Vector3(x - beside, FIX_HEIGHT, FIX), Vector3(x - beside, FIX_HEIGHT, FIX + 3600.0),
		Vector3(x, FIX_HEIGHT, FIX + 3600.0), Vector3(x, FIX_HEIGHT, FIX)]


## Straight lines with round corners.
static func _rounded(points: Array) -> Curve3D:
	var curve := Curve3D.new()
	curve.bake_interval = 4.0
	curve.add_point(points[0])
	for i in range(1, points.size() - 1):
		var before: Vector3 = points[i].direction_to(points[i - 1])
		var after: Vector3 = points[i].direction_to(points[i + 1])
		var cut: float = minf(CORNER, minf(points[i].distance_to(points[i - 1]), points[i].distance_to(points[i + 1])) * 0.48)
		curve.add_point(points[i] + before * cut, Vector3.ZERO, -before * cut * 0.55)
		curve.add_point(points[i] + after * cut, -after * cut * 0.55)
	curve.add_point(points[-1])
	return curve
