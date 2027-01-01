// Where trees grow. The ground is painted and the trees are planted by the same rule.
#include "res://shaders/height_map.gdshaderinc"

uniform sampler2D relief : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 forest_slope = vec2(0.30, 0.46); // Forest thins out between these slopes.
uniform float tree_line = 720.0;

float forest_cover(vec2 at, float height, float steep) {
	float patch = textureLod(relief, at / 5300.0, 1.0).b * 0.6 + textureLod(relief, at.yx / 1730.0 + 0.3, 1.0).b * 0.4;
	return smoothstep(0.46, 0.56, patch) * smoothstep(9.0, 18.0, height) * (1.0 - smoothstep(forest_slope.x, forest_slope.y, steep))
			* (1.0 - smoothstep(tree_line - 150.0, tree_line, height));
}
