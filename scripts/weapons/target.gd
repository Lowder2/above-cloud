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
## hit_radius             Cannon rounds that pass this close to the hull line hit.
## half_length            How far the hull line reaches ahead of and behind the middle.
##                        0 for jets, which count as a point.
## is_aircraft            AI pilots attack anything else only when ordered to.
## needs_lock             Missiles only follow it after a full lock.
## short_name             For the HUD.
## take_damage(amount: float, missile_hit := false) -> bool
##                        Returns whether it did any harm.

## AI jets hurt each other half as much, so that their fights last. Everything else,
## including surface units and the player, takes full damage.
const DUEL_DAMAGE := 0.5


static func damage_to(target: Node3D, amount: float, from_ai_jet: bool) -> float:
	return amount * DUEL_DAMAGE if from_ai_jet and target.is_aircraft and target.pilot else amount


## The point of the hull line nearest to a path. Measuring to the middle alone would let
## rounds pass through the bow of a ship.
static func hull_point(target: Node3D, from: Vector3, to: Vector3) -> Vector3:
	var center: Vector3 = target.current_position()
	if target.half_length == 0.0:
		return center
	var reach: Vector3 = target.global_basis.z * target.half_length
	if from.is_equal_approx(to):
		return Geometry3D.get_closest_point_to_segment(from, center - reach, center + reach)
	return Geometry3D.get_closest_points_between_segments(center - reach, center + reach, from, to)[0]
