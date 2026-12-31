@tool
class_name CityData
extends RefCounted

## Vector model of London, Ontario.
##
## Geometry is authored as [lon, lat, lon, lat, ...] so it can be diffed and
## eyeballed on a map. The Thames reach from -81.3234 to -81.2575 uses real
## OpenStreetMap node coordinates (way 493538528, fetched 2026-12-31); the
## downtown/east reach is a hand-derived alignment verified against four real
## crossing points (Victoria, Richmond, Adelaide and Thompson Road bridges).
## See DATA.md. Run tools/fetch_osm.py to drop in authoritative geometry.

const BOUND_WEST := -81.4200
const BOUND_EAST := -81.1200
const BOUND_SOUTH := 42.9150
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
	water.append({"name": "Thames River", "cls": "river", "width": 92.0, "pts": PackedFloat64Array([-81.3233703, 42.9599873, -81.3207632, 42.9591943, -81.3180113, 42.9587153, -81.3165146, 42.9585229, -81.3141757, 42.9585465, -81.3129473, 42.9584366, -81.3109893, 42.9586407, -81.3096589, 42.9585151, -81.3080281, 42.9585779, -81.3058126, 42.9593906, -81.3042784, 42.9600344, -81.3025993, 42.9608431, -81.3002926, 42.9617853, -81.2988925, 42.9622132, -81.2975836, 42.963226, -81.2964034, 42.9655068, -81.2953466, 42.9681525, -81.2939894, 42.969754, -81.292879, 42.9709119, -81.291613, 42.9711278, -81.2902129, 42.9717441, -81.2901378, 42.9724035, -81.2900627, 42.974727, -81.2894833, 42.9753629, -81.2884963, 42.9757789, -81.2867153, 42.9759595, -81.285519, 42.9760262, -81.2838936, 42.976242, -81.2821019, 42.9766581, -81.2808949, 42.9767797, -81.2797791, 42.9768582, -81.2783709, 42.9767994, -81.2776762, 42.9767562, -81.2763217, 42.9773763, -81.2755439, 42.9777864, -81.2750369, 42.978224, -81.2744629, 42.9784281, -81.274007, 42.9784831, -81.2728965, 42.9782868, -81.2719363, 42.9781377, -81.2709924, 42.9780773, -81.2703055, 42.9781024, -81.2695384, 42.9782005, -81.268428, 42.978381, -81.2676662, 42.9785302, -81.2662929, 42.9790286, -81.2654346, 42.9794407, -81.2646407, 42.9799312, -81.2632835, 42.9805749, -81.2612652, 42.9812614, -81.260156, 42.9815011, -81.2589145, 42.9814524, -81.2574917, 42.9813663, -81.2568, 42.9804, -81.256, 42.9796, -81.2545, 42.9788, -81.2528, 42.9781, -81.251, 42.9776, -81.249, 42.9772, -81.247, 42.9769, -81.245, 42.9766, -81.2425, 42.9763, -81.24, 42.976, -81.237, 42.9757, -81.2335, 42.9755, -81.23, 42.9754, -81.226, 42.9753, -81.222, 42.975, -81.218, 42.9744, -81.214, 42.9739, -81.2097, 42.9737, -81.205, 42.9736, -81.2, 42.9738, -81.194, 42.9744, -81.188, 42.9752, -81.181, 42.9763, -81.174, 42.9775, -81.167, 42.9788, -81.16, 42.98, -81.152, 42.9816, -81.144, 42.9832, -81.136, 42.985, -81.126, 42.9872])})
	water.append({"name": "Medway Creek", "cls": "river", "width": 34.0, "pts": PackedFloat64Array([-81.2745, 43.0235, -81.271, 43.0175, -81.2683, 43.0145, -81.266, 43.01, -81.264, 43.005, -81.2625, 43.0, -81.2608, 42.9932, -81.2592, 42.9905, -81.2572, 42.989, -81.2568, 42.986, -81.2566, 42.983, -81.2562, 42.981, -81.256, 42.9796])})
	water.append({"name": "North Branch Thames", "cls": "creek", "width": 20.0, "pts": PackedFloat64Array([-81.368, 42.99, -81.35, 42.987, -81.334, 42.983, -81.322, 42.979, -81.312, 42.975, -81.301, 42.9735, -81.29, 42.974, -81.28, 42.9748, -81.27, 42.9758, -81.262, 42.9772])})
	water.append({"name": "Sunners Creek", "cls": "creek", "width": 16.0, "pts": PackedFloat64Array([-81.318, 42.94, -81.308, 42.95, -81.299, 42.958, -81.293, 42.965, -81.29, 42.971])})
	water.append({"name": "Petrolia Creek", "cls": "creek", "width": 16.0, "pts": PackedFloat64Array([-81.213, 43.04, -81.21, 43.023, -81.206, 43.006, -81.202, 42.99, -81.198, 42.976, -81.19, 42.964, -81.178, 42.954])})
	# ---- roads: motorway ----
	_roads_motor("Highway 401", PackedFloat64Array([-81.42, 42.941, -81.38, 42.945, -81.34, 42.9475, -81.31, 42.95, -81.29, 42.952, -81.265, 42.9505, -81.24, 42.947, -81.215, 42.9455, -81.19, 42.948, -81.16, 42.952, -81.13, 42.956, -81.12, 42.9575]))
	_roads_motor("Highway 402", PackedFloat64Array([-81.352, 42.985, -81.345, 43.005, -81.33, 43.021, -81.3, 43.033, -81.27, 43.039, -81.24, 43.041, -81.21, 43.038, -81.18, 43.033, -81.155, 43.026, -81.14, 43.014, -81.131, 42.996, -81.126, 42.976, -81.12, 42.9575]))
	# ---- roads: arterials (east-west) ----
	_road("arterial", "Adelaide Street", 4, PackedFloat64Array([-81.3, 42.9898, -81.26089999999999, 42.9875, -81.22295, 42.9891, -81.185, 42.9878]))
	_road("arterial", "Victoria Street", 4, PackedFloat64Array([-81.29, 42.988200000000006, -81.256, 42.9859, -81.223, 42.987500000000004, -81.19, 42.986200000000004]))
	_road("arterial", "Richmond Street", 4, PackedFloat64Array([-81.3, 42.9868, -81.26089999999999, 42.9845, -81.22295, 42.9861, -81.185, 42.9848]))
	_road("arterial", "York Street", 4, PackedFloat64Array([-81.29, 42.985200000000006, -81.256, 42.9829, -81.223, 42.984500000000004, -81.19, 42.983200000000004]))
	_road("arterial", "Queen Street", 4, PackedFloat64Array([-81.31, 42.9836, -81.2658, 42.9813, -81.22290000000001, 42.9829, -81.18, 42.9816]))
	_road("arterial", "Dundas Street", 4, PackedFloat64Array([-81.315, 42.982000000000006, -81.26841999999999, 42.9797, -81.22321, 42.981300000000005, -81.178, 42.980000000000004]))
	_road("arterial", "Talbot Street", 4, PackedFloat64Array([-81.3, 42.9804, -81.26089999999999, 42.9781, -81.22295, 42.9797, -81.185, 42.9784]))
	_road("arterial", "Webster Street", 4, PackedFloat64Array([-81.29, 42.97580000000001, -81.256, 42.9735, -81.223, 42.975100000000005, -81.19, 42.973800000000004]))
	_road("arterial", "Fanshewe Street", 4, PackedFloat64Array([-81.29, 42.973800000000004, -81.256, 42.9715, -81.223, 42.9731, -81.19, 42.9718]))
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
	_road("arterial", "Yonge Street", 4, PackedFloat64Array([-81.2128, 42.9545, -81.2146, 42.97325, -81.2135, 42.992]))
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
	_rect("park", "Victoria Park", -81.2506, 42.9794, -81.2452, 42.9832)
	_rect("park", "Bonshaw Park", -81.2662, 42.9792, -81.2592, 42.9842)
	_rect("park", "Springbank Park", -81.2702, 42.9978, -81.2592, 43.0072)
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
	_district("Wortley Village", -81.254, 42.99, 600)
	_district("Aye Hill", -81.252, 42.998, 700)
	_district("Springbank", -81.266, 43.003, 800)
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
	_district("Fanshawe", -81.28, 42.997, 600)
	_district("Airport", -81.15, 43.028, 800)
	_district("Clarina", -81.223, 43.014, 600)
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
	crossrows.append({"name": "Adelaide Street", "lat": 42.9882})
	crossrows.append({"name": "Victoria Street", "lat": 42.9866})
	crossrows.append({"name": "Richmond Street", "lat": 42.9852})
	crossrows.append({"name": "York Street", "lat": 42.9836})
	crossrows.append({"name": "Queen Street", "lat": 42.982})
	crossrows.append({"name": "Dundas Street", "lat": 42.9804})
	crossrows.append({"name": "Talbot Street", "lat": 42.9788})
	crossrows.append({"name": "Webster Street", "lat": 42.9742})
	crossrows.append({"name": "Fanshewe Street", "lat": 42.9722})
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
