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
var _grab_on := false                # E: the right hand reaches out and holds on
var _punch := 0.0                    # time left of a swing with the left mouse button
var _throw := 0.0                    # time left of a throw (R)
var _throw_was := false
const PUNCH_TIME := 0.30
const THROW_TIME := 0.26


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
	_action("grab_toggle", [KEY_E])
	_action("throw_item", [KEY_R])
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
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and event.button_index == MOUSE_BUTTON_LEFT and _punch <= 0.0 and _throw <= 0.0:
			_punch = PUNCH_TIME
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= event.relative.x * 0.0025
		pitch = clampf(pitch - event.relative.y * 0.0025, -1.45, 1.45)
	elif event.is_action_pressed("fly_toggle"):
		fly = not fly
		player.velocity = Vector3.ZERO
	elif event.is_action_pressed("grab_toggle"):
		_grab_on = not _grab_on
	elif event.is_action_pressed("throw_item") and _throw <= 0.0 and _punch <= 0.0:
		_throw = THROW_TIME
		_grab_on = true


func update(delta: float) -> void:
	yaw += Input.get_axis("look_right", "look_left") * delta * 1.8
	pitch = clampf(pitch + Input.get_axis("look_down", "look_up") * delta * 1.2, -1.45, 1.45)
	player.camera.transform = Transform3D(Basis.from_euler(Vector3(pitch, yaw, 0)), Vector3.ZERO)
	var yaw_basis := Basis(Vector3.UP, yaw)
	var stick := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if Input.is_action_just_pressed("jump") and not fly:
		_jump = 0.34
	_jump = maxf(_jump - delta, 0.0)

	_punch = maxf(_punch - delta, 0.0)
	_throw = maxf(_throw - delta, 0.0)
	if _throw <= 0.0 and _throw_was:
		_grab_on = false                  # the throw is over: the hand is empty and open again
	_throw_was = _throw > 0.0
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
		if side == 1 and override_hands == null and (_punch > 0.0 or _throw > 0.0 or _grab_on):
			var acted := _action_hand()
			hand = yaw_basis.inverse() * (player.camera.transform.basis * acted[0])
			curl = acted[1]
		elif _jump > 0.0 and override_hands == null:
			var k := 1.0 - _jump / 0.34
			hand = Vector3(x, lerpf(-0.6, -1.15, k / 0.45) if k < 0.45 else lerpf(-1.15, -0.45, (k - 0.45) / 0.55), -0.35)
		if not swim and override_hands == null and stick.length() > 0.1:
			# follow the slope, as your arms would: compare the ground under the hand and the head
			var head := player.head_position()
			var there := head + player.global_basis * (yaw_basis * hand)
			hand.y += clampf(player.planet.ground_height(there.normalized())
					- player.planet.ground_height(head.normalized()), -0.3, 0.3)
		var c := player.controllers[side]
		if side == 1:
			player.trigger[1] = 1.0 if _punch > 0.0 else 0.0
			player.grip[1] = 1.0 if (_grab_on and not (_throw > 0.0 and _throw < THROW_TIME * 0.42)) else 0.0
		var model_basis := Basis(Vector3.UP, PI)       # the gorilla model faces +Z, the player -Z
		c.transform = Transform3D(yaw_basis * model_basis * player.hands[side].grip_fix.inverse(), yaw_basis * hand)
		player.hands[side].set_curl(curl)


## The right hand for a swing, a throw or reaching out, in head space (x right, y up, -z ahead of the view)
## and its finger curl. Swings follow where the view points, so the crosshair is the target.
func _action_hand() -> Array:
	if _throw > 0.0:
		var k := 1.0 - _throw / THROW_TIME
		return [Vector3(0.2, -0.02, -0.28).lerp(Vector3(0.05, -0.1, -1.0), smoothstep(0.0, 0.8, k)), Vector3(1, 1, 1) if k < 0.58 else Vector3(0.1, 0.1, 0.0)]
	if _punch > 0.0:
		var k := 1.0 - _punch / PUNCH_TIME
		var out := sin(clampf(k * 1.25, 0.0, 1.0) * PI * 0.5) if k < 0.55 else lerpf(1.0, 0.0, (k - 0.55) / 0.45)
		return [Vector3(0.26, -0.3, -0.3).lerp(Vector3(0.02, -0.1, -1.02), out), Vector3(1, 1, 1)]
	return [Vector3(0.1, -0.1, -0.86), Vector3(0.7, 0.8, 0.3)]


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
	player.update_arms()
