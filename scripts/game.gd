class_name Game
extends Node3D
## One running world: the planet, the player, animals, breaking and digging, saving.
## Quest 2 in VR; keyboard and mouse on a PC for trying it without a headset.

signal exit_to_menu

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
var info: WorldInfo
var paused_ui: Node                  # the pause menu while it is open (a CanvasLayer on a PC, a VrUi in the headset)
var pause_menu: MenuUI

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
var _session_start := 0
var _play_acc := 0.0                   # seconds played since the last save
var _autosave_timer := 0.0
var _saving_note := 0.0
var _closing := false
var _pausing := false                  # the picture for the world list is being taken
var _pause_thumb: Image
var _menu_latch := false
var _ui_sounds: UiSounds
const AUTOSAVE_EVERY := 120.0


## Builds the world described by `p_info` (new, or loaded from its save when it has one).
func start(p_info: WorldInfo, p_vr: bool, p_xr: XRInterface) -> void:
	info = p_info
	vr = p_vr
	_xr = p_xr
	_make_environment()

	var world_seed := info.world_seed
	var started := Time.get_ticks_msec()
	var saved: Dictionary = SaveStore.read_state(info) if info.has_state else {}
	planet = Planet.new()
	add_child(planet)
	planet.setup(world_seed, info.land)
	if not saved.is_empty():
		planet.import_state(saved.planet)
	var spawn := _first_spot(saved)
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
	wildlife.density = [0.4, 1.0, 1.8][info.animals]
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
	if not saved.is_empty():
		debris.import_state(saved.get("debris", []))
	quality = Quality.new()
	add_child(quality)
	if vr:
		var hz = _xr.get("display_refresh_rate") if _xr != null else null
		quality.refresh = float(hz) if hz != null and float(hz) > 20.0 else 72.0
		quality.changed.connect(_apply_quality)
	apply_settings()
	_make_labels(spawn[1])
	_update_globals()
	shadows.update(_sun, true)
	_session_start = Time.get_ticks_msec()
	_autosave_timer = AUTOSAVE_EVERY
	print("world %d ready in %d ms, spawn biome %s, animals %d" % [world_seed,
			Time.get_ticks_msec() - started, WorldGen.NAMES[planet.gen.biome_at(spawn[0])], wildlife.count()])


## Where the player appears: where the save left off, the chosen biome, or a meadow by the sea.
func _first_spot(saved: Dictionary) -> Array:
	if not saved.is_empty():
		var p: Dictionary = saved.get("player", {})
		var d: Vector3 = p.get("dir", Vector3.ZERO)
		if d.length() > 0.5:
			return [d.normalized(), p.get("facing", Vector3.FORWARD)]
	var biome := info.start_biome()
	if biome >= 0:
		var d := _spot_for(biome)
		if d != Vector3.ZERO:
			return [d, d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized()]
	return _find_spawn()


## Applies the settings menu: volume, picture quality, hints.
func apply_settings() -> void:
	Settings.apply_audio()
	if quality != null:
		if Settings.quality < 0:
			quality.auto = true
		else:
			quality.set_level(Settings.quality, true)
			if not vr:
				_apply_quality(Settings.quality)
	if _help != null:
		_help.visible = Settings.tips and _age < 14.0
	if _welcome != null and not Settings.tips:
		_welcome.queue_free()
		_welcome = null


# ---------------------------------------------------------------- saving

## Writes the world to disk: what the player changed, where they stand and (when given) a picture for the list.
func save_world(thumb: Image = null, sync := false) -> void:
	if info == null or planet == null or player == null:
		return
	var head := player.head_position()
	var up := head.normalized()
	var look := -player.camera.global_basis.z
	look -= up * look.dot(up)
	look = look.normalized() if look.length() > 0.1 else Vector3.FORWARD
	var now := int(Time.get_unix_time_from_system())
	var state := {"v": 1, "time": now, "planet": planet.export_state(), "debris": debris.export_state(),
			"player": {"dir": up, "facing": look}}
	info.has_state = true
	info.pos = up
	info.facing = look
	info.played = now
	info.playtime += _play_acc
	_play_acc = 0.0
	info.where = WorldGen.NAMES[planet.gen.biome_at(up)]
	if thumb != null:
		SaveStore.write_thumb(info, thumb)
	SaveStore.write_meta(info)
	if sync:
		SaveStore.write_state(info, state)
	else:
		SaveStore.write_state_async(info, state)
	_autosave_timer = AUTOSAVE_EVERY


# ---------------------------------------------------------------- pause menu

func _unhandled_input(event: InputEvent) -> void:
	if not vr and event.is_action_pressed("ui_cancel") and paused_ui == null:
		open_pause()
		get_viewport().set_input_as_handled()


## Stops the world where it is and shows the pause menu (Esc on a PC, the left "menu" button in the headset).
func open_pause() -> void:
	if paused_ui != null or _pausing or _closing or planet == null:
		return
	_pausing = true
	_pause_thumb = await _capture_thumb()
	_pausing = false
	if _closing or paused_ui != null:
		return
	if _ui_sounds == null:
		_ui_sounds = UiSounds.new()
		add_child(_ui_sounds)
	_ui_sounds.play("whoosh", 0.5)
	for side in 2:
		player.trigger[side] = 0.0
		player.grip[side] = 0.0
		player.hands[side].visible = false
	if vr:
		var v := VrUi.new()
		v.follow = true
		v.up = player.head_position().normalized()
		add_child(v)
		v.setup(player, player.camera)
		v.place_in_front()
		paused_ui = v
		pause_menu = v.ui
	else:
		var layer := CanvasLayer.new()
		layer.layer = 30
		add_child(layer)
		var m := MenuUI.new()
		layer.add_child(m)
		paused_ui = layer
		pause_menu = m
		pilot.set_process_unhandled_input(false)
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	pause_menu.sfx.connect(func(kind: String) -> void: _ui_sounds.play(kind))
	pause_menu.resume_game.connect(close_pause)
	pause_menu.save_game.connect(_on_pause_save)
	pause_menu.exit_to_menu.connect(_on_pause_exit)
	pause_menu.settings_changed.connect(apply_settings)
	pause_menu.show_pause(info)


func close_pause() -> void:
	if paused_ui == null:
		return
	paused_ui.queue_free()
	paused_ui = null
	pause_menu = null
	for side in 2:
		player.hands[side].visible = true
	if pilot != null:
		pilot.set_process_unhandled_input(true)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_ui_sounds.play("back", 0.5)


func _on_pause_save() -> void:
	save_world(_pause_thumb)
	if pause_menu != null:
		pause_menu.flash_saved()


func _on_pause_exit() -> void:
	if _closing:
		return
	save_world(_pause_thumb, true)
	_closing = true
	exit_to_menu.emit()


## A small picture of what the player sees, for the world list.
func _capture_thumb() -> Image:
	var vp := SubViewport.new()
	vp.size = Vector2i(320, 180)
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.msaa_3d = Viewport.MSAA_DISABLED
	add_child(vp)
	var cam := Camera3D.new()
	cam.fov = 80.0
	cam.near = 0.05
	cam.far = 900.0
	vp.add_child(cam)
	cam.global_transform = player.camera.global_transform
	cam.current = true
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	if img != null and img.get_width() > 0:
		return img
	return null


func _notification(what: int) -> void:
	if _closing or planet == null:
		return
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_world(null, true)       # the headset was taken off or the window closed: keep the world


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
		_welcome.visible = Settings.tips
		_welcome.text = "GORILLA PLANET\n\nОтталкивайся руками от земли, деревьев и камней\nВ воде греби руками назад\nГрип — взять камень или палку, отпустил — бросок\nТриггер (кулак) — бить, копать; камень в руке бьёт сильнее\nПравый стик — поворот\nY — следующий биом · X — качество графики · левая кнопка меню — пауза"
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
		_help.text = "WASD — бег руками (в воде — гребки) · Пробел — прыжок · мышь/стрелки — обзор\nЛКМ — удар · E — взять/отпустить · R — бросок · N — биом · F — полёт · O — космос · Esc — меню"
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


## While the pause menu is up the world stands still (the headset keeps tracking by itself).
func _pause_tick() -> void:
	for side in 2:
		player.trigger[side] = 0.0
		player.grip[side] = 0.0


func _process(delta: float) -> void:
	if vr:
		var menu := player.controllers[0].is_button_pressed(&"menu_button")
		if menu and not _menu_latch:
			if paused_ui == null:
				open_pause()
			else:
				close_pause()
		_menu_latch = menu
	if paused_ui != null:
		_pause_tick()
		return
	_age += delta
	_play_acc += delta
	if Settings.autosave:
		_autosave_timer -= delta
		if _autosave_timer <= 0.0:
			save_world()
			_say("Мир сохранён")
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
		_help.visible = Settings.tips and _age < 14.0

	if OS.is_debug_build():
		_stats_timer -= delta
		if _stats_timer <= 0.0:
			_stats_timer = 5.0
			print("perf: draw calls %d, triangles %d, %s, animals %d" % [
					RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
					RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
					planet.stats(), wildlife.count()])
