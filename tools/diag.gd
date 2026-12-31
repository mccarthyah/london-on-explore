@tool
extends SceneTree


func _initialize() -> void:
	var city := CityData.load_city()
	var w := CityWorld.new()
	root.add_child(w)
	w.setup(city)
	var px := -1247.0
	var pz := -1000.0
	print("DIAG ground colour samples (expect dark green/brown):")
	for i in range(5):
		var c: Color = w._ground_color(px + i * 300.0, pz + i * 220.0)
		print("   %.3f %.3f %.3f  a=%.2f  d=%.2f kind=%d" % [c.r, c.g, c.b, c.a, w.masks.density_at(px + i * 300.0, pz + i * 220.0), w.masks.open_kind(px + i * 300.0, pz + i * 220.0)])
	print("DIAG gh=%.1f sy=%.1f riverlvl=%.1f" % [w.ground_height(px, pz), w.surface_y(px, pz), CityData.river_level(px)])
	var wa: ArrayMesh = w.water_mi.mesh
	print("DIAG water aabb=", wa.get_aabb(), " tris=", _tris(wa))
	var arr: PackedFloat32Array = wa.surface_get_arrays(0)[ArrayMesh.ARRAY_VERTEX]
	var cols: PackedFloat32Array = wa.surface_get_arrays(0)[ArrayMesh.ARRAY_COLOR]
	var hi := 0
	var over := 0
	for i in range(arr.size() / 3):
		if arr[i * 3 + 1] > 235.0:
			hi += 1
		if absf(arr[i * 3] - px) < 260.0 and absf(arr[i * 3 + 2] - pz) < 260.0:
			over += 1
	print("DIAG water verts above y=235: %d / %d ; near camera: %d" % [hi, arr.size() / 3, over])
	var mx := 0.0
	for i in range(arr.size() / 3):
		mx = maxf(mx, absf(arr[i * 3]))
	print("DIAG water max |x| = %.0f m" % mx)
	var ba: ArrayMesh = w.base_mi.mesh
	var bcol: PackedFloat32Array = ba.surface_get_arrays(0)[ArrayMesh.ARRAY_COLOR]
	var bright := 0
	for i in range(bcol.size() / 4):
		if bcol[i * 4] > 0.6:
			bright += 1
	print("DIAG base aabb=", ba.get_aabb(), " tris=", _tris(ba), " verts with r>0.6: %d / %d" % [bright, bcol.size() / 4])
	w.force_lod = 0
	for i in range(40):
		w._process(0.5)
	var k: Vector2i = Vector2i(int(floorf(px / 500.0)), int(floorf(pz / 500.0)))
	if w.chunks.has(k):
		var cm: ArrayMesh = (w.chunks[k] as MeshInstance3D).mesh
		var ccol: PackedFloat32Array = cm.surface_get_arrays(0)[ArrayMesh.ARRAY_COLOR]
		var cv: PackedFloat32Array = cm.surface_get_arrays(0)[ArrayMesh.ARRAY_VERTEX]
		var white := 0
		for i in range(ccol.size() / 4):
			if ccol[i * 4] > 0.55 and ccol[i * 4 + 1] > 0.55 and ccol[i * 4 + 2] > 0.5:
				white += 1
		print("DIAG chunk %s aabb=%s tris=%d near-white verts=%d/%d" % [k, cm.get_aabb(), _tris(cm), white, ccol.size() / 4])
		# what is drawn directly over the camera point?
		var found := 0
		for t in range(_tris(cm)):
			var i0 := t * 3
			var ax := cv[i0 * 3]
			var ay := cv[i0 * 3 + 2]
			var bx := cv[i0 * 3 + 3]
			var by := cv[i0 * 3 + 5]
			var cx2 := cv[i0 * 3 + 6]
			var cy2 := cv[i0 * 3 + 8]
			if _in_tri(px, pz, ax, ay, bx, by, cx2, cy2):
				found += 1
				if found < 6:
					print("   tri over point y=%.1f col=(%.2f,%.2f,%.2f a%.2f)" % [cv[i0 * 3 + 1], ccol[i0 * 4], ccol[i0 * 4 + 1], ccol[i0 * 4 + 2], ccol[i0 * 4 + 3]])
		print("DIAG triangles covering camera XZ: %d" % found)
	quit()


func _tris(m: ArrayMesh) -> int:
	var ar: PackedInt32Array = m.surface_get_arrays(0)[ArrayMesh.ARRAY_INDEX]
	if ar.size() > 0:
		return ar.size() / 3
	var v: PackedFloat32Array = m.surface_get_arrays(0)[ArrayMesh.ARRAY_VERTEX]
	return v.size() / 9


func _in_tri(px: float, py: float, ax: float, ay: float, bx: float, by: float, cx: float, cy: float) -> bool:
	var d1 := (px - bx) * (ay - by) - (ax - bx) * (py - by)
	var d2 := (px - cx) * (by - cy) - (bx - cx) * (py - cy)
	var d3 := (px - ax) * (cy - ay) - (cx - ax) * (py - ay)
	var neg := (d1 < 0.0) or (d2 < 0.0) or (d3 < 0.0)
	var pos := (d1 > 0.0) or (d2 > 0.0) or (d3 > 0.0)
	return not (neg and pos)
