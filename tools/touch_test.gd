@tool
extends SceneTree

## Exercises the HUD's touch routing without a device: feed synthetic
## InputEventScreenTouch / ScreenDrag into TouchPad._gui_input and assert that a
## real CityPlayer ends up with the right movement, climb and yaw values.


func _down(idx: int, p: Vector2) -> InputEvent:
	var e := InputEventScreenTouch.new()
	e.index = idx
	e.pressed = true
	e.position = p
	return e


func _up(idx: int, p: Vector2) -> InputEvent:
	var e := InputEventScreenTouch.new()
	e.index = idx
	e.pressed = false
	e.position = p
	return e


func _drag(idx: int, from: Vector2, to: Vector2) -> InputEvent:
	var e := InputEventScreenDrag.new()
	e.index = idx
	e.position = to
	e.relative = to - from
	e.pressure = 1.0
	return e


func _initialize() -> void:
	var pad = load("res://scripts/hud.gd").TouchPad.new()
	var pl: CityPlayer = CityPlayer.new()
	root.add_child(pl)
	root.add_child(pad)
	pad.player = pl
	pad.size = Vector2(1440, 810)
	pad._layout()
	var fails := 0

	# 1. thumb lands in the stick zone and pushes forward-left
	var land: Vector2 = pad.base + Vector2(-40.0, -90.0)
	pad._gui_input(_down(0, land))
	pad._gui_input(_drag(0, land, pad.base + Vector2(-70.0, -100.0)))
	if pl.touch_move.length() <= 0.1:
		print("FAIL stick produced no movement")
		fails += 1
	elif pl.touch_move.y <= 0.0:
		print("FAIL screen-up should mean forward, got y=%.2f" % pl.touch_move.y)
		fails += 1
	else:
		print("ok stick forward=%.2f strafe=%.2f" % [pl.touch_move.y, pl.touch_move.x])
	pad._gui_input(_up(0, pad.base + Vector2(-70.0, -100.0)))
	if pl.touch_move != Vector2.ZERO:
		print("FAIL stick did not re-centre on release")
		fails += 1
	else:
		print("ok stick centres on release")

	# 2. deadzone
	var tiny: Vector2 = pad.base + Vector2(8.0, 8.0)
	pad._gui_input(_down(0, tiny))
	if pl.touch_move != Vector2.ZERO:
		print("FAIL deadzone not honoured")
		fails += 1
	else:
		print("ok deadzone honoured")
	pad._gui_input(_up(0, tiny))

	# 3. drag on empty canvas looks around; yaw must change, pitch too
	var y0 := pl.yaw
	var p0 := pl.pitch
	var a := Vector2(900, 300)
	pad._gui_input(_down(1, a))
	pad._gui_input(_drag(1, a, a + Vector2(120, 60)))
	if absf(pl.yaw - y0) < 0.01 or absf(pl.pitch - p0) < 0.001:
		print("FAIL look drag did not rotate the camera (dyaw=%.4f dpitch=%.4f)" % [pl.yaw - y0, pl.pitch - p0])
		fails += 1
	else:
		print("ok look dyaw=%.3f dpitch=%.3f" % [pl.yaw - y0, pl.pitch - p0])
	pad._gui_input(_up(1, a + Vector2(120, 60)))

	# 4. two fingers: stick and look at once must not fight each other
	pad._gui_input(_down(0, pad.base))
	pad._gui_input(_down(2, Vector2(1000, 400)))
	pad._gui_input(_drag(2, Vector2(1000, 400), Vector2(1040, 400)))
	pad._gui_input(_drag(0, pad.base, pad.base + Vector2(90.0, 0.0)))
	if pl.touch_move.x <= 0.5:
		print("FAIL stick ignored while a second finger looked")
		fails += 1
	else:
		print("ok multitouch: stick + look independent")
	pad._gui_input(_up(0, pad.base + Vector2(90.0, 0.0)))
	pad._gui_input(_up(2, Vector2(1040, 400)))

	# 5. climb buttons
	var r: Rect2 = pad.buttons["UP"]
	var c := r.position + r.size * 0.5
	pad._gui_input(_down(3, c))
	if pl.touch_climb != 1.0:
		print("FAIL UP button, climb=%.2f" % pl.touch_climb)
		fails += 1
	else:
		print("ok UP climbs")
	pad._gui_input(_up(3, c))
	if pl.touch_climb != 0.0:
		print("FAIL UP stuck on")
		fails += 1
	var dr: Rect2 = pad.buttons["DOWN"]
	var dc := dr.position + dr.size * 0.5
	pad._gui_input(_down(4, dc))
	if pl.touch_climb != -1.0:
		print("FAIL DOWN button")
		fails += 1
	else:
		print("ok DOWN descends")
	pad._gui_input(_up(4, dc))
	var br: Rect2 = pad.buttons["BOOST"]
	var bc := br.position + br.size * 0.5
	pad._gui_input(_down(5, bc))
	if not pl.touch_boost:
		print("FAIL BOOST button")
		fails += 1
	else:
		print("ok BOOST engages")
	pad._gui_input(_up(5, bc))
	if pl.touch_boost:
		print("FAIL BOOST stuck on")
		fails += 1

	# 6. taps in the stick's capture radius must never turn into a look
	var y1 := pl.yaw
	pad._gui_input(_down(6, pad.base + Vector2(0, -140.0)))
	pad._gui_input(_drag(6, pad.base + Vector2(0, -140.0), pad.base + Vector2(200, -140.0)))
	if absf(pl.yaw - y1) > 0.0005:
		print("FAIL stick region leaked into look")
		fails += 1
	else:
		print("ok stick region does not rotate the view")

	# 7. geometry: every control must land INSIDE the viewport. This is the
	# regression that produced "no movement controls" on the phone: the anchored
	# Control reported size (0, 0), so base was negative and the pad drew off-screen.
	var vpr: Vector2 = (root as Viewport).get_visible_rect().size
	for cfg in [[Vector2(1440, 810), "landscape"], [Vector2(720, 1560), "portrait"], [Vector2(390, 844), "phone-portrait"], [Vector2.ZERO, "unsized"]]:
		pad.size = cfg[0] as Vector2
		pad._layout()
		var ref: Vector2 = pad._vp()
		var b: Vector2 = pad.base
		var ok: bool = b.x > float(pad.R) * 0.5 and b.y > float(pad.R) * 0.5 and b.x < ref.x and b.y < ref.y
		for k in pad.buttons:
			var rr: Rect2 = pad.buttons[k]
			if rr.position.x < 0.0 or rr.position.y < 0.0:
				ok = false
			if rr.end.x > ref.x + 1.0 or rr.end.y > ref.y + 1.0:
				ok = false
		# the HIT RECT, not just the drawing surface: a pad that renders at the right
		# place but whose Control rect stays empty is visible and untappable, which is
		# exactly the "none of the buttons or joystick work" report
		var gr: Rect2 = pad.get_global_rect()
		if gr.size.x < ref.x * 0.9 or gr.size.y < ref.y * 0.9:
			print("FAIL layout %s: hit rect %s does not cover the screen %s" % [cfg[1], gr, ref])
			fails += 1
		else:
			print("ok hit rect %s covers %s (%s)" % [gr.size, ref, cfg[1]])
		if not ok:
			print("FAIL layout %s: base=%s ref=%s buttons=%s" % [cfg[1], b, ref, pad.buttons])
			fails += 1
		else:
			print("ok layout %s: stick at %s, all buttons on screen" % [cfg[1], b])
	# stick and button cluster must not overlap each other in either aspect
	pad.size = Vector2(720, 1560)
	pad._layout()
	var sb: Rect2 = pad.buttons["MODE"]
	if sb.position.distance_to(pad.base) < float(pad.R) * 1.15:
		print("FAIL portrait: stick overlaps MODE button")
		fails += 1
	else:
		print("ok portrait: stick and buttons do not overlap")
	# deadzone must not swallow a full-deflection drag
	pad.size = Vector2(1440, 810)
	pad._layout()
	var deep: Vector2 = pad.base + Vector2(0.0, -float(pad.R) * 2.0)
	pad._gui_input(_down(7, pad.base))
	pad._gui_input(_drag(7, pad.base, deep))
	if pl.touch_move.y < 0.95:
		print("FAIL full deflection gives forward=%.2f" % pl.touch_move.y)
		fails += 1
	else:
		print("ok full stick deflection = forward %.2f" % pl.touch_move.y)
	pad._gui_input(_up(7, deep))

	print("TOUCH TEST %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails > 0 else 0)
