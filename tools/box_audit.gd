@tool
extends SceneTree

## Dumps the triangles of the buildings nearest a probe point, with each triangle's
## face normal, so "buildings are just 2 walls and no roof" can be answered from the
## mesh rather than from a screenshot: are the top faces emitted, and do the wall faces
## point outward or inward?

const CHUNK := Vector2i(0, 0)


func _initialize() -> void:
	var city := CityData.load_city()
	var w := CityWorld.new()
	root.add_child(w)
	w.setup(city)
	w.focus = Vector3(250.0, 240.0, 250.0)
	w.force_lod = 0
	w._build_chunk(CHUNK)
	if not w.chunks.has(CHUNK):
		print("FAIL chunk not built")
		quit(1)
		return
	var m: ArrayMesh = (w.chunks[CHUNK] as MeshInstance3D).mesh
	var arr: Array = m.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[ArrayMesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arr[ArrayMesh.ARRAY_NORMAL]
	var cols: PackedColorArray = arr[ArrayMesh.ARRAY_COLOR]
	# group triangles by the wall/roof colour so one building's faces can be inspected
	# together, then judge orientation by comparing the normal against the direction
	# from the group's centroid to the triangle centroid
	var groups := {}
	for t in range(verts.size() / 3):
		var i0 := t * 3
		if cols[i0].a <= 0.2:
			continue
		var key := "%s|%d" % [cols[i0], int(round(verts[i0].y * 2.0))]
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(t)
	var up := 0
	var down := 0
	var side := 0
	var bad := 0
	var biggest: Array = []
	for key in groups:
		var g: Array = groups[key]
		if g.size() > biggest.size():
			biggest = g
	print("facade/roof colour groups: %d" % groups.size())
	# orientation census over all role>0.2 triangles, relative to the building axis
	for t in range(verts.size() / 3):
		var i0 := t * 3
		if cols[i0].a <= 0.2:
			continue
		var n: Vector3 = norms[i0]
		if n.y > 0.7:
			up += 1
		elif n.y < -0.7:
			down += 1
		else:
			side += 1
	print("horizontal faces UP=%d  DOWN=%d  vertical=%d" % [up, down, side])
	# for vertical faces, check they point away from the nearest building axis:
	# sample the tallest box by y range and test its 4 wall normals
	var best_lo := 1e9
	var best_hi := -1e9
	for t in range(verts.size() / 3):
		var i0 := t * 3
		if cols[i0].a > 0.2:
			best_lo = minf(best_lo, verts[i0].y)
			best_hi = maxf(best_hi, verts[i0].y)
	var cx := 0.0
	var cz := 0.0
	var cn := 0
	for t in range(verts.size() / 3):
		var i0 := t * 3
		if cols[i0].a > 0.2 and verts[i0].y > best_hi - 3.0:
			cx += verts[i0].x
			cz += verts[i0].z
			cn += 1
	if cn > 0:
		cx /= float(cn)
		cz /= float(cn)
		print("tallest structure top y=%.1f near (%.1f, %.1f)" % [best_hi, cx, cz])
	# classify every vertical face by outwardness about its own cluster centre:
	# cluster by colour only, then compare normal against (tri_centroid - group_centroid)
	for key in groups:
		var g: Array = groups[key]
		if g.size() < 8:
			continue
		var gx := 0.0
		var gz := 0.0
		var gn := 0
		for t in g:
			var i0: int = t * 3
			gx += verts[i0].x
			gz += verts[i0].z
			gn += 1
		gx /= float(gn)
		gz /= float(gn)
		var inward := 0
		var outward := 0
		for t in g:
			var i1: int = t * 3
			var n: Vector3 = norms[i1]
			if absf(n.y) > 0.7:
				continue
			var dir := Vector3(verts[i1].x - gx, 0.0, verts[i1].z - gz)
			if dir.length_squared() < 4.0:
				continue
			if n.dot(dir.normalized()) > 0.2:
				outward += 1
			else:
				inward += 1
		if inward > 0:
			bad += 1
			if bad <= 3:
				print("  INWARD group %s: %d inward vs %d outward, centre (%.0f, %.0f)"
					% [key, inward, outward, gx, gz])
	print("groups with inward-facing walls: %d" % bad)
	quit(1 if bad > 0 else 0)
