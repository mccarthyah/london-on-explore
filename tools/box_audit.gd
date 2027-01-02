@tool
extends SceneTree

## Check the front faces Godot actually renders, along with the lighting normals.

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
	# Culling uses vertex order, even when the stored lighting normals look correct.
	var reversed := 0
	for i in range(0, verts.size(), 3):
		var face := Plane(verts[i], verts[i + 1], verts[i + 2]).normal
		if face.dot(norms[i]) < 0.99:
			reversed += 1
	print("faces with winding opposite to lighting normals: %d" % reversed)
	for lod in [0, 1]:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		w._emit_fine_ground(st, 0.0, 0.0, lod)
		var ground: PackedVector3Array = st.commit_to_arrays()[Mesh.ARRAY_VERTEX]
		var area := 0.0
		for i in range(0, ground.size(), 3):
			var ab := ground[i + 1] - ground[i]
			var ac := ground[i + 2] - ground[i]
			area += ac.cross(ab).y * 0.5
		if not is_equal_approx(area, CityWorld.CHUNK * CityWorld.CHUNK):
			print("FAIL LOD %d upward ground coverage: %.1f m²" % [lod, area])
			quit(1)
			return
	# Geo.emit_box emits four wall quads and a roof in sequence. Use each
	# box's own centre since many neighbouring buildings share a colour.
	var boxes := 0
	var bad := 0
	var start := 0
	while start < verts.size():
		var role := cols[start].a
		if role < 0.2 or role > 0.84 or absf(norms[start].y) > 0.001:
			start += 3
			continue
		if start + 30 > verts.size():
			print("FAIL incomplete box at vertex %d" % start)
			quit(1)
			return
		var centre := Vector3.ZERO
		for i in range(start, start + 24):
			centre += verts[i] / 24.0
		for i in range(start, start + 30, 3):
			var face := Plane(verts[i], verts[i + 1], verts[i + 2]).normal
			if i < start + 24:
				if absf(face.y) > 0.001 or face.dot(verts[i] - centre) <= 0.0:
					bad += 1
			elif face.y < 0.99 or absf(cols[i].a - CityWorld.ROOF) > 0.01:
				bad += 1
		boxes += 1
		start += 30
	print("building boxes: %d, invalid wall or roof faces: %d" % [boxes, bad])
	quit(1 if boxes == 0 or bad > 0 or reversed > 0 else 0)
