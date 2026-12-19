extends Node3D
## Gorilla Planet starts here: splash screen, main menu, and the world while one is being played.
## Quest 2 in VR; keyboard and mouse on a PC for trying it without a headset.

var vr := false
var xr: XRInterface
var game: Game
var ui: MenuUI
var backdrop: MenuBackdrop
var vrui: VrUi
var sounds: UiSounds

var _stage: Node3D
var _canvas: CanvasLayer
var _rig: XROrigin3D
var _rig_cam: XRCamera3D
var _starting := false
var _placed := false
var _away := 0.0


func _ready() -> void:
	xr = XRServer.find_interface("OpenXR")
	vr = xr != null and xr.is_initialized()
	if vr:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		get_viewport().use_xr = true
		Engine.physics_ticks_per_second = 72
	Settings.load_all()
	Settings.apply_audio()
	sounds = UiSounds.new()
	add_child(sounds)
	_build_menu()
	backdrop.show_world(4217, 1, true)
	ui.start_splash()


## Sky, planet and gorilla, plus the screens on top of them.
func _build_menu() -> void:
	_stage = Node3D.new()
	_stage.name = "MenuStage"
	add_child(_stage)
	backdrop = MenuBackdrop.new()
	_stage.add_child(backdrop)
	if vr:
		_rig = XROrigin3D.new()
		_rig.name = "MenuRig"
		add_child(_rig)
		_rig_cam = XRCamera3D.new()
		_rig.add_child(_rig_cam)
		_rig_cam.current = true
		_stage.position = Vector3(0, 1.5, 0)
		vrui = VrUi.new()
		vrui.position = Vector3(0, 0, -VrUi_DISTANCE)
		_stage.add_child(vrui)
		vrui.setup(_rig, _rig_cam)
		ui = vrui.ui
		_placed = false
	else:
		_canvas = CanvasLayer.new()
		_canvas.name = "MenuLayer"
		add_child(_canvas)
		ui = MenuUI.new()
		_canvas.add_child(ui)
	ui.intro_changed.connect(func(v: float) -> void: backdrop.intro = v)
	ui.preview.connect(func(s: int, l: int) -> void: backdrop.show_world(s, l))
	ui.sfx.connect(func(kind: String) -> void: sounds.play(kind))
	ui.splash_finished.connect(_on_splash_finished)
	ui.play_world.connect(_start_game)
	ui.create_world.connect(_on_create)
	ui.quit_game.connect(func() -> void: get_tree().quit())
	ui.settings_changed.connect(func() -> void: Settings.apply_audio())


const VrUi_DISTANCE := 2.2


func _destroy_menu() -> void:
	sounds.stop_pad()
	for n in [_stage, _canvas, _rig]:
		if n != null and is_instance_valid(n):
			remove_child(n)
			n.queue_free()
	_stage = null
	_canvas = null
	_rig = null
	_rig_cam = null
	vrui = null
	ui = null
	backdrop = null


func _on_splash_finished() -> void:
	sounds.start_pad()
	ui.show_main()


func _on_create(title: String, world_seed: int, land: int, animals: int, start: int) -> void:
	_start_game(SaveStore.create(title, world_seed, land, animals, start))


func _start_game(info: WorldInfo) -> void:
	if _starting:
		return
	_starting = true
	sounds.play("confirm")
	ui.show_loading("Загружаю мир…" if info.has_state else "Создаю мир…", info.title)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	_destroy_menu()
	if not vr:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	game = Game.new()
	game.name = "Game"
	add_child(game)
	game.exit_to_menu.connect(_on_exit_to_menu)
	game.start(info, vr, xr)
	_starting = false


func _on_exit_to_menu() -> void:
	if game == null:
		return
	remove_child(game)
	game.queue_free()
	game = null
	if not vr:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame
	_build_menu()
	backdrop.intro = 1.0
	sounds.start_pad()
	ui.show_main()


func _process(_delta: float) -> void:
	if game != null or ui == null:
		return
	if vr:
		_vr_menu(_delta)
	elif backdrop != null and backdrop.camera != null:
		var vp := get_viewport().get_visible_rect().size
		var m := get_viewport().get_mouse_position()
		backdrop.set_parallax(Vector2(clampf(m.x / vp.x * 2.0 - 1.0, -1.0, 1.0), clampf(m.y / vp.y * 2.0 - 1.0, -1.0, 1.0)))


## In the headset the menu is set up around where you are looking (and again when you turn away from it).
func _vr_menu(delta: float) -> void:
	if _rig_cam == null:
		return
	if not _placed and _rig_cam.position.length() > 0.05:
		_placed = true
		_recentre()
	if ui.screen == MenuUI.Screen.SPLASH and vrui != null and vrui.any_press():
		ui.skip_splash()
	var f := -_rig_cam.global_basis.z
	f.y = 0.0
	var s := -_stage.global_basis.z
	s.y = 0.0
	if f.length() > 0.3 and s.length() > 0.1 and f.normalized().dot(s.normalized()) < cos(deg_to_rad(60.0)):
		_away += delta
		if _away > 1.3:
			_recentre()
	else:
		_away = 0.0


func _recentre() -> void:
	_away = 0.0
	var f := -_rig_cam.global_basis.z
	f.y = 0.0
	if f.length() < 0.05:
		f = Vector3.FORWARD
	_stage.global_position = _rig_cam.global_position
	_stage.global_basis = Basis.looking_at(f.normalized(), Vector3.UP)
