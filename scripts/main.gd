@tool
extends Node3D

## Entry point: builds the world, the sky, the avatar and the HUD.

var city: CityData
var world: CityWorld
var player: CityPlayer
var hud: CityHUD
var light: DirectionalLight3D
var env_p: Environment
var sky_mat: ProceduralSkyMaterial
var tod := 17.2  # low warm afternoon sun: faces separate, shadows fall east
var tour := false
var night := 0.0
var _route: PackedVector2Array
var _route_d := 0.0
var _train: Node3D
var _train_pts: PackedVector2Array
var _train_d := 0.0
var _toast := ""
var _toast_t := 0.0


func _ready() -> void:
	if not Engine.is_editor_hint():
		_boot()


func _boot() -> void:
	var t0 := Time.get_ticks_msec()
	city = CityData.load_city()
	print("london-on-explore: city data ready (%d ms)" % (Time.get_ticks_msec() - t0))
	_make_env()
	world = CityWorld.new()
	world.name = "CityWorld"
	add_child(world)
	world.setup(city)
	print("london-on-explore: masks + base built (%d ms)" % (Time.get_ticks_msec() - t0))
	player = CityPlayer.new()
	player.name = "Player"
	player.world = world
	add_child(player)
	# start over the core rather than the western parks, and low enough that roofs,
	# trees and drop shadows have parallax; the previous 110 m over Hyde Park showed
	# an empty park block first, which read as "flat and barren"
	# south-east of the core on the river, looking north-west at the skyline. The
	# previous spot sat inside a tower, so much of "buildings are built all wrong"
	# was literally the inside of a box
	player.place(Vector3(420.0, 0.0, 1180.0), -20.0, -7.0)
	player.global_position.y = world.ground_height(420.0, 1180.0) + 78.0
	_make_train()
	_build_route()
	hud = CityHUD.new()
	hud.main = self
	hud.city = city
	add_child(hud)
	hud.world = world
	hud.player = player
	hud.minimap.city = city
	hud.minimap.world = world
	set_tod(tod)
	toast("London, Ontario - the Forest City by the river")


func _make_env() -> void:
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	env_p = Environment.new()
	var sky := Sky.new()
	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.16, 0.38, 0.66)
	sky_mat.sky_horizon_color = Color(0.74, 0.79, 0.85)
	sky_mat.ground_horizon_color = Color(0.35, 0.37, 0.36)
	sky_mat.ground_bottom_color = Color(0.17, 0.18, 0.18)
	sky_mat.sun_angle_max = 12.0
	sky.sky_material = sky_mat
	env_p.background_mode = Environment.BG_SKY
	env_p.sky = sky
	env_p.ambient_light_source = Environment.AMBIENT_SOURCE_BG
	# Sky ambient was ~1.0 on top of a 1.1 sun: Lambert * (1 + NdotL) pushed every
	# albedo above 0.25 into the same blown-out pale bucket, which is why the
	# ground and the asphalt were indistinguishable. Keep ambient low.
	env_p.ambient_light_energy = 0.26
	env_p.ambient_light_color = Color(0.58, 0.68, 0.88)
	env_p.fog_enabled = true
	env_p.fog_light_color = Color(0.74, 0.79, 0.85)
	env_p.fog_density = 0.000055
	env_p.fog_height = 210.0
	env_p.fog_height_density = 0.12
	env_p.fog_sky_affect = 0.18
	env_p.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env_p.adjustment_enabled = true
	env_p.adjustment_contrast = 1.16
	env_p.adjustment_saturation = 1.20
	env_p.adjustment_brightness = 0.97
	we.environment = env_p
	add_child(we)
	light = DirectionalLight3D.new()
	light.name = "Sun"
	# Shadows are what sells the massing from the air. GL Compatibility supports
	# one directional light; only the near chunks are allowed to cast.
	light.shadow_enabled = true
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	# atlas size is a project setting (rendering/lights_and_shadows/directional_shadow/size),
	# not a Light3D property in 4.x.
	light.directional_shadow_max_distance = 700.0
	light.directional_shadow_blend_splits = true
	# bias lives on Light3D, not prefixed with directional_
	light.shadow_bias = 0.028
	light.shadow_normal_bias = 1.4
	light.light_energy = 1.1
	add_child(light)


func set_tod(v: float) -> void:
	tod = wrapf(v, 0.0, 24.0)
	var ang := (tod - 6.0) / 12.0 * PI
	var elev := sin(ang)
	var dayness := clampf((elev + 0.12) / 0.30, 0.0, 1.0)
	night = 1.0 - dayness
	var dusk := clampf(1.0 - absf(elev) / 0.28, 0.0, 1.0) * dayness
	var day_top := Color(0.16, 0.38, 0.66)
	var night_top := Color(0.016, 0.030, 0.062)
	var day_hor := Color(0.74, 0.79, 0.85)
	var night_hor := Color(0.055, 0.075, 0.115)
	var warm := Color(0.88, 0.46, 0.24)
	var top := night_top.lerp(day_top, dayness)
	var hor := night_hor.lerp(day_hor, dayness).lerp(warm, dusk * 0.75)
	sky_mat.sky_top_color = top
	sky_mat.sky_horizon_color = hor
	sky_mat.ground_horizon_color = hor.darkened(0.45)
	sky_mat.ground_bottom_color = hor.darkened(0.72)
	env_p.fog_light_color = hor
	env_p.ambient_light_energy = lerpf(0.09, 0.30, dayness)
	env_p.ambient_light_color = Color(0.30, 0.38, 0.62).lerp(Color(0.58, 0.68, 0.88), dayness)
	light.light_energy = lerpf(0.04, 1.45, dayness)
	light.light_color = Color(1.0, 0.62, 0.36).lerp(Color(1.0, 0.97, 0.92), clampf(elev * 2.2, 0.0, 1.0))
	var azim := -90.0 + (tod / 24.0) * 360.0
	light.rotation_degrees = Vector3(-rad_to_deg(asin(clampf(elev, -0.99, 0.99))), azim, 0.0)
	if world != null:
		world.set_night(clampf(night * 1.15, 0.0, 1.0))


func _build_route() -> void:
	for w in city.water:
		if String(w["name"]) == "Thames River":
			_route = Geo.resample(w["pts"], 24.0)
			break


func _make_train() -> void:
	for r in city.roads:
		if String(r["cls"]) == "rail":
			_train_pts = Geo.resample(r["pts"], 40.0)
			break
	if _train_pts.size() < 2:
		return
	_train = Node3D.new()
	_train.name = "Train"
	add_child(_train)
	var livery := Color(0.42, 0.10, 0.10)
	for i in range(7):
		var m := MeshInstance3D.new()
		var bm := BoxMesh.new()
		if i == 0:
			bm.size = Vector3(3.0, 4.0, 16.0)
			livery = Color(0.20, 0.20, 0.22)
		else:
			bm.size = Vector3(3.1, 3.6, 15.0)
			livery = [Color(0.42, 0.10, 0.10), Color(0.16, 0.20, 0.34), Color(0.55, 0.53, 0.48)][i % 3]
		m.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = livery
		mat.roughness = 0.7
		m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_train.add_child(m)


func goto(target: Vector3, label: String) -> void:
	tour = false
	player.enabled = true
	var away := (target - Vector3(0.0, 0.0, 0.0))
	if away.length() < 260.0:
		away = Vector3(1.0, 0.0, 0.6)
	away = away.normalized()
	var p := target + away * 420.0
	player.place(Vector3(p.x, 0.0, p.y), rad_to_deg(atan2(-away.x, -away.y)) + 180.0, -13.0)
	player.global_position.y = world.surface_y(p.x, p.y) + 92.0
	player.set_mode(CityPlayer.Mode.DRONE)
	toast(label)


func toast(text: String) -> void:
	_toast = text
	_toast_t = 4.5


func district_name(p: Vector3) -> String:
	var best := "the Greenbelt"
	var bd := 3.2
	for d in city.districts:
		var dx := float(d["x"]) - p.x
		var dz := float(d["z"]) - p.z
		var dd := sqrt(dx * dx + dz * dz) / maxf(float(d["r"]), 1.0)
		if dd < bd:
			bd = dd
			best = String(d["name"])
	return best


func street_name(p: Vector3) -> String:
	var ll := Geo.unproject_xz(Vector2(p.x, p.z))
	var lon: float = ll.x
	var lat: float = ll.y
	var best := "the concession grid"
	var bd := 0.0028
	for a in city.avenues:
		var d := absf(lon - float(a["lon"]))
		if d < bd:
			bd = d
			best = String(a["name"])
	for c in city.crossrows:
		var d2 := absf(lat - float(c["lat"]))
		if d2 < bd:
			bd = d2
			best = String(c["name"])
	return best


func _process(dt: float) -> void:
	if Engine.is_editor_hint() or city == null:
		return
	if _toast_t > 0.0:
		_toast_t -= dt
	if tour:
		_step_tour(dt)
	_step_train(dt)


func _step_tour(dt: float) -> void:
	if _route.size() < 3:
		return
	_route_d += dt * lerpf(16.0, 42.0, 1.0)
	var i := int(_route_d / 24.0) % _route.size()
	var a: Vector2 = _route[i]
	var b: Vector2 = _route[(i + 6) % _route.size()]
	var d := b - a
	if d.length_squared() < 0.001:
		return
	var y := world.water_level_at(a.x, a.y) + 52.0
	player.global_position = Vector3(a.x, y, a.y)
	player.yaw = atan2(-d.x, -d.y)
	player.pitch = deg_to_rad(-13.0)
	player.vel = Vector3(d.x, 0.0, d.y) * 20.0
	world.set_focus(player.global_position)


func _step_train(dt: float) -> void:
	if _train == null or _train_pts.size() < 3:
		return
	_train_d += dt * 21.0
	var i := int(_train_d / 40.0) % (_train_pts.size() - 8)
	var head: Vector2 = _train_pts[i]
	var tail: Vector2 = _train_pts[mini(i + 1, _train_pts.size() - 1)]
	var dir := (tail - head).normalized()
	var ang := atan2(dir.x, dir.y)
	var n := _train.get_child_count()
	for c in range(n):
		var back := float(c) * 17.5
		var p := head - dir * back
		var node: Node3D = _train.get_child(c)
		node.position = Vector3(p.x, world.surface_y(p.x, p.y) + 2.6 - back * 0.0004, p.y)
		node.rotation = Vector3(0.0, ang, 0.0)


func _unhandled_input(e: InputEvent) -> void:
	if Engine.is_editor_hint() or city == null:
		return
	if e is InputEventKey and e.pressed and not e.echo:
		match e.keycode:
			KEY_H:
				hud.toggle_ui()
			KEY_J:
				hud.toggle_touch()
			KEY_L:
				hud.toggle_labels()
			KEY_M:
				tour = false
				player.enabled = true
				player.set_mode(1 if player.mode == CityPlayer.Mode.DRONE else 0)
			KEY_P:
				hud.toggle_places()
			KEY_T:
				tour = not tour
				player.enabled = not tour
				if tour:
					toast("River tour - press T to take the controls")
			KEY_BRACKETLEFT:
				set_tod(tod - 0.5)
			KEY_BRACKETRIGHT:
				set_tod(tod + 0.5)
			KEY_ESCAPE:
				if player.captured:
					player.release()
			KEY_G:
				goto(Vector3.ZERO, "Downtown London")
