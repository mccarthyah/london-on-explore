shader_type spatial;
render_mode blend_mix, depth_draw_always, diffuse_lambert, specular_schlick_ggx;

uniform vec3 deep = vec3(0.035, 0.085, 0.105);
uniform vec3 shallow = vec3(0.115, 0.215, 0.235);
uniform float flow : hint_range(0.0, 3.0) = 1.0;
uniform float night : hint_range(0.0, 1.0) = 0.0;

varying float bank;
varying vec3 tint;
varying vec3 wpos;

void vertex() {
	bank = COLOR.a;
	tint = COLOR.rgb;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = wpos.xz * 0.0075 + vec2(TIME * 0.016 * flow, TIME * 0.027 * flow);
	float n = sin(uv.x * 3.1) * 0.5 + sin(uv.y * 2.7 + 1.3) * 0.5 + sin((uv.x + uv.y) * 5.3) * 0.28;
	float ripple = sin(wpos.x * 0.35 + TIME * 1.6 * flow) * sin(wpos.z * 0.31 - TIME * 1.1 * flow);
	vec3 c = mix(deep, shallow, clamp(0.55 + 0.3 * n, 0.0, 1.0)) * tint;
	c = mix(c, vec3(0.30, 0.34, 0.24), clamp(bank, 0.0, 1.0) * 0.55);
	c *= mix(1.0, 0.42, night);
	ALBEDO = c;
	ROUGHNESS = clamp(0.06 + 0.07 * (0.5 + 0.5 * ripple), 0.02, 0.3);
	SPECULAR = 0.65;
	METALLIC = 0.0;
	ALPHA = clamp(mix(0.80, 0.94, 0.5 + 0.5 * ripple) - bank * 0.15, 0.5, 1.0);
}
