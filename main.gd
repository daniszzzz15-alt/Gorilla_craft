extends Node3D
## Gorilla Planet: a round, non-voxel world with biomes, seas and animals.
## Quest 2 in VR; keyboard and mouse on a PC for trying it without a headset.

const R := WorldGen.R
const TOUR := [WorldGen.Biome.FOREST, WorldGen.Biome.JUNGLE, WorldGen.Biome.DESERT, WorldGen.Biome.BEACH,
		WorldGen.Biome.REEF, WorldGen.Biome.TAIGA, WorldGen.Biome.SNOW, WorldGen.Biome.MOUNTAIN, WorldGen.Biome.OCEAN,
		WorldGen.Biome.MEADOW]

var planet: Planet
var player: Player
var wildlife: Wildlife
var sounds: Sounds
var shadows: Shadows
var grass: Grass
var debris: Debris
var works: Works
var quality: Quality
var _xr: XRInterface
var _quality_latch := false
var _toast := 0.0
var pilot: DesktopPilot
var vr := false

var _env: Environment
var _sky: ShaderMaterial
var _sun := Vector3(0.45, 0.75, 0.35).normalized()
var _up := Vector3.UP
var _sky_x := Vector3.RIGHT
var _underwater := false
var _view_timer := 0.0
var _stats_timer := 2.0
var _tour_index := 0
var _spots := {}
var _wrist: Label3D
var _welcome: Label3D
var _hud: Label
var _help: Label
var _orbit: Camera3D
var _button_latch := false
var _age := 0.0
var _spawn: Array = []
var _placed := false


func _ready() -> void:
	var xr := XRServer.find_interface("OpenXR")
	vr = xr != null and xr.is_initialized()
	_xr = xr
	if vr:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		get_viewport().use_xr = true
		Engine.physics_ticks_per_second = 72
	_make_environment()

	var world_seed := 1 + randi() % 1000000      # a new world on every launch
	var started := Time.get_ticks_msec()
	planet = Planet.new()
	add_child(planet)
	planet.setup(world_seed)
	var spawn := _find_spawn()
	_spawn = spawn
	_up = spawn[0]
	_reset_sun()

	player = Player.new()
	add_child(player)
	player.setup(planet, vr)
	planet.prime(spawn[0] * (R + 3.0))
	player.teleport(spawn[0], spawn[1])

	sounds = Sounds.new()
	add_child(sounds)
	player.hand_hit.connect(_on_hand_hit)
	player.splashed.connect(sounds.splash)

	if not vr:
		pilot = DesktopPilot.new()
		add_child(pilot)
		pilot.setup(player)
		player.teleport(spawn[0], spawn[1])

	wildlife = Wildlife.new()
	add_child(wildlife)
	wildlife.setup(planet, player)
	wildlife.populate()
	shadows = Shadows.new()
	add_child(shadows)
	shadows.setup(planet, player, wildlife)
	planet.set_shadow_map(shadows.texture())
	grass = Grass.new()
	add_child(grass)
	grass.setup(planet, player)
	grass.set_shadow_map(shadows.texture())
	grass.prime()
	debris = Debris.new()
	add_child(debris)
	debris.setup(planet, player)
	works = Works.new()
	add_child(works)
	works.setup(planet, player, debris, grass, sounds)
	works.message.connect(_say)
	quality = Quality.new()
	add_child(quality)
	if vr:
		var hz = _xr.get("display_refresh_rate") if _xr != null else null
		quality.refresh = float(hz) if hz != null and float(hz) > 20.0 else 72.0
		quality.changed.connect(_apply_quality)
	_make_labels(spawn[1])
	_update_globals()
	shadows.update(_sun, true)
	print("world %d ready in %d ms, spawn biome %s, animals %d" % [world_seed,
			Time.get_ticks_msec() - started, WorldGen.NAMES[planet.gen.biome_at(spawn[0])], wildlife.count()])


func _make_environment() -> void:
	_sky = ShaderMaterial.new()
	_sky.shader = load("res://shaders/sky.gdshader")
	_sky.set_shader_parameter("clouds", load("res://textures/clouds.png"))
	var sky := Sky.new()
	sky.sky_material = _sky
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	_set_fog(false)
	var we := WorldEnvironment.new()
	we.environment = _env
	add_child(we)


## Haze is computed by the shaders themselves (common.gdshaderinc), not by the Environment.
func _set_fog(under: bool) -> void:
	RenderingServer.global_shader_parameter_set(&"fog_color",
			Vector3(0.02, 0.17, 0.23) if under else Vector3(0.71, 0.78, 0.85))
	RenderingServer.global_shader_parameter_set(&"fog_sun_color",
			Vector3(0.10, 0.30, 0.32) if under else Vector3(0.96, 0.85, 0.68))
	RenderingServer.global_shader_parameter_set(&"fog_range",
			Vector2(0.5, 0.10) if under else Vector2(14.0, 0.0085))
	_sky.set_shader_parameter("underwater", 1.0 if under else 0.0)


## A meadow or wood a few metres above the sea, with water in sight.
func _find_spawn() -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = planet.gen.seed_value
	var best: Array = [Vector3.UP, Vector3.FORWARD]
	var best_score := -1.0
	for i in 20000:
		if best_score >= 1.0 and i > 3000:
			break
		var d := _random_dir(rng)
		var h := planet.gen.height(d)
		if h < 1.2 or h > 5.0:
			continue
		var biome := planet.gen.biome(h, planet.gen.climate(d, h))
		if biome != WorldGen.Biome.MEADOW and biome != WorldGen.Biome.FOREST:
			continue
		var t := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized()
		for k in 8:
			var way := t.rotated(d, TAU * k / 8.0)
			var shore := planet.gen.height((d + way * (28.0 / R)).normalized())
			var middle := planet.gen.height((d + way * (12.0 / R)).normalized())
			if shore < -0.6 and middle > 0.5:
				var score := (1.0 if biome == WorldGen.Biome.MEADOW else 0.7) + rng.randf() * 0.2
				if score > best_score:
					best_score = score
					best = [d, way]
	return best


static func _random_dir(rng: RandomNumberGenerator) -> Vector3:
	var y := rng.randf_range(-1.0, 1.0)
	var a := rng.randf() * TAU
	var r := sqrt(1.0 - y * y)
	return Vector3(r * cos(a), y, r * sin(a))


## A typical place of the given biome: the point and its neighbourhood all match.
func _spot_for(biome: WorldGen.Biome) -> Vector3:
	if _spots.has(biome):
		return _spots[biome]
	var rng := RandomNumberGenerator.new()
	rng.seed = planet.gen.seed_value + 1000 + biome
	var best := Vector3.ZERO
	var best_score := 0
	for i in 6000:
		var d := _random_dir(rng)
		if planet.gen.biome_at(d) != biome:
			continue
		var t := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized()
		var score := 1
		for k in 8:
			if planet.gen.biome_at((d + t.rotated(d, TAU * k / 8.0) * (11.0 / R)).normalized()) == biome:
				score += 1
		if score > best_score:
			best = d
			best_score = score
		if score == 9:
			break
	_spots[biome] = best
	return best


func travel_to(biome: WorldGen.Biome) -> bool:
	var d := _spot_for(biome)
	if d == Vector3.ZERO:
		return false
	_transport_sun(d)
	planet.prime(d * (R + 3.0))
	player.teleport(d, -player.camera.global_basis.z)
	wildlife.populate()
	grass.prime()
	print("travel: %s  (%s)" % [WorldGen.NAMES[biome], wildlife.census()])
	return true


func _next_biome() -> void:
	for attempt in TOUR.size():
		var biome: WorldGen.Biome = TOUR[_tour_index % TOUR.size()]
		_tour_index += 1
		if travel_to(biome):
			return


func _reset_sun() -> void:
	var side := _up.cross(Vector3.UP if absf(_up.y) < 0.9 else Vector3.RIGHT).normalized()
	_sun = (_up * 0.6 + side * 0.8).normalized()      # a warm, low-ish afternoon sun
	_sky_x = side


## The sun keeps its place in the sky relative to you, so it is always day where you are.
func _transport_sun(new_up: Vector3) -> void:
	new_up = new_up.normalized()
	if _up.dot(new_up) < -0.999:
		_up = new_up
		_reset_sun()
		return
	if _up.dot(new_up) < 0.9999999:
		var turn := Quaternion(_up, new_up)
		_sun = turn * _sun
		_sky_x = turn * _sky_x
		_up = new_up


func _update_globals() -> void:
	RenderingServer.global_shader_parameter_set(&"sun_dir", _sun)
	RenderingServer.global_shader_parameter_set(&"up_dir", _up)
	RenderingServer.global_shader_parameter_set(&"sky_x", _sky_x)


func _label(size: float, parent: Node3D) -> Label3D:
	var l := Label3D.new()
	l.font_size = 48
	l.outline_size = 12
	l.pixel_size = size
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.render_priority = 2
	l.outline_render_priority = 1
	parent.add_child(l)
	return l


func _make_labels(facing: Vector3) -> void:
	if vr:
		_wrist = _label(0.0009, player.hands[0])
		_wrist.position = Vector3(0, 0.16, 0)
		_welcome = _label(0.0022, self)
		_welcome.text = "GORILLA PLANET\n\nОтталкивайся руками от земли, деревьев и камней\nВ воде греби руками назад\nГрип — взять камень или палку, отпустил — бросок\nТриггер (кулак) — бить, копать; камень в руке бьёт сильнее\nПравый стик — поворот\nY — следующий биом · X — качество графики"
		var head := player.head_position()
		_welcome.global_position = head + (facing - head.normalized() * facing.dot(head.normalized())).normalized() * 2.4
	else:
		var layer := CanvasLayer.new()
		add_child(layer)
		_hud = Label.new()
		_hud.position = Vector2(24, 16)
		_hud.add_theme_font_size_override("font_size", 26)
		_hud.add_theme_constant_override("outline_size", 8)
		_hud.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
		layer.add_child(_hud)
		_help = _hud.duplicate()
		_help.position = Vector2(24, 636)
		_help.add_theme_font_size_override("font_size", 20)
		_help.text = "WASD — бег руками (в воде — гребки) · Пробел — прыжок · мышь/стрелки — обзор\nЛКМ — удар · E — взять/отпустить · R — бросок · N — биом · F — полёт · O — космос"
		layer.add_child(_help)


## A short note on the wrist (headset) or the top of the screen (PC).
func _say(text: String) -> void:
	_toast = 3.0
	if _wrist != null:
		_wrist.text = text
	if _hud != null:
		_hud.text = text


func _on_hand_hit(side: int, strength: float) -> void:
	sounds.hand(strength)
	if vr:
		player.controllers[side].trigger_haptic_pulse(&"haptic", 0.0, strength * 0.6, 0.05, 0.0)


func _vr_buttons() -> void:
	for side in 2:
		var c := player.controllers[side]
		var thumb := 1.0 if c.is_button_pressed(&"primary_touch") or c.is_button_pressed(&"ax_touch") \
				or c.is_button_pressed(&"by_touch") else 0.0
		player.trigger[side] = c.get_float(&"trigger")
		player.grip[side] = c.get_float(&"grip")
		player.hands[side].set_curl(Vector3(player.trigger[side], player.grip[side], thumb))
	var y := player.controllers[0].is_button_pressed(&"by_button")
	if y and not _button_latch:
		_next_biome()
	_button_latch = y
	var x := player.controllers[0].is_button_pressed(&"ax_button")
	if x and not _quality_latch:
		quality.cycle()
	_quality_latch = x


## Cheaper or richer picture for the headset (see Quality).
func _apply_quality(level: int) -> void:
	planet.lod_scale = Quality.BANDS[level]
	grass.set_range(Quality.GRASS[level])
	get_viewport().msaa_3d = Viewport.MSAA_2X if level > 0 else Viewport.MSAA_DISABLED
	if _xr != null and _xr.get("render_target_size_multiplier") != null:
		_xr.set("render_target_size_multiplier", Quality.SCALE[level])
	elif _xr != null:
		push_warning("no render_target_size_multiplier on this XR interface")
	if _wrist != null:
		_wrist.text = "Графика: %s%s" % [Quality.NAMES[level], "" if quality.auto else " (вручную)"]
		_toast = 3.0
	print("quality: %s" % Quality.NAMES[level])


func _toggle_orbit() -> void:
	if _orbit == null:
		_orbit = Camera3D.new()
		_orbit.fov = 48.0
		_orbit.near = 100.0
		_orbit.far = R * 9.0
		add_child(_orbit)
		var up := player.head_position().normalized()
		var side := up.cross(Vector3.UP if absf(up.y) < 0.9 else Vector3.RIGHT).normalized()
		_orbit.global_position = (up * 0.8 + side * 0.6).normalized() * R * 3.0
		_orbit.look_at(Vector3.ZERO, side)
		_orbit.current = true
		RenderingServer.global_shader_parameter_set(&"fog_range", Vector2(0.0, 0.0))
		grass.visible = false
		planet.show_globe()
	else:
		_orbit.queue_free()
		_orbit = null
		player.camera.current = true
		grass.visible = true
		_set_fog(_underwater)
		planet.hide_globe()


## The headset reports its real height a few frames after the start: put the eyes back on the spot.
func _place_on_tracking() -> void:
	if player.camera.position.length() < 0.05:
		return
	_placed = true
	player.teleport(_spawn[0], _spawn[1])
	if _welcome != null:
		var head := player.head_position()
		var facing: Vector3 = _spawn[1]
		_welcome.global_position = head + (facing - head.normalized() * facing.dot(head.normalized())).normalized() * 2.4


func _process(delta: float) -> void:
	_age += delta
	if vr and not _placed:
		_place_on_tracking()
	if pilot != null:
		pilot.update(delta)
		if Input.is_action_just_pressed("next_biome"):
			_next_biome()
		if Input.is_action_just_pressed("orbit_view"):
			_toggle_orbit()
	else:
		_vr_buttons()
	if pilot != null and pilot.fly:
		pilot.fly_step(delta)
	else:
		player.step(delta)
	var head := player.head_position()
	_transport_sun(head)
	_update_globals()
	wildlife.update(delta)
	if vr:
		quality.update(delta)
	shadows.update(_sun)
	RenderingServer.global_shader_parameter_set(&"hand_l", player.hands[0].global_position)
	RenderingServer.global_shader_parameter_set(&"hand_r", player.hands[1].global_position)

	_view_timer -= delta
	if _view_timer <= 0.0 and _orbit == null:
		_view_timer = 0.15
		planet.update_view(head)

	var under := player.head_under and _orbit == null
	if under != _underwater:
		_underwater = under
		_set_fog(under)
	var biome := planet.gen.biome_at(head.normalized())
	sounds.update(delta, under, biome == WorldGen.Biome.FOREST or biome == WorldGen.Biome.JUNGLE or biome == WorldGen.Biome.MEADOW)

	_toast -= delta
	if _wrist != null and _toast <= 0.0:
		_wrist.text = WorldGen.NAMES[biome]
		if _welcome != null and _age > 20.0:
			_welcome.queue_free()
			_welcome = null
	if _hud != null:
		if _toast <= 0.0:
			_hud.text = "%s%s%s" % [WorldGen.NAMES[biome], "  · под водой" if under else ("  · плывёшь" if player.in_water else ""),
				"  · полёт" if pilot != null and pilot.fly else ""]
		_help.visible = _age < 12.0

	if OS.is_debug_build():
		_stats_timer -= delta
		if _stats_timer <= 0.0:
			_stats_timer = 5.0
			print("perf: draw calls %d, triangles %d, %s, animals %d" % [
					RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
					RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
					planet.stats(), wildlife.count()])
