@tool
class_name CityHUD
extends CanvasLayer

## Instrument layer: readout, live minimap, compass ribbon, place finder and a
## time-of-day control. Everything is built in code so the .tscn stays trivial.

const W_EW := -81.3900
const W_NS := 43.0800

var main: Node
var city: CityData
var world: CityWorld
var player: CityPlayer

var root: Control
var info: Label
var help: Label
var minimap: Minimap
var compass: Compass
var progress: ProgressBar
var places_panel: PanelContainer
var time_slider: HSlider
var ui_shown := true
var places_shown := false


func _ready() -> void:
	layer = 10
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	info = Label.new()
	info.position = Vector2(16, 12)
	info.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0))
	info.add_theme_font_size_override("font_size", 13)
	root.add_child(info)

	compass = Compass.new()
	compass.set_anchors_preset(Control.PRESET_TOP_WIDE)
	compass.offset_left = 0
	compass.offset_right = 0
	compass.offset_top = 8
	compass.offset_bottom = 46
	root.add_child(compass)

	minimap = Minimap.new()
	minimap.position = Vector2(16, 0)
	minimap.size = Vector2(240, 240)
	minimap.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	minimap.offset_left = 16
	minimap.offset_top = -256
	minimap.offset_right = 256
	minimap.offset_bottom = -16
	root.add_child(minimap)

	help = Label.new()
	help.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	help.offset_left = -360
	help.offset_top = -150
	help.offset_right = -16
	help.offset_bottom = -14
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	help.add_theme_color_override("font_color", Color(0.80, 0.85, 0.92, 0.85))
	help.add_theme_font_size_override("font_size", 12)
	root.add_child(help)

	progress = ProgressBar.new()
	progress.set_anchors_preset(Control.PRESET_CENTER_TOP)
	progress.offset_left = -170
	progress.offset_top = 56
	progress.offset_right = 170
	progress.offset_bottom = 76
	progress.show_percentage = false
	root.add_child(progress)

	_build_time()
	_build_places()


func _build_time() -> void:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	panel.offset_left = -210
	panel.offset_top = -74
	panel.offset_right = 210
	panel.offset_bottom = -16
	root.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)
	var row := HBoxContainer.new()
	box.add_child(row)
	time_slider = HSlider.new()
	time_slider.min_value = 0.0
	time_slider.max_value = 24.0
	time_slider.step = 0.05
	time_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	time_slider.custom_minimum_size = Vector2(280, 18)
	time_slider.value = 13.5 if main == null else main.tod
	time_slider.value_changed.connect(func(v: float) -> void:
		if main != null:
			main.set_tod(v))
	row.add_child(time_slider)
	for preset in [["Dawn", 6.4], ["Noon", 13.0], ["Dusk", 19.1], ["Night", 22.4]]:
		var b := Button.new()
		b.text = String(preset[0])
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func() -> void:
			time_slider.value = float(preset[1])
			if main != null:
				main.set_tod(float(preset[1])))
		row.add_child(b)
	var hint := Label.new()
	hint.text = "drag to travel through the day - night windows light up on their own"
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.7, 0.76, 0.84, 0.8))
	box.add_child(hint)


func _build_places() -> void:
	places_panel = PanelContainer.new()
	places_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	places_panel.offset_left = -268
	places_panel.offset_top = 56
	places_panel.offset_right = -12
	places_panel.offset_bottom = -90
	places_panel.visible = false
	root.add_child(places_panel)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 3)
	places_panel.add_child(outer)
	var title := Label.new()
	title.text = "FLY TO A PLACE"
	title.add_theme_font_size_override("font_size", 12)
	outer.add_child(title)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(230, 0)
	outer.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	var rows: Array = []
	for p in city.pois:
		var y := float(p["z"])
		var x := float(p["x"])
		rows.append([x * x + y * y, "poi", p])
	for d in city.districts:
		var y2 := float(d["z"])
		var x2 := float(d["x"])
		rows.append([x2 * x2 + y2 * y2 * 1.4, "district", d])
	rows.sort_custom(func(a, b) -> bool: return float(a[0]) < float(b[0]))
	for r in rows:
		var item: Dictionary = r[2]
		var b2 := Button.new()
		b2.text = String(item["name"])
		b2.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b2.focus_mode = Control.FOCUS_NONE
		var xx := float(item["x"])
		var zz := float(item["z"])
		b2.pressed.connect(func() -> void:
			if main != null:
				main.goto(Vector3(xx, 0.0, zz), String(item["name"])))
		box.add_child(b2)


func toggle_places() -> void:
	places_shown = not places_shown
	places_panel.visible = places_shown


func toggle_ui() -> void:
	ui_shown = not ui_shown
	root.visible = ui_shown


func _process(_dt: float) -> void:
	if player == null or world == null:
		return
	minimap.player = player
	minimap.world = world
	minimap.city = city
	compass.player = player
	compass.queue_redraw()
	minimap.queue_redraw()
	var pos := player.global_position
	var ll := Geo.unproject_xz(Vector2(pos.x, pos.z))
	var gh := world.ground_height(pos.x, pos.z)
	var spd := player.vel.length()
	var mode_txt := "DRONE" if player.mode == CityPlayer.Mode.DRONE else "ON FOOT"
	info.text = "%s   |   %.0f km/h   |   alt %.0f m (%.0f m AGL)   |   %.5f%c  %.5f%c\n%s   -   %s   |   built %d/%d tiles   |   %.0f fps" % [
		mode_txt, spd * 3.6, pos.y, pos.y - gh,
		absf(ll.y), "N" if ll.y >= 0.0 else "S", absf(ll.x), "W" if ll.x >= 0.0 else "E",
		main.district_name(pos) if main != null else "", main.street_name(pos) if main != null else "",
		world.chunks.size(), world._want, Engine.get_frames_per_second(),
	]
	var cov := world.coverage()
	progress.visible = cov < 0.995
	help.text = "click to look around\nWASD move - Shift boost - Q/E down/up\nM street / drone - P places - H hide - T river tour\n[ and ] nudge the clock"


class Minimap extends Control:
	var city: CityData
	var world: CityWorld
	var player: CityPlayer
	var range_m := 5200.0
	var _rivers: Array = []
	var _parks: Array = []

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		if city == null:
			return
		for w in city.water:
			_rivers.append([w["pts"], float(w["width"]), String(w["cls"]) == "lake"])
		for p in city.parks:
			_parks.append(p["ring"])

	func _draw() -> void:
		if player == null or city == null:
			return
		if _rivers.is_empty():
			for w in city.water:
				_rivers.append([w["pts"], float(w["width"]), String(w["cls"]) == "lake"])
		var r := size.x * 0.5
		draw_circle(Vector2(r, r), r, Color(0.055, 0.075, 0.068, 0.86))
		var s := r / range_m
		var c := Vector2(player.global_position.x, player.global_position.z)
		var to_px := func(p: Vector2) -> Vector2:
			return Vector2(r, r) + (p - c) * s
		for ring in _parks:
			if ring.size() < 3:
				continue
			var poly := PackedVector2Array()
			for q in ring:
				var pv: Vector2 = to_px.call(q)
				poly.append(pv)
			draw_colored_polygon(poly, Color(0.13, 0.26, 0.13, 0.75))
		for e in _rivers:
			var pts: PackedVector2Array = e[0]
			if pts.size() < 2:
				continue
			var poly := PackedVector2Array()
			for q in pts:
				var pv: Vector2 = to_px.call(q)
				poly.append(pv)
			if bool(e[2]):
				draw_colored_polygon(poly, Color(0.16, 0.34, 0.44, 0.9))
			else:
				draw_polyline(poly, Color(0.24, 0.50, 0.62, 0.95), maxf(1.6, float(e[1]) * s), true)
		for p in city.pois:
			var q: Vector2 = to_px.call(Vector2(float(p["x"]), float(p["z"])))
			if q.distance_to(Vector2(r, r)) > r - 4.0:
				continue
			draw_circle(q, 2.6, Color(1.0, 0.86, 0.45, 0.95))
		var hd := wrapf(-player.yaw, 0.0, TAU)
		var fwd := Vector2(sin(hd), -cos(hd))
		var tip := Vector2(r, r) + fwd * 11.0
		var left := Vector2(r, r) + fwd.rotated(2.5) * 8.0
		var right := Vector2(r, r) + fwd.rotated(-2.5) * 8.0
		draw_colored_polygon(PackedVector2Array([tip, left, right]), Color(1.0, 0.35, 0.28, 0.98))
		draw_arc(Vector2(r, r), r - 1.0, 0, TAU, 64, Color(0.5, 0.6, 0.7, 0.6), 1.5)
		draw_string(ThemeDB.fallback_font, Vector2(r - 5, 14), "N", HORIZONTAL_ALIGNMENT_CENTER, -1, 12, Color(0.9, 0.93, 1.0))
		draw_string(ThemeDB.fallback_font, Vector2(r - 26, size.y - 6), "%d m" % int(range_m), HORIZONTAL_ALIGNMENT_CENTER, -1, 10, Color(0.7, 0.8, 0.9, 0.7))


class Compass extends Control:
	var player: CityPlayer
	const MARKS := [[0, "N"], [45, "NE"], [90, "E"], [135, "SE"], [180, "S"], [225, "SW"], [270, "W"], [315, "NW"]]

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if player == null:
			return
		var cy := size.y * 0.66
		var hd := wrapf(rad_to_deg(-player.yaw), 0.0, 360.0)
		var px_per_deg := size.x / 110.0
		draw_line(Vector2(size.x * 0.5, cy - 12), Vector2(size.x * 0.5, cy + 4), Color(1.0, 0.6, 0.4, 0.9), 2.0)
		for m in MARKS:
			var d: float = wrapf(float(m[0]) - hd + 180.0, 0.0, 360.0) - 180.0
			if absf(d) > 52.0:
				continue
			var x := size.x * 0.5 + d * px_per_deg
			var major: bool = int(m[0]) % 90 == 0
			var col := Color(0.95, 0.97, 1.0, 1.0) if major else Color(0.65, 0.72, 0.8, 0.7)
			draw_line(Vector2(x, cy - 6), Vector2(x, cy + (6 if major else 2)), col, 2.0 if major else 1.0)
			draw_string(ThemeDB.fallback_font, Vector2(x - 12, cy + 22), String(m[1]), HORIZONTAL_ALIGNMENT_CENTER, 24, 12 if major else 10, col)
		draw_string(ThemeDB.fallback_font, Vector2(size.x * 0.5 - 30, cy - 18), "%03d" % int(round(hd)), HORIZONTAL_ALIGNMENT_CENTER, 60, 11, Color(1.0, 0.85, 0.6, 0.9))
