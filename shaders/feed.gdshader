shader_type canvas_item;

uniform float grain : hint_range(0.0, 1.0) = 0.3;
uniform float scanline : hint_range(0.0, 1.0) = 0.25;
uniform float degrade : hint_range(0.0, 1.0) = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 res = vec2(textureSize(TEXTURE, 0));
	vec2 uv = UV;
	if (degrade > 0.0) {
		vec2 blocks = res / mix(1.0, 2.5, degrade);
		uv = (floor(uv * blocks) + 0.5) / blocks;
	}
	vec4 c = texture(TEXTURE, uv);
	float n = hash(floor(uv * res) + vec2(TIME * 60.0, TIME * 17.0)) - 0.5;
	float lum = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	vec3 col = mix(c.rgb, vec3(lum) * vec3(0.8, 1.0, 0.85), 0.7);
	col = mix(col, col * vec3(0.8, 0.9, 1.1), degrade);
	col += n * (grain + 0.15 * degrade);
	col *= 1.0 - scanline * step(0.5, fract(UV.y * res.y * 0.5));
	COLOR = vec4(col, 1.0);
}