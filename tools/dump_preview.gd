extends SceneTree

## Offline dump used by tools/render_preview.py. Not part of the game.

var f := 0
var node: Node = null
var done := false


func _initialize() -> void:
	var scene: PackedScene = load("res://scenes/main.tscn")
	node = scene.instantiate()
	root.add_child(node)


func _process(_delta: float) -> bool:
	f += 1
	if f < 3 or done:
		return false
	done = true
	var w: CityWorld = node.world
	var city: CityData = node.city
	w.set_process(false)
	node.player.set_process(false)
	w.force_lod = 0
	var k0: Vector2i = Vector2i(int(floorf(w.masks.x0 / CityWorld.CHUNK)), int(floorf(w.masks.z0 / CityWorld.CHUNK)))
	var k1: Vector2i = Vector2i(int(floorf((w.masks.x0 + float(w.masks.cols) * CityMasks.CELL) / CityWorld.CHUNK)), int(floorf((w.masks.z0 + float(w.masks.rows) * CityMasks.CELL) / CityWorld.CHUNK)))
	var t0: int = Time.get_ticks_msec()
	for kx in range(k0.x, k1.x + 1):
		for kz in range(k0.y, k1.y + 1):
			w._build_chunk(Vector2i(kx, kz))
	print("DUMP built %d chunks in %d ms" % [w.chunks.size(), Time.get_ticks_msec() - t0])
	var fa: FileAccess = FileAccess.open("res://build/preview.tsv", FileAccess.WRITE)
	fa.store_line("# London on Explore geometry dump")
	for wt in city.water:
		var pts: PackedVector2Array = wt["pts"]
		var tag := "WL" if String(wt["cls"]) == "lake" else "W"
		for i in range(pts.size()):
			fa.store_line("%s\t%s\t%.1f\t%.1f\t%.1f\t%.1f\t%.1f" % [tag, String(wt["name"]), float(wt["width"]), pts[i].x, pts[i].y, CityData.river_level(pts[i].x), 0.0])
	for r in city.roads:
		var pts2: PackedVector2Array = r["pts"]
		var rp := Geo.resample(pts2, 60.0)
		for i in range(rp.size() - 1):
			var a: Vector2 = rp[i]
			var b: Vector2 = rp[i + 1]
			fa.store_line("R\t%s\t%.1f\t%.1f\t%.1f\t%.1f\t%.1f" % [String(r["cls"]), a.x, a.y, b.x, b.y, 0.0])
	for pk in city.parks:
		var ring: PackedVector2Array = pk["ring"]
		for i in range(ring.size()):
			var p1: Vector2 = ring[i]
			var p2: Vector2 = ring[(i + 1) % ring.size()]
			fa.store_line("P\t%s\t%.1f\t%.1f\t%.1f\t%.1f\t%s" % [String(pk["cls"]), p1.x, p1.y, p2.x, p2.y, String(pk["name"])])
	var solids := 0
	for k in w.solid:
		var arr: PackedFloat32Array = w.solid[k]
		var i := 0
		while i + 4 < arr.size():
			var x: float = arr[i]
			var z: float = arr[i + 1]
			var top: float = arr[i + 4]
			var h: float = top - w.ground_height(x, z)
			fa.store_line("B\t\t%.1f\t%.1f\t%.1f\t%.1f\t%.1f" % [x, z, arr[i + 2] * 2.0, arr[i + 3] * 2.0, h])
			solids += 1
			i += 5
	print("DUMP solids: %d" % solids)
	for g in range(0, 400):
		for h2 in range(0, 300):
			var xg := w.masks.x0 + float(g) * (float(w.masks.cols) * CityMasks.CELL) / 400.0
			var zg := w.masks.z0 + float(h2) * (float(w.masks.rows) * CityMasks.CELL) / 300.0
			fa.store_line("G\t\t%.1f\t%.1f\t%.3f\t%d\t%.1f" % [xg, zg, w.density_at(xg, zg), w.masks.open_kind(xg, zg), w.ground_height(xg, zg)])
	for p in city.pois:
		fa.store_line("O\t%s\t%.1f\t%.1f\t%.1f\t%.1f\t%s" % [String(p["cls"]), float(p["x"]), float(p["z"]), float(p["h"]), 0.0, String(p["name"])])
	fa.flush()
	print("DUMP wrote res://build/preview.tsv")
	quit()
	return true
