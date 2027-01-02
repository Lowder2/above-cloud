extends Node3D
## The sun, the moon, the sky and everything they light.
##
## A stage either fixes its sun with sun_angles, which keeps the colors chosen for it, or names
## an hour. From then on the date, the hour and the place decide where the sun, moon and stars
## stand, and the height of the sun decides the colors. By day they are the stage's own.
##
## set_time() moves the clock and clock_speed lets it run. One shadow casting light serves as
## the sun and, after dark, as the moon. It fades out before it changes sides.

const STAGE := preload("res://scripts/world/stage.gd")
const EPHEMERIS := preload("res://scripts/world/ephemeris.gd")

const JET_FOG_TINT := 1.22 # Other jets fade into slightly brighter haze than the scenery.
const HAZE_TOP := 1500.0 # Above this the haze grows thinner.
const HAZE_FADE := 3000.0 # Metres in which it falls to about a third.
const FULL_DAY := 24.0 # Degrees above the horizon from which the stage's own colors apply.
const LOWEST := 0.045 # The light never comes in flatter than this, or shadows would run forever.
const STEP := 0.0009 # Radians the sun or moon may move before the sky is drawn again.
const PROBE_STEP := 0.035 # The same for the reflection probes, which take longer to draw.
## Colors below FULL_DAY, by the height of the sun in degrees. "glow" is the light around the
## place where it rises or sets, "sky" how much light the sky gives compared to day.
const HOURS := [
	{"sun": -18.0, "zenith": Color(0.032, 0.051, 0.108), "horizon": Color(0.115, 0.155, 0.236), "haze": Color(0.104, 0.142, 0.216),
		"glow": Color(0.0, 0.0, 0.0), "light": Color(1.0, 0.40, 0.18), "sky": 0.110},
	{"sun": -10.0, "zenith": Color(0.058, 0.090, 0.195), "horizon": Color(0.185, 0.222, 0.330), "haze": Color(0.158, 0.193, 0.288),
		"glow": Color(0.34, 0.16, 0.10), "light": Color(1.0, 0.40, 0.18), "sky": 0.160},
	{"sun": -4.0, "zenith": Color(0.095, 0.160, 0.345), "horizon": Color(0.420, 0.390, 0.480), "haze": Color(0.345, 0.340, 0.440),
		"glow": Color(0.86, 0.42, 0.20), "light": Color(1.0, 0.42, 0.20), "sky": 0.260},
	{"sun": 1.0, "zenith": Color(0.150, 0.250, 0.480), "horizon": Color(0.660, 0.560, 0.540), "haze": Color(0.560, 0.500, 0.530),
		"glow": Color(1.0, 0.58, 0.28), "light": Color(1.0, 0.50, 0.24), "sky": 0.480},
	{"sun": 8.0, "zenith": Color(0.165, 0.310, 0.590), "horizon": Color(0.700, 0.690, 0.700), "haze": Color(0.610, 0.630, 0.690),
		"glow": Color(0.62, 0.42, 0.24), "light": Color(1.0, 0.72, 0.46), "sky": 0.760},
]
const MOONLIGHT := Color(0.66, 0.77, 1.0)
const MOON_ENERGY := 0.85 # Of the light when full. Far brighter than real, so the ground can be read.
const MOON_SKY := 0.080 # What a full moon adds to the light of the night sky.
const GLOOM_SUN := 0.55 # Share of the sun and the moon that the worst weather takes away.
const GLOOM_SKY := 0.42 # The same for the light of the sky.
## Eyes get used to the dark. Most of that has to be real light in the scene, because the
## Mobile renderer keeps 10 bits per color and raising the exposure would show the steps.
const NIGHT_EXPOSURE := 1.25
const NIGHT_AMBIENT := 16.0
const NIGHT_SATURATION := 0.62 # Eyes hardly see color in the dark.

## Seconds of world time per second of play. 0 stops the clock, 60 passes an hour each minute.
var clock_speed := 0.0
## Days since noon UTC on January 1, 2000. Use set_time() or set_date().
var moment := 0.0
## How much an overcast sky dulls all colors and the sun, from 0 to 1. Call refresh() afterwards.
var gloom := 0.0
## False while the sun stands where the stage's sun_angles put it.
var follows_clock := false
var sun := DirectionalLight3D.new()
var environment: Environment
var sky_material: ShaderMaterial
## What else is lit by hand.
var ocean: Node3D
var clouds: Node3D
var grading: Node
var probes: Array[ReflectionProbe] = []

## True directions, also below the horizon.
var sun_direction := Vector3.UP
var moon_direction := Vector3.DOWN
var moon_phase := 0.0
## Direct light and sky light compared to the stage's day.
var direct := Color.WHITE
var ambient := Color.WHITE

## Density of the haze for a view from low down. It thins out as the camera climbs.
var haze := 0.0:
	set(value):
		haze = value
		_thin_haze()

var _stage: STAGE
var _shown_sun := Vector3.ZERO
var _shown_moon := Vector3.ZERO
var _probed_sun := Vector3.ZERO
var _palette := {}
var _exposure := 1.0 # By day.
var _contrast := 1.0
var _saturation := 1.0


func _init(stage: STAGE, world_environment: Environment, material: ShaderMaterial) -> void:
	_stage = stage
	environment = world_environment
	haze = environment.fog_density
	sky_material = material
	_exposure = environment.tonemap_exposure
	_contrast = environment.adjustment_contrast
	_saturation = environment.adjustment_saturation
	add_child(sun)
	if stage.hour >= 0.0:
		set_date(stage.date.x, stage.date.y, stage.date.z, stage.hour)


# --- Clock ---

## Move the clock to an hour of the stage's current day, such as 18.5 for half past six.
func set_time(hour: float) -> void:
	if follows_clock:
		var today := floorf(_local_days())
		moment = _to_utc(today + hour / 24.0)
	else:
		moment = _to_utc(_midnight(_stage.date.x, _stage.date.y, _stage.date.z) + hour / 24.0)
	follows_clock = true
	refresh()


func set_date(year: int, month: int, day: int, hour: float) -> void:
	moment = _to_utc(_midnight(year, month, day) + hour / 24.0)
	follows_clock = true
	refresh()


## Back to the sun and the colors the stage was made with.
func stop_following() -> void:
	follows_clock = false
	refresh()


## Hours since midnight, by the sun at the stage's longitude. No time zones or summer time.
func hour() -> float:
	return fposmod(_local_days(), 1.0) * 24.0


## Sun directly overhead counts as 90, on the horizon as 0.
func sun_height() -> float:
	return rad_to_deg(asin(clampf(sun_direction.y, -1.0, 1.0)))


func is_night() -> bool:
	return sun_height() < -6.0


## Local time with midnight at whole numbers.
func _local_days() -> float:
	return moment + _stage.longitude / 360.0 + 0.5


func _to_utc(local_days: float) -> float:
	return local_days - _stage.longitude / 360.0 - 0.5


static func _midnight(year: int, month: int, day: int) -> float:
	return EPHEMERIS.day_number(year, month, day, 0.0) + 0.5


## Seen from high up, most of the way to the ground is through clear air.
static func thinning(height: float) -> float:
	var depth := maxf(height - HAZE_TOP, 0.0) / HAZE_FADE
	return (1.0 - exp(-depth)) / depth if depth > 0.001 else 1.0


func _process(_delta: float) -> void:
	_thin_haze()


func _thin_haze() -> void:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var density := haze * thinning(camera.global_position.y if camera else 0.0)
	if absf(density - environment.fog_density) > density * 0.002:
		environment.fog_density = density
		refresh_fog()


func _physics_process(delta: float) -> void:
	if not follows_clock or clock_speed == 0.0:
		return
	moment += delta * clock_speed / 86400.0
	_find_bodies()
	# Every change redraws the sky's reflection map, so wait until it would show.
	if _shown_sun.angle_to(sun_direction) > STEP or _shown_moon.angle_to(moon_direction) > STEP:
		_light()
	if _probed_sun.angle_to(sun_direction) > PROBE_STEP:
		_redraw_probes()


# --- Light ---

func refresh() -> void:
	_find_bodies()
	_light()
	_redraw_probes()


## A probe draws its surroundings again when it is moved.
func _redraw_probes() -> void:
	_probed_sun = sun_direction
	for probe in probes:
		if is_instance_valid(probe):
			probe.position.y += 0.01 if fposmod(probe.position.y, 0.02) < 0.01 else -0.01


func _find_bodies() -> void:
	if follows_clock:
		sun_direction = EPHEMERIS.sun_direction(moment, _stage.latitude, _stage.longitude)
		moon_direction = EPHEMERIS.moon_direction(moment, _stage.latitude, _stage.longitude)
		moon_phase = EPHEMERIS.moon_phase(moment)
	else:
		sun_direction = Basis.from_euler(_stage.sun_angles * (PI / 180.0)).z
		moon_direction = -sun_direction
		moon_phase = 0.0


func _light() -> void:
	_shown_sun = sun_direction
	_shown_moon = moon_direction
	var height := sun_height() if follows_clock else 90.0
	_palette = _dulled(_palette_at(height))

	# Which body casts the shadows, and how strongly.
	var by_day := smoothstep(-2.5, 10.0, height)
	var moon_height := rad_to_deg(asin(clampf(moon_direction.y, -1.0, 1.0)))
	var by_moon := smoothstep(-5.0, -9.0, height) * smoothstep(0.0, 14.0, moon_height) * moon_phase if follows_clock else 0.0
	var night := by_day <= 0.0
	var toward := moon_direction if night else sun_direction
	var light: Color = MOONLIGHT if night else _palette.light
	var strength := (by_moon * MOON_ENERGY if night else by_day) * (1.0 - GLOOM_SUN * gloom)
	if toward.y < LOWEST:
		var flat := Vector3(toward.x, 0.0, toward.z).normalized() * sqrt(1.0 - LOWEST * LOWEST)
		toward = flat + Vector3.UP * LOWEST
	sun.basis = Basis.looking_at(-toward, Vector3.UP if toward.y < 0.999 else Vector3.BACK)
	sun.light_color = light
	sun.light_energy = _stage.sun_energy * strength
	sun.visible = strength > 0.001 # Saves drawing the shadows when nothing casts any.
	direct = _relative(light, _stage.sun_color) * strength

	var moonlit := by_moon * MOON_SKY
	ambient = _relative(_palette.horizon, _stage.horizon_color) if follows_clock else Color.WHITE
	# The darkest hours keep enough light to fly by.
	var glimmer: float = _palette.sky + moonlit
	var gray := maxf(ambient.get_luminance(), 0.0001)
	ambient = ambient * (glimmer / gray) if glimmer > gray else ambient

	_paint(height, moonlit)
	refresh_fog()


func _paint(height: float, moonlit: float) -> void:
	var stars := smoothstep(-5.0, -14.0, height) if follows_clock else 0.0
	var lift := MOONLIGHT.srgb_to_linear() * moonlit * 0.22 # Moonlight in the air.
	var colors := {
		"zenith_color": _add(_palette.zenith, lift * 0.55),
		"horizon_color": _add(_palette.horizon, lift),
		"haze_color": _add(_palette.haze, lift),
		"glow_color": _palette.glow,
		"sun_direction": sun_direction,
		"sun_color": _palette.disc,
		"sun_glare": smoothstep(-3.0, 1.0, height),
	}
	for uniform: String in colors:
		sky_material.set_shader_parameter(uniform, colors[uniform])
	sky_material.set_shader_parameter("moon_direction", moon_direction)
	# The moon is washed out by day but never quite gone.
	sky_material.set_shader_parameter("moon_light", lerpf(0.10, 1.5, smoothstep(6.0, -10.0, height)) if follows_clock else 0.0)
	sky_material.set_shader_parameter("star_light", stars)
	if follows_clock:
		sky_material.set_shader_parameter("star_basis", EPHEMERIS.star_basis(moment, _stage.latitude, _stage.longitude))

	environment.fog_light_color = colors.haze_color
	# After dark the sky alone would leave the ground black.
	var day := smoothstep(-12.0, 3.0, height)
	var fill := lerpf(NIGHT_AMBIENT, 1.0, day)
	environment.ambient_light_energy = _stage.ambient_energy * fill
	# The sky's own map is too coarse for so little light, so its color takes over.
	environment.ambient_light_color = colors.horizon_color
	environment.ambient_light_sky_contribution = day
	var exposure := _exposure * lerpf(NIGHT_EXPOSURE, 1.0, day)
	if grading:
		grading.set_light(exposure, (direct.get_luminance() + ambient.get_luminance()) * 0.5, day)
	else:
		environment.tonemap_exposure = exposure
	environment.adjustment_contrast = lerpf(1.0, _contrast, day)
	environment.adjustment_saturation = lerpf(NIGHT_SATURATION, _saturation, day)
	environment.background_energy_multiplier = 1.0
	if ocean:
		ocean.set_lighting(colors, direct, ambient, maxf(fill * 0.5, 1.0))
	if clouds:
		clouds.set_lighting(sun.basis.z, _stage.cloud_color, direct, ambient)
	RenderingServer.global_shader_parameter_set("air_sun", Vector3(direct.r, direct.g, direct.b))
	RenderingServer.global_shader_parameter_set("air_sky", Vector3(ambient.r, ambient.g, ambient.b))


## The haze that other jets fade into. Call it when the density of the fog changes.
func refresh_fog() -> void:
	var tint := environment.fog_light_color.srgb_to_linear() * JET_FOG_TINT
	RenderingServer.global_shader_parameter_set("jet_fog_air", Vector4(tint.r, tint.g, tint.b, environment.fog_density))


func _palette_at(height: float) -> Dictionary:
	var day := {"zenith": _stage.zenith_color, "horizon": _stage.horizon_color, "haze": _stage.fog_color, "glow": Color.BLACK,
		"light": _stage.sun_color, "disc": _stage.sun_disc_color, "sky": 1.0}
	if height >= FULL_DAY:
		return day
	var below: Dictionary = HOURS[0]
	var above := day
	var from := -90.0
	var to := FULL_DAY
	for entry: Dictionary in HOURS:
		if height >= entry.sun:
			below = entry
			from = entry.sun
		else:
			above = entry
			to = entry.sun
			break
	var share := smoothstep(from, to, height)
	var mixed := {}
	for key: String in ["zenith", "horizon", "haze", "glow", "light"]:
		var low: Color = below[key]
		mixed[key] = low.lerp(above[key], share)
	mixed.sky = lerpf(below.sky, above.sky, share)
	# A low sun is red, but its disc stays bright.
	mixed.disc = _stage.sun_disc_color.lerp(mixed.light, 1.0 - smoothstep(0.0, FULL_DAY, height))
	return mixed


## Bad weather turns the sky gray and dark.
func _dulled(palette: Dictionary) -> Dictionary:
	if gloom <= 0.0:
		return palette
	for key: String in ["zenith", "horizon", "haze"]:
		var clear: Color = palette[key].srgb_to_linear()
		var gray := clear.get_luminance()
		var dull := clear.lerp(Color(gray * 0.94, gray, gray * 1.07), gloom * 0.85) * (1.0 - GLOOM_SKY * gloom)
		dull.a = 1.0
		palette[key] = dull.linear_to_srgb()
	palette.sky *= 1.0 - GLOOM_SKY * gloom
	palette.glow = palette.glow.lerp(Color.BLACK, gloom * 0.8)
	return palette


## One color compared to another, in linear light.
static func _relative(color: Color, to: Color) -> Color:
	var a := color.srgb_to_linear()
	var b := to.srgb_to_linear()
	return Color(a.r / maxf(b.r, 0.001), a.g / maxf(b.g, 0.001), a.b / maxf(b.b, 0.001))


static func _add(color: Color, light: Color) -> Color:
	var sum := (color.srgb_to_linear() + light).linear_to_srgb()
	return Color(sum.r, sum.g, sum.b)
