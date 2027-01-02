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
var touch: TouchPad
var touch_on := false
var build_id := ""


func _ready() -> void:
	layer = 10
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# added first so every other widget keeps input priority over the touch layer
	touch = TouchPad.new()
	touch.name = "TouchPad"
	root.add_child(touch)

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

	# phones get the on-screen controls immediately; J reveals them on desktop
	touch.visible = false
	build_id = _web_build_id()
	if _wants_touch():
		_set_touch(true)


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
	if OS.has_feature("web") or build_id != "":
		var rrow := HBoxContainer.new()
		rrow.add_theme_constant_override("separation", 8)
		box.add_child(rrow)
		var rb := Button.new()
		rb.text = "Nuke caches + reload"
		rb.custom_minimum_size = Vector2(180, 30)
		rb.add_theme_font_size_override("font_size", 13)
		rb.tooltip_text = "Clear Safari/CDN caches and fetch a fresh build"
		rb.pressed.connect(_hard_reload)
		rrow.add_child(rb)
		var ver := Label.new()
		ver.text = ("build %s" % build_id) if build_id != "" else "local build"
		ver.add_theme_color_override("font_color", Color(0.72, 0.78, 0.9, 0.8))
		ver.add_theme_font_size_override("font_size", 12)
		rrow.add_child(ver)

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


## JavaScriptBridge only exists in web exports, so it must be reached through
## Engine or this script fails to parse in the desktop editor.
func _js(code: String) -> Variant:
	if not Engine.has_singleton("JavaScriptBridge"):
		return null
	var jb: Object = Engine.get_singleton("JavaScriptBridge")
	return jb.call("eval", code, true)


func _web_build_id() -> String:
	var r: Variant = _js("String(window.BUILD_ID || '')")
	if r is Dictionary and (r as Dictionary).has("result"):
		return String((r as Dictionary)["result"])
	return ""


## Whether to show the on-screen controls. is_touchscreen_available() is not
## enough: iPadOS Safari reports itself as a Macintosh and answers false, which is
## exactly the device this game gets tested on, so ask the browser instead.
func _wants_touch() -> bool:
	if DisplayServer.is_touchscreen_available():
		return true
	for f in ["web_ios", "web_android", "mobile"]:
		if OS.has_feature(f):
			return true
	var r: Variant = _js("JSON.stringify({t:(navigator.maxTouchPoints||0),c:window.matchMedia('(pointer: coarse)').matches})")
	if r is Dictionary and (r as Dictionary).has("result"):
		var parsed: Variant = JSON.parse_string(String((r as Dictionary)["result"]))
		if parsed is Dictionary:
			var d: Dictionary = parsed
			return float(d.get("t", 0.0)) > 0.0 and bool(d.get("c", false))
	return false


## Clears every browser cache the iPhone will hold onto, then reloads bypassing
## the URL the CDN already cached.
func _hard_reload() -> void:
	if not OS.has_feature("web"):
		get_tree().reload_current_scene()
		return
	_js("if('caches'in window){caches.keys().then(function(k){k.forEach(function(c){caches.delete(c)})})}")
	_js("if('serviceWorker'in navigator){navigator.serviceWorker.getRegistrations().then(function(r){r.forEach(function(x){x.unregister()})})}")
	_js("location.href=location.pathname+'?nocache='+Date.now()")


## Turn the on-screen controls on/off. Touch is on by default for phones and
## tablets; `J` toggles it on a desktop so the layout can be checked.
func _set_touch(on: bool) -> void:
	if touch_on == on or touch == null:
		return
	touch_on = on
	touch.visible = on
	touch.active = on
	if player != null:
		player.look_from_raw_touch = not on
	if on:
		# the stick owns the bottom-left corner, so the map moves out of it
		minimap.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		minimap.offset_left = -246
		minimap.offset_top = 60
		minimap.offset_right = -16
		minimap.offset_bottom = 290
		help.set_anchors_preset(Control.PRESET_TOP_LEFT)
		help.offset_left = 16
		help.offset_top = 64
		help.offset_right = 460
		help.offset_bottom = 150
		info.add_theme_font_size_override("font_size", 15)
	else:
		minimap.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		minimap.offset_left = 16
		minimap.offset_top = -256
		minimap.offset_right = 256
		minimap.offset_bottom = -16
		help.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		help.offset_left = -360
		help.offset_top = -150
		help.offset_right = -16
		help.offset_bottom = -14
		info.add_theme_font_size_override("font_size", 13)


func toggle_touch() -> void:
	_set_touch(not touch_on)


func _input(e: InputEvent) -> void:
	# do not consume: the clock buttons and place list are real Controls and must
	# still receive the same touch
	if not touch_on and (e is InputEventScreenTouch or e is InputEventScreenDrag):
		_set_touch(true)


func _process(_dt: float) -> void:
	if player == null or world == null:
		return
	touch.player = player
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
		absf(ll.y), "N" if ll.y >= 0.0 else "S", absf(ll.x), "W" if ll.x <= 0.0 else "E",
		main.district_name(pos) if main != null else "", main.street_name(pos) if main != null else "",
		world.chunks.size(), world._want, Engine.get_frames_per_second(),
	]
	var cov := world.coverage()
	progress.visible = cov < 0.995
	if touch_on:
		help.text = "left thumb stick to fly - drag anywhere else to look\nUP/DOWN climb - BOOST speed - MODE walk or fly\nDawn/Noon/Dusk/Night set the clock"
	else:
		help.text = "click to look around\nWASD move - Shift boost - Q/E down/up\nM street / drone - P places - H hide - T river tour\n[ and ] nudge the clock - J touch controls"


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


## On-screen controls for touch devices: left thumb stick, drag-to-look anywhere
## else, and a right-hand button cluster. This is a single full-rect Control that
## hit-routes touches itself, because Godot's anchored Controls cannot express
## "stick follows wherever the thumb landed" and because real Buttons sized for a
## mouse are unusable on a phone.
class TouchPad extends Control:
	var player: CityPlayer
	var active := false

	var base := Vector2.ZERO
	var knob := Vector2.ZERO
	var stick := Vector2.ZERO
	var stick_owner := -1
	var fingers := {}
	var buttons := {}
	var hit := Rect2()

	const R := 104.0
	const KNOB := 48.0
	const BTN := 96.0
	const LOOK_SENS := 0.0055
	const DEAD := 0.16

	func _ready() -> void:
		set_anchors_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_NONE

	func _layout() -> void:
		base = Vector2(R + 62.0, size.y - R - 58.0)
		var bx := size.x - BTN * 0.5 - 58.0
		var by := size.y - BTN * 0.5 - 58.0
		buttons = {
			"UP": Rect2(Vector2(bx - BTN * 1.7, by - BTN * 0.1), Vector2(BTN, BTN)),
			"DOWN": Rect2(Vector2(bx - BTN * 0.1, by - BTN * 0.1), Vector2(BTN, BTN)),
			"BOOST": Rect2(Vector2(bx - BTN * 0.9, by - BTN * 1.95), Vector2(BTN, BTN)),
			"MODE": Rect2(Vector2(bx - BTN * 1.7, by - BTN * 1.95), Vector2(BTN, BTN)),
		}

	func _reposition(p: Vector2) -> void:
		base = Vector2(clampf(p.x, R + 20.0, size.x * 0.42), clampf(p.y, R + 20.0, size.y - R - 20.0))

	func _zone(p: Vector2) -> String:
		if base == Vector2.ZERO:
			_layout()
		if p.distance_to(base) <= R * 1.55:
			return "stick"
		for k in buttons:
			if (buttons[k] as Rect2).grow(10.0).has_point(p):
				return "btn:" + String(k)
		return "look"

	func _gui_input(e: InputEvent) -> void:
		# mouse is folded into the same finger table so this is testable on desktop,
		# but Godot's web export also synthesises mouse events from touches: ignore
		# the mouse once real touch is in play or every tap would look twice
		if (e is InputEventMouseButton or e is InputEventMouseMotion) and player != null and player.is_touch:
			return
		var idx := -999
		var kind := ""
		var pos := Vector2.ZERO
		if e is InputEventScreenTouch:
			idx = e.index
			kind = "down" if e.pressed else "up"
			pos = e.position
		elif e is InputEventScreenDrag:
			idx = e.index
			kind = "move"
			pos = e.position
		elif e is InputEventMouseButton:
			idx = 900
			kind = "down" if e.pressed else "up"
			pos = e.position
		elif e is InputEventMouseMotion and e.button_mask != 0:
			idx = 900
			kind = "move"
			pos = e.position
		else:
			return
		_handle(idx, kind, pos)
		accept_event()

	func _handle(idx: int, kind: String, pos: Vector2) -> void:
		if kind == "down":
			var z := _zone(pos)
			fingers[idx] = z
			if z == "stick":
				stick_owner = idx
				_reposition(pos)
				_stick_to(pos)
			elif z.begins_with("btn:"):
				_press(z.substr(4))
			else:
				fingers[idx] = "look:" + str(pos.x) + "," + str(pos.y)
		elif kind == "up":
			if not fingers.has(idx):
				return
			var f := String(fingers[idx])
			fingers.erase(idx)
			if idx == stick_owner:
				stick_owner = -1
				stick = Vector2.ZERO
				knob = Vector2.ZERO
				if player != null:
					player.touch_move = Vector2.ZERO
			elif f.begins_with("btn:"):
				_release(f.substr(4))
		else:
			var fv := String(fingers.get(idx, ""))
			if idx == stick_owner:
				_stick_to(pos)
			elif fv.begins_with("look:"):
				var prev := _parse(fv.substr(5))
				fingers[idx] = "look:" + str(pos.x) + "," + str(pos.y)
				if player != null:
					player.look_delta((pos - prev) * LOOK_SENS)
		queue_redraw()

	func _parse(s: String) -> Vector2:
		var parts := s.split(",")
		if parts.size() < 2:
			return Vector2.ZERO
		return Vector2(float(parts[0]), float(parts[1]))

	func _stick_to(p: Vector2) -> void:
		var v := p - base
		if v.length() > R:
			v = v.normalized() * R
		knob = v
		stick = v / R
		if player == null:
			return
		var m := stick
		if m.length() < DEAD:
			m = Vector2.ZERO
		else:
			m = ((m.length() - DEAD) / (1.0 - DEAD)) * m.normalized()
		# screen up is -y and should mean forward
		player.touch_move = Vector2(m.x, -m.y)

	func _press(name: String) -> void:
		if player == null:
			return
		match name:
			"UP":
				# on foot this is a jump; climbing does nothing at street level
				if player.mode == CityPlayer.Mode.STREET:
					player.jump()
				else:
					player.touch_climb = 1.0
			"DOWN":
				player.touch_climb = -1.0
			"BOOST":
				player.touch_boost = true
			"MODE":
				player.set_mode(
					CityPlayer.Mode.STREET if player.mode == CityPlayer.Mode.DRONE else CityPlayer.Mode.DRONE
				)
			"JUMP":
				player.jump()

	func _release(name: String) -> void:
		if player == null:
			return
		match name:
			"UP", "DOWN":
				player.touch_climb = 0.0
			"BOOST":
				player.touch_boost = false

	func _process(_dt: float) -> void:
		if stick_owner != -1 or fingers.size() > 0:
			queue_redraw()

	func _draw() -> void:
		_layout()
		var ink := Color(0.92, 0.95, 1.0, 0.9)
		var soft := Color(0.10, 0.13, 0.18, 0.34)
		draw_circle(base, R, soft)
		draw_arc(base, R, 0.0, TAU, 56, Color(0.85, 0.9, 1.0, 0.42), 3.0)
		draw_circle(base + knob, KNOB, Color(0.88, 0.93, 1.0, 0.62 if stick_owner == -1 else 0.85))
		var f := ThemeDB.fallback_font
		for k in buttons:
			var r: Rect2 = buttons[k]
			var held := fingers.values().has("btn:" + String(k))
			draw_rect(r.grow(1.0), Color(0.05, 0.07, 0.10, 0.42))
			draw_rect(r, Color(0.85, 0.9, 1.0, 0.30 if not held else 0.75), false, 2.0)
			var lbl := String(k)
			if lbl == "UP" and player != null and player.mode == CityPlayer.Mode.STREET:
				lbl = "JUMP"
			draw_string(
				f,
				r.position + Vector2(0, r.size.y * 0.5 + 7.0),
				lbl,
				HORIZONTAL_ALIGNMENT_CENTER,
				r.size.x,
				22,
				ink if not held else Color(1.0, 0.86, 0.5)
			)
