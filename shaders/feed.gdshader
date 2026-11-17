shader_type canvas_item;

uniform float grain : hint_range(0.0, 1.0) = 0.3;
uniform float scanline : hint_range(0.0, 1.0) = 0.25;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	vec2 res = vec2(textureSize(TEXTURE, 0));
	float n = hash(floor(UV * res) + vec2(TIME * 60.0, TIME * 17.0)) - 0.5;
	float lum = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	vec3 col = mix(c.rgb, vec3(lum) * vec3(0.8, 1.0, 0.85), 0.7);
	col += n * grain;
	col *= 1.0 - scanline * step(0.5, fract(UV.y * res.y * 0.5));
	COLOR = vec4(col, 1.0);
}