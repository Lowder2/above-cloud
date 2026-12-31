// Reads the map drawn by cloud_shadow.gdshader. Include clouds.gdshaderinc first.
uniform sampler2D shadow_map : repeat_disable, filter_linear;
uniform vec2 shadow_center;
uniform float shadow_extent = 1.0;

// Fraction of direct sun reaching a point below the cloud layer.
float cloud_shadow(vec3 point) {
	vec2 ground = point.xz + cloud_sun.xz / max(cloud_sun.y, 0.1) * (CLOUD_BOTTOM - point.y);
	vec2 uv = (ground - shadow_center) / shadow_extent + 0.5;
	vec2 rim = abs(uv - 0.5) * 2.0;
	return mix(textureLod(shadow_map, uv, 0.0).r, 0.8, smoothstep(0.85, 1.0, max(rim.x, rim.y)));
}
