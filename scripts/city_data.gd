@tool
class_name CityData
extends RefCounted

## Vector model of London, Ontario.
##
## Geometry is authored as [lon, lat, lon, lat, ...] so it can be diffed and
## eyeballed on a map. Names and control points are checked against
## data/geo/anchors.json, which records OpenStreetMap element ids (Nominatim and
## Overpass reads, 2027-01-02); run tools/geo_verify.py to re-check them. The
## Thames reach from -81.3234 to -81.2575 uses real node coordinates (way
## 493538528); the downtown/east reach is hand-derived but pinned to Springbank
## Park (way 28039083) and the verified bridge crossings. See DATA.md for the
## provenance of every layer, including what is still invented.

const BOUND_WEST := -81.4200
const BOUND_EAST := -81.1200
const BOUND_SOUTH := 42.8200  # must reach south of the Highway 401 arc (OSM 683813190)
const BOUND_NORTH := 43.0820

var water: Array = []      # name, cls, width, pts
var roads: Array = []      # name, cls, lanes, pts
var parks: Array = []      # name, cls, ring
var pois: Array = []       # name, cls, lon, lat, x, z, h, w, d
var hubs: Array = []       # density centre: name, x, z, r, w
var districts: Array = []  # label: name, x, z, r
var avenues: Array = []    # north-south, west to east: name, lon
var crossrows: Array = []  # east-west, north to south: name, lat


static func river_level(x: float) -> float:
	## Thames surface elevation (m ASL) falls gently downstream to the east.
	return 242.5 - x * 0.00082


func _road(cls: String, name: String, lanes: int, raw: PackedFloat64Array) -> void:
	roads.append({"name": name, "cls": cls, "lanes": lanes, "pts": raw})


func _box(kind: String, name: String, w: float, s: float, e: float, n: float) -> void:
	parks.append({"name": name, "cls": kind, "ring": Geo.line_from_flat(PackedFloat64Array([
		w, s, w + (e - w) * 0.45, s, e, s + (n - s) * 0.2, e, n, w + (e - w) * 0.5, n, w, n - (n - s) * 0.15,
	]))})


func _rect(kind: String, name: String, w: float, s: float, e: float, n: float) -> void:
	parks.append({"name": name, "cls": kind, "ring": Geo.line_from_flat(PackedFloat64Array([w, s, e, s, e, n, w, n]))})


func _poi(cls: String, name: String, lon: float, lat: float, h: float, bw: float, bd: float) -> void:
	var p := Geo.project_xz(lon, lat)
	pois.append({"name": name, "cls": cls, "lon": lon, "lat": lat, "x": p.x, "z": p.y, "h": h, "w": bw, "d": bd})


func _hub(name: String, lon: float, lat: float, r: float, w: float) -> void:
	var p := Geo.project_xz(lon, lat)
	hubs.append({"name": name, "x": p.x, "z": p.y, "r": r, "w": w})


func _district(name: String, lon: float, lat: float, r: float) -> void:
	var p := Geo.project_xz(lon, lat)
	districts.append({"name": name, "x": p.x, "z": p.y, "r": r})


static func load_city(overlay_path: String = "res://data/geo/osm.geojson") -> CityData:
	var c := CityData.new()
	c._author()
	if ResourceLoader.exists(overlay_path) or FileAccess.file_exists(overlay_path):
		c._merge_geojson(overlay_path)
	c._finalise()
	return c


func _merge_geojson(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	water.clear()
	roads.clear()
	parks.clear()
	pois.clear()
	for feat: Variant in parsed.get("features", []):
		if typeof(feat) != TYPE_DICTIONARY:
			continue
		var props: Dictionary = feat.get("properties", {})
		var geom: Dictionary = feat.get("geometry", {})
		var kind: String = String(props.get("kind", ""))
		var name: String = String(props.get("name", ""))
		match kind:
			"river", "creek":
				var pts := _coords(geom, false)
				if pts.size() > 1:
					water.append({"name": name, "cls": kind, "width": float(props.get("width", 60.0)), "pts": pts})
			"road":
				var pts := _coords(geom, false)
				if pts.size() > 1:
					roads.append({"name": name, "cls": String(props.get("class", "street")), "lanes": int(props.get("lanes", 2)), "pts": pts})
			"polygon":
				var ring := _coords(geom, true)
				if ring.size() > 2:
					parks.append({"name": name, "cls": String(props.get("class", "park")), "ring": ring})
			"poi":
				var one := _coords(geom, true)
				if one.size() > 0:
					pois.append({"name": name, "cls": String(props.get("class", "tower")), "x": one[0].x, "z": one[0].y, "lon": 0.0, "lat": 0.0, "h": float(props.get("height", 30.0)), "w": float(props.get("width", 45.0)), "d": float(props.get("depth", 45.0))})


func _coords(geom: Dictionary, closed: bool) -> PackedVector2Array:
	var out := PackedVector2Array()
	var gtype: String = String(geom.get("type", ""))
	var raw: Variant = geom.get("coordinates", [])
	if gtype == "Point":
		out.append(Geo.project_xz(float(raw[0]), float(raw[1])))
	elif gtype == "LineString":
		for pair: Variant in raw:
			out.append(Geo.project_xz(float(pair[0]), float(pair[1])))
	elif gtype == "Polygon" and raw is Array and raw.size() > 0:
		for pair: Variant in raw[0]:
			out.append(Geo.project_xz(float(pair[0]), float(pair[1])))
		if out.size() > 1 and not closed:
			out.remove_at(out.size() - 1)
	return out


func _finalise() -> void:
	# Features may still carry raw [lon,lat,...] arrays; turn them into world XZ.
	for pool in [water, roads]:
		for f in pool:
			if typeof(f["pts"]) == TYPE_PACKED_FLOAT64_ARRAY:
				f["pts"] = Geo.line_from_flat(f["pts"])
	for w in water:
		if String(w["cls"]) != "lake":
			w["pts"] = Geo.smooth(w["pts"], 2)
	for r in roads:
		r["pts"] = Geo.smooth(r["pts"], 1)
	for p in pois:
		if not p.has("x"):
			var q := Geo.project_xz(float(p["lon"]), float(p["lat"]))
			p["x"] = q.x
			p["z"] = q.y

func _author() -> void:
	# ---- water ----
	# The Thames through the city, from OpenStreetMap way 493538528 + 814232621
	# (node geometry, `out geom`, read 2027-01-02), simplified at 55 m. Confluence
	# with the north branch at 42.981366, -81.257492 (node 1855162312).
	water.append({"name": "Thames River", "cls": "river", "width": 92.0, "pts": PackedFloat64Array([-81.37079, 42.97771, -81.37022, 42.97845, -81.36907, 42.97928, -81.36687, 42.98081, -81.36554, 42.98179, -81.36455, 42.98231, -81.36310, 42.98272, -81.36211, 42.98289, -81.36136, 42.98290, -81.36059, 42.98329, -81.36007, 42.98384, -81.35950, 42.98444, -81.35897, 42.98482, -81.35812, 42.98529, -81.35578, 42.98617, -81.35455, 42.98642, -81.35373, 42.98672, -81.35293, 42.98677, -81.35147, 42.98651, -81.35068, 42.98617, -81.35009, 42.98574, -81.34969, 42.98528, -81.34930, 42.98484, -81.34881, 42.98413, -81.34848, 42.98355, -81.34809, 42.98263, -81.34785, 42.98214, -81.34711, 42.98149, -81.34549, 42.98071, -81.34489, 42.98031, -81.34423, 42.97996, -81.34345, 42.97941, -81.34303, 42.97888, -81.34318, 42.97773, -81.34335, 42.97723, -81.34388, 42.97665, -81.34489, 42.97594, -81.34547, 42.97547, -81.34614, 42.97476, -81.34686, 42.97398, -81.34730, 42.97351, -81.34762, 42.97305, -81.34784, 42.97213, -81.34779, 42.97159, -81.34763, 42.97111, -81.34725, 42.97053, -81.34642, 42.96906, -81.34604, 42.96861, -81.34554, 42.96804, -81.34493, 42.96730, -81.34375, 42.96609, -81.34316, 42.96555, -81.34262, 42.96515, -81.34180, 42.96483, -81.34073, 42.96424, -81.34003, 42.96404, -81.33884, 42.96396, -81.33771, 42.96406, -81.33673, 42.96416, -81.33562, 42.96418, -81.33437, 42.96409, -81.33346, 42.96388, -81.33280, 42.96358, -81.33203, 42.96317, -81.33120, 42.96269, -81.33009, 42.96197, -81.32941, 42.96170, -81.32838, 42.96146, -81.32720, 42.96126, -81.32624, 42.96078, -81.32535, 42.96048, -81.32337, 42.95999, -81.32193, 42.95952, -81.32076, 42.95919, -81.31904, 42.95893, -81.31801, 42.95872, -81.31651, 42.95852, -81.31418, 42.95855, -81.31295, 42.95844, -81.31178, 42.95858, -81.31099, 42.95864, -81.30966, 42.95852, -81.30893, 42.95850, -81.30803, 42.95858, -81.30690, 42.95884, -81.30581, 42.95939, -81.30428, 42.96003, -81.30260, 42.96084, -81.30105, 42.96149, -81.30029, 42.96179, -81.29948, 42.96201, -81.29823, 42.96264, -81.29758, 42.96323, -81.29715, 42.96370, -81.29681, 42.96414, -81.29640, 42.96551, -81.29604, 42.96635, -81.29575, 42.96719, -81.29535, 42.96815, -81.29503, 42.96861, -81.29460, 42.96908, -81.29399, 42.96975, -81.29341, 42.97027, -81.29288, 42.97091, -81.29161, 42.97113, -81.29074, 42.97136, -81.29021, 42.97174, -81.29014, 42.97240, -81.29021, 42.97307, -81.29029, 42.97370, -81.29022, 42.97433, -81.28977, 42.97512, -81.28905, 42.97561, -81.28770, 42.97590, -81.28672, 42.97596, -81.28552, 42.97603, -81.28389, 42.97624, -81.28210, 42.97666, -81.28089, 42.97678, -81.27978, 42.97686, -81.27837, 42.97680, -81.27768, 42.97676, -81.27665, 42.97713, -81.27596, 42.97762, -81.27527, 42.97796, -81.27446, 42.97843, -81.27371, 42.97846, -81.27290, 42.97829, -81.27194, 42.97814, -81.27099, 42.97808, -81.27031, 42.97810, -81.26954, 42.97820, -81.26843, 42.97838, -81.26767, 42.97853, -81.26629, 42.97903, -81.26543, 42.97944, -81.26464, 42.97993, -81.26328, 42.98057, -81.26127, 42.98126, -81.26064, 42.98145, -81.25891, 42.98145, -81.25749, 42.98137, -81.25686, 42.98076, -81.25657, 42.98005, -81.25586, 42.97905, -81.25558, 42.97823, -81.25584, 42.97715, -81.25559, 42.97661, -81.25409, 42.97674, -81.25349, 42.97695, -81.25259, 42.97709, -81.25173, 42.97695, -81.25068, 42.97649, -81.24989, 42.97579, -81.24945, 42.97527, -81.24865, 42.97483, -81.24776, 42.97475, -81.24695, 42.97514, -81.24634, 42.97570, -81.24551, 42.97601, -81.24454, 42.97578, -81.24424, 42.97487, -81.24416, 42.97412, -81.24372, 42.97326, -81.24240, 42.97274, -81.24098, 42.97344, -81.24038, 42.97385, -81.23894, 42.97426, -81.23716, 42.97468, -81.23561, 42.97499, -81.23495, 42.97486, -81.23425, 42.97430, -81.23376, 42.97371, -81.23309, 42.97355, -81.23239, 42.97357, -81.23176, 42.97391, -81.23108, 42.97426, -81.23007, 42.97463, -81.22877, 42.97479, -81.22651, 42.97499, -81.22542, 42.97551, -81.22484, 42.97596, -81.22401, 42.97619, -81.22321, 42.97605, -81.22291, 42.97552, -81.22230, 42.97431, -81.22136, 42.97389, -81.22013, 42.97412, -81.21777, 42.97437, -81.21636, 42.97441, -81.21275, 42.97457, -81.21120, 42.97433, -81.21039, 42.97408, -81.20820, 42.97300, -81.20628, 42.97219, -81.20518, 42.97156, -81.20441, 42.97111, -81.20325, 42.97074, -81.20246, 42.97064, -81.20129, 42.97085, -81.20053, 42.97116, -81.20021, 42.97164, -81.19969, 42.97218, -81.19888, 42.97282, -81.19770, 42.97322, -81.19669, 42.97328, -81.19516, 42.97341, -81.19429, 42.97297, -81.19333, 42.97274, -81.19088, 42.97236, -81.18962, 42.97238, -81.18864, 42.97282, -81.18728, 42.97295, -81.18647, 42.97288, -81.18591, 42.97236, -81.18530, 42.97164, -81.18390, 42.97077, -81.18307, 42.97063, -81.18232, 42.97072, -81.18090, 42.97104, -81.17957, 42.97101, -81.17836, 42.97101, -81.17731, 42.97087, -81.17644, 42.97079, -81.17556, 42.97053, -81.17459, 42.97026, -81.17306, 42.96979, -81.17192, 42.96943, -81.17090, 42.96921, -81.17016, 42.96899, -81.16944, 42.96874, -81.16866, 42.96850, -81.16768, 42.96829, -81.16621, 42.96875, -81.16495, 42.96921, -81.16385, 42.96935, -81.16320, 42.96901, -81.16277, 42.96849, -81.16222, 42.96821, -81.16100, 42.96818, -81.16007, 42.96825, -81.15909, 42.96884, -81.15744, 42.96905, -81.15658, 42.96881, -81.15557, 42.96842, -81.15433, 42.96827, -81.15323, 42.96846, -81.15155, 42.96842, -81.15070, 42.96847, -81.14984, 42.96865, -81.14897, 42.96887, -81.14705, 42.96960, -81.14637, 42.96969, -81.14579, 42.97000, -81.14524, 42.97037, -81.14528, 42.97133, -81.14573, 42.97193, -81.14596, 42.97265, -81.14535, 42.97348, -81.14439, 42.97435, -81.14386, 42.97504, -81.14316, 42.97564, -81.14240, 42.97550, -81.14152, 42.97523, -81.14036, 42.97547, -81.13919, 42.97594, -81.13826, 42.97619, -81.13762, 42.97645, -81.13672, 42.97687, -81.13591, 42.97695, -81.13494, 42.97698, -81.13350, 42.97691, -81.13278, 42.97687, -81.13173, 42.97713, -81.13105, 42.97748, -81.13015, 42.97792])})  # OSM 493538528 + 814232621
	water.append({"name": "Medway Creek", "cls": "river", "width": 34.0, "pts": PackedFloat64Array([-81.2745, 43.0235, -81.271, 43.0175, -81.2683, 43.0145, -81.266, 43.01, -81.264, 43.005, -81.2625, 43.0, -81.2608, 42.9932, -81.2592, 42.9905, -81.2572, 42.989, -81.2568, 42.986, -81.2566, 42.983, -81.2562, 42.981, -81.256, 42.9796])})
	# North Thames, OSM way 533822752, simplified at 55 m; joins the Thames at
	# 42.981366, -81.257492 (the Forks, Byron area).
	water.append({"name": "North Thames River", "cls": "river", "width": 44.0, "pts": PackedFloat64Array([-81.25154, 43.01952, -81.25235, 43.01946, -81.25308, 43.01921, -81.25370, 43.01901, -81.25438, 43.01849, -81.25489, 43.01768, -81.25487, 43.01686, -81.25445, 43.01615, -81.25356, 43.01495, -81.25332, 43.01398, -81.25369, 43.01337, -81.25517, 43.01325, -81.25622, 43.01333, -81.25815, 43.01356, -81.26086, 43.01359, -81.26185, 43.01378, -81.26313, 43.01417, -81.26420, 43.01482, -81.26632, 43.01584, -81.26709, 43.01546, -81.26810, 43.01483, -81.26870, 43.01403, -81.26888, 43.01330, -81.26890, 43.01276, -81.26863, 43.01162, -81.26778, 43.01067, -81.26737, 43.01022, -81.26730, 43.00931, -81.26732, 43.00881, -81.26764, 43.00824, -81.26831, 43.00666, -81.26911, 43.00529, -81.26952, 43.00488, -81.27033, 43.00417, -81.27082, 43.00373, -81.27142, 43.00330, -81.27190, 43.00196, -81.27209, 43.00078, -81.27184, 42.99982, -81.27137, 42.99924, -81.26977, 42.99864, -81.26844, 42.99855, -81.26586, 42.99829, -81.26439, 42.99813, -81.26260, 42.99815, -81.26170, 42.99794, -81.26123, 42.99741, -81.26107, 42.99687, -81.26083, 42.99522, -81.26107, 42.99453, -81.26103, 42.99326, -81.26067, 42.99248, -81.25983, 42.99159, -81.25856, 42.99050, -81.25800, 42.99007, -81.25733, 42.98927, -81.25732, 42.98838, -81.25801, 42.98719, -81.25824, 42.98661, -81.25827, 42.98598, -81.25810, 42.98543, -81.25756, 42.98442, -81.25701, 42.98358, -81.25679, 42.98311, -81.25664, 42.98252, -81.25712, 42.98166, -81.25749, 42.98137])})  # OSM 533822752
	water.append({"name": "Sunners Creek", "cls": "creek", "width": 16.0, "pts": PackedFloat64Array([-81.318, 42.94, -81.308, 42.95, -81.299, 42.958, -81.293, 42.965, -81.29, 42.971])})
	water.append({"name": "Pottersburg Creek", "cls": "creek", "width": 14.0, "pts": PackedFloat64Array([-81.1616, 43.0257, -81.1725, 43.0093, -81.1844, 43.0070, -81.1900, 42.9950, -81.1960, 42.9760])})  # OSM 40382053, 40382037, 40382708
	# ---- roads: motorway ----
	_roads_motor("Highway 401", PackedFloat64Array([-81.4200, 42.8300, -81.3400, 42.8380, -81.3000, 42.8470, -81.2737, 42.8553, -81.2687, 42.8619, -81.2560, 42.8775, -81.2516, 42.8830, -81.2268, 42.9105, -81.2212, 42.9150, -81.2014, 42.9308, -81.1900, 42.9340, -81.1801, 42.9364, -81.1359, 42.9422, -81.1105, 42.9452]))  # OSM samples 683813190, 1306285742, 4208907, 1313019096, 1313420242, 1312997310, 1313180237, 31342384, 1498339227, 1395760008, 1313209894; west of -81.28 not verified in this extract
	_roads_motor("Highway 402", PackedFloat64Array([-81.4200, 42.8600, -81.3900, 42.8700, -81.3735, 42.8844, -81.3427, 42.8855, -81.3000, 42.8920, -81.2644, 42.9038, -81.2400, 42.9074, -81.2296, 42.9074]))  # OSM 4054957, 1312763073, 4054954
	# ---- roads: arterials (east-west) ----
	_road("arterial", "Stanley Street", 4, PackedFloat64Array([-81.3, 42.9898, -81.2609, 42.9898, -81.2455, 42.9896, -81.218, 42.9898, -81.19, 42.9896]))  # OSM 24236971
	_road("arterial", "Victoria Street", 4, PackedFloat64Array([-81.29, 42.988200000000006, -81.256, 42.9859, -81.223, 42.987500000000004, -81.19, 42.986200000000004]))
	_road("arterial", "Richmond Street", 4, PackedFloat64Array([-81.3, 42.9868, -81.26089999999999, 42.9845, -81.22295, 42.9861, -81.185, 42.9848]))
	_road("arterial", "York Street", 4, PackedFloat64Array([-81.29, 42.985200000000006, -81.256, 42.9829, -81.223, 42.984500000000004, -81.19, 42.983200000000004]))
	_road("arterial", "Queen Street", 4, PackedFloat64Array([-81.31, 42.9836, -81.2658, 42.9813, -81.22290000000001, 42.9829, -81.18, 42.9816]))
	_road("arterial", "Dundas Street", 4, PackedFloat64Array([-81.315, 42.982000000000006, -81.26841999999999, 42.9797, -81.22321, 42.981300000000005, -81.178, 42.980000000000004]))
	_road("arterial", "Talbot Street", 4, PackedFloat64Array([-81.3, 42.9804, -81.26089999999999, 42.9781, -81.22295, 42.9797, -81.185, 42.9784]))
	_road("arterial", "Webster Street", 4, PackedFloat64Array([-81.29, 42.97580000000001, -81.256, 42.9735, -81.223, 42.975100000000005, -81.19, 42.973800000000004]))
	_road("arterial", "Thames Street", 4, PackedFloat64Array([-81.29, 42.9738, -81.256, 42.9715, -81.223, 42.9731, -81.19, 42.9718]))  # OSM 24498394
	_road("arterial", "Dufferin Avenue", 4, PackedFloat64Array([-81.295, 42.9711, -81.2576, 42.968799999999995, -81.2213, 42.9704, -81.185, 42.9691]))
	_road("arterial", "Hamilton Avenue", 4, PackedFloat64Array([-81.3, 42.96810000000001, -81.2592, 42.9658, -81.2196, 42.967400000000005, -81.18, 42.966100000000004]))
	_road("arterial", "Westminster Place", 4, PackedFloat64Array([-81.288, 42.9652, -81.25468, 42.9629, -81.22234, 42.9645, -81.19, 42.9632]))
	_road("arterial", "Commissioners Road", 4, PackedFloat64Array([-81.32, 42.956100000000006, -81.26899999999999, 42.9538, -81.2195, 42.955400000000004, -81.17, 42.954100000000004]))
	_road("arterial", "Bisson Avenue", 4, PackedFloat64Array([-81.27, 43.0078, -81.2496, 43.0055, -81.2298, 43.0071, -81.21, 43.0058]))
	_road("arterial", "Clarke Road", 4, PackedFloat64Array([-81.262, 43.0238, -81.22732, 43.021499999999996, -81.19366, 43.0231, -81.16, 43.0218]))
	_road("arterial", "Sarnia Road", 4, PackedFloat64Array([-81.33, 42.9921, -81.3096, 42.989799999999995, -81.2898, 42.9914, -81.27, 42.9901]))
	_road("arterial", "Wonderland Road South", 4, PackedFloat64Array([-81.31, 42.96360000000001, -81.2862, 42.9613, -81.2631, 42.962900000000005, -81.24, 42.961600000000004]))
	# ---- roads: arterials (north-south) ----
	_road("arterial", "Horton Street", 4, PackedFloat64Array([-81.2608, 42.9765, -81.2626, 42.99125, -81.2615, 43.006]))
	_road("arterial", "Maitland Street", 4, PackedFloat64Array([-81.2583, 42.976, -81.26010000000001, 42.989000000000004, -81.259, 43.002]))
	_road("arterial", "Polk Street", 4, PackedFloat64Array([-81.256, 42.9768, -81.2578, 42.9894, -81.2567, 43.002]))
	_road("arterial", "William Street", 4, PackedFloat64Array([-81.2534, 42.9775, -81.2552, 42.98975, -81.2541, 43.002]))
	_road("arterial", "Byron Street", 4, PackedFloat64Array([-81.2508, 42.9778, -81.2526, 42.990899999999996, -81.2515, 43.004]))
	_road("arterial", "Blake Street", 4, PackedFloat64Array([-81.2484, 42.9782, -81.2502, 42.991600000000005, -81.2491, 43.005]))
	_road("arterial", "Coxwell Avenue", 4, PackedFloat64Array([-81.24600000000001, 42.978, -81.24780000000001, 42.992000000000004, -81.2467, 43.006]))
	_road("arterial", "Wellington Street", 4, PackedFloat64Array([-81.24380000000001, 42.961, -81.24560000000001, 42.9865, -81.2445, 43.012]))
	_road("arterial", "Ferguson Street", 4, PackedFloat64Array([-81.24080000000001, 42.9778, -81.24260000000001, 42.9924, -81.2415, 43.007]))
	_road("arterial", "Medway Street", 4, PackedFloat64Array([-81.2384, 42.9774, -81.2402, 42.9927, -81.2391, 43.008]))
	_road("arterial", "Dorchester Road", 4, PackedFloat64Array([-81.2356, 42.958, -81.23740000000001, 42.989999999999995, -81.2363, 43.022]))
	_road("arterial", "Quebec Street", 4, PackedFloat64Array([-81.2193, 42.968, -81.2211, 42.987, -81.22, 43.006]))
	_road("arterial", "Millers Road", 4, PackedFloat64Array([-81.226, 42.958, -81.2278, 42.9685, -81.2267, 42.979]))
	_road("arterial", "Adelaide Street South", 4, PackedFloat64Array([-81.2128, 42.9545, -81.2146, 42.97325, -81.2135, 42.992]))  # OSM 25839053 corridor (Adelaide St S / Highbury Ave N)
	_road("arterial", "Second Street", 4, PackedFloat64Array([-81.26440000000001, 42.9745, -81.26620000000001, 42.98675, -81.2651, 42.999]))
	_road("arterial", "Sunningdale Avenue", 4, PackedFloat64Array([-81.315, 42.956, -81.3168, 42.984, -81.31569999999999, 43.012]))
	_road("arterial", "Botsford Road", 4, PackedFloat64Array([-81.2318, 42.956, -81.23360000000001, 42.981, -81.2325, 43.006]))
	_road("arterial", "Oxford Street West", 4, PackedFloat64Array([-81.2462, 42.9872, -81.252, 42.9895, -81.2608, 42.9932, -81.272, 42.9985, -81.283, 43.0045, -81.296, 43.012, -81.312, 43.021]))
	_road("arterial", "Oxford Street East", 4, PackedFloat64Array([-81.2462, 42.9872, -81.235, 42.988, -81.22, 42.9895, -81.205, 42.991, -81.188, 42.993]))
	_road("arterial", "Highbury Avenue", 6, PackedFloat64Array([-81.2048, 42.9615, -81.2048, 42.98, -81.2046, 42.999, -81.2055, 43.02, -81.206, 43.034]))
	_road("arterial", "Wonderland Road", 6, PackedFloat64Array([-81.2935, 42.9395, -81.2928, 42.96, -81.2922, 42.971, -81.2905, 42.99, -81.2885, 43.015, -81.287, 43.034]))
	_road("arterial", "Wharncliffe Avenue", 4, PackedFloat64Array([-81.313, 42.944, -81.3, 42.953, -81.288, 42.96, -81.276, 42.968, -81.268, 42.975, -81.262, 42.98, -81.258, 42.9845]))
	_road("arterial", "Riverside Drive", 2, PackedFloat64Array([-81.282, 42.979, -81.274, 42.98, -81.266, 42.9805, -81.2585, 42.9812, -81.253, 42.98, -81.248, 42.979]))
	_road("arterial", "Boler Road", 2, PackedFloat64Array([-81.29, 42.966, -81.286, 42.97, -81.282, 42.974]))
	# ---- rail ----
	_road("rail", "CN London Subdivision", 1, PackedFloat64Array([-81.332, 42.961, -81.305, 42.9672, -81.28, 42.9735, -81.262, 42.9768, -81.245, 42.9798, -81.228, 42.9802, -81.212, 42.9778, -81.195, 42.9758, -81.17, 42.9748, -81.14, 42.9762]))
	_road("rail", "CN Secondary", 1, PackedFloat64Array([-81.245, 42.9798, -81.2438, 42.969, -81.242, 42.956, -81.24, 42.945]))
	# ---- open space ----
	_rect("park", "Victoria Park", -81.25034, 42.98700, -81.24669, 42.99089)  # OSM way 26840210
	_rect("park", "Bonshaw Park", -81.2662, 42.9792, -81.2592, 42.9842)
	_rect("park", "Springbank Park", -81.33296, 42.95475, -81.29239, 42.97048)  # OSM way 28039083
	_rect("park", "Kains Woods", -81.2922, 42.992, -81.2842, 42.9992)
	_rect("park", "Boler Mountain", -81.2902, 42.964, -81.2812, 42.9702)
	_rect("park", "Gibbons Park", -81.2662, 42.9722, -81.2602, 42.9762)
	_rect("park", "Wonderland Park", -81.2962, 42.9782, -81.2882, 42.9842)
	_rect("park", "Harris Park", -81.2482, 42.9745, -81.2442, 42.9775)
	_rect("park", "Queen's Park", -81.253, 42.9792, -81.2482, 42.9812)
	_box("park", "Coronation Park", -81.2250, 42.9770, -81.2150, 42.9830)
	_box("campus", "Western University", -81.2852, 43.0040, -81.2640, 43.0192)
	_box("campus", "Fanshawe College", -81.2872, 42.9930, -81.2742, 43.0012)
	_box("campus", "University & Health Park", -81.2462, 43.0020, -81.2350, 43.0092)
	_box("airfield", "London International Airport", -81.1652, 43.0180, -81.1320, 43.0402)
	_rect("golf", "Lambeth Golf Links", -81.3400, 43.0020, -81.3260, 43.0140)
	water.append({"name": "Stoney Creek", "cls": "creek", "width": 12.0, "pts": PackedFloat64Array([-81.2620, 43.0270, -81.2531, 43.0338, -81.2450, 43.0397])})  # OSM 161082565, 161082552
	water.append({"name": "Snake Creek", "cls": "creek", "width": 14.0, "pts": PackedFloat64Array([-81.3333, 43.0189, -81.3203, 43.0172, -81.3038, 43.0128, -81.2940, 43.0060])})  # OSM 703518142, 479886347, 60235540
	water.append({"name": "Fanshawe Lake", "cls": "lake", "width": 700.0, "pts": PackedFloat64Array([-81.281, 43.019, -81.27, 43.017, -81.26, 43.021, -81.262, 43.028, -81.274, 43.031, -81.284, 43.026])})
	water.append({"name": "Ilderton Lake", "cls": "lake", "width": 420.0, "pts": PackedFloat64Array([-81.14, 42.933, -81.128, 42.934, -81.121, 42.941, -81.13, 42.947, -81.142, 42.943])})
	# ---- landmarks ----
	_poi("civic", "London City Hall", -81.2452, 42.984, 76, 46, 34)
	_poi("historic", "Old City Hall", -81.2458, 42.9856, 20, 62, 38)
	_poi("civic", "Middlesex Courthouse", -81.244, 42.985, 26, 42, 32)
	_poi("library", "London Public Library", -81.2444, 42.9832, 18, 54, 40)
	_poi("office", "One London Plaza", -81.2466, 42.9838, 66, 38, 38)
	_poi("office", "Globe Building", -81.2432, 42.9826, 84, 34, 34)
	_poi("office", "275 Front", -81.2436, 42.9812, 52, 30, 26)
	_poi("tower", "Masonic Temple", -81.2468, 42.9812, 44, 26, 26)
	_poi("cinema", "Imperial 6 Cinema", -81.2456, 42.9822, 22, 36, 24)
	_poi("retail", "Citi Plaza", -81.247, 42.9846, 20, 60, 44)
	_poi("sports", "Budweiser Gardens", -81.2474, 42.9818, 26, 72, 58)
	_poi("museum", "Huron Natural History Museum", -81.2498, 42.9822, 14, 26, 22)
	_poi("museum", "Museum London", -81.2552, 42.989, 12, 52, 34)
	_poi("market", "Covent Garden Market", -81.2658, 42.9704, 12, 74, 48)
	_poi("transit", "London Station", -81.233, 42.9806, 12, 52, 22)
	_poi("hospital", "Victoria Hospital", -81.24, 43.006, 74, 42, 30)
	_poi("hospital", "University Hospital", -81.2418, 43.0046, 56, 46, 32)
	_poi("hospital", "Children's Hospital", -81.2388, 43.0032, 38, 38, 28)
	_poi("university", "Owen Science Tower", -81.2735, 43.0112, 62, 26, 26)
	_poi("university", "Middlesex College", -81.2742, 43.0128, 24, 52, 32)
	_poi("university", "Alumni Hall", -81.276, 43.01, 18, 30, 44)
	_poi("college", "Fanshawe College", -81.2803, 42.9968, 34, 62, 42)
	_poi("retail", "White Oaks Mall", -81.2255, 42.999, 16, 112, 82)
	_poi("retail", "Upper Canada Mall", -81.256, 43.0065, 15, 102, 72)
	_poi("retail", "Masonville Place", -81.277, 42.998, 15, 96, 66)
	_poi("retail", "West London Plaza", -81.3, 42.996, 14, 84, 52)
	_poi("sports", "Labatt Memorial Park", -81.253, 42.9796, 10, 72, 42)
	_poi("industrial", "Labatt Brewery", -81.227, 42.973, 30, 92, 72)
	_poi("industrial", "BJ Wholesale Silos", -81.305, 42.988, 44, 32, 32)
	_poi("watertower", "Highbury Water Tower", -81.206, 42.995, 58, 18, 18)
	_poi("church", "St. Peter's Cathedral", -81.2478, 42.9866, 46, 22, 46)
	_poi("church", "First Church", -81.2466, 42.9804, 50, 20, 20)
	_poi("residential", "Clarke Road Towers", -81.2055, 43.02, 40, 34, 26)
	_poi("residential", "Highbury Towers", -81.205, 42.999, 46, 30, 24)
	_poi("residential", "Oxford Towers", -81.268, 43.001, 44, 28, 22)
	_poi("recreation", "Boler Mountain Ski Hill", -81.2855, 42.967, 10, 34, 34)
	_poi("airport", "YXU Terminal", -81.148, 43.028, 16, 84, 40)
	_poi("cemetery", "City Cemetery", -81.247, 42.989, 8, 90, 110)
	# ---- density hubs, districts, street index ----
	_hubs_raw("Downtown", -81.2455, 42.984, 1150, 1.0)
	_hubs_raw("Wellington South", -81.244, 42.979, 700, 0.6)
	_hubs_raw("Western University", -81.2745, 43.011, 950, 0.62)
	_hubs_raw("Health Park", -81.24, 43.0055, 800, 0.55)
	_hubs_raw("North London", -81.23, 42.987, 700, 0.45)
	_hubs_raw("Highbury", -81.205, 42.996, 900, 0.5)
	_hubs_raw("East London", -81.19, 42.983, 850, 0.4)
	_hubs_raw("Coventry South", -81.266, 42.97, 900, 0.55)
	_hubs_raw("Commissioners", -81.245, 42.956, 900, 0.45)
	_hubs_raw("West London", -81.299, 42.99, 900, 0.5)
	_hubs_raw("Byron", -81.29, 43.005, 700, 0.45)
	_hubs_raw("Clarke North", -81.235, 43.025, 800, 0.35)
	_hubs_raw("Dorchester East", -81.16, 42.98, 700, 0.3)
	_hubs_raw("Lambeth", -81.316, 43.008, 600, 0.28)
	_hubs_raw("Airport Employment", -81.152, 43.018, 700, 0.3)
	_district("Downtown", -81.2455, 42.9845, 900)
	_district("Old East Village", -81.238, 42.9835, 700)
	_district("Riverside", -81.256, 42.98, 700)
	_district("Victoria Park", -81.2482, 42.9818, 420)
	_district("The Forks", -81.2556, 42.98, 320)
	_district("Wortley Village", -81.252876, 42.972215, 700)  # OSM node 6856160628
	_district("Aye Hill", -81.252, 42.998, 700)
	_district("North London", -81.24, 43.008, 900)
	_district("Talbot Village", -81.225, 43.002, 700)
	_district("Highbury", -81.206, 42.995, 800)
	_district("East London", -81.19, 42.983, 900)
	_district("Millers Village", -81.223, 42.97, 700)
	_district("South London", -81.245, 42.964, 900)
	_district("Coventry", -81.265, 42.97, 700)
	_district("Strathlea", -81.252, 42.96, 700)
	_district("West London", -81.298, 42.992, 900)
	_district("Byron", -81.29, 43.004, 700)
	_district("Uplands", -81.296, 42.996, 600)
	_district("Lambeth", -81.316, 43.006, 800)
	_district("Medway", -81.245, 43.02, 800)
	_district("Dorchester", -81.165, 42.96, 900)
	_district("Ilderton", -81.135, 42.945, 700)
	_district("Hyde Park", -81.268, 42.977, 600)
	_district("Oakhurst", -81.228, 42.968, 600)
	_district("Lakeridge", -81.228, 42.96, 600)
	_district("Western University", -81.274, 43.011, 800)
	_district("Fanshawe", -81.227005, 43.043175, 700)  # OSM node 485249472
	_district("Airport", -81.15, 43.028, 800)
	_district("Clarina", -81.223, 43.014, 600)
	# Remaining named places are OpenStreetMap place nodes (CanVec import), at the
	# coordinates OSM records; see data/geo/anchors.json for the element ids.
	_district("Pottersburg", -81.180342, 43.002108, 700)  # OSM node 485248630
	_district("The Grove", -81.187686, 43.027948, 700)  # OSM node 485248654
	_district("Northdale", -81.260570, 43.036367, 700)  # OSM node 485248764
	_district("Crumlin", -81.147803, 43.012349, 700)  # OSM node 485248932
	_district("Huron Heights", -81.201606, 43.021095, 700)  # OSM node 485249467
	_district("Medway Heights", -81.291936, 43.010111, 700)  # OSM node 485249502
	_district("Nelson Park", -81.158303, 43.001969, 700)  # OSM node 485249540
	_district("Berkshire Village", -81.288541, 42.959722, 700)  # OSM node 1993162014
	_district("Cleardale", -81.253125, 42.960000, 700)  # OSM node 1993162015
	_district("Glendale", -81.252024, 42.941218, 700)  # OSM node 1993162016
	_district("Kensal Park", -81.279078, 42.967219, 700)  # OSM node 1993166592
	_district("Manor Park", -81.267287, 42.964675, 700)  # OSM node 1993166593
	_district("Southcrest Estates", -81.271347, 42.958398, 700)  # OSM node 1993166594
	_district("Westmount", -81.289886, 42.951036, 700)  # OSM node 1993166595
	_district("White Oak", -81.244209, 42.911106, 700)  # OSM node 2012982277
	_district("Wilton Grove", -81.208238, 42.934482, 700)  # OSM node 2012982278
	_district("Glen Cairn Woods", -81.200566, 42.961559, 700)  # OSM node 2015441308
	_district("Lockwood Park", -81.236590, 42.953591, 700)  # OSM node 2015451158
	_district("Pond Mills", -81.194285, 42.955116, 700)  # OSM node 2015451164
	_district("Southdale", -81.241400, 42.946451, 700)  # OSM node 2015451170
	_district("Fairmont", -81.191710, 42.982761, 700)  # OSM node 2016927584
	avenues.append({"name": "Wonderland Road", "lon": -81.2922})
	avenues.append({"name": "Sunningdale Avenue", "lon": -81.3162})
	avenues.append({"name": "Sarnia Road", "lon": -81.33})
	avenues.append({"name": "Wharncliffe Avenue", "lon": -81.268})
	avenues.append({"name": "Second Street", "lon": -81.2656})
	avenues.append({"name": "Horton Street", "lon": -81.262})
	avenues.append({"name": "Maitland Street", "lon": -81.2595})
	avenues.append({"name": "Polk Street", "lon": -81.2572})
	avenues.append({"name": "William Street", "lon": -81.2546})
	avenues.append({"name": "Byron Street", "lon": -81.252})
	avenues.append({"name": "Blake Street", "lon": -81.2496})
	avenues.append({"name": "Coxwell Avenue", "lon": -81.2472})
	avenues.append({"name": "Grey Street", "lon": -81.246})
	avenues.append({"name": "Wellington Street", "lon": -81.245})
	avenues.append({"name": "Dufferin Avenue", "lon": -81.2438})
	avenues.append({"name": "Ferguson Street", "lon": -81.242})
	avenues.append({"name": "Medway Street", "lon": -81.2396})
	avenues.append({"name": "Dorchester Road", "lon": -81.2368})
	avenues.append({"name": "Quebec Street", "lon": -81.2205})
	avenues.append({"name": "Highbury Avenue", "lon": -81.2048})
	avenues.append({"name": "Clarke Road", "lon": -81.188})
	avenues.append({"name": "Eastern Avenue", "lon": -81.17})
	crossrows.append({"name": "Clarke Road", "lat": 43.0222})
	crossrows.append({"name": "Bisson Avenue", "lat": 43.0062})
	crossrows.append({"name": "Albert Street", "lat": 42.9882})  # OSM 27672323
	crossrows.append({"name": "Victoria Street", "lat": 42.9866})
	crossrows.append({"name": "Richmond Street", "lat": 42.9852})
	crossrows.append({"name": "York Street", "lat": 42.9836})
	crossrows.append({"name": "Queen Street", "lat": 42.982})
	crossrows.append({"name": "Dundas Street", "lat": 42.9804})
	crossrows.append({"name": "Talbot Street", "lat": 42.9788})
	crossrows.append({"name": "Webster Street", "lat": 42.9742})
	crossrows.append({"name": "Thames Street", "lat": 42.9722})  # OSM 24498394
	crossrows.append({"name": "Dufferin Avenue", "lat": 42.9695})
	crossrows.append({"name": "Hamilton Avenue", "lat": 42.9665})
	crossrows.append({"name": "Westminster Place", "lat": 42.9636})
	crossrows.append({"name": "Commissioners Road", "lat": 42.9545})
	_final_author()


func _roads_motor(name: String, raw: PackedFloat64Array) -> void:
	roads.append({"name": name, "cls": "motorway", "lanes": 6, "pts": raw})


func _hubs_raw(name: String, lon: float, lat: float, r: float, w: float) -> void:
	_hub(name, lon, lat, r, w)


func _final_author() -> void:
	# YXU runways: 05/23 is the long one, 13/31 crosses it.
	_road("runway", "YXU Runway 05/23", 1, PackedFloat64Array([
		-81.1660, 43.0205, -81.1560, 43.0250, -81.1420, 43.0315, -81.1310, 43.0365]))
	_road("runway", "YXU Runway 13/31", 1, PackedFloat64Array([
		-81.1580, 43.0360, -81.1500, 43.0280, -81.1420, 43.0200, -81.1370, 43.0150]))
	_road("runway", "YXU Taxiway", 1, PackedFloat64Array([
		-81.1600, 43.0250, -81.1520, 43.0290, -81.1440, 43.0250, -81.1400, 43.0190]))
