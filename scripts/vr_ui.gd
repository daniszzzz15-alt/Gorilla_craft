class_name VrUi
extends Node3D
## A MenuUI on a panel floating in front of you, clicked with the laser of either controller:
## the trigger is the left mouse button, the thumbstick scrolls lists.

const PANEL_W := 2.56
const PANEL_H := 1.44
const PRESS := 0.6
const RELEASE := 0.35

var ui: MenuUI
var follow := false                    # turn the panel after you when you look away (pause menu)
var distance := 2.2
var up := Vector3.UP

var test_rays: Array[Transform3D] = []   # tests only: fake controller poses and trigger values
var test_trigger: Array[float] = [0.0, 0.0]

var _origin: Node3D
var _camera: Camera3D
var _viewport: SubViewport
var _quad: MeshInstance3D
var _ctrl: Array[XRController3D] = []
var _line: Array[MeshInstance3D] = []
var _dot: MeshInstance3D
var _active := 1
var _down: Array[bool] = [false, false]
var _pos := Vector2(-1, -1)
var _over := [false, false]
var _scroll := 0.0
var _away := 0.0
var _fwd := Vector3.FORWARD


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(1920, 1080)
	_viewport.size_2d_override = Vector2i(1280, 720)
	_viewport.size_2d_override_stretch = true
	_viewport.transparent_bg = true
	_viewport.disable_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	add_child(_viewport)
	ui = MenuUI.new()
	ui.vr = true
	_viewport.add_child(ui)
	ui.sfx.connect(_on_sfx)

	var mesh := QuadMesh.new()
	mesh.size = Vector2(PANEL_W, PANEL_H)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = _viewport.get_texture()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mat.no_depth_test = true
	mat.render_priority = 20
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_quad = MeshInstance3D.new()
	_quad.mesh = mesh
	_quad.material_override = mat
	_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_quad)

	var beam := BoxMesh.new()
	beam.size = Vector3(0.0035, 0.0035, 1.0)
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.albedo_color = Color(1.0, 0.8, 0.4, 0.85)
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.no_depth_test = true
	bm.render_priority = 21
	for i in 2:
		var l := MeshInstance3D.new()
		l.mesh = beam
		l.material_override = bm
		l.top_level = true
		l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(l)
		_line.append(l)
	var ball := SphereMesh.new()
	ball.radius = 0.011
	ball.height = 0.022
	ball.radial_segments = 12
	ball.rings = 6
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.albedo_color = Color(1, 1, 1)
	dm.no_depth_test = true
	dm.render_priority = 22
	_dot = MeshInstance3D.new()
	_dot.mesh = ball
	_dot.material_override = dm
	_dot.top_level = true
	_dot.visible = false
	add_child(_dot)


## `origin` is the node the controllers belong to (the XROrigin3D), `camera` the headset.
func setup(origin: Node3D, camera: Camera3D) -> void:
	_origin = origin
	_camera = camera
	for side in 2:
		var c := XRController3D.new()
		c.tracker = &"left_hand" if side == 0 else &"right_hand"
		c.pose = &"aim"
		origin.add_child(c)
		_ctrl.append(c)


func _exit_tree() -> void:
	for c in _ctrl:
		if is_instance_valid(c):
			c.queue_free()


## Puts the panel straight ahead of the headset, facing it.
func place_in_front() -> void:
	if _camera == null:
		return
	_fwd = _flat_forward()
	global_position = _camera.global_position + _fwd * distance
	global_basis = Basis.looking_at(_fwd, up)


func _flat_forward() -> Vector3:
	var f := -_camera.global_basis.z
	f -= up * f.dot(up)
	if f.length() < 0.2:
		f = -_camera.global_basis.y if f.length() < 0.01 else f
		f -= up * f.dot(up)
	return f.normalized() if f.length() > 0.001 else _fwd


## True while any button is held (used to leave the splash screen).
func any_press() -> bool:
	for c in _ctrl:
		if c.get_float(&"trigger") > 0.6 or c.get_float(&"grip") > 0.6:
			return true
		for b in [&"ax_button", &"by_button", &"menu_button"]:
			if c.is_button_pressed(b):
				return true
	return false


func _trigger(side: int) -> float:
	return test_trigger[side] if not test_rays.is_empty() else _ctrl[side].get_float(&"trigger")


func _on_sfx(kind: String) -> void:
	if _ctrl.size() < 2 or not is_instance_valid(_ctrl[_active]):
		return
	var strength := 0.25 if kind == "tick" else 0.5
	if not test_rays.is_empty():
		return
	_ctrl[_active].trigger_haptic_pulse(&"haptic", 0.0, strength, 0.03 if kind == "tick" else 0.06, 0.0)


func _process(delta: float) -> void:
	if _camera == null or _ctrl.size() < 2:
		return
	if follow:
		var f := _flat_forward()
		var cur := -global_basis.z
		cur -= up * cur.dot(up)
		if cur.normalized().dot(f) < cos(deg_to_rad(52.0)):
			_away += delta
		else:
			_away = 0.0
		if _away > 1.1:
			_fwd = _fwd.slerp(f, 1.0 - exp(-4.0 * delta))
			global_position = _camera.global_position + _fwd * distance
			global_basis = Basis.looking_at(_fwd, up)
			if _fwd.dot(f) > 0.995:
				_away = 0.0
	var inv := _quad.global_transform.affine_inverse()
	var n := _quad.global_basis.z.normalized()
	var hits: Array[Vector2] = [Vector2(-1, -1), Vector2(-1, -1)]
	for side in 2:
		var c := _ctrl[side]
		var line := _line[side]
		var pose := c.global_transform
		if not test_rays.is_empty():
			pose = test_rays[side]
		elif not c.get_is_active():
			line.visible = false
			_over[side] = false
			continue
		var o := pose.origin
		var d := -pose.basis.z
		var reach := 3.0
		_over[side] = false
		var denom := d.dot(n)
		if denom < -0.0001:
			var t := (_quad.global_position - o).dot(n) / denom
			if t > 0.0:
				var local := inv * (o + d * t)
				if absf(local.x) <= PANEL_W * 0.5 + 0.02 and absf(local.y) <= PANEL_H * 0.5 + 0.02:
					hits[side] = Vector2((local.x / PANEL_W + 0.5) * MenuUI.W, (0.5 - local.y / PANEL_H) * MenuUI.H)
					_over[side] = true
					reach = t
		line.visible = true
		line.global_transform = Transform3D(Basis.looking_at(d, Vector3.UP if absf(d.y) < 0.99 else Vector3.RIGHT).scaled(Vector3(1, 1, reach)),
				o + d * reach * 0.5)
		(line.material_override as StandardMaterial3D).albedo_color.a = 0.85 if _over[side] else 0.35
	# which hand is pointing: the one that pulled the trigger last, if it is on the panel
	for side in 2:
		if _over[side] and _trigger(side) > PRESS and side != _active:
			_release(_active)
			_active = side
	if not _over[_active] and _over[1 - _active] and not _down[_active]:
		_active = 1 - _active
	var act := _ctrl[_active]
	_dot.visible = _over[_active]
	if _over[_active]:
		var hit_pos := hits[_active]
		_dot.global_position = _quad.global_transform * Vector3((hit_pos.x / MenuUI.W - 0.5) * PANEL_W, (0.5 - hit_pos.y / MenuUI.H) * PANEL_H, 0.004)
		_motion(hit_pos)
		var trig := _trigger(_active)
		if not _down[_active] and trig > PRESS:
			_down[_active] = true
			_button(hit_pos, true)
		elif _down[_active] and trig < RELEASE:
			_down[_active] = false
			_button(hit_pos, false)
		_wheel(delta)
	else:
		_release(_active)
		_pos = Vector2(-1, -1)


## The canvas is laid out at 1280x720 but drawn at a higher resolution; events are given in drawn pixels.
func _scale() -> float:
	return float(_viewport.size.x) / MenuUI.W


func _release(side: int) -> void:
	if _down[side]:
		_down[side] = false
		_button(_pos, false)


func _motion(p: Vector2) -> void:
	if p.is_equal_approx(_pos):
		return
	var ev := InputEventMouseMotion.new()
	ev.position = p * _scale()
	ev.global_position = ev.position
	ev.relative = (p - _pos) * _scale() if _pos.x >= 0.0 else Vector2.ZERO
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if _down[_active] else 0
	_pos = p
	_viewport.push_input(ev)


func _button(p: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = p * _scale()
	ev.global_position = ev.position
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	_viewport.push_input(ev)


## The thumbstick (either hand) scrolls whatever is under the laser.
func _wheel(delta: float) -> void:
	var y := 0.0
	if not test_rays.is_empty():
		return
	for c in _ctrl:
		var v := c.get_vector2(&"primary")
		if absf(v.y) > absf(y):
			y = v.y
	if absf(y) < 0.3:
		_scroll = 0.0
		return
	_scroll -= delta
	if _scroll > 0.0:
		return
	_scroll = 0.05
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_WHEEL_UP if y > 0.0 else MOUSE_BUTTON_WHEEL_DOWN
		ev.pressed = pressed
		ev.factor = absf(y)
		ev.position = _pos * _scale()
		ev.global_position = ev.position
		_viewport.push_input(ev)
