extends SceneTree

var f := 0
var node: Node = null


func _initialize() -> void:
	var scene: PackedScene = load("res://scenes/main.tscn")
	node = scene.instantiate()
	root.add_child(node)


func _process(_delta: float) -> bool:
	f += 1
	if f < 260:
		return false
	var w = node.world
	var verts := 0
	var chunks_with_mesh := 0
	for k in w.chunks:
		var mi: MeshInstance3D = w.chunks[k]
		if mi.mesh != null and mi.mesh.get_surface_count() > 0:
			verts += mi.mesh.surface_get_array_len(0)
			chunks_with_mesh += 1
	print("SMOKE chunks built: %d (want %d, %d with mesh)" % [w.chunks.size(), w._want, chunks_with_mesh])
	print("SMOKE chunk verts: %d   solids: %d" % [verts, w.solid.values().reduce(func(a, b): return a + b.size(), 0) / 5.0])
	var wm = w.water_mi.mesh
	print("SMOKE water verts: %d" % (wm.surface_get_array_len(0) if wm != null and wm.get_surface_count() > 0 else -1))
	var bm = w.base_mi.mesh
	print("SMOKE base verts: %d" % (bm.surface_get_array_len(0) if bm != null and bm.get_surface_count() > 0 else -1))
	var probes := {
		"downtown": Vector2(0.0, -100.0),
		"river at forks": Vector2(-620.0, 470.0),
		"western": Vector2(-2200.0, -3000.0),
		"airport": Vector2(8000.0, -4900.0),
		"greenbelt west": Vector2(-9000.0, 1200.0),
		"401 south": Vector2(-100.0, 4200.0),
	}
	for name in probes:
		var p: Vector2 = probes[name]
		print("  %-16s ground=%7.1f  river_d=%7.1f  dens=%.2f  open=%d" % [name, w.ground_height(p.x, p.y), w.masks.river_at(p.x, p.y), w.density_at(p.x, p.y), w.masks.open_kind(p.x, p.y)])
	print("SMOKE coverage %.2f" % w.coverage())
	print("SMOKE district=%s street=%s" % [node.district_name(Vector3.ZERO), node.street_name(Vector3(0.0, 0.0, 0.0))])
	quit()
	return true
