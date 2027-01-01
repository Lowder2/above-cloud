extends RefCounted
## What sensors, weapons, pilots and the HUD expect from anything that can be shot at.
## Jets (jet_controller.gd) and surface units (surface_unit.gd) both have:
##
## alive, dead            Opposites of each other.
## invulnerable           Seconds left in which nothing can hurt it.
## health, max_health     Hull points. Damage comes in fractions.
## velocity               In metres per second.
## current_position()     The middle of the hull now, even between the steps of a distant jet.
## aim_point()            Where missiles head: the exhaust of a jet, or the middle of the hull.
## is_aircraft            AI pilots attack anything else only when ordered to.
## needs_lock             Missiles only follow it after a full lock.
## short_name             For the HUD.
## take_damage(amount: float, missile_hit := false) -> bool
##                        Returns whether it did any harm.
##
## What cannon rounds can hit is different. A jet has:
##
## hull                   Boxes around its body, wings and tail, in its own space.
## hitbox                 The scale of its hull, already applied to the boxes.
## reach                  No part of it is farther from its middle, in metres.
## show_hit(at, course)   Marks the airframe where a round struck.
##
## Everything else has a line with a radius:
##
## hit_radius             Cannon rounds that pass this close to the hull line hit.
## half_length            How far the hull line reaches ahead of and behind the middle.

## AI jets hurt each other half as much, so that their fights last. Everything else,
## including surface units and the player, takes full damage.
const DUEL_DAMAGE := 0.5
## A cannon round this close to the hull of a jet still hits, in metres. It is scaled like the
## hull, so the player's jet is the harder target.
const GRAZE := 1.5
const JET_REACH := 16.0 # No part of a fighter is farther from its middle, with room to spare.
const LARGEST_REACH := 26.0 # The same for the largest aircraft, a B-29.

const SPARK := preload("res://scripts/fx/spark.gd")


static func damage_to(target: Node3D, amount: float, from_ai_jet: bool) -> float:
	return amount * DUEL_DAMAGE if from_ai_jet and target.is_aircraft and target.pilot else amount


## Where a cannon round on this path strikes, or null if it misses.
static func strike_point(target: Node3D, from: Vector3, to: Vector3) -> Variant:
	if not target.is_aircraft:
		var middle := hull_point(target, from, to)
		var closest := Geometry3D.get_closest_point_to_segment(middle, from, to)
		return closest if closest.distance_to(middle) <= target.hit_radius else null
	var center: Vector3 = target.current_position()
	if Geometry3D.get_closest_point_to_segment(center, from, to).distance_squared_to(center) > target.reach * target.reach:
		return null
	var pose := Transform3D(target.global_basis, center)
	var start := from * pose # Into the jet's space.
	var end := to * pose
	var nearest: Variant = null
	for box: AABB in target.hull:
		var at: Variant = box.grow(GRAZE * target.hitbox).intersects_segment(start, end)
		if at != null and (nearest == null or start.distance_squared_to(at) < start.distance_squared_to(nearest)):
			nearest = at
	return null if nearest == null else pose * (nearest as Vector3)


## From a point to the nearest part of a jet, for blasts.
static func distance_to_jet(jet: Node3D, point: Vector3) -> float:
	var at := point * Transform3D(jet.global_basis, jet.current_position())
	var nearest := INF
	for box: AABB in jet.hull:
		nearest = minf(nearest, at.distance_to(at.clamp(box.position, box.end)))
	return nearest


## A cannon round lands, at a point in the target's own space, and shows it.
static func land_round(target: Node3D, damage: float, spot: Vector3, course: Vector3) -> void:
	if not target.alive or target.invulnerable > 0.0:
		return
	if target.is_aircraft and target.detailed:
		target.show_hit(spot, course) # First, since the last hit turns the airframe into a wreck.
	else:
		var spark := SPARK.new()
		target.get_tree().current_scene.add_child(spark)
		spark.global_position = Transform3D(target.global_basis, target.current_position()) * spot
	target.take_damage(damage)


## The point of the hull line nearest to a path. Measuring to the middle alone would let
## rounds pass through the bow of a ship.
static func hull_point(target: Node3D, from: Vector3, to: Vector3) -> Vector3:
	var center: Vector3 = target.current_position()
	if target.is_aircraft or target.half_length == 0.0:
		return center
	var reach: Vector3 = target.global_basis.z * target.half_length
	if from.is_equal_approx(to):
		return Geometry3D.get_closest_point_to_segment(from, center - reach, center + reach)
	return Geometry3D.get_closest_points_between_segments(center - reach, center + reach, from, to)[0]
