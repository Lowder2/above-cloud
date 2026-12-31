extends SceneTree
## Writes the heightmap of the test stage: two ridges with a strait between them.
##   godot --headless --path . --script tests/stages/source/bake_strait.gd

const SIZE := 257


func _initialize() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 12
	noise.frequency = 0.02
	var image := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RF)
	for y in SIZE:
		for x in SIZE:
			var at := Vector2(x, y) / (SIZE - 1) * 2.0 - Vector2.ONE
			var bend := sin(at.y * 3.0) * 0.12
			var ridge := 1.0 - smoothstep(0.0, 0.28, absf(absf(at.x - bend) - 0.42))
			var shore := 1.0 - smoothstep(0.6, 0.9, absf(at.y))
			var height := ridge * shore * (0.8 + noise.get_noise_2d(x, y) * 0.4)
			image.set_pixel(x, y, Color(clampf(height, 0.0, 1.0), 0.0, 0.0))
	image.save_exr("res://tests/stages/strait.exr", true)
	quit()
