@tool
extends SceneTree

## Counts one chunk's triangles by shader role band, so the baked-shadow decals and
## the paved/natural split can be confirmed without a GPU.


func _initialize() -> void:
	var city := CityData.load_city()
	var w := CityWorld.new()
	root.add_child(w)
	w.setup(city)
	var k := Vector2i(-3, 2)  # Hyde Park / Webster area, where the phone screenshot was taken
	w.focus = Vector3(float(k.x) * w.CHUNK + 250.0, 240.0, float(k.y) * w.CHUNK + 250.0)
	w.force_lod = 0
	w._build_chunk(k)
	if not w.chunks.has(k):
		print("ROLE CHECK FAIL: chunk not built")
		quit(1)
		return
	var mi: MeshInstance3D = w.chunks[k]
	var m: ArrayMesh = mi.mesh
	var verts: PackedVector3Array = m.surface_get_arrays(0)[ArrayMesh.ARRAY_VERTEX]
	var cols: PackedColorArray = m.surface_get_arrays(0)[ArrayMesh.ARRAY_COLOR]
	var tris := verts.size() / 3
	var bands := {
		"shadow decal": 0, "natural": 0, "paved": 0, "facade": 0, "glass": 0, "lamp": 0, "other": 0,
	}
	var decal_y_min := 1e9
	var decal_y_max := -1e9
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
		elif a > 0.05:
			band = "paved"
		elif a > 0.015:
			band = "shadow decal"
			var ymin := minf(verts[i0].y, minf(verts[i0 + 1].y, verts[i0 + 2].y))
			var ymax := maxf(verts[i0].y, maxf(verts[i0 + 1].y, verts[i0 + 2].y))
			decal_y_min = minf(decal_y_min, ymin)
			decal_y_max = maxf(decal_y_max, ymax)
		else:
			band = "natural"
		bands[band] = int(bands[band]) + 1
	print("ROLE CHECK chunk %s triangles=%d cast_shadow=%s" % [k, tris, mi.cast_shadow])
	for key in bands:
		print("   %-14s %6d  (%.1f%%)" % [key, bands[key], 100.0 * bands[key] / maxi(tris, 1)])
	if int(bands["shadow decal"]) > 0:
		var gh := w.ground_height(w.focus.x, w.focus.z)
		print("   decal y range %.2f..%.2f (chunk ground ~%.2f) -> sits on the surface: %s"
			% [decal_y_min, decal_y_max, gh, decal_y_min > gh - 2.0 and decal_y_max < gh + 4.0])
	var expect := w.masks.density_at(w.focus.x, w.focus.z)
	print("   density here %.2f, open_kind %d, river %.0f m" % [expect, w.masks.open_kind(w.focus.x, w.focus.z), w.masks.river_at(w.focus.x, w.focus.z)])
	quit()
