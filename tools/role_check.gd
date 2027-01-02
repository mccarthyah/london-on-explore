@tool
extends SceneTree

## Headless material and massing audit for a few chunks. Answers the two questions a
## GPU-less sandbox cannot otherwise: does the emitted ground actually carry varied
## albedo (the "the ground is still grey" complaint), and is the massing this city's
## height. Role bands are the vertex-colour alpha the city shader branches on.

const CHUNK_KEYS := [Vector2i(-3, 2), Vector2i(0, 0), Vector2i(-1, 1)]


func _initialize() -> void:
	var city := CityData.load_city()
	var w := CityWorld.new()
	root.add_child(w)
	w.setup(city)
	var fails := 0
	for k in CHUNK_KEYS:
		w.focus = Vector3(float(k.x) * w.CHUNK + 250.0, 240.0, float(k.y) * w.CHUNK + 250.0)
		w.force_lod = 0
		if w.chunks.has(k):
			(w.chunks[k] as MeshInstance3D).free()
			w.chunks.erase(k)
			w.solid.erase(k)
		w._build_chunk(k)
		if not w.chunks.has(k):
			print("FAIL chunk %s not built" % k)
			fails += 1
			continue
		var m: ArrayMesh = (w.chunks[k] as MeshInstance3D).mesh
		var verts: PackedVector3Array = m.surface_get_arrays(0)[ArrayMesh.ARRAY_VERTEX]
		var cols: PackedColorArray = m.surface_get_arrays(0)[ArrayMesh.ARRAY_COLOR]
		var tris := verts.size() / 3
		var bands := {}
		var glum: Array = []
		var hmax := 0.0
		var painted := 0
		for t in range(tris):
			var i0 := t * 3
			var a: float = cols[i0].a
			var band := "other"
			if a > 0.84:
				band = "lamp"
			elif a > 0.5:
				band = "glass"
			elif a > 0.2:
				band = "facade"
			elif a > 0.11:
				band = "roof"
			elif a >= 0.09:
				band = "prop"
			elif a > 0.05:
				band = "paved"
			elif a > 0.03:
				band = "foliage"
			elif a > 0.015:
				band = "decal"
			else:
				band = "ground"
			bands[band] = int(bands.get(band, 0)) + 1
			if band == "ground":
				glum.append(cols[i0].get_luminance())
				# A surface well above the terrain that still carries the terrain role is a
				# building painted in ground colour - which is literally "no roof". Foliage
				# shares this role legitimately, so green vertices are excluded.
				var hgt := 0.0
				for u in range(3):
					hgt = maxf(hgt, verts[i0 + u].y - w.ground_height(verts[i0 + u].x, verts[i0 + u].z))
				if hgt > 6.0:
					painted += 1
					if painted <= 3:
						print("   FAIL a %.0f m high surface uses the terrain role at (%0.0f, %0.0f) col %s"
							% [hgt, verts[i0].x, verts[i0].z, cols[i0]])
			elif band == "facade" or band == "glass":
				# height above the terrain under that exact vertex: a chunk y range would
				# be meaningless because the land itself drops ~30 m into the river valley
				for v in range(3):
					var vv: Vector3 = verts[i0 + v]
					hmax = maxf(hmax, vv.y - w.ground_height(vv.x, vv.z))
		var parts: Array[String] = []
		for key in ["ground", "paved", "roof", "facade", "glass", "foliage", "prop", "decal", "lamp"]:
			if bands.has(key):
				parts.append("%s %d" % [key, bands[key]])
		var gmean := 0.0
		var spread := 0.0
		if glum.size() > 8:
			for v2 in glum:
				gmean += v2
			gmean /= float(glum.size())
			var acc := 0.0
			for v3 in glum:
				acc += (v3 - gmean) * (v3 - gmean)
			spread = sqrt(acc / float(glum.size())) / maxf(gmean, 0.001)
		var levels := {}
		for v4 in glum:
			levels[int(v4 * 400.0)] = true
		print("chunk %s tris=%d | %s" % [k, tris, ", ".join(parts)])
		print("   ground albedo mean %.3f, stdev %.1f%%, %d distinct surface levels"
			% [gmean, spread * 100.0, levels.size()])
		print("   tallest structure above local ground: %.0f m (this city tops out ~80 m)" % hmax)
		if int(bands.get("ground", 0)) == 0:
			print("   FAIL no ground quads")
			fails += 1
		if spread < 0.06:
			print("   FAIL ground spread will read as grey whatever the shader does")
			fails += 1
		if painted > 0:
			print("   FAIL %d building-height surfaces still use the terrain role" % painted)
			fails += 1
		if int(bands.get("facade", 0)) > 40 and int(bands.get("roof", 0)) == 0:
			print("   FAIL facade tris but no roof band: roofs fall through to terrain")
			fails += 1
		if hmax > 88.0:
			print("   FAIL %.0f m of massing - that is not London, Ontario" % hmax)
			fails += 1
	if fails == 0:
		print("ROLE CHECK PASS (0 failures)")
	else:
		print("ROLE CHECK FAIL (%d failures)" % fails)
	quit(1 if fails > 0 else 0)
