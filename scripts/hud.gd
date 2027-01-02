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
var time_panel: PanelContainer
var time_box: VBoxContainer
var time_grid: GridContainer
var time_slider: HSlider
var reload_btn: Button
var hint_lbl: Label
var _probe_left := 1.0
var touch_src := "?"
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
	time_panel = PanelContainer.new()
	time_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	time_panel.offset_left = -210
	time_panel.offset_top = -116
	time_panel.offset_right = 210
	time_panel.offset_bottom = -26
	root.add_child(time_panel)
	time_box = VBoxContainer.new()
	time_box.add_theme_constant_override("separation", 4)
	time_panel.add_child(time_box)

	time_slider = HSlider.new()
	time_slider.min_value = 0.0
	time_slider.max_value = 24.0
	time_slider.step = 0.05
	time_slider.custom_minimum_size = Vector2(250, 26)
	time_slider.value = 13.5 if main == null else main.tod
	time_slider.value_changed.connect(func(v: float) -> void:
		if main != null:
			main.set_tod(v))
	time_box.add_child(time_slider)

	# a grid instead of a row: on a phone this lives on the left edge and has to
	# stack, and 44 px is the smallest touch target that is not frustrating
	time_grid = GridContainer.new()
	time_grid.columns = 4
	time_grid.add_theme_constant_override("h_separation", 6)
	time_grid.add_theme_constant_override("v_separation", 6)
	time_box.add_child(time_grid)
	for preset in [["Dawn", 6.4], ["Noon", 13.0], ["Dusk", 19.1], ["Night", 22.4]]:
		var b := Button.new()
		b.text = String(preset[0])
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(74, 40)
		b.pressed.connect(func() -> void:
			time_slider.value = float(preset[1])
			if main != null:
				main.set_tod(float(preset[1])))
		time_grid.add_child(b)

	if OS.has_feature("web") or build_id != "":
		reload_btn = Button.new()
		reload_btn.text = "Reload build"
		reload_btn.focus_mode = Control.FOCUS_NONE
		reload_btn.custom_minimum_size = Vector2(74, 40)
		reload_btn.tooltip_text = "Clear Safari/CDN caches and fetch a fresh build"
		reload_btn.pressed.connect(_hard_reload)
		time_grid.add_child(reload_btn)

	hint_lbl = Label.new()
	hint_lbl.text = "drag to travel through the day - night windows light up on their own"
	hint_lbl.add_theme_font_size_override("font_size", 11)
	hint_lbl.add_theme_color_override("font_color", Color(0.7, 0.76, 0.84, 0.8))
	time_box.add_child(hint_lbl)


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
		touch_src = "ds"
		return true
	for f in ["web_ios", "web_android", "mobile"]:
		if OS.has_feature(f):
			touch_src = f
			return true
	var r: Variant = _js("JSON.stringify({t:(navigator.maxTouchPoints||0),c:window.matchMedia('(pointer: coarse)').matches})")
	if r is Dictionary and (r as Dictionary).has("result"):
		var parsed: Variant = JSON.parse_string(String((r as Dictionary)["result"]))
		if parsed is Dictionary:
			var d: Dictionary = parsed
			if float(d.get("t", 0.0)) > 0.0 and bool(d.get("c", false)):
				touch_src = "js"
				return true
			touch_src = "js0"
			return false
	touch_src = "none"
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
	touch.diag_src = touch_src
	touch.block = []
	if player != null:
		player.touch_layer_on = on
	if player != null:
		player.look_from_raw_touch = not on
	var vs: Vector2 = get_viewport().get_visible_rect().size
	if on:
		# iOS: the bottom edge belongs to the home-indicator swipe and the centre
		# of the screen to look-drags, so the clock moves to the left edge
		time_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
		time_panel.offset_left = 10
		time_panel.offset_top = maxf(150.0, vs.y * 0.28)
		time_panel.offset_right = 186
		time_panel.offset_bottom = time_panel.offset_top + 250
		time_grid.columns = 2
		hint_lbl.visible = false
		time_slider.custom_minimum_size = Vector2(150, 34)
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
		time_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		time_panel.offset_left = -210
		time_panel.offset_top = -116
		time_panel.offset_right = 210
		time_panel.offset_bottom = -26
		time_grid.columns = 4
		hint_lbl.visible = true
		time_slider.custom_minimum_size = Vector2(250, 26)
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
	if touch_on and touch != null:
		# the pad is the sole owner of touch semantics, and it is fed here rather than
		# through GUI picking so that one coordinate space governs both drawing and
		# hit zones; a Control rect that lags an orientation change used to silently
		# turn the whole pad into an invisible no-op
		touch.push(e)


func _sync_pad_block() -> void:
	## The pad resolves geometry through _vp() while its presets are real Controls;
	## publish the panel rect to the pad so the two agree every frame.
	if touch == null:
		return
	var rects: Array[Rect2] = []
	if touch_on and time_panel != null and time_panel.visible:
		var gr: Rect2 = time_panel.get_global_rect()
		if gr.size.x > 1.0:
			rects.append(gr.grow(6.0))
	touch.block = rects


func _process(_dt: float) -> void:
	if player == null or world == null:
		return
	_sync_pad_block()
	touch.player = player
	# JavaScriptBridge returns nothing when queried from _ready; poll until the
	# page has answered so the HUD can name the build the phone actually loaded
	if build_id == "":
		_probe_left -= _dt
		if _probe_left <= 0.0:
			build_id = _web_build_id()
			_probe_left = 1.0
			if build_id != "" and time_grid != null and reload_btn != null:
				reload_btn.text = "Build " + build_id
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
		help.text = "left thumb stick to fly\ndrag the scene to look\nright side: UP/DOWN/BOOST/MODE\nclock lives on the left edge"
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

	var R := 104.0
	var BTN := 94.0
	var KNOB := 50.0
	var portrait := false
	var laid_out := Vector2.ZERO
	var gui_hits := 0
	var raw_hits := 0
	var diag_src := "?"
	var seen_screen := 0
	## Rects owned by real Controls (the clock presets, the reload button). Without
	## this the same touch that pressed Noon also began a look drag, so the UI
	## appeared to hijack the camera.
	var block: Array[Rect2] = []
	# bottom clearance for the iOS home-indicator swipe zone
	var M := 26.0
	const LOOK_SENS := 0.0052
	const DEAD := 0.16

	func _ready() -> void:
		# deliberately outside GUI picking: drawing resolves through _vp(), and if the
		# control's own rect disagreed with it - empty on the first frames, or still the
		# pre-rotation size after an orientation change - the pad rendered in the right
		# place while hit-testing somewhere else. Visible controls that receive no input
		# is precisely "none of the buttons or joystick work".
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		focus_mode = Control.FOCUS_NONE
		_layout()

	## An anchored Control under a CanvasLayer reports size (0, 0) for the first
	## frames. Layout from that and every control lands at negative coordinates -
	## invisible, and with every touch falling through to the look zone, which is
	## exactly the "I can only rotate the camera" report.
	## Test seam: force a viewport without a real window resize (headless cannot
	## rotate). Never set by the game.
	var vp_override := Vector2.ZERO


	func _vp() -> Vector2:
		if vp_override.x >= 80.0 and vp_override.y >= 80.0:
			return vp_override
		# window before control size: after a rotation the control can keep reporting
		# the old portrait rect, and sizing the stick off that drops it below a
		# landscape screen - "movement joystick now missing from landscape"
		var sz := Vector2.ZERO
		var win := get_window()
		if win != null:
			sz = win.get_visible_rect().size
		if sz.x < 80.0 or sz.y < 80.0:
			sz = size
		if sz.x < 80.0 or sz.y < 80.0:
			var ds: Vector2 = DisplayServer.window_get_size()
			if ds.x > 80.0 and ds.y > 80.0:
				sz = ds
		if sz.x < 80.0 or sz.y < 80.0:
			# never lay out blind: sizing off a zero rect puts every control and
			# every hit zone off-screen, which reads to the user as "no controls"
			sz = Vector2(1280.0, 720.0)
		return sz


	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			_layout()
			queue_redraw()


	func _layout() -> void:
		var scr := _vp()
		portrait = scr.y > scr.x * 1.08
		# both widgets scale off the SHORT axis so an iPhone on its side (844 x 390)
		# gets the same usable stick as one held upright instead of one twice the
		# height of the screen
		var narrow := minf(scr.x, scr.y)
		R = clampf(narrow * 0.19, 58.0, 104.0)
		BTN = clampf(narrow * 0.17, 56.0, 86.0)
		KNOB = R * 0.42
		# clearance for the home indicator, and so MODE clears the build badge
		M = 54.0
		base = Vector2(R + 46.0, scr.y - R - M - 22.0)
		# explicit gaps: without them the padding in _zone() makes neighbouring
		# buttons overlap, and a tap on BOOST lands on UP
		var gap := maxf(14.0, BTN * 0.16)
		var pitch := BTN + gap
		if portrait:
			var cx := scr.x - BTN - 34.0
			var yb := scr.y - BTN - M - 22.0
			buttons = {
				"MODE": Rect2(Vector2(cx, yb), Vector2(BTN, BTN)),
				"BOOST": Rect2(Vector2(cx, yb - pitch), Vector2(BTN, BTN)),
				"DOWN": Rect2(Vector2(cx, yb - pitch * 2.0), Vector2(BTN, BTN)),
				"UP": Rect2(Vector2(cx, yb - pitch * 3.0), Vector2(BTN, BTN)),
			}
		else:
			var col_r := scr.x - BTN - 34.0
			var col_l := col_r - pitch
			var row_b := scr.y - BTN - M - 22.0
			var row_t := row_b - pitch
			buttons = {
				"UP": Rect2(Vector2(col_l, row_t), Vector2(BTN, BTN)),
				"DOWN": Rect2(Vector2(col_r, row_t), Vector2(BTN, BTN)),
				"BOOST": Rect2(Vector2(col_l, row_b), Vector2(BTN, BTN)),
				"MODE": Rect2(Vector2(col_r, row_b), Vector2(BTN, BTN)),
			}


	func _reposition(p: Vector2) -> void:
		var scr := _vp()
		base = Vector2(clampf(p.x, R + 20.0, scr.x * 0.44), clampf(p.y, R + 20.0, scr.y - R - M - 12.0))

	func _zone(p: Vector2) -> String:
		if base == Vector2.ZERO:
			_layout()
		if p.distance_to(base) <= R * 1.55:
			return "stick"
		for k in buttons:
			if (buttons[k] as Rect2).grow(6.0).has_point(p):
				return "btn:" + String(k)
		return "look"

	## The single entry point for pad input. Returns true when the event was consumed.
	func push(e: InputEvent) -> bool:
		var idx := -999
		var kind := ""
		var pos := Vector2.ZERO
		var screen := false
		if e is InputEventScreenTouch:
			idx = e.index
			kind = "down" if e.pressed else "up"
			pos = e.position
			screen = true
		elif e is InputEventScreenDrag:
			idx = e.index
			kind = "move"
			pos = e.position
			screen = true
		elif e is InputEventMouseButton:
			idx = 900
			kind = "down" if e.pressed else "up"
			pos = e.position
		elif e is InputEventMouseMotion and (e.button_mask != 0 or fingers.has(900)):
			idx = 900
			kind = "move"
			pos = e.position
		else:
			return false
		if screen:
			seen_screen = Time.get_ticks_msec()
			gui_hits += 1
			if player != null:
				player.is_touch = true
		elif seen_screen > 0 and Time.get_ticks_msec() - seen_screen < 300:
			# iOS Godot can emit a synthesised mouse event beside the real touch;
			# handling both presses the stick and starts a look drag at the same time,
			# which feels like the joystick fighting the camera
			return false
		# only presses are blocked; a stick that slides over the panel must keep
		# tracking and still release cleanly
		if kind == "down":
			for r in block:
				if r.has_point(pos):
					return false
		raw_hits += 1
		_handle(idx, kind, pos)
		return true


	func _dt_layout() -> void:
		_layout()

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
		# cheap (a dozen primitives) and it keeps the pad correct through an
		# orientation change, where the first _layout() may have used size (0, 0)
		_layout()
		queue_redraw()

	func _draw() -> void:
		_layout()
		var f := ThemeDB.fallback_font
		# I cannot see this device, so make the page report its own state: which
		# detector fired, whether GUI input ever reaches the pad, and what rect it
		# thinks the screen is. One screenshot then says where the chain is broken.
		var scr := _vp()
		var line := "pad  rect %.0fx%.0f  gui %d  raw %d  src %s  touch %d" % [
			scr.x, scr.y, gui_hits, raw_hits, diag_src, 1 if (player != null and player.is_touch) else 0]
		draw_string(f, Vector2(8, 18), line, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.55, 0.95, 0.75, 0.95))
		var ink := Color(0.92, 0.95, 1.0, 0.9)
		var soft := Color(0.10, 0.13, 0.18, 0.34)
		draw_circle(base, R, soft)
		draw_arc(base, R, 0.0, TAU, 56, Color(0.85, 0.9, 1.0, 0.42), 3.0)
		draw_circle(base + knob, KNOB, Color(0.88, 0.93, 1.0, 0.62 if stick_owner == -1 else 0.85))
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
