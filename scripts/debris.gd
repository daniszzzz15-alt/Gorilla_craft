class_name Debris
extends Node3D
## Loose things that obey physics: pebbles, rock shards, clods of soil, logs and sticks.
##
## There is no physics engine: every body is a few spheres that are pushed out of the ground and the
## props with Planet.push_out(), with impulses for bounce, friction and spin. Gravity points to the
## planet's centre. Bodies are drawn with one MultiMesh per model, and go to sleep when they rest.

signal impact(body: Body, point: Vector3, speed: float, col: Variant)

const GRAVITY := 9.8
const MAX_BODIES := 420
const FAR := 260.0
const MAX_LIFT := 9.0            # kilograms a hand can hold
const POOL := 200

## model prefix -> shape and material. `size` is the radius of the model when its scale is 1.
const KINDS := {
	"pebble": {"r": 0.045, "density": 2200.0, "shape": "ball", "tool": "pebble"},
	"shard": {"r": 0.12, "density": 1900.0, "shape": "ball", "tool": "stone"},
	"shard_soil": {"r": 0.07, "density": 900.0, "shape": "ball", "tool": "soil"},
	"log": {"r": 0.25, "density": 450.0, "shape": "log", "tool": "wood"},
	"stick": {"r": 0.05, "density": 500.0, "shape": "stick", "tool": "wood"},
}


class Body extends RefCounted:
	var model := ""
	var kind := ""
	var tool := "stone"
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO
	var q := Quaternion.IDENTITY
	var w := Vector3.ZERO                  # angular velocity
	var scale := Vector3.ONE
	var spheres: Array = []                # [local offset, radius]
	var mass := 1.0
	var inertia := 1.0
	var floats := false
	var asleep := false
	var rest := 0.0
	var check := 0.0
	var cooldown := 0.0
	var held := -1
	var life := -1.0                       # seconds left, -1 = forever
	var age := 0.0
	var slot := -1
	var big_r := 0.1                       # radius of everything it is made of


var planet: Planet
var player: Player
var bodies: Array[Body] = []
var held: Array = [null, null]

var _pools := {}                           # model -> {mm, free, top}
var _hand_rot: Array[Quaternion] = [Quaternion.IDENTITY, Quaternion.IDENTITY]
var _hand_w: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _clean := 0.0
var _rng := RandomNumberGenerator.new()


func setup(p_planet: Planet, p_player: Player) -> void:
	planet = p_planet
	player = p_player
	_rng.seed = 77
	for model in ["pebble_a", "pebble_b", "pebble_c", "shard_a", "shard_b", "shard_c", "shard_soil", "log", "stick"]:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = planet.prop_mesh(model)
		mm.instance_count = POOL
		mm.visible_instance_count = 0
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.custom_aabb = AABB(Vector3.ONE * -Planet.R * 1.5, Vector3.ONE * Planet.R * 3.0)
		add_child(node)
		_pools[model] = {"mm": mm, "free": [], "top": 0}


## The loose things that stay (not the short-lived chips and clods), for the save file.
func export_state() -> Array:
	var out: Array = []
	for b: Body in bodies:
		if b.life >= 0.0 or b.held >= 0:
			continue
		var size := b.scale
		if b.kind == "log":
			size = Vector3(b.scale.x * 0.25, b.scale.y, b.scale.x * 0.25)
		out.append([b.model, b.pos, b.q, size])
	return out


func import_state(list: Array) -> void:
	for e: Array in list:
		if _pools.has(e[0]):
			spawn(e[0], e[1], Vector3.ZERO, e[3], Vector3.ZERO, -1.0, e[2], false)


static func kind_of(model: String) -> String:
	if model.begins_with("pebble"):
		return "pebble"
	if model == "shard_soil":
		return "shard_soil"
	if model.begins_with("shard"):
		return "shard"
	return model


## Creates a body. `size` scales the model; for logs `size` is (radius, length, radius) in metres.
func spawn(model: String, pos: Vector3, vel: Vector3 = Vector3.ZERO, size: Vector3 = Vector3.ONE,
		spin: Vector3 = Vector3.ZERO, life: float = -1.0, rot: Quaternion = Quaternion.IDENTITY, random_rot := true) -> Body:
	if bodies.size() >= MAX_BODIES:
		_make_room("")
	var pool: Dictionary = _pools[model]
	var slot := -1
	if (pool.free as Array).is_empty() and pool.top >= POOL:
		_make_room(model)
	if not (pool.free as Array).is_empty():
		slot = (pool.free as Array).pop_back()
	elif pool.top < POOL:
		slot = pool.top
		pool.top += 1
		(pool.mm as MultiMesh).visible_instance_count = pool.top
	if slot < 0:
		return null
	var kind := kind_of(model)
	var info: Dictionary = KINDS[kind]
	var b := Body.new()
	b.model = model
	b.kind = kind
	b.tool = info.tool
	b.pos = pos
	b.vel = vel
	b.w = spin
	b.scale = size
	if kind == "log":
		b.scale = Vector3(size.x / 0.25, size.y, size.x / 0.25)
	b.life = life
	b.slot = slot
	if random_rot:
		b.q = Quaternion(Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)).normalized(), _rng.randf() * TAU)
	else:
		b.q = rot
	match info.shape:
		"ball":
			var r: float = info.r * size.x
			b.spheres = [[Vector3.ZERO, r]]
			b.mass = info.density * 4.18879 * r * r * r * 0.8
			b.inertia = 0.4 * b.mass * r * r
			b.big_r = r
		"log":
			var r: float = size.x
			var length: float = size.y
			var reach := maxf(length * 0.5 - r, 0.0)
			b.spheres = [[Vector3(0, -reach, 0), r], [Vector3.ZERO, r], [Vector3(0, reach, 0), r]]
			b.mass = info.density * PI * r * r * length
			b.inertia = b.mass * (length * length / 12.0 + r * r * 0.25)
			b.floats = true
			b.big_r = length * 0.5
		"stick":
			var r: float = info.r * size.x
			var length: float = size.x
			b.spheres = [[Vector3(0, -0.36 * length, 0), r], [Vector3.ZERO, r], [Vector3(0, 0.36 * length, 0), r]]
			b.mass = info.density * PI * 0.035 * 0.035 * length
			b.inertia = b.mass * length * length / 12.0
			b.floats = true
			b.big_r = length * 0.5
	bodies.append(b)
	_write(b)
	return b


func _make_room(model: String) -> void:
	# drop the oldest temporary body, else the oldest sleeping one (of this model if one is given)
	var victim: Body = null
	for b: Body in bodies:
		if b.held < 0 and b.life >= 0.0 and (model == "" or b.model == model) and (victim == null or b.age > victim.age):
			victim = b
	if victim == null:
		for b: Body in bodies:
			if b.held < 0 and b.asleep and (model == "" or b.model == model) and (victim == null or b.age > victim.age):
				victim = b
	if victim == null:
		for b: Body in bodies:
			if b.held < 0 and (model == "" or b.model == model):
				victim = b
				break
	if victim != null:
		remove(victim)


func remove(b: Body) -> void:
	var pool: Dictionary = _pools[b.model]
	(pool.mm as MultiMesh).set_instance_transform(b.slot, Transform3D(Basis.from_scale(Vector3.ZERO), b.pos))
	(pool.free as Array).append(b.slot)
	b.slot = -1
	bodies.erase(b)
	for side in 2:
		if held[side] == b:
			held[side] = null


func nearest(p: Vector3, r: float) -> Body:
	var best: Body = null
	var best_d := INF
	for b: Body in bodies:
		if b.held >= 0 or (b.life >= 0.0 and b.life < 0.8):
			continue
		var d := b.pos.distance_to(p) - b.big_r
		if d < r and d < best_d:
			best_d = d
			best = b
	return best


func grab(side: int, b: Body) -> void:
	held[side] = b
	b.held = side
	b.asleep = false
	b.life = -1.0 if b.life < 0.0 else maxf(b.life, 30.0)
	_hand_rot[side] = player.hands[side].global_basis.get_rotation_quaternion()
	_hand_w[side] = Vector3.ZERO


func release(side: int) -> Body:
	var b: Body = held[side]
	if b == null:
		return null
	held[side] = null
	b.held = -1
	b.vel = player.hand_vel[side] * 1.15
	b.w = _hand_w[side] * 0.8
	b.asleep = false
	b.rest = 0.0
	b.cooldown = 0.25
	return b


func wake(b: Body) -> void:
	b.asleep = false
	b.rest = 0.0


func _process(delta: float) -> void:
	if planet == null or player == null:
		return
	delta = minf(delta, 1.0 / 20.0)
	var steps := 1 if delta < 0.02 else 2
	var dt := delta / steps
	var eye := player.head_position()
	for side in 2:
		_follow_hand(side, delta)
	_kick(delta)
	for b: Body in bodies.duplicate():
		if b.held >= 0:
			_write(b)
			continue
		b.age += delta
		if b.life >= 0.0:
			b.life -= delta
			if b.life <= 0.0:
				remove(b)
				continue
		b.cooldown -= delta
		if b.asleep:
			b.check -= delta
			if b.check <= 0.0:
				b.check = 0.9
				var d := b.pos.normalized()
				var gap := b.pos.length() - (Planet.R + planet.ground_height(d))
				if gap > b.big_r + 0.15:
					wake(b)
			continue
		for i in steps:
			_step(b, dt)
		_write(b)
	_clean -= delta
	if _clean <= 0.0:
		_clean = 1.5
		for b: Body in bodies.duplicate():
			if b.held < 0 and b.pos.distance_to(eye) > FAR:
				remove(b)


func _follow_hand(side: int, delta: float) -> void:
	var rot := player.hands[side].global_basis.get_rotation_quaternion()
	var diff := rot * _hand_rot[side].inverse()
	var axis := diff.get_axis() if diff.get_angle() > 0.0001 else Vector3.ZERO
	var angle := diff.get_angle()
	if angle > PI:
		angle -= TAU
	_hand_w[side] = _hand_w[side].lerp(axis * angle / maxf(delta, 0.001), 0.4)
	_hand_rot[side] = rot
	var b: Body = held[side]
	if b == null:
		return
	var hx := player.hands[side].global_transform
	# a long thing is held like a club: it points away from the fist
	b.pos = hx.origin + hx.basis * Vector3(0.0, 0.015, -0.02)
	var along := hx.basis * Vector3(0, 0.25, -1.0).normalized()
	if b.kind == "log" or b.kind == "stick":
		b.q = Quaternion(Vector3.UP, along)
	else:
		b.q = rot
	b.vel = player.hand_vel[side]


## Hands knock loose things about.
func _kick(delta: float) -> void:
	for side in 2:
		var v := player.hand_vel[side]
		var speed := v.length()
		if speed < 1.2:
			continue
		var p := player.hand_world[side]
		for b: Body in bodies:
			if b.held >= 0 or b == held[1 - side]:
				continue
			if b.pos.distance_to(p) < b.big_r + 0.11:
				var push := minf(1.0, 4.0 / (b.mass + 1.0))
				b.vel += v * push * 0.9
				b.w += Vector3(_rng.randf_range(-3, 3), _rng.randf_range(-3, 3), _rng.randf_range(-3, 3)) * push
				wake(b)
				if push > 0.3 and b.cooldown <= 0.0:
					b.cooldown = 0.15
					impact.emit(b, b.pos, speed * 0.5, null)


func _step(b: Body, dt: float) -> void:
	var up := b.pos.normalized()
	var depth := Planet.R - b.pos.length()          # > 0 below the sea surface
	var g := GRAVITY
	if depth > 0.0:
		if b.floats:
			g = GRAVITY * (1.0 - 1.5 * clampf(depth / maxf(b.spheres[0][1], 0.05) + 0.2, 0.0, 1.0))
		else:
			g = GRAVITY * 0.5
		b.vel *= exp(-(2.6 if b.floats else 1.8) * dt)
		b.w *= exp(-2.0 * dt)
	b.vel -= up * g * dt
	b.pos += b.vel * dt
	var basis := Basis(b.q)
	var touched := false
	for sph: Array in b.spheres:
		var centre := b.pos + basis * (sph[0] as Vector3)
		var radius: float = sph[1]
		var fixed := planet.push_out(centre, radius)
		if not planet.hit:
			continue
		var n := planet.hit_normal
		var col: Variant = planet.hit_col
		b.pos += fixed - centre
		touched = true
		var arm := centre - n * radius - b.pos                       # lever arm to the contact point
		var vc := b.vel + b.w.cross(arm)
		var vn := vc.dot(n)
		if vn < 0.0:
			var e := 0.34 if b.tool == "stone" or b.tool == "pebble" else (0.12 if b.tool == "wood" else 0.02)
			if vn > -1.0:
				e = 0.0
			var denom := 1.0 / b.mass + arm.cross(n).length_squared() / b.inertia
			var jn := -(1.0 + e) * vn / denom
			b.vel += n * jn / b.mass
			b.w += arm.cross(n * jn) / b.inertia
			vc = b.vel + b.w.cross(arm)
			var vt := vc - n * vc.dot(n)
			if vt.length() > 0.0001:
				var t := vt.normalized()
				var denom_t := 1.0 / b.mass + arm.cross(t).length_squared() / b.inertia
				var jt := minf(vt.length() / denom_t, 0.7 * jn)
				b.vel -= t * jt / b.mass
				b.w -= arm.cross(t * jt) / b.inertia
			if -vn > 1.8 and b.cooldown <= 0.0:
				b.cooldown = 0.12
				impact.emit(b, centre - n * radius, -vn, col)
		basis = Basis(b.q)
	if touched:
		b.vel *= exp(-0.35 * dt)
		b.w *= exp(-1.6 * dt)
		if b.vel.length() < 0.07 and b.w.length() < 0.3:
			b.rest += dt
			if b.rest > 0.5:
				b.asleep = true
				b.vel = Vector3.ZERO
				b.w = Vector3.ZERO
				b.check = 0.9
		else:
			b.rest = 0.0
	else:
		b.rest = 0.0
	var spin := b.w.length()
	if spin > 0.0001:
		b.q = (Quaternion(b.w / spin, spin * dt) * b.q).normalized()


func _write(b: Body) -> void:
	var scale := b.scale
	if b.life >= 0.0 and b.life < 0.8:
		scale *= maxf(b.life / 0.8, 0.01)          # small things shrink away before they vanish
	var xf := Transform3D(Basis(b.q) * Basis.from_scale(scale), b.pos)
	(_pools[b.model].mm as MultiMesh).set_instance_transform(b.slot, xf)
