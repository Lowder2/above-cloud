shader_type spatial;
// Painted airframe of a complete AI jet. The same surface as the imported material,
// plus the rim light and thinner haze from jet_presence.gdshaderinc.
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/jet_presence.gdshaderinc"

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D paint : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D orm : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D seams : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D occlusion : hint_default_white, filter_linear_mipmap;
uniform float occlusion_in_sun = 0.0;
uniform float metallic = 1.0;
uniform float roughness = 1.0;
uniform float seam_depth = 1.0;

instance uniform float team = 0.0;

void fragment() {
	vec4 surface = texture(orm, UV);
	ALBEDO = albedo.rgb * texture(paint, UV).rgb;
	METALLIC = metallic * surface.b;
	ROUGHNESS = roughness * surface.g;
	NORMAL_MAP = texture(seams, UV).rgb;
	NORMAL_MAP_DEPTH = seam_depth;
	AO = texture(occlusion, UV2).r;
	AO_LIGHT_AFFECT = occlusion_in_sun;
	float range = length(VERTEX);
	EMISSION = jet_rim(normalize(NORMAL), VIEW, range, team);
	FOG = jet_fog(range);
}
