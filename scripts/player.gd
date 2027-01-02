@tool
class_name CityPlayer
extends Node3D

## Two ways to explore: a smooth drone camera, or a street-level walker that
## stays on the ground and cannot walk through buildings.

enum Mode { DRONE, STREET }

signal mode_changed(mode: int)

var world: CityWorld
var mode := Mode.DRONE
var yaw := 0.0
var pitch := -0.16
var vel := Vector3.ZERO
var speed := 45.0
var boost := false
var stick_up := 0.0
var captured := false
var enabled := true
var touch_look := Vector2.ZERO

# fed by the on-screen controls in the HUD (touch devices)
var touch_move := Vector2.ZERO
var touch_climb := 0.0
var touch_boost := false
var is_touch := false
var look_from_raw_touch := true
var touch_layer_on := false
var _jump_req := false

var _pitch_node: Node3D
var _cam: Camera3D
var _vy := 0.0
var _grounded := false


func _ready() -> void:
	_pitch_node = Node3D.new()
	add_child(_pitch_node)
	_cam = Camera3D.new()
	_cam.current = true
	_cam.near = 0.35
	_cam.far = 12000.0
	_cam.fov = 65.0
	_pitch_node.add_child(_cam)
	position = Vector3(0.0, 0.0, 0.0)


func place(p: Vector3, yaw_deg: float = 0.0, pitch_deg: float = -14.0) -> void:
	global_position = p
	yaw = deg_to_rad(yaw_deg)
	pitch = deg_to_rad(pitch_deg)
	vel = Vector3.ZERO
	_vy = 0.0


func camera() -> Camera3D:
	return _cam


func set_mode(m: int) -> void:
	if m == mode:
		return
	mode = m
	if mode == Mode.STREET:
		var g := world.ground_height(global_position.x, global_position.z)
		global_position.y = g + 1.75
		_cam.fov = 70.0
	else:
		_cam.fov = 65.0
	_vy = 0.0
	mode_changed.emit(mode)


func ground_alt() -> float:
	return world.ground_height(global_position.x, global_position.z)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		is_touch = true
		# when the HUD's on-screen controls are up they own touch input; raw
		# drag-to-look is only the fallback (e.g. touch layer switched off)
		if not look_from_raw_touch:
			return
		if event is InputEventScreenTouch and event.pressed:
			_look(Vector2.ZERO)
		elif event is InputEventScreenDrag:
			_look(event.relative * sensitivity() * 1.6)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			capture()
	elif event is InputEventMouseMotion and captured:
		_look(event.relative * sensitivity())


## Called by the HUD touch layer for every drag outside the stick and buttons.
func look_delta(d: Vector2) -> void:
	_look(d)


func jump() -> void:
	_jump_req = true


func sensitivity() -> float:
	return 0.0022


func capture() -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		captured = true


func release() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	captured = false


func _look(d: Vector2) -> void:
	yaw -= d.x
	pitch = clampf(pitch - d.y, -1.45, 1.45)


func _process(delta: float) -> void:
	if not enabled or world == null:
		return
	# the pointer-position steering is a desktop convenience only; on a phone the
	# synthesised mouse position from a tap would drift the camera and look exactly
	# like "only the camera responds"
	if not captured and not is_touch and not touch_layer_on and mode == Mode.DRONE:
		# fallback steering: pointer position pushes the view, centre is a deadzone
		var m: Vector2 = get_viewport().get_mouse_position()
		var vp: Vector2 = get_viewport().get_visible_rect().size
		if vp.x > 0.0 and get_viewport().gui_get_hovered_control() == null:
			var mx := clampf((m.x / vp.x - 0.5) * 2.0, -1.0, 1.0)
			var my := clampf((m.y / vp.y - 0.5) * 2.0, -1.0, 1.0)
			if absf(mx) > 0.12:
				yaw -= mx * delta * 0.55
			if absf(my) > 0.12:
				pitch = clampf(pitch + my * delta * 0.35, -1.45, 1.45)
	if mode == Mode.DRONE:
		_step_drone(delta)
	else:
		_step_street(delta)
	rotation = Vector3(0.0, yaw, 0.0)
	_pitch_node.rotation = Vector3(pitch, 0.0, 0.0)
	world.set_focus(global_position)


func _wish() -> Vector3:
	var f := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var r := Vector3(cos(yaw), 0.0, -sin(yaw))
	var v := Vector3.ZERO
	if Input.is_action_pressed("move_forward"):
		v += f
	if Input.is_action_pressed("move_back"):
		v -= f
	if Input.is_action_pressed("move_right"):
		v += r
	if Input.is_action_pressed("move_left"):
		v -= r
	v += Vector3(0.0, stick_up, 0.0)
	v += f * touch_move.y + r * touch_move.x
	v.y += touch_climb
	if Input.is_action_pressed("ascend"):
		v.y += 1.0
	if Input.is_action_pressed("descend"):
		v.y -= 1.0
	return v


func _step_drone(delta: float) -> void:
	var w := _wish()
	if w.length_squared() > 0.0:
		w = w.normalized()
	var s: float = speed * (4.5 if (boost or touch_boost or Input.is_action_pressed("boost")) else 1.0)
	vel = vel.lerp(w * s, clampf(delta * 3.4, 0.0, 1.0))
	var nxt := global_position + vel * delta
	var floor_y := world.ground_height(nxt.x, nxt.z) + 2.2
	if nxt.y < floor_y:
		nxt.y = lerp_f(nxt.y, floor_y, 0.5)
		vel.y = maxf(vel.y, 0.0)
	nxt.y = minf(nxt.y, 2600.0)
	global_position = nxt


func lerp_f(a: float, b: float, t: float) -> float:
	return a + (b - a) * clampf(t, 0.0, 1.0)


func _step_street(delta: float) -> void:
	var w := _wish()
	w.y = 0.0
	if w.length_squared() > 0.0:
		w = w.normalized()
	var s := 4.6 * (2.4 if (boost or touch_boost or Input.is_action_pressed("boost")) else 1.0)
	vel = vel.lerp(w * s, clampf(delta * 9.0, 0.0, 1.0))
	var nxt := global_position + vel * delta
	# block buildings
	if world.solid_at(nxt.x, nxt.z, nxt.y - 1.0, 0.9):
		nxt.x = global_position.x
	if world.solid_at(nxt.x, nxt.z, nxt.y - 1.0, 0.9):
		nxt.z = global_position.z
	var g := world.ground_height(nxt.x, nxt.z) + 1.75
	_vy -= 26.0 * delta
	if (_jump_req or Input.is_action_just_pressed("ascend")) and _grounded:
		_jump_req = false
		_vy = 7.4
		_grounded = false
	nxt.y += _vy * delta
	if nxt.y <= g:
		nxt.y = g
		_vy = 0.0
		_grounded = true
	else:
		_grounded = false
	# do not wade into the river
	var rd := world.masks.river_at(nxt.x, nxt.z)
	if rd < 14.0:
		var wl := world.masks.water_level_at(nxt.x, nxt.z)
		nxt.y = maxf(nxt.y, wl + 0.7)
	global_position = nxt
