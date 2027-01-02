@tool
class_name CityWorld
extends Node3D

## Streams the city: a coarse world plate, one water mesh, and 500 m chunks of
## merged, vertex-coloured geometry (ground + streets + buildings + trees) so a
## whole district costs one draw call. Built without threads so the nothreads
## web export works.

const PAVED := 0.08
const ROOF := 0.14
const FOLIAGE := 0.04
const PROP := 0.10
const DECAL := 0.02
# unit-ish direction shadows fall, for the baked drop quads: the default clock
# puts the sun in the west, so contact shadows stretch east and slightly south
const SUN_OFF := Vector2(0.72, 0.34)
const CHUNK := 500.0
const RADIUS := 6
const GROUND_CELLS := 14
const FAR_LOD := 4
const BATCH := 2

var city: CityData
var masks: CityMasks
var mat_city: ShaderMaterial
var mat_water: ShaderMaterial
var chunks := {}
var solid := {}
var night := 0.0
var focus := Vector3.ZERO
var water_mi: MeshInstance3D
var base_mi: MeshInstance3D
var _road_buckets := {}
var _poi_buckets := {}
var _pending: Array = []
var force_lod := -1
var _want := 0

signal chunk_built(have: int, want: int)


func setup(c: CityData) -> void:
	city = c
	masks = CityMasks.new()
	masks.build(city)
	mat_city = ShaderMaterial.new()
	mat_city.shader = load("res://shaders/building.gdshader")
	mat_water = ShaderMaterial.new()
	mat_water.shader = load("res://shaders/water.gdshader")
	_bucket_roads()
	_bucket_pois()
	_build_base()
	_build_water()


# ---------------------------------------------------------------- heights

func ground_height(x: float, z: float) -> float:
	var h := 250.0
	h += -x * 0.0011
	if z < 0.0:
		h += -z * 0.00045
	h += Geo.fbm(x, z, 11) * 3.2
	var rd := masks.river_at(x, z)
	if rd < 900.0:
		var t := 1.0 - rd / 900.0
		t = t * t * (3.0 - 2.0 * t)
		var bed := masks.water_level_at(x, z) - 2.9
		h = lerpf(h, bed, t * 0.95)
	return h


func surface_y(x: float, z: float) -> float:
	## Roadbed height: drapes on the ground but bridges/embanks the river.
	var h := ground_height(x, z)
	var rd := masks.river_at(x, z)
	if rd < 150.0:
		h = maxf(h, masks.water_level_at(x, z) + 2.8)
	return h


func water_level_at(x: float, z: float) -> float:
	return masks.water_level_at(x, z)


func river_at(x: float, z: float) -> float:
	return masks.river_at(x, z)


func density_at(x: float, z: float) -> float:
	return masks.density_at(x, z)


func set_night(v: float) -> void:
	night = v
	mat_city.set_shader_parameter("night", v)
	mat_water.set_shader_parameter("night", v)


func height_callable() -> Callable:
	return Callable(self, "_elev_cb")


func _elev_cb(p: Vector2) -> float:
	return ground_height(p.x, p.y)


func road_callable() -> Callable:
	return Callable(self, "_road_cb")


func _road_cb(p: Vector2) -> float:
	return surface_y(p.x, p.y)


# ---------------------------------------------------------------- buckets

func _key(x: float, z: float) -> Vector2i:
	return Vector2i(int(floorf(x / CHUNK)), int(floorf(z / CHUNK)))


func _bucket_roads() -> void:
	for r in city.roads:
		var cls := String(r["cls"])
		var hw := masks._road_half_width(cls)
		var src: PackedVector2Array = r["pts"]
		var pts := Geo.resample(src, 46.0)
		for i in range(pts.size() - 1):
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var mid := (a + b) * 0.5
			var k := _key(mid.x, mid.y)
			var arr = _road_buckets.get(k)
			if arr == null:
				arr = []
				_road_buckets[k] = arr
			arr.append({"a": a, "b": b, "hw": hw, "cls": cls, "name": String(r["name"])})


func _bucket_pois() -> void:
	for p in city.pois:
		var k := _key(float(p["x"]), float(p["z"]))
		var arr = _poi_buckets.get(k)
		if arr == null:
			arr = []
			_poi_buckets[k] = arr
		arr.append(p)


# ---------------------------------------------------------------- base plate

func _build_base() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := 1000.0
	var x0 := Geo.project_xz(CityData.BOUND_WEST, 0.0).x - 6000.0
	var x1 := Geo.project_xz(CityData.BOUND_EAST, 0.0).x + 6000.0
	var z0 := Geo.project_xz(0.0, CityData.BOUND_NORTH).y - 6000.0
	var z1 := Geo.project_xz(0.0, CityData.BOUND_SOUTH).y + 6000.0
	var nx := int((x1 - x0) / step)
	var nz := int((z1 - z0) / step)
	var hgt := PackedFloat32Array()
	hgt.resize((nx + 1) * (nz + 1))
	var cols2: Array = []
	for iz in range(nz + 1):
		for ix in range(nx + 1):
			var wx := x0 + float(ix) * step
			var wz := z0 + float(iz) * step
			hgt[iz * (nx + 1) + ix] = ground_height(wx, wz) - 1.8
			cols2.append(_ground_color(wx, wz))
	for ix in range(nx):
		for iz in range(nz):
			var q := iz * (nx + 1) + ix
			var a := Vector3(x0 + float(ix) * step, hgt[q], z0 + float(iz) * step)
			var b := Vector3(x0 + float(ix + 1) * step, hgt[q + 1], z0 + float(iz) * step)
			var c := Vector3(x0 + float(ix + 1) * step, hgt[q + (nx + 1) + 1], z0 + float(iz + 1) * step)
			var d := Vector3(x0 + float(ix) * step, hgt[q + (nx + 1)], z0 + float(iz + 1) * step)
			var cc: Color = cols2[q]
			Geo.emit_quad(st, a, b, c, d, cc)
	var mesh := st.commit()
	base_mi = MeshInstance3D.new()
	base_mi.mesh = mesh
	if mesh != null:
		mesh.surface_set_material(0, mat_city)
	base_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(base_mi)


func _ground_color(x: float, z: float) -> Color:
	# alpha 0 = "plain surface" for the city shader; without this the whole
	# landscape would be shaded as a windowed facade
	var c := _ground_base(x, z, _paved_tier(x, z))
	c.a = 0.0
	return c


func _ground_base(x: float, z: float, tier: int = 3) -> Color:
	# Albedo here is deliberately dark and saturated: the sun hits ~1.45 and the
	# tonemapper lifts the mids, so anything above ~0.30 renders as pale grey.
	# `tier` is the chunk's paved-proximity raster: 0 carriageway, 1 sidewalk,
	# 2 lot frontage, 3 block interior. Colour by surface type, not by noise, so the
	# street grid is legible from altitude - that is what "ground is still just grey"
	# was really about: the old code returned one grey for all urban land.
	var kind := masks.open_kind(x, z)
	var rd := masks.river_at(x, z)
	var d := masks.density_at(x, z)
	var nz := Geo.noise(x, z, 130.0, 41)
	var nz2 := Geo.noise(x, z, 34.0, 7)
	# parcel identity: a block is either parking, lawn, gravel or hardstanding, and it
	# stays that way across the whole block instead of flickering per pixel
	var pk := Geo.hash2(int(floorf(x / 62.0)), int(floorf(z / 62.0)), 17)
	var pk2 := Geo.hash2(int(floorf(x / 62.0)), int(floorf(z / 62.0)), 89)
	if kind == 3:
		# institutional / industrial land: concrete yards, not grey void
		var yard := Color(0.225, 0.22, 0.205).lerp(Color(0.15, 0.155, 0.17), pk * 0.8)
		if tier == 1:
			return Color(0.26, 0.255, 0.235)
		if tier == 0:
			return yard.darkened(0.3)
		return yard.lerp(Color(0.12, 0.125, 0.14), 0.35 * pk2)
	if kind == 2 or kind == 1:
		# parkland and greenbelt: mown field with lighter fairway bands
		var g := Color(0.09, 0.19, 0.075).lerp(Color(0.16, 0.29, 0.11), nz * 0.5 + 0.5)
		var stripe := 0.5 + 0.5 * sin((x + z * 0.35) / 9.0)
		g = g.lerp(Color(0.20, 0.31, 0.14), 0.22 * stripe)
		if tier == 1:
			return g.lerp(Color(0.27, 0.26, 0.24), 0.75)
		if pk2 > 0.86:
			return g.lerp(Color(0.24, 0.22, 0.17), 0.55)  # ballfield, car park
		return g
	if rd < 34.0:
		return Color(0.20, 0.17, 0.11).lerp(Color(0.13, 0.12, 0.09), nz2 * 0.5 + 0.5)
	if rd < 260.0:
		return Color(0.07, 0.16, 0.06).lerp(Color(0.15, 0.27, 0.10), nz * 0.5 + 0.5)
	if d < 0.05:
		# farmland: real parcel lines, so the horizon is a quilt not a plain
		var fields := [
			Color(0.21, 0.20, 0.10), Color(0.13, 0.22, 0.09), Color(0.27, 0.25, 0.14),
			Color(0.11, 0.19, 0.08), Color(0.20, 0.17, 0.11), Color(0.16, 0.24, 0.11),
		]
		var fx := int(floorf(x / 240.0))
		var fz := int(floorf(z / 190.0))
		var f: Color = fields[int(Geo.hash2(fx, fz, 91) * 5.99)]
		if Geo.hash2(fx, fz, 5) > 0.72:
			f = f.lerp(Color(0.08, 0.17, 0.07), 0.8)  # hedge / treeline
		return f.lerp(Color(0.13, 0.21, 0.10), nz * 0.25 + 0.15)
	if d < 0.30:
		# fringe subdivision: big lawns, driveway aprons, cul-de-sac asphalt
		var rb := Geo.hash2(int(floorf(x / 220.0)), int(floorf(z / 220.0)), 23)
		var lawn := Color(0.105, 0.20, 0.095).lerp(Color(0.185, 0.245, 0.15), rb * 0.6 + nz * 0.2)
		if tier == 1:
			return lawn.lerp(Color(0.27, 0.265, 0.245), 0.8)
		if tier == 0:
			return Color(0.115, 0.115, 0.13)
		if tier == 2 and pk > 0.45:
			return lawn.lerp(Color(0.16, 0.16, 0.175), 0.7)  # driveway
		return lawn
	# urban blocks: sidewalk, then a mix of parking, lawn and hardstanding lots
	var lot := Color(0.145, 0.145, 0.135)
	if pk > 0.62:
		lot = Color(0.125, 0.125, 0.145)  # asphalt parking, often with paint
		if pk2 > 0.7:
			lot = lot.lerp(Color(0.30, 0.29, 0.22), 0.18)
	elif pk > 0.30:
		lot = Color(0.12, 0.20, 0.10)  # garden and yard
	else:
		lot = Color(0.205, 0.195, 0.175)  # concrete, gravel, service yard
	if tier == 0:
		return Color(0.105, 0.105, 0.118)
	if tier == 1:
		return Color(0.255, 0.25, 0.23)
	if tier == 2:
		return lot.lerp(Color(0.25, 0.245, 0.225), 0.3)
	return lot.lerp(Color(0.16, 0.23, 0.14), nz2 * 0.18)


# ---------------------------------------------------------------- water

func _build_water() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for w in city.water:
		var pts: PackedVector2Array = w["pts"]
		var hw: float = float(w["width"]) * 0.5
		var cls := String(w["cls"])
		if cls == "lake":
			_emit_lake(st, pts, hw)
			continue
		var rp := Geo.resample(pts, 55.0)
		Geo.emit_ribbon(st, rp, Callable(self, "_water_bank_cb"), hw + 11.0, 0.0, Color(0.52, 0.50, 0.40, 0.75))
		Geo.emit_ribbon(st, rp, Callable(self, "_water_top_cb"), hw, 0.35, Color(1.0, 1.0, 1.0, 0.0))
	var mesh := st.commit()
	water_mi = MeshInstance3D.new()
	water_mi.mesh = mesh
	if mesh != null:
		mesh.surface_set_material(0, mat_water)
	water_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water_mi)


func _water_top_cb(p: Vector2) -> float:
	return CityData.river_level(p.x)


func _water_bank_cb(p: Vector2) -> float:
	return CityData.river_level(p.x) - 1.1


func _emit_lake(st: SurfaceTool, ring: PackedVector2Array, _hw: float) -> void:
	if ring.size() < 3:
		return
	var c := Vector2.ZERO
	for p in ring:
		c += p
	c /= float(ring.size())
	for i in range(ring.size()):
		var a: Vector2 = ring[i]
		var b: Vector2 = ring[(i + 1) % ring.size()]
		if (a - c).cross(b - c) < 0.0:
			var tmp := a
			a = b
			b = tmp
		var col := Color(0.72, 0.80, 0.66, 0.35)
		Geo.emit_tri(st, Vector3(c.x, CityData.river_level(c.x) + 0.2, c.y), Vector3(a.x, CityData.river_level(a.x) + 0.2, a.y), Vector3(b.x, CityData.river_level(b.x) + 0.2, b.y), col)


# ---------------------------------------------------------------- streaming

func set_focus(p: Vector3) -> void:
	focus = p


func _process(_delta: float) -> void:
	var k := _key(focus.x, focus.z)
	_pending.clear()
	_want = 0
	var r2 := float(RADIUS * RADIUS)
	for ox in range(-RADIUS, RADIUS + 1):
		for oz in range(-RADIUS, RADIUS + 1):
			var dd := float(ox * ox + oz * oz)
			if dd > r2:
				continue
			var key := Vector2i(k.x + ox, k.y + oz)
			_want += 1
			if not chunks.has(key):
				_pending.append([dd, key])
	_pending.sort_custom(func(a, b) -> bool: return float(a[0]) < float(b[0]))
	var budget := BATCH
	for e in _pending:
		if budget <= 0:
			break
		_build_chunk(e[1])
		budget -= 1
	var drop := float((RADIUS + 2) * (RADIUS + 2))
	for key in chunks.keys():
		var dx := float(key.x - k.x)
		var dz := float(key.y - k.y)
		if dx * dx + dz * dz > drop:
			var mi: MeshInstance3D = chunks[key]
			chunks.erase(key)
			solid.erase(key)
			mi.queue_free()
	chunk_built.emit(clampi(chunks.size(), 0, _want), _want)


# ---------------------------------------------------------------- chunks

func _lod(ox: float, oz: float) -> int:
	if force_lod >= 0:
		return force_lod
	var k := _key(focus.x, focus.z)
	var ck := _key(ox + CHUNK * 0.5, oz + CHUNK * 0.5)
	var d: int = maxi(absi(ck.x - k.x), absi(ck.y - k.y))
	if d > FAR_LOD:
		return 1
	return 0


# A 20 m raster of "how close is the nearest paved surface", built once per chunk
# from the exact same street geometry the ribbons use. This is what makes the ground
# stop looking like one grey sheet: land colour is chosen by frontage vs block
# interior vs sidewalk, so blocks read as blocks from 100 m up.
const GN := 25
const GS := CHUNK / float(GN)
var _paved: PackedFloat32Array = PackedFloat32Array()


func _raster_reset() -> void:
	_paved.resize(GN * GN)
	for i in range(_paved.size()):
		_paved[i] = 3.0


func _raster_mark(ax: float, az: float, bx: float, bz: float, hw: float) -> void:
	var reach := hw + 22.0
	var i0 := clampi(int((minf(ax, bx) - reach) / GS), 0, GN - 1)
	var i1 := clampi(int((maxf(ax, bx) + reach) / GS), 0, GN - 1)
	var j0 := clampi(int((minf(az, bz) - reach) / GS), 0, GN - 1)
	var j1 := clampi(int((maxf(az, bz) + reach) / GS), 0, GN - 1)
	for ii in range(i0, i1 + 1):
		for jj in range(j0, j1 + 1):
			var px := (float(ii) + 0.5) * GS
			var pz := (float(jj) + 0.5) * GS
			var d := Geo.seg_dist(Vector2(px, pz), Vector2(ax, az), Vector2(bx, bz)) - hw
			var q := jj * GN + ii
			var tier := 3.0
			if d < 1.0:
				tier = 0.0
			elif d < 6.0:
				tier = 1.0
			elif d < 17.0:
				tier = 2.0
			if tier < _paved[q]:
				_paved[q] = tier


func _paved_tier(x: float, z: float) -> int:
	# x, z are world coords; _paved covers the current chunk only. The global base
	# sheet is built before any chunk raster exists, so treat "no raster" as interior.
	if _paved.size() != GN * GN:
		return 3
	var ix := int(floorf((x - _ras_ox) / GS))
	var iz := int(floorf((z - _ras_oz) / GS))
	if ix < 0 or iz < 0 or ix >= GN or iz >= GN:
		return 3
	return int(_paved[iz * GN + ix])


var _ras_ox := 0.0
var _ras_oz := 0.0


func _raster_prepass(ox: float, oz: float, k: Vector2i, d0: float) -> void:
	_ras_ox = ox
	_ras_oz = oz
	_raster_reset()
	var arr = _road_buckets.get(k)
	if arr != null:
		for st_ in arr:
			var a: Vector2 = st_["a"]
			var b: Vector2 = st_["b"]
			var hw: float = float(st_["hw"])
			_raster_mark(a.x - ox, a.y - oz, b.x - ox, b.y - oz, hw)
	var sp := _grid_spacing(maxf(d0, masks.density_at(ox + CHUNK * 0.5, oz + CHUNK * 0.5)))
	if sp > 0.0:
		var hw2 := 5.5 if sp < 230.0 else 4.5
		var i0 := int(floorf(ox / sp))
		var j0 := int(floorf(oz / sp))
		var n := int(ceilf(CHUNK / sp)) + 1
		for ii in range(n + 1):
			var lz := float(j0 + ii) * sp - oz
			_raster_mark(-20.0, lz, CHUNK + 20.0, lz, hw2)
		for jj in range(n + 1):
			var lx := float(i0 + jj) * sp - ox
			_raster_mark(lx, -20.0, lx, CHUNK + 20.0, hw2)


func _build_chunk(k: Vector2i) -> void:
	var ox := float(k.x) * CHUNK
	var oz := float(k.y) * CHUNK
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var boxes := PackedFloat32Array()
	var lod := _lod(ox, oz)
	_emit_strips(st, k)
	var d0 := masks.density_at(ox + CHUNK * 0.5, oz + CHUNK * 0.5)
	_raster_prepass(ox, oz, k, d0)
	_emit_fine_ground(st, ox, oz, lod)
	if d0 > 0.045:
		_emit_blocks(st, ox, oz, d0, boxes, lod)
	_emit_pois(st, k, boxes)
	_emit_greenery(st, ox, oz, d0, lod)
	_emit_lamps(st, ox, oz, lod)
	var mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	if mesh != null and mesh.get_surface_count() > 0:
		mesh.surface_set_material(0, mat_city)
	# only the near field casts: one 2048 atlas over ~9 LOD-0 chunks is cheap,
	# the whole city casting is not
	mi.cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON if lod == 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)
	add_child(mi)
	chunks[k] = mi
	solid[k] = boxes


func _emit_fine_ground(st: SurfaceTool, ox: float, oz: float, lod: int) -> void:
	# Divide the full chunk so neither detail level leaves a strip of bare base.
	var n := GROUND_CELLS if lod == 0 else GROUND_CELLS / 2
	var step := CHUNK / float(n)
	for ix in range(n):
		for iz in range(n):
			var x0 := ox + float(ix) * step
			var z0 := oz + float(iz) * step
			var pts: Array = []
			for o in [[0.0, 0.0], [step, 0.0], [step, step], [0.0, step]]:
				var px: float = x0 + float(o[0])
				var pz: float = z0 + float(o[1])
				pts.append(Vector3(px, ground_height(px, pz) + 0.02, pz))
			var c := _ground_color(x0 + step * 0.5, z0 + step * 0.5)
			Geo.emit_quad(st, pts[0], pts[1], pts[2], pts[3], c)


func _emit_strips(st: SurfaceTool, k: Vector2i) -> void:
	var arr = _road_buckets.get(k)
	if arr == null:
		return
	for s: Dictionary in arr:
		var cls := String(s["cls"])
		var hw: float = float(s["hw"])
		var a: Vector2 = s["a"]
		var b: Vector2 = s["b"]
		var col := Color(0.10, 0.10, 0.12, 0.0)
		var verge := 3.2
		match cls:
			"motorway":
				col = Color(0.09, 0.09, 0.11, 0.0)
				verge = 7.0
			"arterial":
				col = Color(0.11, 0.11, 0.13, 0.0)
				verge = 5.5
			"rail":
				col = Color(0.19, 0.16, 0.13, 0.0)
				verge = 3.0
			"runway":
				col = Color(0.30, 0.31, 0.33, 0.0)
				verge = 9.0
			_:
				col = Color(0.13, 0.13, 0.15, 0.0)
		var pair := PackedVector2Array([a, b])
		# alpha 0.08 = "paved" for the city shader, which gives asphalt/concrete a
		# grain and patchy tar sheen instead of the grass speckle used at 0.0
		col.a = PAVED
		# the pale shoulder ribbon is what makes a road legible from 300 m up
		Geo.emit_ribbon(st, pair, Callable(self, "road_callable_cb"), hw + verge, 0.045, Color(0.31, 0.29, 0.24, PAVED))
		Geo.emit_ribbon(st, pair, Callable(self, "road_callable_cb"), hw, 0.09, col)
		if cls == "motorway" or cls == "arterial":
			Geo.emit_ribbon(st, pair, Callable(self, "road_callable_cb"), 0.7, 0.13, Color(0.66, 0.62, 0.40, PAVED))
		if cls == "rail":
			Geo.emit_ribbon(st, pair, Callable(self, "road_callable_cb"), hw + 3.5, 0.04, Color(0.28, 0.26, 0.22, PAVED))
		if lod_want_car(cls, a, b):
			_emit_car(st, a, b)


func road_callable_cb(p: Vector2) -> float:
	return surface_y(p.x, p.y)


func lod_want_car(cls: String, _a: Vector2, _b: Vector2) -> bool:
	return (cls == "arterial" or cls == "motorway") and Geo.hash2(int(_a.x), int(_a.y), 3) > 0.72


func _emit_car(st: SurfaceTool, a: Vector2, b: Vector2) -> void:
	var t := 0.5
	var p := a.lerp(b, t)
	if masks.road_clearance(p.x, p.y) > 11.0:
		return
	# seat on the pavement, not on surface_y(): surface_y includes building roofs, so a
	# car placed beside a tall box floated several metres above the street
	var y := float(road_callable_cb(p)) + 0.55
	var dir := (b - a).normalized()
	var nrm := Vector2(-dir.y, dir.x) * 1.1
	var side := 1.0 if Geo.hash2(int(a.x), int(a.y), 8) > 0.5 else -1.0
	var c := Vector3(p.x + nrm.x * side, y, p.y + nrm.y * side)
	var cols := [
		Color(0.55, 0.12, 0.12, PROP), Color(0.75, 0.75, 0.78, PROP), Color(0.15, 0.16, 0.20, PROP),
		Color(0.20, 0.30, 0.45, PROP), Color(0.62, 0.60, 0.55, PROP),
	]
	var col: Color = cols[int(Geo.hash2(int(a.x * 0.1), int(a.y * 0.1), 23) * 4.99)]
	var ang := atan2(dir.x, dir.y)
	Geo.emit_box(st, c.x, c.z, y - 0.7, y + 0.35, 2.0, 4.6, col, col, ang)


func _shadow_quad(st: SurfaceTool, x: float, z: float, w: float, d: float, h: float) -> void:
	## Baked drop shadow. Deliberately not a shadow map: the GL Compatibility
	## renderer is what ships to phones, and a flat dark polygon is free, exact,
	## and works everywhere. Length and offset scale with height so a tower throws
	## a long blade and a bungalow only a skirt.
	if h < 2.0:
		return
	var stretch := minf(h * 0.5, 54.0)
	var off := SUN_OFF * stretch
	var y := ground_height(x, z) + 0.12
	var col := Color(0.05, 0.055, 0.062, DECAL)
	var hw := w * 0.60
	var hd := d * 0.60
	Geo.emit_quad(st,
		Vector3(x - hw, y, z - hd),
		Vector3(x + hw, y, z - hd),
		Vector3(x + hw + off.x, y, z + hd + off.y),
		Vector3(x - hw + off.x, y, z + hd + off.y), col)


func _emit_lamps(st: SurfaceTool, ox: float, oz: float, lod: int) -> void:
	## Street lamps along the grid. Their heads carry the self-lit role code so
	## the city glows at night without any real light sources (web-friendly).
	if lod == 2:
		return
	var sp := _grid_spacing(masks.density_at(ox + CHUNK * 0.5, oz + CHUNK * 0.5))
	if sp <= 0.0 or sp > 220.0:
		return
	var post := Color(0.16, 0.16, 0.17, PROP)
	var head := Color(1.0, 0.78, 0.42, 0.94)
	var i0 := int(floorf(ox / sp))
	var j0 := int(floorf(oz / sp))
	var n := int(ceilf(CHUNK / sp)) + 1
	for ii in range(n):
		for jj in range(n):
			if (ii + jj) % 2 == 1:
				continue
			var px := float(i0 + ii) * sp + 9.0
			var pz := float(j0 + jj) * sp + sp * 0.5 - 9.0
			if masks.river_at(px, pz) < 44.0:
				continue
			if masks.open_kind(px, pz) != 0 or masks.density_at(px, pz) < 0.16:
				continue
			var y := surface_y(px, pz)
			var h := 8.2
			Geo.emit_box(st, px, pz, y, y + h, 0.5, 0.5, post, post)
			Geo.emit_box(st, px, pz, y + h, y + h + 0.9, 2.6, 1.1, post, post)
			Geo.emit_box(st, px + 1.0, pz, y + h - 0.1, y + h + 0.55, 1.5, 0.9, head, head)


func _grid_spacing(d: float) -> float:
	if d > 0.78:
		return 140.0
	if d > 0.46:
		return 168.0
	if d > 0.155:
		return 210.0
	if d > 0.055:
		return 300.0
	return 0.0


func _emit_blocks(st: SurfaceTool, ox: float, oz: float, d0: float, boxes: PackedFloat32Array, lod: int) -> void:
	var sp := _grid_spacing(d0)
	if sp <= 0.0:
		return
	_emit_local_streets(st, ox, oz, sp)
	var i0 := int(floorf(ox / sp))
	var j0 := int(floorf(oz / sp))
	var n := int(ceilf(CHUNK / sp)) + 1
	for ii in range(n):
		for jj in range(n):
			var bx := float(i0 + ii) * sp
			var bz := float(j0 + jj) * sp
			_emit_lot(st, bx, bz, sp, boxes, lod)


func _emit_local_streets(st: SurfaceTool, ox: float, oz: float, sp: float) -> void:
	var col := Color(0.12, 0.12, 0.14, 0.0) if sp < 230.0 else Color(0.22, 0.20, 0.17, 0.0)
	var hw := 5.5 if sp < 230.0 else 4.5
	var i0 := int(floorf(ox / sp))
	var j0 := int(floorf(oz / sp))
	var n := int(ceilf(CHUNK / sp)) + 1
	for ii in range(n + 1):
		var lz := float(j0 + ii) * sp
		for s in range(10):
			_street_seg(st, ox + float(s) * CHUNK / 10.0, lz, ox + float(s + 1) * CHUNK / 10.0, lz, hw, col)
	for jj in range(n + 1):
		var lx := float(i0 + jj) * sp
		for s in range(10):
			_street_seg(st, lx, oz + float(s) * CHUNK / 10.0, lx, oz + float(s + 1) * CHUNK / 10.0, hw, col)


func _street_seg(st: SurfaceTool, ax: float, az: float, bx: float, bz: float, hw: float, col: Color) -> void:
	# fade the grid out towards the Greenbelt instead of stopping on a chunk edge
	if masks.density_at((ax + bx) * 0.5, (az + bz) * 0.5) < 0.07:
		return
	if masks.river_at((ax + bx) * 0.5, (az + bz) * 0.5) < 42.0:
		return
	var pair := PackedVector2Array([Vector2(ax, az), Vector2(bx, bz)])
	var cb := Callable(self, "road_callable_cb")
	var paved := col
	paved.a = PAVED
	Geo.emit_ribbon(st, pair, cb, hw + 3.0, 0.04, Color(0.28, 0.26, 0.22, PAVED))
	Geo.emit_ribbon(st, pair, cb, hw, 0.075, paved)


func _emit_lot(st: SurfaceTool, bx: float, bz: float, sp: float, boxes: PackedFloat32Array, lod: int) -> void:
	var cx := bx + sp * 0.5
	var cz := bz + sp * 0.5
	if not masks.in_bounds(cx, cz):
		return
	if masks.open_kind(cx, cz) != 0:
		return
	var rd := masks.river_at(cx, cz)
	if rd < 46.0:
		return
	var d := masks.density_at(cx, cz)
	if d < 0.05:
		return
	if rd < 190.0 and d < 0.85:
		return
	if masks.road_clearance(cx, cz) < 10.0:
		return
	var r1 := Geo.hash2(int(floorf(bx / sp)), int(floorf(bz / sp)), 3)
	var r2 := Geo.hash2(int(floorf(bx / sp)), int(floorf(bz / sp)), 71)
	var r3 := Geo.hash2(int(floorf(bx / sp)), int(floorf(bz / sp)), 199)
	if d > 0.78:
		_emit_towers(st, cx, cz, sp, r1, r2, r3, d, boxes)
	elif d > 0.46:
		_emit_midrise(st, bx, bz, sp, r1, r2, boxes, lod)
	elif d > 0.155:
		_emit_rows(st, bx, bz, sp, r1, boxes, lod)
	else:
		_emit_fringe(st, cx, cz, sp, r1, r2, r3, boxes)


func _emit_towers(st: SurfaceTool, cx: float, cz: float, sp: float, r1: float, r2: float, r3: float, d: float, boxes: PackedFloat32Array) -> void:
	## Downtown massing. The old numbers are why close-up looked wrong: 104 m plus a
	## 1.35x bonus put 160 m monoliths over a city whose tallest building is about 80 m,
	## and a podium 1.75x the tower footprint merged every tower into its neighbour so a
	## whole block read as one poured-concrete slab. Now: 3-6 storey podium, 6-15 storey
	## tower, about one site in fifteen allowed a landmark height, and a parapet lip so a
	## flat roof has an edge instead of a knife line.
	var count := 3 if r3 > 0.5 else 2
	for i in range(count):
		var jx := (Geo.hash2(int(cx) + i * 37, int(cz), 7) - 0.5) * maxf(sp - 96.0, 8.0)
		var jz := (Geo.hash2(int(cz) + i * 53, int(cx), 11) - 0.5) * maxf(sp - 96.0, 8.0)
		var px := cx + jx
		var pz := cz + jz
		if masks.river_at(px, pz) < 44.0 or masks.road_clearance(px, pz) < 8.0:
			continue
		var hh := Geo.hash2(int(px), int(pz), 23)
		var tw := lerpf(18.0, 34.0, r1)
		var td := lerpf(16.0, 30.0, r2)
		var th := lerpf(16.0, 38.0, pow(hh, 1.3))
		if hh > 0.935:
			th = lerpf(44.0, 62.0, (hh - 0.935) / 0.065)
		th = minf(th, 64.0)
		var y := ground_height(px, pz)
		var podium := lerpf(4.0, 9.0, r2)
		var stone := Geo.hash2(int(px * 0.7), int(pz * 0.7), 31) > 0.62
		var wall := Color(0.50, 0.56, 0.60, 0.66) if not stone else Color(0.58, 0.55, 0.48, 0.36)
		var pw := minf(tw * 1.14, 54.0)
		var pd := minf(td * 1.10, 48.0)
		Geo.emit_box(st, px, pz, y - 9.0, y + podium, pw, pd, Color(0.42, 0.41, 0.39, 0.36), Color(0.33, 0.33, 0.34, ROOF))
		Geo.emit_box(st, px, pz, y + podium - 0.4, y + podium + th, tw, td, wall, Color(0.30, 0.31, 0.33, ROOF))
		Geo.emit_box(st, px, pz, y + podium + th - 0.7, y + podium + th + 0.9, tw + 1.1, td + 1.1, wall.darkened(0.16), Color(0.30, 0.31, 0.33, ROOF))
		_shadow_quad(st, px, pz, pw, pd, podium + th)
		# rooftop plant: one to three housings, which is what a flat roof is actually
		# covered with and the main thing that reads as "building" from above
		var nh := 1 + int(r1 * 2.2)
		for hi_i in range(nh):
			var bx := px + (Geo.hash2(int(px) + hi_i * 13, int(pz), 41) - 0.5) * tw * 0.5
			var bz := pz + (Geo.hash2(int(pz) + hi_i * 17, int(px), 43) - 0.5) * td * 0.5
			var bh := lerpf(1.2, 3.2, Geo.hash2(int(bx), int(bz), 47))
			Geo.emit_box(st, bx, bz, y + podium + th - 0.2, y + podium + th + bh,
				lerpf(2.6, 6.5, r2), lerpf(2.2, 5.0, r1), Color(0.36, 0.36, 0.38, ROOF), Color(0.30, 0.30, 0.32, ROOF))
		_boxes_add(boxes, px, pz, pw, pd, y + podium + th + 1.0)


func _emit_midrise(st: SurfaceTool, bx: float, bz: float, sp: float, r1: float, r2: float, boxes: PackedFloat32Array, lod: int) -> void:
	var count := 2 + int(r1 * 2.2)
	for c in range(count):
		var w := lerpf(26.0, 54.0, Geo.hash2(int(bx + c * 13.0), int(bz), 5))
		var d := lerpf(18.0, 42.0, Geo.hash2(int(bz + c * 17.0), int(bx), 9))
		var h := lerpf(11.0, 30.0, Geo.hash2(int(bx), int(bz + c * 7.0), 33))
		var offx := (Geo.hash2(int(bx + c * 29.0), int(bz), 61) - 0.5) * (sp - w - 22.0)
		var offz := (Geo.hash2(int(bz + c * 31.0), int(bx), 67) - 0.5) * (sp - d - 22.0)
		var px := bx + sp * 0.5 + offx
		var pz := bz + sp * 0.5 + offz
		if masks.river_at(px, pz) < 40.0 or masks.road_clearance(px, pz) < 6.0:
			continue
		var y := ground_height(px, pz)
		var brick := Color(0.46, 0.31, 0.24, 0.36).lerp(Color(0.62, 0.58, 0.52, 0.36), Geo.hash2(int(px), int(pz), 5))
		if lod == 1:
			Geo.emit_box(st, px, pz, y - 5.0, y + h * 0.6, w * 1.5, d * 1.5, brick, Color(0.28, 0.28, 0.30, ROOF))
		else:
			Geo.emit_box(st, px, pz, y - 5.0, y + h, w, d, brick, Color(0.28, 0.28, 0.30, ROOF))
			Geo.emit_box(st, px, pz, y + h - 0.6, y + h + 0.8, w + 0.9, d + 0.9, brick.darkened(0.18), Color(0.28, 0.28, 0.30, ROOF))
			_shadow_quad(st, px, pz, w, d, h)
			Geo.emit_box(st, px, pz, y + h, y + h + 2.2, w * 0.3, d * 0.3, Color(0.4, 0.4, 0.42, ROOF), Color(0.34, 0.34, 0.36, ROOF))
		_boxes_add(boxes, px, pz, w, d, y + h)


func _emit_rows(st: SurfaceTool, bx: float, bz: float, sp: float, r1: float, boxes: PackedFloat32Array, lod: int) -> void:
	## Suburban fabric: houses lined up in rows facing the street on two sides
	## of every block, which is how London's neighbourhoods actually read.
	var centre := Vector2(bx + sp * 0.5, bz + sp * 0.5)
	if masks.density_at(centre.x, centre.y) < 0.10:
		return
	var gap := 31.0 if lod == 0 else 66.0
	var n := int(sp / gap)
	if n < 1:
		n = 1
	for side in range(2):
		for i in range(n):
			var h1 := Geo.hash2(int(bx * 0.1) + i * 7 + side * 31, int(bz * 0.1) + side * 17, 131)
			if h1 > 0.83:
				continue
			var along := (float(i) + 0.5) * gap + (h1 - 0.5) * 7.0
			var back := 10.0 + Geo.hash2(int(bx) + i, int(bz) + side, 7) * 7.0
			var px: float
			var pz: float
			var w: float
			var d: float
			if side == 0:
				px = bx + along
				pz = bz + back
				w = lerpf(10.0, 17.0, h1)
				d = lerpf(8.5, 14.0, Geo.hash2(int(px), int(pz), 29))
			else:
				px = bx + back
				pz = bz + along
				w = lerpf(8.5, 14.0, h1)
				d = lerpf(10.0, 17.0, Geo.hash2(int(px), int(pz), 31))
			if masks.river_at(px, pz) < 40.0 or masks.road_clearance(px, pz) < 5.0:
				continue
			if masks.open_kind(px, pz) != 0:
				continue
			var y := ground_height(px, pz)
			var hues := [
				Color(0.66, 0.60, 0.50, 0.36), Color(0.55, 0.42, 0.36, 0.36), Color(0.72, 0.70, 0.64, 0.36),
				Color(0.42, 0.47, 0.50, 0.36), Color(0.60, 0.52, 0.44, 0.36), Color(0.50, 0.53, 0.48, 0.36),
				Color(0.48, 0.50, 0.55, 0.36), Color(0.68, 0.55, 0.44, 0.36),
			]
			var wall: Color = hues[int(Geo.hash2(int(px), int(pz), 13) * 7.99)]
			var roof := Color(0.21, 0.185, 0.17, ROOF)
			var hgt := lerpf(5.4, 8.6, Geo.hash2(int(px * 0.5), int(pz * 0.5), 43))
			if lod == 1:
				# Distant chunks can stay loaded as the player approaches.
				Geo.emit_box(st, px, pz, y - 0.5, y + hgt, w, d, wall, roof)
			else:
				Geo.emit_box(st, px, pz, y - 0.5, y + hgt, w, d, wall, Color(0.34, 0.32, 0.31, ROOF))
				Geo.emit_prism(st, px, pz, y + hgt, y + hgt + lerpf(1.8, 4.2, h1), w * 1.06, d * 1.06, roof, false)
				_shadow_quad(st, px, pz, w, d, hgt + 2.0)
				if h1 > 0.62:
					# attached garage / porch
					Geo.emit_box(st, px + w * 0.42, pz + d * 0.36, y - 0.4, y + hgt * 0.62, w * 0.42, d * 0.5, wall.darkened(0.12), Color(0.32, 0.30, 0.29, ROOF))
			_boxes_add(boxes, px, pz, w, d, y + hgt + 3.0)


func _emit_fringe(st: SurfaceTool, cx: float, cz: float, sp: float, r1: float, r2: float, r3: float, boxes: PackedFloat32Array) -> void:
	if r1 < 0.42:
		return
	var px := cx + (r1 - 0.5) * sp * 0.3
	var pz := cz + (r2 - 0.5) * sp * 0.3
	if masks.road_clearance(px, pz) < 8.0 or masks.open_kind(px, pz) != 0:
		return
	var y := ground_height(px, pz)
	if r3 > 0.80:
		# strip mall / big box at the interchange
		Geo.emit_box(st, px, pz, y - 0.8, y + lerpf(7.0, 12.0, r1), lerpf(40.0, 80.0, r2), lerpf(28.0, 46.0, r3), Color(0.62, 0.61, 0.58, 0.36), Color(0.42, 0.42, 0.44, ROOF))
		_boxes_add(boxes, px, pz, 60.0, 36.0, y + 12.0)
	else:
		Geo.emit_box(st, px, pz, y - 0.5, y + lerpf(4.0, 7.5, r3), lerpf(10.0, 17.0, r1), lerpf(8.0, 13.0, r2), Color(0.60, 0.56, 0.48, 0.36), Color(0.33, 0.31, 0.29, ROOF))
		_shadow_quad(st, px, pz, 16.0, 12.0, 7.0)


func _boxes_add(boxes: PackedFloat32Array, x: float, z: float, w: float, d: float, top: float) -> void:
	boxes.append(x)
	boxes.append(z)
	boxes.append(w * 0.5)
	boxes.append(d * 0.5)
	boxes.append(top)


func _emit_pois(st: SurfaceTool, k: Vector2i, boxes: PackedFloat32Array) -> void:
	var arr = _poi_buckets.get(k)
	if arr == null:
		return
	for p: Dictionary in arr:
		var x := float(p["x"])
		var z := float(p["z"])
		var h := float(p["h"])
		var w := float(p["w"])
		var d := float(p["d"])
		var cls := String(p["cls"])
		var y := ground_height(x, z)
		var wall := Color(0.58, 0.56, 0.52, 0.36)
		var roof := Color(0.30, 0.31, 0.32, ROOF)
		var parapet := h > 7.0
		match cls:
			"office", "tower":
				wall = Color(0.52, 0.58, 0.62, 0.66)
				Geo.emit_box(st, x, z, y - 1.5, y + h, w, d, wall, roof)
				Geo.emit_box(st, x, z, y + h, y + h + 5.0, w * 0.35, d * 0.35, Color(0.4, 0.42, 0.45, ROOF), Color(0.25, 0.25, 0.27, ROOF))
			"civic", "library", "museum", "cinema", "historic":
				wall = Color(0.66, 0.62, 0.54, 0.36) if cls != "historic" else Color(0.42, 0.28, 0.24, 0.36)
				Geo.emit_box(st, x, z, y - 1.2, y + h, w, d, wall, Color(0.32, 0.30, 0.28, ROOF))
				if cls == "historic":
					Geo.emit_prism(st, x, z, y + h, y + h + 9.0, w * 1.03, d * 1.03, Color(0.30, 0.22, 0.19, ROOF))
			"hospital", "college", "university":
				wall = Color(0.62, 0.61, 0.58, 0.36)
				Geo.emit_box(st, x, z, y - 1.5, y + h, w, d, wall, roof)
				Geo.emit_box(st, x + w * 0.7, z, y - 1.5, y + h * 0.45, w * 0.8, d * 0.7, wall, roof)
			"retail":
				Geo.emit_box(st, x, z, y - 1.0, y + h, w, d, Color(0.68, 0.67, 0.64, 0.36), Color(0.42, 0.42, 0.44, ROOF))
			"industrial":
				Geo.emit_box(st, x, z, y - 1.0, y + h, w, d, Color(0.52, 0.52, 0.50, 0.36), Color(0.44, 0.44, 0.46, ROOF))
				for i in range(3):
					Geo.emit_cone(st, x - w * 0.3 + float(i) * w * 0.3, z + d * 0.6, y, h * 0.8, 5.0, Color(0.7, 0.7, 0.68, 0.0), 8)
			"church":
				Geo.emit_box(st, x, z, y - 1.0, y + h * 0.45, w, d * 1.5, Color(0.72, 0.70, 0.64, 0.36), Color(0.34, 0.30, 0.28, ROOF))
				Geo.emit_prism(st, x, z, y + h * 0.45, y + h * 0.62, w * 1.05, d * 1.55, Color(0.36, 0.30, 0.27, ROOF))
				Geo.emit_cone(st, x - d * 0.55, z - d * 0.4, y + h * 0.5, h * 0.6, w * 0.30, Color(0.74, 0.72, 0.66, 0.36), 6)
			"watertower":
				Geo.emit_cone(st, x, z, y + h * 0.55, h * 0.35, w * 0.75, Color(0.5, 0.5, 0.52, 0.36), 10)
				Geo.emit_box(st, x, z, y, y + h * 0.6, 3.0, 3.0, Color(0.45, 0.45, 0.47, ROOF), Color(0.45, 0.45, 0.47, ROOF))
			"silo":
				for i in range(4):
					Geo.emit_cone(st, x, z + float(i) * 12.0 - 18.0, y, h, 5.5, Color(0.72, 0.70, 0.64, 0.0), 8)
			"sports":
				Geo.emit_box(st, x, z, y - 1.0, y + h, w, d, Color(0.56, 0.56, 0.58, 0.36), Color(0.4, 0.4, 0.42, ROOF))
				Geo.emit_box(st, x, z, y + 0.2, y + 0.5, w * 0.7, d * 0.7, Color(0.16, 0.36, 0.18, ROOF), Color(0.16, 0.36, 0.18, ROOF))
			"market":
				Geo.emit_box(st, x, z, y - 0.8, y + h, w, d, Color(0.64, 0.62, 0.56, 0.36), Color(0.5, 0.49, 0.46, ROOF))
				for i in range(4):
					Geo.emit_box(st, x - w * 0.4 + float(i) * w * 0.27, z, y + h, y + h + 3.0, w * 0.22, d * 0.8, Color(0.72, 0.71, 0.66, ROOF), Color(0.62, 0.62, 0.6, ROOF))
			"transit":
				Geo.emit_box(st, x, z, y - 0.6, y + h, w, d, Color(0.58, 0.55, 0.50, 0.36), Color(0.36, 0.36, 0.38, ROOF))
			"airport":
				Geo.emit_box(st, x, z, y - 1.0, y + h, w, d, Color(0.60, 0.62, 0.64, 0.66), Color(0.4, 0.41, 0.42, ROOF))
				Geo.emit_box(st, x, z - d, y - 1.0, minf(y + h * 1.6, y + 58.0), 8.0, 8.0, Color(0.55, 0.57, 0.58, 0.36), Color(0.35, 0.35, 0.36, ROOF))
			"recreation", "cemetery":
				pass
			_:
				Geo.emit_box(st, x, z, y - 1.2, y + h, w, d, wall, roof)
		if parapet:
			# parapet lip + rooftop plant, same treatment the towers get
			Geo.emit_box(st, x, z, y + h - 0.6, y + h + 0.8, w + 0.9, d + 0.9,
				wall.darkened(0.18), Color(0.30, 0.31, 0.32, ROOF))
			if h > 14.0:
				Geo.emit_box(st, x - w * 0.2, z + d * 0.15, y + h - 0.2, y + h + 2.4,
					w * 0.22, d * 0.24, Color(0.36, 0.36, 0.38, ROOF), Color(0.3, 0.3, 0.32, ROOF))
		if h > 6.0:
			_boxes_add(boxes, x, z, w, d, y + h)


func _emit_greenery(st: SurfaceTool, ox: float, oz: float, d0: float, lod: int) -> void:
	var step := 42.0 if lod == 0 else 84.0
	var n := int(CHUNK / step)
	for ii in range(n):
		for jj in range(n):
			var px := ox + (float(ii) + Geo.hash2(ii + int(ox), jj + int(oz), 2)) * step
			var pz := oz + (float(jj) + Geo.hash2(ii + int(oz), jj + int(ox), 3)) * step
			if not masks.in_bounds(px, pz):
				continue
			var kind := masks.open_kind(px, pz)
			var rd := masks.river_at(px, pz)
			var d := masks.density_at(px, pz)
			var p := 0.0
			if kind == 1 or kind == 2:
				p = 0.55
			elif kind == 3:
				p = 0.0
			elif rd < 300.0:
				p = 0.45
			elif d > 0.6:
				p = 0.06
			elif d > 0.13:
				p = 0.30
			else:
				p = 0.05 + maxf(0.0, Geo.fbm(px, pz, 5)) * 0.22
			if masks.road_clearance(px, pz) < 7.0:
				p *= 0.25
			if Geo.hash2(int(px * 0.5), int(pz * 0.5), 11) > p:
				continue
			_emit_tree(st, px, pz, kind, lod)


func _emit_tree(st: SurfaceTool, x: float, z: float, kind: int, _lod: int) -> void:
	var r := Geo.hash2(int(x), int(z), 29)
	var r2 := Geo.hash2(int(x * 0.37), int(z * 0.37), 53)
	var y := ground_height(x, z)
	var h := lerpf(7.0, 17.0, r)
	var rad := lerpf(2.2, 4.6, r2)
	var trunk := Color(0.24, 0.18, 0.13, FOLIAGE)
	Geo.emit_box(st, x, z, y - 0.2, y + h * 0.42, 0.7, 0.7, trunk, trunk)
	_shadow_quad(st, x, z, rad * 1.5, rad * 1.4, h * 0.55)
	var greens := [
		Color(0.11, 0.24, 0.10, FOLIAGE), Color(0.16, 0.30, 0.12, FOLIAGE), Color(0.09, 0.21, 0.12, FOLIAGE),
		Color(0.20, 0.31, 0.13, FOLIAGE), Color(0.13, 0.26, 0.16, FOLIAGE),
	]
	var g: Color = greens[int(r2 * 4.99)]
	if kind == 2:
		g = g.lerp(Color(0.18, 0.29, 0.12, FOLIAGE), 0.4)
	if r > 0.72:
		Geo.emit_cone(st, x, z, y + h * 0.25, h * 0.95, rad * 0.62, Color(0.08, 0.20, 0.11, FOLIAGE), 6)
	else:
		Geo.emit_prism(st, x, z, y + h * 0.36, y + h, rad * 2.1, rad * 1.9, g)
		Geo.emit_prism(st, x, z, y + h * 0.62, y + h * 1.16, rad * 1.4, rad * 1.3, g.lightened(0.06))


func solid_at(x: float, z: float, y: float, pad: float) -> bool:
	var k := _key(x, z)
	for ox in range(-1, 2):
		for oz in range(-1, 2):
			var arr = solid.get(Vector2i(k.x + ox, k.y + oz))
			if arr == null:
				continue
			var i := 0
			while i + 4 < arr.size():
				if absf(x - arr[i]) < arr[i + 2] + pad and absf(z - arr[i + 3]) < arr[i + 3] + pad and y < arr[i + 4] and y > arr[i + 4] - 240.0:
					return true
				i += 5
	return false


func coverage() -> float:
	if _want <= 0:
		return 0.0
	return minf(1.0, float(chunks.size()) / float(_want))
