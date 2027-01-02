extends Node
## Run with --headless --fixed-fps 60 res://tests/daylight.tscn.
## Covers where the sun, moon and stars stand, against known events, and how the world follows them.

const EPHEMERIS := preload("res://scripts/world/ephemeris.gd")
const GROUND := preload("res://scripts/world/battleground.gd")
const FLIGHT := preload("res://scenes/flight/free_flight.tscn")

var world: Node3D
var daylight: Node3D
var failures := 0


func _ready() -> void:
	_run.call_deferred()


func _check(label: String, success: bool) -> void:
	if not success:
		failures += 1
	print("PASS " if success else "FAIL ", label)


func _run() -> void:
	_events()
	Settings.battlegrounds.free_flight = {} # Not the hour the player chose.
	world = FLIGHT.instantiate()
	add_child(world)
	world.jet.set_physics_process(false)
	daylight = world.daylight
	await get_tree().physics_frame
	_fixed_sun()
	_hours()
	await _running_clock()
	print("DAYLIGHT RESULT fail=", failures)
	get_tree().quit(1 if failures else 0)


func _height(direction: Vector3) -> float:
	return rad_to_deg(asin(clampf(direction.y, -1.0, 1.0)))


func _events() -> void:
	_check("Days are counted from noon on January 1, 2000", is_zero_approx(EPHEMERIS.day_number(2000, 1, 1, 12.0)) and is_equal_approx(EPHEMERIS.day_number(2024, 3, 1, 12.0) - EPHEMERIS.day_number(2024, 2, 28, 12.0), 2.0))

	# Totality passed over Texas and up to Maine. Dallas was under it at 18:42 UTC.
	var eclipse := EPHEMERIS.day_number(2024, 4, 8, 18.0 + 42.0 / 60.0)
	var sun := EPHEMERIS.sun_direction(eclipse, 32.78, -96.8)
	var moon := EPHEMERIS.moon_direction(eclipse, 32.78, -96.8)
	var apart := rad_to_deg(sun.angle_to(moon))
	_check("The moon covers the sun over Dallas on April 8, 2024: %.2f deg apart" % apart, apart < 0.5)
	_check("It did so 65 deg up in the south: %.1f" % _height(sun), absf(_height(sun) - 64.8) < 1.0 and sun.z > 0.0)
	_check("An eclipse needs a new moon", EPHEMERIS.moon_phase(eclipse) < 0.01)
	_check("The moon is full on December 24, 2026", EPHEMERIS.moon_phase(EPHEMERIS.day_number(2026, 12, 24, 1.5)) > 0.995)

	# On the equinox the sun crosses the equator, so its noon height is 90 minus the latitude.
	var best := -90.0
	for minute in range(0, 1440, 2):
		best = maxf(best, _height(EPHEMERIS.sun_direction(EPHEMERIS.day_number(2026, 3, 20, minute / 60.0), 40.0, 0.0)))
	_check("Noon on the equinox at 40 deg north: %.2f deg up" % best, absf(best - 50.0) < 0.35)
	var morning := EPHEMERIS.sun_direction(EPHEMERIS.day_number(2026, 3, 20, 6.5), 40.0, 0.0)
	var evening := EPHEMERIS.sun_direction(EPHEMERIS.day_number(2026, 3, 20, 17.5), 40.0, 0.0)
	_check("The sun rises in the east and sets in the west", morning.x > 0.9 and evening.x < -0.9)

	# Polaris is within a degree of the pole, which stands as high as the latitude, due north.
	var pole := EPHEMERIS.star_basis(eclipse, 32.0, 135.0).inverse() * Vector3(0, 0, 1)
	_check("The stars turn around a pole in the north", absf(_height(pole) - 32.0) < 0.01 and pole.z < 0.0 and absf(pole.x) < 0.001)


func _fixed_sun() -> void:
	var stage: Resource = world.stage
	var angles := Basis.from_euler(stage.sun_angles * (PI / 180.0))
	_check("Without an hour the stage keeps its own sun", not daylight.follows_clock and world.sun.global_basis.z.angle_to(angles.z) < 0.001)
	_check("and its own colors", world.sky_material.get_shader_parameter("zenith_color").is_equal_approx(stage.zenith_color) and world.environment.fog_light_color.is_equal_approx(stage.fog_color) \
		and is_equal_approx(world.sun.light_energy, stage.sun_energy) and is_equal_approx(world.environment.ambient_light_energy, stage.ambient_energy) and daylight.direct.is_equal_approx(Color.WHITE))


func _hours() -> void:
	world.set_time(12.0)
	_check("At noon the sun is high and the colors are the stage's", daylight.sun_height() > 75.0 and is_equal_approx(world.sun.light_energy, world.stage.sun_energy) and absf(daylight.hour() - 12.0) < 0.001)
	var noon: float = world.environment.fog_light_color.get_luminance()
	world.set_time(0.0)
	_check("At midnight it is dark", daylight.is_night() and world.environment.fog_light_color.get_luminance() < noon * 0.4 and world.sky_material.get_shader_parameter("star_light") > 0.99)

	# No jumps and nothing broken through a full day and a full month of moons.
	var worst := 0.0
	var below := 0
	var last_energy: float = world.sun.light_energy
	var last_fog: Color = world.environment.fog_light_color
	for minute in range(0, 1441):
		world.set_time(minute / 60.0 if minute < 1440 else 23.999)
		if world.sun.visible and world.sun.global_basis.z.y < 0.04:
			below += 1
		if minute > 0 and minute < 1440:
			var fog: Color = world.environment.fog_light_color
			worst = maxf(worst, maxf(absf(world.sun.light_energy - last_energy) / world.stage.sun_energy, absf(fog.get_luminance() - last_fog.get_luminance())))
			last_energy = world.sun.light_energy
			last_fog = fog
	_check("Light changes smoothly all day, %.3f at most in a minute" % worst, worst < 0.05)
	_check("Nothing is ever lit from below the horizon", below == 0)

	daylight.set_date(2026, 12, 24, 0.0)
	_check("A full moon at midnight casts the light", daylight.moon_phase > 0.99 and world.sun.visible and world.sun.global_basis.z.angle_to(daylight.moon_direction) < 0.01)
	daylight.set_date(2026, 12, 9, 0.0)
	_check("Without a moon nothing casts shadows", not world.sun.visible)
	daylight.set_date(2026, 12, 21, 12.0)
	_check("Winter noon is lower than summer noon", daylight.sun_height() < 36.0)


func _running_clock() -> void:
	await get_tree().physics_frame
	_check("The clock of Free Flight stands still", daylight.clock_speed == 0.0)
	daylight.set_date(2026, 6, 21, 12.0)
	await _dusk()
	daylight.set_date(2026, 6, 21, 23.5)
	daylight.clock_speed = 3600.0
	for i in 60:
		await get_tree().physics_frame
	daylight.clock_speed = 0.0
	_check("The clock runs past midnight: %.2f" % daylight.hour(), absf(daylight.hour() - 0.5) < 0.1)
	world.set_time(8.0)
	_check("Setting the hour stays on the new day", absf(daylight.moment - (EPHEMERIS.day_number(2026, 6, 22, 8.0) - world.stage.longitude / 360.0)) < 0.0001)


## The pace of the endless modes, through the evening.
func _dusk() -> void:
	daylight.set_time(18.0)
	daylight.clock_speed = 1440.0 / GROUND.DAY_MINUTES
	world.clouds._settled = 100
	var redrawn := 0
	var place: Vector3 = world.probe.position
	for i in 60 * 60:
		await get_tree().physics_frame
		if world.probe.position != place:
			redrawn += 1
			place = world.probe.position
	_check("A minute of play takes the clock 48 minutes on: %.3f" % daylight.hour(), absf(daylight.hour() - 18.8) < 0.01)
	_check("Reflections follow the hour, %d times a minute" % redrawn, redrawn >= 4 and redrawn <= 8)
	_check("Clouds keep their history meanwhile", world.clouds._settled >= 100)
