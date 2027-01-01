extends RefCounted
## Where the sun, the moon and the stars stand for a date, a time and a place on Earth.
## Directions are unit vectors in game space: X is east, Y is up and -Z is north.
##
## Short series from Meeus, "Astronomical Algorithms". The sun is good to about 0.01 degrees
## and the moon to about 0.3, less than its own width.
##
## Moments are days since noon UTC on January 1, 2000, which day_number() works out.


## hour may be a fraction, and may run past midnight in either direction.
static func day_number(year: int, month: int, day: int, utc_hour: float) -> float:
	var y := year - 1 if month < 3 else year
	var m := month + 12 if month < 3 else month
	var century := floori(y / 100.0)
	var julian := floorf(365.25 * (y + 4716)) + floorf(30.6001 * (m + 1)) + day + 2 - century + floori(century / 4.0) - 1524.5
	return julian - 2451545.0 + utc_hour / 24.0


static func sun_direction(days: float, latitude: float, longitude: float) -> Vector3:
	return _to_sky(_sun(days), days, latitude, longitude)


static func moon_direction(days: float, latitude: float, longitude: float) -> Vector3:
	var place := _to_sky(_moon(days), days, latitude, longitude)
	# The moon is near enough that standing on the surface lowers it by up to a degree.
	return (place - Vector3.UP * 0.0166).normalized()


## The lit share of the moon's face, from 0 when new to 1 when full.
static func moon_phase(days: float) -> float:
	return (1.0 - _sun(days).dot(_moon(days))) * 0.5


## Turns a direction in game space into the frame of the stars.
static func star_basis(days: float, latitude: float, longitude: float) -> Basis:
	return _sky_frame(days, latitude, longitude).transposed()


# Directions below are equatorial: X to the spring equinox, Z to the north celestial pole.

static func _sun(days: float) -> Vector3:
	var anomaly := deg_to_rad(fposmod(357.52911 + 0.98560028 * days, 360.0))
	var longitude := 280.46646 + 0.98564736 * days + 1.914602 * sin(anomaly) + 0.019993 * sin(2.0 * anomaly) + 0.000289 * sin(3.0 * anomaly)
	return _from_ecliptic(deg_to_rad(fposmod(longitude, 360.0)), 0.0, days)


static func _moon(days: float) -> Vector3:
	var mean := fposmod(218.3164477 + 13.17639648 * days, 360.0)
	var apart := deg_to_rad(fposmod(297.8501921 + 12.19074912 * days, 360.0)) # Angle from the sun.
	var sun := deg_to_rad(fposmod(357.5291092 + 0.98560028 * days, 360.0))
	var moon := deg_to_rad(fposmod(134.9633964 + 13.06499295 * days, 360.0))
	var node := deg_to_rad(fposmod(93.2720950 + 13.22935024 * days, 360.0))
	var longitude := mean + 6.288774 * sin(moon) + 1.274027 * sin(2.0 * apart - moon) + 0.658314 * sin(2.0 * apart) \
		+ 0.213618 * sin(2.0 * moon) - 0.185116 * sin(sun) - 0.114332 * sin(2.0 * node) \
		+ 0.058793 * sin(2.0 * apart - 2.0 * moon) + 0.057066 * sin(2.0 * apart - sun - moon) + 0.053322 * sin(2.0 * apart + moon)
	var latitude := 5.128122 * sin(node) + 0.280602 * sin(moon + node) + 0.277693 * sin(moon - node) \
		+ 0.173237 * sin(2.0 * apart - node) + 0.055413 * sin(2.0 * apart - moon + node)
	return _from_ecliptic(deg_to_rad(longitude), deg_to_rad(latitude), days)


static func _from_ecliptic(longitude: float, latitude: float, days: float) -> Vector3:
	var tilt := deg_to_rad(23.439291 - 0.00000036 * days)
	var flat := Vector3(cos(latitude) * cos(longitude), cos(latitude) * sin(longitude), sin(latitude))
	return Vector3(flat.x, flat.y * cos(tilt) - flat.z * sin(tilt), flat.y * sin(tilt) + flat.z * cos(tilt))


## Columns are where the three equatorial axes point in the game.
static func _sky_frame(days: float, latitude: float, longitude: float) -> Basis:
	var turn := deg_to_rad(fposmod(280.46061837 + 360.98564736629 * days + longitude, 360.0))
	var tilt := deg_to_rad(latitude)
	var south := Vector3(0.0, cos(tilt), sin(tilt)) # Where the celestial equator crosses the south.
	var pole := Vector3(0.0, sin(tilt), -cos(tilt))
	var west := Vector3.LEFT
	return Basis(south * cos(turn) + west * sin(turn), south * sin(turn) - west * cos(turn), pole)


static func _to_sky(direction: Vector3, days: float, latitude: float, longitude: float) -> Vector3:
	return _sky_frame(days, latitude, longitude) * direction
