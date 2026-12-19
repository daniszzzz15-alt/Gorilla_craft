class_name Player
extends XROrigin3D
## Gorilla-style movement on a sphere: there is no stick locomotion. A hand that touches
## something solid stays put there and the body moves instead; letting go keeps the speed,
## which is how you run and leap. In water, sweeping the hands back swims.

signal hand_hit(side: int, strength: float)
## A hand arrived at something solid: how fast it came in, and the prop it hit (null = the ground).
signal hand_strike(side: int, pos: Vector3, normal: Vector3, speed: float, col: Variant)
signal splashed

const HAND_RADIUS := 0.075
const HEAD_RADIUS := 0.11
const BODY_RADIUS := 0.16
const BODY_DROP := 0.42      # body sphere centre below the eyes, so the lowest point is 0.58 m down
const ARM_REACH := 1.08      # farthest a hand may be from its shoulder
const SHOULDER := Vector3(0.19, -0.21, 0.07)   # from the eyes: right, up, back
const UNSTICK := 1.0         # a planted hand lets go if the real hand strays this far
const GRAVITY := 9.8
const LEAP_GAIN := 1.15
const MAX_LEAP := 7.5
const STROKE := 1.1

var planet: Planet
var camera: XRCamera3D
var controllers: Array[XRController3D] = []
var hands: Array[HandVisual] = []
var velocity := Vector3.ZERO
var touching: Array[bool] = [false, false]
var anchor: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var hand_world: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var in_water := false
var head_under := false
var on_ground := false
var vr := false
var trigger: Array[float] = [0.0, 0.0]           # button values, set by the input code
var grip: Array[float] = [0.0, 0.0]
var hand_vel: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]    # how the real hands move through the world

var _body_dir := Vector3.FORWARD                 # where the chest faces (follows the head, with a lag)
var _prev_hand: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _history: Array[Vector3] = []
var _prev_rel: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _turn_latch := false


func setup(p: Planet, use_vr: bool) -> void:
	planet = p
	vr = use_vr
	camera = XRCamera3D.new()
	camera.near = 0.05
	camera.far = 900.0
	camera.fov = 78.0
	add_child(camera)
	camera.current = true
	for side in 2:
		var c := XRController3D.new()
		c.tracker = &"left_hand" if side == 0 else &"right_hand"
		c.pose = &"grip"
		add_child(c)
		controllers.append(c)
		var hand := HandVisual.new()
		add_child(hand)
		hand.setup("L" if side == 0 else "R")
		hand.top_level = true
		hands.append(hand)


func head_position() -> Vector3:
	return camera.global_position


## Puts the player above the ground (or afloat) at direction dir, looking towards `facing`.
func teleport(dir: Vector3, facing := Vector3.ZERO) -> void:
	dir = dir.normalized()
	var forward := facing - dir * facing.dot(dir)
	if forward.length() < 0.01:
		forward = dir.cross(Vector3.RIGHT if absf(dir.x) < 0.9 else Vector3.FORWARD)
	forward = forward.normalized()
	# turn the play space so that the direction the headset looks ends up on `forward`
	var look := -camera.transform.basis.z
	var yaw := atan2(-look.x, -look.z) if vr else 0.0
	global_basis = Basis(forward.cross(dir), dir, -forward) * Basis(Vector3.UP, -yaw)
	var ground := planet.ground_height(dir)
	var head := dir * (WorldGen.R + (ground + 0.85 if ground > -0.3 else 0.25))
	global_position += head - camera.global_position
	velocity = Vector3.ZERO
	touching = [false, false]
	_history.clear()
	_body_dir = forward
	for side in 2:
		_prev_rel[side] = controllers[side].position
		hand_world[side] = controllers[side].global_position
		_prev_hand[side] = controllers[side].global_position
		hand_vel[side] = Vector3.ZERO


func turn(angle: float) -> void:
	var head := camera.global_position
	var q := Basis(head.normalized(), angle)
	global_transform = Transform3D((q * global_basis).orthonormalized(), head + q * (global_position - head))


## Keeps the player's up pointing away from the planet, turning around the eyes.
func _align() -> void:
	var head := camera.global_position
	var up := head.normalized()
	var current := global_basis.y.normalized()
	if current.dot(up) < 0.9999999:
		var q := Basis(Quaternion(current, up))
		global_transform = Transform3D((q * global_basis).orthonormalized(), head + q * (global_position - head))
		velocity = q * velocity


func shoulder(side: int) -> Vector3:
	var head := camera.global_position
	var up := head.normalized()
	var right := _body_dir.cross(up).normalized()
	return head + right * (SHOULDER.x if side == 1 else -SHOULDER.x) + up * SHOULDER.y - _body_dir * SHOULDER.z


func _hand_target(side: int) -> Vector3:
	var from := shoulder(side)
	return from + (controllers[side].global_position - from).limit_length(ARM_REACH)


## Bends both arms between the shoulders and the hands.
func update_arms() -> void:
	var head := camera.global_position
	var up := head.normalized()
	var right := _body_dir.cross(up).normalized()
	for side in 2:
		var out := right if side == 1 else -right
		hands[side].update_arm(shoulder(side), -up + out * 0.8 - _body_dir * 0.3)


func step(delta: float) -> void:
	delta = minf(delta, 1.0 / 30.0)
	if delta <= 0.0:
		return
	if vr:
		_read_turn(delta)
	_align()
	var head := camera.global_position
	var up := head.normalized()
	var look := -camera.global_basis.z
	look -= up * look.dot(up)
	if look.length() > 0.25:
		_body_dir = _body_dir.slerp(look.normalized(), 1.0 - exp(-7.0 * delta))
	_body_dir = (_body_dir - up * _body_dir.dot(up)).normalized()
	for side in 2:
		var here := controllers[side].global_position
		hand_vel[side] = hand_vel[side].lerp((here - _prev_hand[side]) / delta, 0.6)
		_prev_hand[side] = here
	var chest := head - up * 0.3
	var was_in_water := in_water
	in_water = chest.length() < WorldGen.R + 0.05
	head_under = head.length() < WorldGen.R
	if in_water and not was_in_water and velocity.length() > 1.6:
		splashed.emit()

	velocity -= up * GRAVITY * delta
	if in_water:
		# buoyancy settles the eyes a little above the surface
		var depth := WorldGen.R - chest.length()
		velocity += up * GRAVITY * clampf((depth + 0.2) / 0.3, 0.0, 1.14) * delta
		velocity *= exp(-1.9 * delta)
	for side in 2:
		var rel := controllers[side].position          # real hand motion, without body motion
		var sweep := global_basis * ((rel - _prev_rel[side]) / delta)
		_prev_rel[side] = rel
		var speed := sweep.length()
		if in_water and speed > 0.35 and speed < 12.0 and hand_world[side].length() < WorldGen.R + 0.12:
			# quadratic drag; bringing the arms forward again costs little, so any stroke carries you
			var push := sweep
			var ahead := -camera.global_basis.z
			var forward_part := push.dot(ahead)
			if forward_part > 0.0:
				push -= ahead * forward_part * 0.75
			velocity -= push.limit_length(4.0) * minf(push.length(), 4.0) * STROKE * delta
	if in_water:
		velocity = velocity.limit_length(5.0)

	# ---- planted hands move the body
	var move := velocity * delta
	var pull := Vector3.ZERO
	var planted := 0
	var held := 0                       # planted hands that were already down last frame
	for side in 2:
		var want := _hand_target(side)
		# on land a resting hand stays on the ground; in water it lets you float off the bottom
		var probe := want if in_water else want - up * (GRAVITY * delta * delta * 2.0)
		var rest := planet.push_out(probe, HAND_RADIUS - (0.012 if in_water else 0.0))
		if planet.hit:
			if touching[side] and anchor[side].distance_to(want) > UNSTICK:
				touching[side] = false
			else:
				if touching[side]:
					held += 1
				else:
					anchor[side] = rest
					touching[side] = true
					var strength := clampf((hand_world[side] - want).length() / delta / 4.0, 0.15, 1.0)
					hand_hit.emit(side, strength)
					var v := hand_vel[side]
					hand_strike.emit(side, rest, planet.hit_normal, maxf(-v.dot(planet.hit_normal), v.length() * 0.5),
							planet.hit_col)
				pull += anchor[side] - want
				planted += 1
		else:
			touching[side] = false
	if planted > 0:
		move = pull / planted
		if held == 0:
			# the first touch only stops the fall; lifting the hand out of the ground is not a leap
			velocity -= up * minf(velocity.dot(up), 0.0)
	# speed of the body over the last frames, in the air too, so one jolt cannot launch you
	_history.append(move / delta if held > 0 or planted == 0 else velocity)
	if _history.size() > 8:
		_history.pop_front()
	if held > 0:
		var average := Vector3.ZERO
		for v in _history:
			average += v
		average /= _history.size()
		velocity = (average * LEAP_GAIN).limit_length(MAX_LEAP) if average.length() > 0.5 else Vector3.ZERO

	# ---- the head and body never pass through anything
	on_ground = false
	var steps := clampi(ceili(move.length() / 0.12), 1, 8)
	for i in steps:
		global_position += move / steps
		_collide(Vector3.ZERO, HEAD_RADIUS)
		_collide(-up * BODY_DROP, BODY_RADIUS)
	if on_ground and planted == 0 and not in_water:
		velocity *= exp(-5.0 * delta)

	for side in 2:
		if touching[side]:
			hand_world[side] = anchor[side]
		else:
			hand_world[side] = planet.push_out(_hand_target(side), HAND_RADIUS)
		hands[side].global_transform = Transform3D(
				(controllers[side].global_basis * hands[side].grip_fix).orthonormalized(), hand_world[side])
	update_arms()

	var r := camera.global_position.length()
	if is_nan(r) or r < WorldGen.R - 40.0 or r > WorldGen.R + 150.0:
		teleport(Vector3.UP if is_nan(r) else camera.global_position.normalized())


func _collide(offset: Vector3, radius: float) -> void:
	var p := camera.global_position + offset
	var q := planet.push_out(p, radius, true)
	if not planet.hit:
		return
	global_position += q - p
	var n := planet.hit_normal
	var into := velocity.dot(n)
	if into < 0.0:
		velocity -= n * into
	if n.dot(p.normalized()) > 0.65:
		on_ground = true


func _read_turn(delta: float) -> void:
	var x := controllers[1].get_vector2(&"primary").x
	if not Settings.snap_turn:
		if absf(x) > 0.2:
			turn(-signf(x) * (absf(x) - 0.2) / 0.8 * deg_to_rad(110.0) * delta)
		return
	if absf(x) > 0.7 and not _turn_latch:
		_turn_latch = true
		turn(-signf(x) * PI / 6.0)
	elif absf(x) < 0.3:
		_turn_latch = false
