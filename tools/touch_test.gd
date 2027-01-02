@tool
extends SceneTree

## Exercises the HUD's touch routing without a device: feed synthetic
## InputEventScreenTouch / ScreenDrag into TouchPad.push and assert that a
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


func push_all() -> void:
	pass


func _initialize() -> void:
	var pad = load("res://scripts/hud.gd").TouchPad.new()
	var pl: CityPlayer = CityPlayer.new()
	root.add_child(pl)
	root.add_child(pad)
	pad.player = pl
	pad.size = Vector2(1440, 810)
	pad.vp_override = Vector2(1440, 810)
	pad._layout()
	var fails := 0

	# 1. thumb lands in the stick zone and pushes forward-left
	var land: Vector2 = pad.base + Vector2(-40.0, -90.0)
	pad.push(_down(0, land))
	pad.push(_drag(0, land, pad.base + Vector2(-70.0, -100.0)))
	if pl.touch_move.length() <= 0.1:
		print("FAIL stick produced no movement")
		fails += 1
	elif pl.touch_move.y <= 0.0:
		print("FAIL screen-up should mean forward, got y=%.2f" % pl.touch_move.y)
		fails += 1
	else:
		print("ok stick forward=%.2f strafe=%.2f" % [pl.touch_move.y, pl.touch_move.x])
	pad.push(_up(0, pad.base + Vector2(-70.0, -100.0)))
	if pl.touch_move != Vector2.ZERO:
		print("FAIL stick did not re-centre on release")
		fails += 1
	else:
		print("ok stick centres on release")

	# 2. deadzone
	var tiny: Vector2 = pad.base + Vector2(8.0, 8.0)
	pad.push(_down(0, tiny))
	if pl.touch_move != Vector2.ZERO:
		print("FAIL deadzone not honoured")
		fails += 1
	else:
		print("ok deadzone honoured")
	pad.push(_up(0, tiny))

	# 3. drag on empty canvas looks around; yaw must change, pitch too
	var y0 := pl.yaw
	var p0 := pl.pitch
	var a := Vector2(900, 300)
	pad.push(_down(1, a))
	pad.push(_drag(1, a, a + Vector2(120, 60)))
	if absf(pl.yaw - y0) < 0.01 or absf(pl.pitch - p0) < 0.001:
		print("FAIL look drag did not rotate the camera (dyaw=%.4f dpitch=%.4f)" % [pl.yaw - y0, pl.pitch - p0])
		fails += 1
	else:
		print("ok look dyaw=%.3f dpitch=%.3f" % [pl.yaw - y0, pl.pitch - p0])
	pad.push(_up(1, a + Vector2(120, 60)))

	# 4. two fingers: stick and look at once must not fight each other
	pad.push(_down(0, pad.base))
	pad.push(_down(2, Vector2(1000, 400)))
	pad.push(_drag(2, Vector2(1000, 400), Vector2(1040, 400)))
	pad.push(_drag(0, pad.base, pad.base + Vector2(90.0, 0.0)))
	if pl.touch_move.x <= 0.5:
		print("FAIL stick ignored while a second finger looked")
		fails += 1
	else:
		print("ok multitouch: stick + look independent")
	pad.push(_up(0, pad.base + Vector2(90.0, 0.0)))
	pad.push(_up(2, Vector2(1040, 400)))

	# 5. climb buttons
	var r: Rect2 = pad.buttons["UP"]
	var c := r.position + r.size * 0.5
	pad.push(_down(3, c))
	if pl.touch_climb != 1.0:
		print("FAIL UP button, climb=%.2f" % pl.touch_climb)
		fails += 1
	else:
		print("ok UP climbs")
	pad.push(_up(3, c))
	if pl.touch_climb != 0.0:
		print("FAIL UP stuck on")
		fails += 1
	var dr: Rect2 = pad.buttons["DOWN"]
	var dc := dr.position + dr.size * 0.5
	pad.push(_down(4, dc))
	if pl.touch_climb != -1.0:
		print("FAIL DOWN button")
		fails += 1
	else:
		print("ok DOWN descends")
	pad.push(_up(4, dc))
	var br: Rect2 = pad.buttons["BOOST"]
	var bc := br.position + br.size * 0.5
	pad.push(_down(5, bc))
	if not pl.touch_boost:
		print("FAIL BOOST button")
		fails += 1
	else:
		print("ok BOOST engages")
	pad.push(_up(5, bc))
	if pl.touch_boost:
		print("FAIL BOOST stuck on")
		fails += 1

	# 6. taps in the stick's capture radius must never turn into a look
	var y1 := pl.yaw
	pad.push(_down(6, pad.base + Vector2(0, -140.0)))
	pad.push(_drag(6, pad.base + Vector2(0, -140.0), pad.base + Vector2(200, -140.0)))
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
		pad.size = (cfg[0] as Vector2) * 0.37
		pad.vp_override = cfg[0] as Vector2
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
		# the pad has no Control hit rect on purpose, so what must be correct is the
		# zone classifier, evaluated in the same coordinate space as the drawing
		if String(pad._zone(pad.base)) != "stick":
			print("FAIL layout %s: stick centre misses the stick zone" % cfg[1])
			fails += 1
		for k in pad.buttons:
			var ctr: Vector2 = (pad.buttons[k] as Rect2).get_center()
			if String(pad._zone(ctr)) != "btn:" + String(k):
				print("FAIL layout %s: tap at %s resolves to %s, not %s"
					% [cfg[1], ctr, pad._zone(ctr), k])
				fails += 1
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
	pad.vp_override = Vector2(1440, 810)
	pad._layout()
	var deep: Vector2 = pad.base + Vector2(0.0, -float(pad.R) * 2.0)
	pad.push(_down(7, pad.base))
	pad.push(_drag(7, pad.base, deep))
	if pl.touch_move.y < 0.95:
		print("FAIL full deflection gives forward=%.2f" % pl.touch_move.y)
		fails += 1
	else:
		print("ok full stick deflection = forward %.2f" % pl.touch_move.y)
	pad.push(_up(7, deep))

	# 8. rotation. The control can keep reporting the pre-rotation rect while the
	# window is already landscape; sizing off the stale rect buried the stick below
	# a landscape screen - "movement joystick now missing from landscape".
	pad.size = Vector2(390, 844)
	pad.vp_override = Vector2(844, 390)
	pad._layout()
	if pad._vp() != Vector2(844, 390):
		print("FAIL rotation: _vp gave %s, expected the landscape 844x390" % pad._vp())
		fails += 1
	else:
		print("ok rotation: viewport follows the window, not the stale control rect")
	var inl: bool = pad.base.y + pad.R <= 391.0 and pad.base.x - pad.R >= 0.0
	for k in pad.buttons:
		var rr2: Rect2 = pad.buttons[k]
		if rr2.end.y > 391.0 or rr2.end.x > 845.0 or rr2.position.x < 0.0:
			inl = false
	if not inl:
		print("FAIL rotation: controls outside the landscape viewport (base=%s)" % pad.base)
		fails += 1
	else:
		print("ok rotation: stick and buttons fit the landscape viewport")
	if pad.R > 390.0 * 0.34:
		print("FAIL sizing: stick radius %.0f is too big for a 390 px tall screen" % pad.R)
		fails += 1
	else:
		print("ok sizing: stick radius %.0f leaves room on a landscape phone" % pad.R)
	# 9. MODE must clear the home-indicator swipe zone and the build badge
	pad.vp_override = Vector2(390, 844)
	pad._layout()
	var mode: Rect2 = pad.buttons["MODE"]
	if 844.0 - mode.end.y < 40.0:
		print("FAIL MODE bottom clearance %.0f px overlaps the iOS gesture area" % (844.0 - mode.end.y))
		fails += 1
	else:
		print("ok MODE clears the gesture area by %.0f px" % (844.0 - mode.end.y))
	# 10. a synthesised mouse event beside a real touch must not double-press
	pad.vp_override = Vector2(390, 844)
	pad._layout()
	var mdown := InputEventMouseButton.new()
	mdown.button_index = MOUSE_BUTTON_LEFT
	mdown.pressed = true
	mdown.position = pad.base
	var before: int = pad.fingers.size()
	pad.push(_down(0, pad.base))
	pad.push(mdown)
	if pad.fingers.size() != before + 1:
		print("FAIL dedupe: touch and its mouse twin tracked %d fingers, expected 1"
			% (pad.fingers.size() - before))
		fails += 1
	else:
		print("ok dedupe: iOS mouse twin ignored, the stick keeps the finger")
	pad.push(_up(0, pad.base))

	# 11. the safe zone: a thumb that lands beside the stick must neither move the drone
	# nor spin the camera - this was the report ("needs more of a safe zone so it does not
	# affect the camera control")
	pad.vp_override = Vector2(390, 844)
	pad._layout()
	push_all()
	var yaw0 := pl.yaw
	var pitch0 := pl.pitch
	var near_stick: Vector2 = pad.base + Vector2(0.0, float(pad.R) * 1.5)
	pad.push(_down(11, near_stick))
	if pl.touch_move.length() <= 0.05:
		print("FAIL capture: a touch at 1.5R from the stick centre did nothing")
		fails += 1
	else:
		print("ok capture: 1.5R from centre still drives the stick (mag %.2f)" % pl.touch_move.length())
	pad.push(_up(11, near_stick))
	pl.touch_move = Vector2.ZERO
	var ring: Vector2 = pad.base + Vector2(0.0, float(pad.R) * 1.85 + 40.0)
	pad.push(_down(12, ring))
	pad.push(_drag(12, ring, ring + Vector2(90.0, 50.0)))
	if absf(pl.yaw - yaw0) > 0.0005 or absf(pl.pitch - pitch0) > 0.0005:
		print("FAIL safe zone: a drag %d px outside the stick rotated the camera by %.3f rad"
			% [40, pl.yaw - yaw0])
		fails += 1
	else:
		print("ok safe zone: touch just outside capture is inert, camera did not move")
	if pl.touch_move.length() > 0.001:
		print("FAIL safe zone: an inert touch still produced movement")
		fails += 1
	pad.push(_up(12, ring + Vector2(90.0, 50.0)))
	# a deliberate look drag past the safe ring must still work
	var far_pt: Vector2 = Vector2(200.0, 300.0)
	pad.push(_down(13, far_pt))
	pad.push(_drag(13, far_pt, far_pt + Vector2(120.0, 0.0)))
	if absf(pl.yaw - yaw0) < 0.01:
		print("FAIL safe zone swallowed deliberate look drags (yaw delta %.4f)" % (pl.yaw - yaw0))
		fails += 1
	else:
		print("ok look: a drag past the safe ring still steers the camera")
	pad.push(_up(13, far_pt + Vector2(120.0, 0.0)))

	print("TOUCH TEST %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails > 0 else 0)
