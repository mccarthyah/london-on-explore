@tool
class_name CityMasks
extends RefCounted

## Rasterised fields + a segment index built from CityData. Everything the
## generator asks about a spot on the ground ("how far from the river, is this
## parkland, how urban is it, is a road in the way") is answered here in O(1).
##
## Two grids: a fine 50 m grid for water/open-space so the valley matches the
## drawn river, and a coarse 200 m grid for urban intensity (cheap to build).

const CELL := 50.0
const DENS_CELL := 200.0
const RIVER_CAP := 1100.0
const SEG_CELL := 250.0
const STRIP_REACH := 1500.0

var x0 := 0.0
var z0 := 0.0
var cols := 0
var rows := 0
var dcols := 0
var drows := 0
var river_d: PackedFloat32Array
var water_lvl: PackedFloat32Array
var open_t: PackedByteArray
var dens: PackedFloat32Array
var seg_grid := {}


func build(city: CityData) -> void:
	var nw := Geo.project_xz(CityData.BOUND_WEST, CityData.BOUND_NORTH)
	var se := Geo.project_xz(CityData.BOUND_EAST, CityData.BOUND_SOUTH)
	x0 = nw.x
	z0 = nw.y
	cols = int(ceilf((se.x - nw.x) / CELL)) + 1
	rows = int(ceilf((se.y - nw.y) / CELL)) + 1
	dcols = int(ceilf((se.x - nw.x) / DENS_CELL)) + 2
	drows = int(ceilf((se.y - nw.y) / DENS_CELL)) + 2
	var n := cols * rows
	river_d = PackedFloat32Array()
	river_d.resize(n)
	river_d.fill(RIVER_CAP)
	water_lvl = PackedFloat32Array()
	water_lvl.resize(n)
	water_lvl.fill(240.0)
	open_t = PackedByteArray()
	open_t.resize(n)
	dens = PackedFloat32Array()
	dens.resize(dcols * drows)

	for w in city.water:
		var pts: PackedVector2Array = w["pts"]
		var hw: float = float(w["width"]) * 0.5
		if String(w["cls"]) == "lake":
			_fill_poly(pts, 0, true)
		else:
			_stamp_water(pts, hw)
			_index_line(pts, hw + 34.0)
	for r in city.roads:
		_index_line(r["pts"], _road_half_width(String(r["cls"])) + 7.0)
	for p in city.parks:
		var code := 1
		match String(p["cls"]):
			"campus":
				code = 2
			"airfield":
				code = 3
		_fill_poly(p["ring"], code)
	_fill_density(city)


static func _road_half_width(cls: String) -> float:
	match cls:
		"motorway":
			return 25.0
		"arterial":
			return 14.0
		"rail":
			return 8.0
		"runway":
			return 30.0
		_:
			return 9.0


func _idx(cx: int, cy: int) -> int:
	return cy * cols + cx


func _in(cx: int, cy: int) -> bool:
	return cx >= 0 and cy >= 0 and cx < cols and cy < rows


func _cell_of(x: float, z: float) -> Vector2i:
	return Vector2i(int(floorf((x - x0) / CELL)), int(floorf((z - z0) / CELL)))


func _stamp_water(pts: PackedVector2Array, hw: float) -> void:
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var lvl := CityData.river_level((a.x + b.x) * 0.5)
		var c0 := _cell_of(minf(a.x, b.x) - RIVER_CAP, minf(a.y, b.y) - RIVER_CAP)
		var c1 := _cell_of(maxf(a.x, b.x) + RIVER_CAP, maxf(a.y, b.y) + RIVER_CAP)
		for cx in range(c0.x, c1.x + 1):
			for cy in range(c0.y, c1.y + 1):
				if not _in(cx, cy):
					continue
				var px := x0 + (float(cx) + 0.5) * CELL
				var pz := z0 + (float(cy) + 0.5) * CELL
				var d := maxf(Geo.seg_dist(Vector2(px, pz), a, b) - hw, 0.0)
				var k := _idx(cx, cy)
				if d < river_d[k]:
					river_d[k] = d
					water_lvl[k] = lvl


func _point_in_ring(p: Vector2, ring: PackedVector2Array) -> bool:
	var inside := false
	var n := ring.size()
	if n < 3:
		return false
	var j := n - 1
	for i in range(n):
		var a: Vector2 = ring[i]
		var b: Vector2 = ring[j]
		if (a.y > p.y) != (b.y > p.y):
			if p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x:
				inside = not inside
		j = i
	return inside


func _fill_poly(ring: PackedVector2Array, code: int, as_water: bool = false) -> void:
	if ring.size() < 3:
		return
	var mn := ring[0]
	var mx := ring[0]
	for p in ring:
		mn = Vector2(minf(mn.x, p.x), minf(mn.y, p.y))
		mx = Vector2(maxf(mx.x, p.x), maxf(mx.y, p.y))
	var c0 := _cell_of(mn.x, mn.y)
	var c1 := _cell_of(mx.x, mx.y)
	for cx in range(c0.x, c1.x + 1):
		for cy in range(c0.y, c1.y + 1):
			if not _in(cx, cy):
				continue
			var px := x0 + (float(cx) + 0.5) * CELL
			var pz := z0 + (float(cy) + 0.5) * CELL
			if _point_in_ring(Vector2(px, pz), ring):
				var k := _idx(cx, cy)
				if as_water:
					river_d[k] = 0.0
					water_lvl[k] = CityData.river_level(px)
				elif not as_water and code > open_t[k]:
					open_t[k] = code


func _fill_density(city: CityData) -> void:
	for cx in range(dcols):
		var wx := x0 + (float(cx) + 0.5) * DENS_CELL
		for cy in range(drows):
			var wz := z0 + (float(cy) + 0.5) * DENS_CELL
			var best := 0.0
			for h in city.hubs:
				var dx: float = wx - float(h["x"])
				var dz: float = wz - float(h["z"])
				var r: float = float(h["r"])
				if absf(dx) > r or absf(dz) > r:
					continue
				var d := sqrt(dx * dx + dz * dz)
				if d < r:
					best = maxf(best, float(h["w"]) * pow(1.0 - d / r, 0.55))
			# the built-up plate: London is continuous inside the beltline,
			# tapering hard to nothing in the Greenbelt
			var dc := sqrt(wx * wx + wz * wz)
			if dc < 7000.0:
				best = maxf(best, 0.26 * (1.0 - pow(dc / 7000.0, 2.2)))
			if best < 0.36:
				var v := 1.0 - minf(road_clearance(wx, wz) / 1150.0, 1.0)
				best = maxf(best, v * 0.42)
			dens[cy * dcols + cx] = best


func _index_line(pts: PackedVector2Array, hw: float) -> void:
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		# a segment may straddle several buckets; register it in each
		var k0 := Vector2i(int(floorf(minf(a.x, b.x) / SEG_CELL)) - 1, int(floorf(minf(a.y, b.y) / SEG_CELL)) - 1)
		var k1 := Vector2i(int(floorf(maxf(a.x, b.x) / SEG_CELL)) + 1, int(floorf(maxf(a.y, b.y) / SEG_CELL)) + 1)
		for gx in range(k0.x, k1.x + 1):
			for gy in range(k0.y, k1.y + 1):
				var key := Vector2i(gx, gy)
				var arr = seg_grid.get(key)
				if arr == null:
					arr = []
					seg_grid[key] = arr
				arr.append({"a": a, "b": b, "hw": hw})


func road_clearance(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var best := INF
	var k := Vector2i(int(floorf(x / SEG_CELL)), int(floorf(z / SEG_CELL)))
	for ox in range(-2, 3):
		for oy in range(-2, 3):
			var arr = seg_grid.get(Vector2i(k.x + ox, k.y + oy))
			if arr == null:
				continue
			for s in arr:
				var d: float = Geo.seg_dist(p, s["a"], s["b"]) - float(s["hw"])
				if d < best:
					best = d
	return best


func river_at(x: float, z: float) -> float:
	var fx := (x - x0) / CELL - 0.5
	var fz := (z - z0) / CELL - 0.5
	var cx := int(floorf(fx))
	var cy := int(floorf(fz))
	if cx < 0 or cy < 0 or cx >= cols - 1 or cy >= rows - 1:
		return RIVER_CAP
	var tx := fx - float(cx)
	var tz := fz - float(cy)
	tx = tx * tx * (3.0 - 2.0 * tx)
	tz = tz * tz * (3.0 - 2.0 * tz)
	var a := river_d[_idx(cx, cy)]
	var b := river_d[_idx(cx + 1, cy)]
	var c := river_d[_idx(cx, cy + 1)]
	var d := river_d[_idx(cx + 1, cy + 1)]
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)


func water_level_at(x: float, z: float) -> float:
	var c := _cell_of(x, z)
	if not _in(c.x, c.y):
		return CityData.river_level(x)
	return water_lvl[_idx(c.x, c.y)]


func density_at(x: float, z: float) -> float:
	var fx := (x - x0) / DENS_CELL - 0.5
	var fz := (z - z0) / DENS_CELL - 0.5
	var cx := int(floorf(fx))
	var cy := int(floorf(fz))
	if cx < 0 or cy < 0 or cx >= dcols - 1 or cy >= drows - 1:
		return 0.0
	var tx := clampf(fx - float(cx), 0.0, 1.0)
	var tz := clampf(fz - float(cy), 0.0, 1.0)
	var a := dens[cy * dcols + cx]
	var b := dens[cy * dcols + cx + 1]
	var c := dens[(cy + 1) * dcols + cx]
	var d := dens[(cy + 1) * dcols + cx + 1]
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)


func open_kind(x: float, z: float) -> int:
	var c := _cell_of(x, z)
	if not _in(c.x, c.y):
		return 0
	return int(open_t[_idx(c.x, c.y)])


func in_bounds(x: float, z: float) -> bool:
	var c := _cell_of(x, z)
	return _in(c.x, c.y)
