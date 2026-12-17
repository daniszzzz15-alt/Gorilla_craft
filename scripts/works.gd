class_name Works
extends Node
## Everything the player does to the world: picking things up and throwing them, hitting trees and
## rocks, digging. Blows are measured in joules (half the mass times the speed squared) and each
## tool hurts each material differently, so bare hands take very long and a stone is much better.

signal message(text: String)

## Damage per joule: tool -> material of the prop.
const HIT := {
	"fist": {"wood": 0.06, "plant": 0.35, "stone": 0.003, "coral": 0.08},
	"pebble": {"wood": 0.05, "plant": 0.45, "stone": 0.04, "coral": 0.3},
	"stone": {"wood": 0.12, "plant": 0.8, "stone": 0.1, "coral": 0.5},
	"wood": {"wood": 0.04, "plant": 0.5, "stone": 0.004, "coral": 0.1},
	"soil": {"wood": 0.002, "plant": 0.05, "stone": 0.0, "coral": 0.0},
}
## Metres of digging depth per joule.
const DIG := {"fist": 0.00015, "pebble": 0.0002, "stone": 0.0004, "wood": 0.0002, "soil": 0.00003}
## What a rock breaks into: [shards, shard size, spread, pebbles]
const SHATTER := {
	"boulder": [8, 0.8, 1.3, 6], "rock_a": [4, 0.62, 0.8, 4], "rock_b": [3, 0.55, 0.7, 4], "rock_snow": [4, 0.62, 0.8, 4],
}
const LEAVES := {
	"tree_oak": Color(0.3, 0.46, 0.13), "tree_pine": Color(0.1, 0.27, 0.14), "tree_snow": Color(0.2, 0.35, 0.26),
	"tree_palm": Color(0.34, 0.5, 0.14), "tree_jungle": Color(0.1, 0.38, 0.12), "cactus": Color(0.3, 0.52, 0.28),
	"bush": Color(0.3, 0.43, 0.14), "dead_bush": Color(0.5, 0.4, 0.2),
}
const DUST := Color(0.6, 0.57, 0.5)
const MIN_STRIKE := 1.4            # m/s of a hand or a tool before it counts as a blow
const MIN_IMPACT := 3.0            # m/s of a thrown thing

var planet: Planet
var player: Player
var debris: Debris
var grass: Grass
var sounds: Sounds

var _fall: Array = []
var _cool: Array[float] = [0.0, 0.0]
var _try: Array[float] = [0.0, 0.0]
var _dig_timer := 0.0
var _dig_spot := Vector3.ZERO
var _rng := RandomNumberGenerator.new()


class Fall extends RefCounted:
	var node: MeshInstance3D
	var type := ""
	var pos := Vector3.ZERO
	var basis := Basis.IDENTITY
	var s := 1.0
	var axis := Vector3.RIGHT
	var angle := 0.04
	var rate := 0.2
	var length := 4.0
	var up := Vector3.UP
	var trunk: Array = []
	var age := 0.0


func setup(p_planet: Planet, p_player: Player, p_debris: Debris, p_grass: Grass, p_sounds: Sounds) -> void:
	planet = p_planet
	player = p_player
	debris = p_debris
	grass = p_grass
	sounds = p_sounds
	_rng.seed = 5
	player.hand_strike.connect(_on_strike)
	debris.impact.connect(_on_impact)


func _process(delta: float) -> void:
	for side in 2:
		_cool[side] -= delta
		_try[side] -= delta
		if player.grip[side] > 0.6 and debris.held[side] == null and _try[side] <= 0.0:
			_try[side] = 0.12                        # holding the grip while the hand sweeps over a stone picks it up
			_try_grab(side)
		elif player.grip[side] < 0.35 and debris.held[side] != null:
			debris.release(side)
	_falling(delta)
	if _dig_timer > 0.0:
		_dig_timer -= delta
		if _dig_timer <= 0.0 and grass != null:
			grass.invalidate(_dig_spot, 2.5)


# ---------------------------------------------------------------- picking up and throwing

func _try_grab(side: int) -> void:
	var at := player.hand_world[side]
	var body := debris.nearest(at, 0.16)
	if body == null:
		var pick := planet.pickup_near(at, 0.2)
		if pick.is_empty():
			return
		planet.take_pickup(pick.chunk, pick.key)
		body = debris.spawn(pick.type, pick.pos, Vector3.ZERO, Vector3.ONE * pick.scale)
		if body == null:
			return
	if body.mass > Debris.MAX_LIFT:
		message.emit("Слишком тяжело — сломай на куски или толкни рукой")
		_pulse(side, 0.3)
		return
	debris.grab(side, body)
	_pulse(side, 0.25)
	if sounds != null:
		sounds.fx("pick", 0.7)


func _pulse(side: int, strength: float) -> void:
	if player.vr:
		player.controllers[side].trigger_haptic_pulse(&"haptic", 0.0, clampf(strength, 0.05, 1.0), 0.06, 0.0)


# ---------------------------------------------------------------- blows

func _on_strike(side: int, pos: Vector3, normal: Vector3, speed: float, col: Variant) -> void:
	if _cool[side] > 0.0 or speed < MIN_STRIKE:
		return
	var tool_body: Debris.Body = debris.held[side]
	if tool_body == null and player.trigger[side] < 0.5:
		return                                   # an open hand only moves you around
	_cool[side] = 0.11
	var tool := "fist"
	var mass := 1.3
	if tool_body != null:
		tool = tool_body.tool
		mass = minf(tool_body.mass, 6.0) + 1.0
	var energy := 0.5 * mass * speed * speed
	_blow(pos, normal, energy, tool, col, side, speed)


func _on_impact(body: Debris.Body, point: Vector3, speed: float, col: Variant) -> void:
	if speed < MIN_IMPACT:
		if sounds != null and speed > 1.8:
			sounds.fx("tick", clampf(speed / 6.0, 0.2, 0.7), randf_range(0.9, 1.3))
		return
	var energy := 0.5 * body.mass * speed * speed
	if col != null:
		_blow(point, Vector3.UP, energy, body.tool, col, -1, speed)
	elif sounds != null:
		sounds.fx("thud" if body.tool == "wood" or body.tool == "soil" else "tick", clampf(energy / 60.0, 0.2, 1.0), randf_range(0.8, 1.2))


func _blow(pos: Vector3, normal: Vector3, energy: float, tool: String, col: Variant, side: int, speed: float) -> void:
	if col != null:
		var info := planet.prop_at(col)
		if info.is_empty():
			return
		var material := planet.prop_material(info.type)
		var amount: float = energy * (HIT[tool] as Dictionary)[material]
		var result := planet.hit_prop(col, amount)
		if result.is_empty():
			return
		var power := clampf(energy / 40.0, 0.2, 1.0)
		if side >= 0:
			_pulse(side, power)
		if sounds != null:
			sounds.fx("thud" if material == "wood" or material == "plant" else "crack", power, randf_range(0.85, 1.15))
		_chips(pos, material, normal, 1 + int(power * 2.0))
		if result.destroyed:
			_destroy(result, pos)
		return
	# the ground
	if pos.length() < Planet.R - 0.2:
		return                                   # not under water
	var depth := minf(energy * (DIG[tool] as float), 0.05)
	if depth < 0.0008:
		if sounds != null:
			sounds.fx("tick", 0.3, 0.8)
		return
	var surface := pos - normal * Player.HAND_RADIUS
	var dug := planet.dig(surface, 0.6 + minf(depth * 6.0, 0.3), depth)
	if dug < 0.0:
		return
	if side >= 0:
		_pulse(side, 0.3)
	if sounds != null:
		sounds.fx("dig", clampf(depth * 14.0, 0.25, 0.9), randf_range(0.85, 1.15))
	_dig_timer = 0.8
	_dig_spot = surface
	var up := surface.normalized()
	var lumps := 1 + int(depth / 0.025)
	for i in mini(lumps, 4):
		var out := _scatter_dir(up)
		debris.spawn("shard_soil", surface + up * 0.08, out * _rng.randf_range(0.8, 2.2) + up * _rng.randf_range(1.0, 2.2),
				Vector3.ONE * _rng.randf_range(0.5, 0.9), Vector3.ZERO, 14.0)
	if _rng.randf() < 0.12 + depth * 2.0:
		debris.spawn("pebble_%s" % ["a", "b", "c"][_rng.randi() % 3], surface + up * 0.06,
				_scatter_dir(up) * 1.2 + up * 1.8, Vector3.ONE * _rng.randf_range(0.8, 1.15))


func _scatter_dir(up: Vector3) -> Vector3:
	var v := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1))
	v -= up * v.dot(up)
	return v.normalized() if v.length() > 0.01 else up.cross(Vector3.RIGHT).normalized()


func _chips(pos: Vector3, material: String, normal: Vector3, count: int) -> void:
	var up := pos.normalized()
	for i in count:
		var v := (normal + _scatter_dir(up) * 0.8).normalized() * _rng.randf_range(1.0, 2.6) + up * 1.0
		if material == "stone" or material == "coral":
			debris.spawn("shard_a", pos, v, Vector3.ONE * _rng.randf_range(0.2, 0.3), Vector3.ZERO, 4.0)
		elif material == "wood":
			debris.spawn("stick", pos, v, Vector3.ONE * _rng.randf_range(0.12, 0.2), Vector3.ZERO, 4.0)


# ---------------------------------------------------------------- when something breaks

func _destroy(info: Dictionary, hit_at: Vector3) -> void:
	var type: String = info.type
	var material := planet.prop_material(type)
	var pos: Vector3 = info.pos
	var up := pos.normalized()
	if type.begins_with("tree"):
		_start_fall(info, hit_at)
		return
	if material == "stone":
		var spec: Array = SHATTER.get(type, [3, 0.55, 0.7, 3])
		for i in spec[0]:
			var out := _scatter_dir(up)
			debris.spawn("shard_%s" % ["a", "b", "c"][_rng.randi() % 3], pos + up * 0.35 * spec[2] + out * 0.3 * spec[2],
					out * _rng.randf_range(1.2, 3.2) + up * _rng.randf_range(1.0, 3.0),
					Vector3.ONE * float(spec[1]) * _rng.randf_range(0.75, 1.2), Vector3(_rng.randf_range(-4, 4), _rng.randf_range(-4, 4), 0))
		for i in spec[3]:
			var out := _scatter_dir(up)
			debris.spawn("pebble_%s" % ["a", "b", "c"][_rng.randi() % 3], pos + up * 0.3 + out * 0.25,
					out * _rng.randf_range(1.5, 3.5) + up * _rng.randf_range(1.5, 3.5), Vector3.ONE * _rng.randf_range(0.8, 1.2))
		_puff(pos + up * 0.4, up, DUST, 14, 1.2)
		if sounds != null:
			sounds.fx("crash", 0.8, 1.4)
		return
	# bushes, cactus, coral: leaves and a few twigs
	var color: Color = LEAVES.get(type, Color(0.3, 0.45, 0.15))
	_puff(pos + up * 0.4, up, color, 18, 1.8)
	if type != "cactus":
		for i in 3:
			debris.spawn("stick", pos + up * 0.3, _scatter_dir(up) * 1.5 + up * 2.0, Vector3.ONE * _rng.randf_range(0.4, 0.8))
	if sounds != null:
		sounds.fx("thud", 0.7, 1.3)


## A tree goes over like a stiff rod hinged at its foot, then breaks up where it lands.
func _start_fall(info: Dictionary, hit_at: Vector3) -> void:
	var f := Fall.new()
	f.type = info.type
	f.pos = info.pos
	f.basis = info.basis
	f.s = info.s
	f.up = (f.pos).normalized()
	var away := f.pos - hit_at
	away -= f.up * away.dot(f.up)
	if away.length() < 0.05:
		away = _scatter_dir(f.up)
	away = away.normalized()
	f.axis = f.up.cross(away).normalized()
	f.trunk = (Planet.COLLIDERS.get(f.type, []) as Array)[0] if not (Planet.COLLIDERS.get(f.type, []) as Array).is_empty() else ["cap", Vector3.ZERO, Vector3(0, 4, 0), 0.3]
	f.length = ((f.trunk[2] as Vector3) - (f.trunk[1] as Vector3)).length() * f.s
	f.rate = 0.25
	f.node = MeshInstance3D.new()
	f.node.mesh = planet.prop_mesh((Planet.LODS[f.type] as Array)[0])
	f.node.top_level = true
	f.node.custom_aabb = AABB(Vector3.ONE * -40.0, Vector3.ONE * 80.0)
	add_child(f.node)
	f.node.global_transform = Transform3D(f.basis, f.pos)
	_fall.append(f)
	if sounds != null:
		sounds.fx("crack", 1.0, 0.6)


func _falling(delta: float) -> void:
	delta = minf(delta, 1.0 / 30.0)
	for f: Fall in _fall.duplicate():
		f.age += delta
		var sin_a := sin(f.angle)
		f.rate += (1.5 * Debris.GRAVITY / maxf(f.length, 1.5)) * sin_a * delta * 1.0
		f.angle += f.rate * delta
		var rot := Basis(f.axis, f.angle)
		f.node.global_transform = Transform3D(rot * f.basis, f.pos)
		var top := f.pos + rot * (f.up * f.length)
		var ground := Planet.R + planet.ground_height(top.normalized())
		if f.angle > 1.45 or top.length() - ground < 0.5 or f.age > 8.0:
			_fall.erase(f)
			_land(f, rot)


func _land(f: Fall, rot: Basis) -> void:
	f.node.queue_free()
	var a: Vector3 = f.pos + rot * (f.basis * (f.trunk[1] as Vector3))
	var b: Vector3 = f.pos + rot * (f.basis * (f.trunk[2] as Vector3))
	var radius: float = f.trunk[3] * f.s
	var along := (b - a)
	var length := along.length()
	var dir := along / length
	var count := clampi(roundi(length / 1.1), 2, 6)
	var seg := length / count
	var q := Quaternion(Vector3.UP, dir)
	for i in count:
		var t := (i + 0.5) / count
		var r := radius * (1.0 - 0.45 * t)
		debris.spawn("log", a + dir * seg * (i + 0.5) + f.up * r, dir * 0.4 + _scatter_dir(f.up) * 0.3,
				Vector3(r, seg * 0.96, r), Vector3.ZERO, -1.0, q, false)
	for i in 3 + _rng.randi() % 4:
		var from := b - dir * _rng.randf_range(0.0, 1.2)
		debris.spawn("stick", from + _scatter_dir(f.up) * 0.5 + f.up * 0.4, _scatter_dir(f.up) * _rng.randf_range(1.0, 3.0) + f.up * 1.5,
				Vector3.ONE * _rng.randf_range(0.6, 1.3), Vector3(_rng.randf_range(-3, 3), 0, _rng.randf_range(-3, 3)))
	_puff(b + f.up * 0.5, f.up, LEAVES.get(f.type, Color(0.3, 0.45, 0.15)), 34, 3.0)
	_puff(a + dir * length * 0.5, f.up, DUST, 10, 1.4)
	if sounds != null:
		sounds.fx("crash", 1.0, 0.8)
	for side in 2:
		_pulse(side, clampf(1.0 - player.head_position().distance_to(b) / 40.0, 0.0, 0.8))


static var _leaf_tex: ImageTexture
static var _dust_tex: ImageTexture


static func _textures() -> void:
	if _leaf_tex != null:
		return
	var leaf := Image.create(24, 24, false, Image.FORMAT_RGBA8)
	var dust := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in 24:
		for x in 24:
			var u := (x + 0.5) / 12.0 - 1.0
			var v := (y + 0.5) / 12.0 - 1.0
			# a pointed oval, a little darker towards the stem
			var inside := absf(u) < (1.0 - absf(v)) * 0.55
			leaf.set_pixel(x, y, Color(1, 1, 1, 1) if inside else Color(1, 1, 1, 0))
	for y in 32:
		for x in 32:
			var u := (x + 0.5) / 16.0 - 1.0
			var v := (y + 0.5) / 16.0 - 1.0
			var a := clampf(1.0 - sqrt(u * u + v * v), 0.0, 1.0)
			dust.set_pixel(x, y, Color(1, 1, 1, a * a))
	_leaf_tex = ImageTexture.create_from_image(leaf)
	_dust_tex = ImageTexture.create_from_image(dust)


## A burst of leaves or dust.
func _puff(pos: Vector3, up: Vector3, color: Color, count: int, size: float) -> void:
	_textures()
	var is_dust := color == DUST
	var p := CPUParticles3D.new()
	p.amount = count
	p.lifetime = 2.0 + size * 0.3
	p.one_shot = true
	p.explosiveness = 0.9
	p.local_coords = true
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = 0.6 * size
	p.initial_velocity_max = 2.6 * size
	p.gravity = Vector3(0, -0.4, 0) if is_dust else Vector3(0, -2.4, 0)
	p.damping_min = 0.5
	p.damping_max = 1.5
	p.angle_min = 0.0
	p.angle_max = 360.0
	p.angular_velocity_min = -180.0
	p.angular_velocity_max = 180.0
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.7
	var quad := QuadMesh.new()
	quad.size = Vector2(0.9, 0.9) if is_dust else Vector2(0.16, 0.16)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.albedo_texture = _dust_tex if is_dust else _leaf_tex
	mat.albedo_color = Color(color.r, color.g, color.b, 0.4) if is_dust else color.lightened(randf_range(0.0, 0.25))
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if is_dust else BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	quad.material = mat
	p.mesh = quad
	add_child(p)
	var x := up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.FORWARD).normalized()
	p.global_transform = Transform3D(Basis(x, up, x.cross(up)), pos)
	p.emitting = true
	get_tree().create_timer(p.lifetime + 0.5).timeout.connect(p.queue_free)
