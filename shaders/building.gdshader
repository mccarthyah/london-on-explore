shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

// One material draws terrain, roads, foliage and buildings: the vertex-colour
// alpha channel is a role code so a merged chunk mesh stays a single draw call.
//   a ~ 0.0   plain surface (ground, roof, road, foliage)
//   a ~ 0.36  building facade -> procedural window grid, lights up at night
//   a ~ 0.66  curtain-wall glass
//   a ~ 0.94  lamp: self-lit regardless of time of day
// Roles live inside 0..1 because vertex colour may be stored as 8-bit.
uniform float night : hint_range(0.0, 1.0) = 0.0;
uniform float floor_h : hint_range(1.5, 6.0) = 3.3;
uniform float win_w : hint_range(1.0, 6.0) = 3.1;
uniform float lit_bias : hint_range(0.0, 1.0) = 0.42;

varying vec2 facade_uv;
varying vec3 albedo_v;
varying float role;
varying float upness;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	albedo_v = COLOR.rgb;
	role = COLOR.a;
	upness = abs(NORMAL.y);
	// chunk meshes are baked in world space, so VERTEX is the world position
	vec2 g = VERTEX.xz;
	if (abs(NORMAL.x) > abs(NORMAL.z) && abs(NORMAL.x) > abs(NORMAL.y)) {
		facade_uv = vec2(VERTEX.z, VERTEX.y);
	} else if (abs(NORMAL.z) > abs(NORMAL.x) && abs(NORMAL.z) > abs(NORMAL.y)) {
		facade_uv = vec2(VERTEX.x, VERTEX.y);
	} else {
		facade_uv = g;
	}
}

void fragment() {
	vec3 alb = albedo_v;
	float rough = 0.9;
	float spec = 0.1;
	vec3 emis = vec3(0.0);

	if (role > 0.84) {
		// lamp head: self-lit, no surface detail wanted
		alb = albedo_v;
		emis = albedo_v * 3.2;
		rough = 1.0;
	} else if (role > 0.015 && role < 0.03) {
		// baked drop shadow: an intentionally flat dark polygon. The Compatibility
		// renderer's real shadow map is not something to bet the whole look on,
		// and contact is what stops massing reading as cut-out paper.
		alb = albedo_v * 0.60;
		rough = 1.0;
		spec = 0.0;
	} else if (role >= 0.09 && role < 0.11) {
		// painted street furniture and vehicles: flat colour with a hard gloss, no terrain
		// noise, so a car or a sign post never blends into the asphalt it stands on
		alb = albedo_v * 1.06;
		rough = 0.42;
		spec = 0.45;
		emis = vec3(0.0);
	} else if (role >= 0.11 && role < 0.20) {
		// rooftops. They used to fall through to the terrain branch, so every flat
		// roof was rendered as dirt with green speckle - which is a large part of why
		// close-up buildings looked "built all wrong". Membrane + gravel ballast.
		float seam = hash12(floor(facade_uv * 0.115));
		float grit = hash12(floor(facade_uv * 3.4));
		// deliberately lighter and cooler than any terrain albedo: a rooftop that matches
		// the ground colour reads as a hole in the building, which is the "no roof" report
		alb = albedo_v * mix(1.05, 1.35, 0.55 * seam + 0.45 * grit);
		alb = mix(alb, vec3(0.40, 0.41, 0.44), 0.30);
		rough = mix(0.85, 0.66, seam);
		spec = 0.12;
		emis = vec3(0.0);
	} else if (role < 0.20) {
		// The whole landscape is flat vertex colour with no texture maps, which is
		// why it reads as untextured plastic. Derive detail from world position at
		// three scales instead of shipping image assets: 28 m field tone shifts,
		// ~7 m patchiness and ~1 m speckle.
		float coarse = hash12(floor(facade_uv * 0.035));
		float patch = hash12(floor(facade_uv * 0.14));
		float grain = hash12(floor(facade_uv * 1.1));
		float m = 0.42 * coarse + 0.36 * patch + 0.22 * grain;
		if (role > 0.05) {
			// paved: asphalt, concrete shoulders, runways, rail ballast
			float tar = hash12(floor(facade_uv * 0.22));
			float crack = hash12(floor(facade_uv * 2.6));
			alb *= mix(0.74, 1.26, 0.40 * grain + 0.60 * tar);
			alb = mix(alb, alb * 0.7, 0.18 * crack * crack);
			rough = mix(0.94, 0.58, tar * tar);
			spec = mix(0.08, 0.30, tar * tar);
		} else {
			// natural ground: lawns, fields, parks, river mud. Amplitude is high on
			// purpose - at +-15% the variance is invisible after tonemapping and the
			// whole city reads as one flat sheet.
			float furrow = hash12(floor(facade_uv * vec2(0.05, 1.35)));
			alb *= mix(0.66, 1.38, m);
			alb *= mix(0.94, 1.08, furrow);
			alb = mix(alb, vec3(0.28, 0.26, 0.15), 0.22 * patch * patch);
			alb = mix(alb, vec3(0.09, 0.20, 0.08), 0.16 * grain);
			rough = 0.96 - 0.08 * coarse;
		}
		// roofs and walls sit in the same role band; keep their top faces brighter
		alb *= mix(0.90, 1.06, upness);
	} else if (role > 0.20) {
		float glass = role > 0.5 ? 1.0 : 0.0;
		vec2 c = vec2(facade_uv.x / win_w, (facade_uv.y - 1.1) / floor_h);
		vec2 cell = floor(c);
		vec2 f = fract(c);
		float pane = step(0.16, f.x) * step(f.x, 0.84) * step(0.20, f.y) * step(f.y, 0.80);
		float band = step(0.86, f.y) * (1.0 - step(4.0, mod(cell.y, 5.0)));
		pane = clamp(pane + band * 0.6, 0.0, 1.0);
		float bseed = floor(facade_uv.x / 24.0) * 17.3 + floor(facade_uv.y / 31.0) * 53.7;
		float r = hash12(cell + vec2(bseed, cell.x * 0.37));
		float lit = step(1.0 - lit_bias, r);
		alb = mix(albedo_v, mix(vec3(0.055, 0.062, 0.075), vec3(0.05, 0.085, 0.12), glass), pane * 0.72);
		rough = mix(0.9, mix(0.3, 0.13, glass), pane);
		spec = mix(0.1, 0.6, pane);
		emis = vec3(1.0, 0.79, 0.48) * pane * lit * night * (0.3 + 0.8 * hash12(cell * 1.7 + bseed)) * 2.6;
	}

	ALBEDO = alb;
	ROUGHNESS = rough;
	SPECULAR = spec;
	EMISSION = emis;
}
