class_name DesktopPilot
extends Node
## Plays the headset and both controllers from a keyboard and mouse, so the game can be tried
## and tested without VR. It only moves the virtual hands: the same movement code does the rest.

var player: Player
var yaw := 0.0
var pitch := -0.22
var fly := false
var override_hands: Variant = null   # tests can drive the hands directly: [left, right] in head space
var _phase := 0.0
var _jump := 0.0


func setup(p: Player) -> void:
	player = p
	_action("move_forward", [KEY_W])
	_action("move_back", [KEY_S])
	_action("move_left", [KEY_A])
	_action("move_right", [KEY_D])
	_action("jump", [KEY_SPACE])
	_action("look_left", [KEY_LEFT])
	_action("look_right", [KEY_RIGHT])
	_action("look_up", [KEY_UP])
	_action("look_down", [KEY_DOWN])
	_action("fly_toggle", [KEY_F])
	_action("next_biome", [KEY_N])
	_action("orbit_view", [KEY_O])
	update(0.0)


static func _action(action: String, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
		for k in keys:
			var e := InputEventKey.new()
			e.physical_keycode = k
			InputMap.action_add_event(action, e)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= event.relative.x * 0.0025
		pitch = clampf(pitch - event.relative.y * 0.0025, -1.45, 1.45)
	elif event.is_action_pressed("fly_toggle"):
		fly = not fly
		player.velocity = Vector3.ZERO


func update(delta: float) -> void:
	yaw += Input.get_axis("look_right", "look_left") * delta * 1.8
	pitch = clampf(pitch + Input.get_axis("look_down", "look_up") * delta * 1.2, -1.45, 1.45)
	player.camera.transform = Transform3D(Basis.from_euler(Vector3(pitch, yaw, 0)), Vector3.ZERO)
	var yaw_basis := Basis(Vector3.UP, yaw)
	var stick := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if Input.is_action_just_pressed("jump") and not fly:
		_jump = 0.34
	_jump = maxf(_jump - delta, 0.0)

	var swim := player.in_water
	if stick.length() > 0.1:
		_phase = fposmod(_phase + delta * (0.95 if swim else 1.45), 1.0)
	else:
		_phase = 0.0
	var move := Vector3(stick.x, 0, stick.y)
	if swim:
		move = Basis.from_euler(Vector3(pitch, 0, 0)) * move   # look down to dive
		if Input.is_action_pressed("jump"):
			move.y -= 0.9

	for side in 2:
		var x := -0.34 if side == 0 else 0.34
		var hand := Vector3(x, -0.53, -0.58)
		var curl := Vector3(1, 1, 1)
		if override_hands != null:
			hand = override_hands[side]
		elif stick.length() > 0.1 and swim:
			# breaststroke: a quick pull backwards, a slow narrow return
			var pull := _phase / 0.38 if _phase < 0.38 else 1.0 - (_phase - 0.38) / 0.62
			var reach := lerpf(-0.75, 0.3, pull)
			hand = Vector3(x * (1.0 if _phase < 0.38 else 0.45), -0.32, -0.2) - move.normalized() * (reach + 0.1)
			curl = Vector3(0, 0, 0)
		elif stick.length() > 0.1:
			# knuckle run: plant in front, drive back, swing forward through the air
			var dir := move.normalized()
			var reach := 0.0
			var height := -0.76
			if _phase < 0.52:
				reach = lerpf(0.62, -0.26, _phase / 0.52)
			else:
				# lift, reach forward, then come straight down, so it also works uphill
				var k := (_phase - 0.52) / 0.48
				reach = lerpf(-0.26, 0.62, smoothstep(0.05, 0.7, k))
				height = -0.76 + 0.42 * smoothstep(0.0, 0.25, k) * (1.0 - smoothstep(0.55, 1.0, k))
			hand = Vector3(x, height, -0.08) + dir * reach
		if _jump > 0.0 and override_hands == null:
			var k := 1.0 - _jump / 0.34
			hand = Vector3(x, lerpf(-0.6, -1.15, k / 0.45) if k < 0.45 else lerpf(-1.15, -0.45, (k - 0.45) / 0.55), -0.35)
		if not swim and override_hands == null and stick.length() > 0.1:
			# follow the slope, as your arms would: compare the ground under the hand and the head
			var head := player.head_position()
			var there := head + player.global_basis * (yaw_basis * hand)
			hand.y += clampf(player.planet.ground_height(there.normalized())
					- player.planet.ground_height(head.normalized()), -0.3, 0.3)
		var c := player.controllers[side]
		var model_basis := Basis(Vector3.UP, PI)       # the gorilla model faces +Z, the player -Z
		c.transform = Transform3D(yaw_basis * model_basis * player.hands[side].grip_fix.inverse(), yaw_basis * hand)
		player.hands[side].set_curl(curl)


## Free flight for looking around: no gravity, no collision.
func fly_step(delta: float) -> void:
	var stick := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var basis := player.camera.global_basis
	var up := player.head_position().normalized()
	var move := basis * Vector3(stick.x, 0, stick.y)
	if Input.is_action_pressed("jump"):
		move += up
	player.global_position += move * delta * 16.0
	player._align()
	for side in 2:
		player.hands[side].global_position = player.controllers[side].global_position
		player.hands[side].global_basis = (player.controllers[side].global_basis * player.hands[side].grip_fix).orthonormalized()
