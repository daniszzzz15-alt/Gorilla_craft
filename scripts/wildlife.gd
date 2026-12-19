class_name Wildlife
extends Node3D
## Animals live only around the player: they appear in the biome they belong to and vanish
## when left far behind. Each species is one MultiMesh (one draw call); limbs move in the
## vertex shader. Thinking is staggered: close animals every frame, distant ones rarely.

const R := WorldGen.R
const B := WorldGen.Biome

## domain: land | water | air | flutter | crawl.  role: prey | predator | calm
const SPECIES := [
	# predators
	{"id": "wolf", "domain": "land", "role": "predator", "biomes": [B.TAIGA, B.FOREST, B.SNOW], "count": 3, "group": 3, "walk": 1.0, "run": 3.8, "freq": 8.0, "leg": 0.5},
	{"id": "fox", "domain": "land", "role": "predator", "biomes": [B.FOREST, B.MEADOW, B.TAIGA], "count": 2, "group": 1, "walk": 0.9, "run": 3.5, "freq": 10.0, "leg": 0.55},
	{"id": "tiger", "domain": "land", "role": "predator", "biomes": [B.JUNGLE], "count": 2, "group": 1, "walk": 0.85, "run": 4.2, "freq": 6.5, "leg": 0.45},
	{"id": "bear", "domain": "land", "role": "predator", "biomes": [B.SNOW], "count": 2, "group": 1, "walk": 0.65, "run": 2.6, "freq": 5.0, "leg": 0.4},
	{"id": "snake", "domain": "land", "role": "predator", "biomes": [B.DESERT], "count": 4, "group": 1, "walk": 0.45, "run": 1.4, "freq": 7.0, "leg": 0.0, "swim": 0.07, "wave": 9.0, "tail": 0.0},
	# grazers and small animals
	{"id": "deer", "domain": "land", "role": "prey", "biomes": [B.FOREST, B.MEADOW, B.TAIGA], "count": 6, "group": 3, "walk": 0.9, "run": 4.6, "freq": 6.5, "leg": 0.4},
	{"id": "rabbit", "domain": "land", "role": "prey", "biomes": [B.MEADOW, B.FOREST, B.SNOW, B.TAIGA], "count": 8, "group": 2, "walk": 0.7, "run": 3.8, "freq": 9.0, "leg": 0.6, "hop": 0.2},
	{"id": "squirrel", "domain": "land", "role": "prey", "biomes": [B.FOREST, B.TAIGA], "count": 5, "group": 1, "walk": 0.8, "run": 2.8, "freq": 15.0, "leg": 0.7, "hop": 0.07},
	{"id": "frog", "domain": "land", "role": "prey", "biomes": [B.JUNGLE, B.MEADOW, B.FOREST], "count": 6, "group": 2, "walk": 0.35, "run": 1.4, "freq": 7.0, "leg": 0.8, "hop": 0.24},
	{"id": "turtle", "domain": "land", "role": "calm", "biomes": [B.BEACH], "count": 4, "group": 1, "walk": 0.16, "run": 0.25, "freq": 3.0, "leg": 0.8, "shore": true},
	{"id": "crab", "domain": "land", "role": "prey", "biomes": [B.BEACH], "count": 8, "group": 3, "walk": 0.3, "run": 1.1, "freq": 15.0, "leg": 0.7, "shore": true, "sideways": true},
	{"id": "penguin", "domain": "land", "role": "calm", "biomes": [B.SNOW], "count": 8, "group": 5, "walk": 0.4, "run": 1.2, "freq": 8.0, "leg": 0.7, "wing": 0.5, "waddle": 0.12},
	{"id": "camel", "domain": "land", "role": "calm", "biomes": [B.DESERT], "count": 3, "group": 2, "walk": 0.65, "run": 2.0, "freq": 4.2, "leg": 0.3},
	# the sea
	{"id": "fish_blue", "domain": "water", "role": "prey", "biomes": [B.OCEAN, B.REEF], "count": 28, "group": 14, "walk": 0.9, "run": 2.4, "freq": 10.0, "swim": 0.05, "wave": 14.0, "tail": 2.8},
	{"id": "fish_clown", "domain": "water", "role": "prey", "biomes": [B.REEF], "count": 14, "group": 7, "walk": 0.55, "run": 1.8, "freq": 12.0, "swim": 0.04, "wave": 16.0, "tail": 3.2},
	{"id": "fish_gold", "domain": "water", "role": "prey", "biomes": [B.REEF, B.OCEAN], "count": 18, "group": 9, "walk": 0.7, "run": 2.0, "freq": 11.0, "swim": 0.035, "wave": 17.0, "tail": 3.4},
	{"id": "shark", "domain": "water", "role": "predator", "biomes": [B.OCEAN], "count": 2, "group": 1, "walk": 1.5, "run": 2.4, "freq": 5.0, "swim": 0.2, "wave": 2.4, "tail": 0.4},
	{"id": "jellyfish", "domain": "water", "role": "calm", "biomes": [B.OCEAN, B.REEF], "count": 6, "group": 3, "walk": 0.12, "run": 0.12, "freq": 2.6, "pulse": 0.14},
	{"id": "whale", "domain": "water", "role": "calm", "biomes": [B.OCEAN], "count": 1, "group": 1, "walk": 1.1, "run": 1.1, "freq": 1.5, "swim": 0.35, "wave": 0.8, "tail": 0.2, "vertical": 1.0},
	# the sky
	{"id": "seagull", "domain": "air", "role": "calm", "biomes": [B.BEACH, B.REEF, B.OCEAN], "count": 6, "group": 3, "walk": 3.4, "run": 3.4, "freq": 7.0, "wing": 0.55},
	{"id": "eagle", "domain": "air", "role": "predator", "biomes": [B.MOUNTAIN, B.PEAK, B.TAIGA], "count": 2, "group": 1, "walk": 4.6, "run": 4.6, "freq": 3.0, "wing": 0.35},
	# insects
	{"id": "butterfly", "domain": "flutter", "role": "calm", "biomes": [B.MEADOW, B.FOREST, B.JUNGLE], "count": 16, "group": 4, "walk": 0.6, "run": 1.4, "freq": 17.0, "wing": 1.1, "tints": true},
	{"id": "bee", "domain": "flutter", "role": "calm", "biomes": [B.MEADOW, B.FOREST], "count": 10, "group": 5, "walk": 0.8, "run": 1.8, "freq": 60.0, "wing": 0.9},
	{"id": "dragonfly", "domain": "flutter", "role": "calm", "biomes": [B.BEACH, B.JUNGLE, B.MEADOW], "count": 6, "group": 2, "walk": 2.0, "run": 3.5, "freq": 55.0, "wing": 0.5},
	{"id": "ladybug", "domain": "crawl", "role": "calm", "biomes": [B.MEADOW, B.FOREST], "count": 8, "group": 2, "walk": 0.07, "run": 0.07, "freq": 12.0, "leg": 0.9},
	{"id": "ant", "domain": "crawl", "role": "calm", "biomes": [B.FOREST, B.JUNGLE, B.DESERT, B.MEADOW], "count": 24, "group": 12, "walk": 0.14, "run": 0.14, "freq": 20.0, "leg": 0.8},
]
## Multiplied into the model colours (which are in display space) before lighting.
const TINTS := [Color(1.0, 0.52, 0.16), Color(0.32, 0.55, 1.0), Color(1.0, 0.86, 0.3), Color(0.95, 0.4, 0.62), Color(0.88, 0.9, 0.96)]
## Beyond size * NEAR_PER_SIZE metres (at least NEAR_MIN) a species is drawn with its lighter model.
const NEAR_PER_SIZE := 6.0
const NEAR_MIN := 3.5
const CAPACITY := 1.8              # most animals per species, relative to its normal count


class Group:
	var dir := Vector3.UP        # where the herd or school is
	var head := Vector3.FORWARD
	var alt := 0.0
	var angle := 0.0
	var members := 0


class Animal:
	var group: Group
	var dir := Vector3.UP
	var head := Vector3.FORWARD
	var alt := 0.0
	var speed := 0.0
	var state := 0               # 0 idle, 1 walk, 2 flee, 3 chase, 4 curious
	var timer := 0.0
	var scale := 1.0
	var phase := 0.0
	var offset := Vector3.ZERO   # place inside a school or flock
	var prey: Animal
	var alive := true
	var color := Color.WHITE
	var out := PackedFloat32Array()   # cached instance data for the MultiMesh
	var wait := 0.0              # time since the last update
	var pos := Vector3.ZERO


var planet: Planet
var player: Player
var lists: Array = []            # per species: Array[Animal]
var _nodes: Array[MultiMeshInstance3D] = []
var _far_nodes: Array[MultiMeshInstance3D] = []   # null where a species has a single model
var _far_at: Array[float] = []
var _prey: Array[Animal] = []
var _predators: Array[Animal] = []
var _spawn_timer := 0.0
var density := 1.0                 # fewer or more animals (world option)
var _frame := 0
var _time := 0.0


func setup(p: Planet, pl: Player) -> void:
	planet = p
	player = pl
	for s: Dictionary in SPECIES:
		var mesh := Planet.load_model(s.id)
		var mat := ShaderMaterial.new()
		mat.shader = load("res://shaders/animal.gdshader")
		mat.set_shader_parameter("skin", load("res://textures/skin.png"))
		for pair in [["freq", "freq"], ["leg", "leg_amp"], ["wing", "wing_amp"], ["swim", "swim_amp"], ["wave", "swim_wave"],
				["tail", "swim_tail"], ["vertical", "swim_vertical"], ["pulse", "pulse_amp"]]:
			mat.set_shader_parameter(pair[1], float(s.get(pair[0], 0.0)))
		var box := mesh.get_aabb()
		var size := maxf(box.size.x, maxf(box.size.y, box.size.z))
		mat.set_shader_parameter("grain", clampf(8.0 / size, 3.0, 300.0))
		mesh.surface_set_material(0, mat)
		_nodes.append(_make_node(mesh, int(s.count * CAPACITY) + 1))
		var far: MultiMeshInstance3D = null
		if ResourceLoader.exists("res://models/%s_far.glb" % s.id):
			var far_mesh := Planet.load_model(s.id + "_far")
			far_mesh.surface_set_material(0, mat)
			far = _make_node(far_mesh, int(s.count * CAPACITY) + 1)
		_far_nodes.append(far)
		_far_at.append(clampf(size * NEAR_PER_SIZE, NEAR_MIN, 40.0))
		lists.append([] as Array[Animal])


func _make_node(mesh: Mesh, count: int) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = count
	mm.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.custom_aabb = AABB(Vector3.ONE * -R * 1.5, Vector3.ONE * R * 3.0)  # culled by hand below
	add_child(node)
	return node


## How many of this species there should be around the player.
func _want(s: Dictionary) -> int:
	return maxi(1, roundi(float(s.count) * density))


func count() -> int:
	var n := 0
	for list: Array in lists:
		n += list.size()
	return n


func census() -> String:
	var parts: PackedStringArray = []
	for i in SPECIES.size():
		if not lists[i].is_empty():
			parts.append("%s %d" % [SPECIES[i].id, lists[i].size()])
	return ", ".join(parts)


## [centre, radius] of every animal above water close enough to need a shadow.
func shadow_casters(eye: Vector3, radius: float) -> Array:
	var out: Array = []
	for i in SPECIES.size():
		if SPECIES[i].domain == "water" or SPECIES[i].domain == "crawl":
			continue
		var box := _nodes[i].multimesh.mesh.get_aabb()
		var wide := (box.size.x + box.size.z) * 0.24
		var centre := box.get_center().y
		for a: Animal in lists[i]:
			if a.pos.distance_squared_to(eye) < radius * radius:
				out.append([a.pos + a.dir * (centre * a.scale), wide * a.scale])
	return out


## Fills the surroundings at once (start of the game and after a teleport).
func populate() -> void:
	for list: Array in lists:
		list.clear()
	_prey.clear()
	_predators.clear()
	for attempt in 14:
		_spawn(true)
	update(0.016)


static func _limits(s: Dictionary) -> Vector3:
	# nearest spawn distance, farthest spawn distance, forget distance
	match s.domain:
		"flutter", "crawl":
			return Vector3(3.0, 20.0, 30.0)
		"water":
			return Vector3(5.0, 40.0, 62.0)
		"air":
			return Vector3(8.0, 45.0, 85.0)
	return Vector3(9.0, 46.0, 68.0)


func _random_near(center: Vector3, lo: float, hi: float) -> Vector3:
	var t := center.cross(Vector3.UP if absf(center.y) < 0.9 else Vector3.RIGHT).normalized()
	t = t.rotated(center, randf() * TAU)
	return (center + t * (randf_range(lo, hi) / R)).normalized()


func _fits(s: Dictionary, d: Vector3, h: float) -> bool:
	var biome := planet.gen.biome(h, planet.gen.climate(d, h))
	if not s.biomes.has(biome):
		return false
	match s.domain:
		"water":
			return h < -1.3
		"land":
			return h > (0.15 if s.get("shore", false) else 0.6)
		"flutter", "crawl":
			return h > 0.7
	return true


func _spawn(initial: bool) -> void:
	var center := player.head_position().normalized()
	for i in SPECIES.size():
		var s: Dictionary = SPECIES[i]
		var list: Array = lists[i]
		if list.size() >= _want(s):
			continue
		var lim := _limits(s)
		var d := _random_near(center, lim.x * (0.5 if initial else 1.0), lim.y)
		var h := planet.gen.height(d)
		if not _fits(s, d, h):
			continue
		var group := Group.new()
		group.dir = d
		group.head = d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized().rotated(d, randf() * TAU)
		group.angle = randf() * TAU
		if s.domain == "water":
			group.alt = randf_range(maxf(h + 0.6, -5.0), -0.6)
		elif s.domain == "air":
			group.alt = maxf(h, 0.0) + randf_range(6.0, 16.0)
		for k in mini(int(s.group), _want(s) - list.size()):
			var a := Animal.new()
			a.group = group
			group.members += 1
			a.phase = randf()
			a.scale = randf_range(0.85, 1.18)
			a.timer = randf_range(0.2, 3.0)
			a.head = group.head
			a.dir = d
			match s.domain:
				"land":
					if k > 0:
						a.dir = _random_near(d, 0.8, 3.5)
						if planet.gen.height(a.dir) < (0.15 if s.get("shore", false) else 0.6):
							a.dir = d
					a.head = a.dir.cross(Vector3.UP if absf(a.dir.y) < 0.9 else Vector3.RIGHT).normalized().rotated(a.dir, randf() * TAU)
					a.state = 1 if randf() < 0.5 else 0
				"water":
					a.offset = Vector3(randf_range(-1.6, 1.6), randf_range(-0.7, 0.7), randf_range(-1.6, 1.6))
					if s.group == 1:
						a.offset = Vector3.ZERO
				"air":
					a.offset = Vector3(randf_range(7.0, 14.0), randf_range(-1.5, 1.5), TAU * k / float(s.group) + randf())
				"flutter":
					a.dir = _random_near(d, 0.2, 2.5)
					a.head = a.dir.cross(Vector3.UP if absf(a.dir.y) < 0.9 else Vector3.RIGHT).normalized().rotated(a.dir, randf() * TAU)
					a.offset = Vector3(randf_range(0.35, 1.5), 0, randf() * TAU)
					a.alt = maxf(planet.gen.height(a.dir), 0.0) + a.offset.x   # not from under the ground
					a.scale = randf_range(0.9, 1.5)
				"crawl":
					a.offset = Vector3(randf_range(-0.06, 0.06), 0, k * 0.16)
					a.dir = (d - group.head * (k * 0.16 / R)).normalized()
					a.scale = randf_range(1.0, 1.5)
			if s.get("tints", false):
				a.color = TINTS[randi() % TINTS.size()].srgb_to_linear()
			if s.id == "rabbit" and planet.gen.biome_at(d) == B.SNOW:
				a.color = Color(1.7, 1.9, 2.2)      # winter coat
			a.wait = 1.0
			list.append(a)
			if s.role == "prey" and s.domain == "land":
				_prey.append(a)
			elif s.role == "predator" and s.domain == "land":
				_predators.append(a)


# ---------------------------------------------------------------- movement on the sphere

static func _advance(dir: Vector3, head: Vector3, metres: float, radius: float) -> Array:
	var axis := dir.cross(head)
	if axis.length_squared() < 0.000001:
		return [dir, head]
	axis = axis.normalized()
	var angle := metres / radius
	var d := dir.rotated(axis, angle).normalized()
	var h := head.rotated(axis, angle)
	return [d, (h - d * h.dot(d)).normalized()]


static func _steer(a: Animal, towards: Vector3, max_angle: float) -> void:
	var want := towards - a.dir * towards.dot(a.dir)
	if want.length_squared() > 0.0000001:
		a.head = a.head.rotated(a.dir, clampf(a.head.signed_angle_to(want.normalized(), a.dir), -max_angle, max_angle))


func _walk(a: Animal, s: Dictionary, dt: float) -> void:
	var here := player.head_position()
	var away := a.pos - here
	var near_player := away.length()
	var curious := false
	a.timer -= dt
	if s.role == "prey":
		if near_player < 5.0:
			a.state = 2
			a.timer = 1.4
			_steer(a, away, 7.0 * dt)
		elif a.state != 2:
			for hunter in _predators:
				if hunter.alive and hunter.state == 3 and hunter.pos.distance_squared_to(a.pos) < 49.0:
					a.state = 2
					a.timer = 1.2
					_steer(a, a.pos - hunter.pos, 4.0)
					break
		else:
			_steer(a, a.dir + a.head, 1.0 * dt)
	elif s.role == "predator":
		if near_player < 8.0 and a.state != 3:
			a.state = 4                  # comes to have a look, then stops; no attacking yet
			curious = true
			_steer(a, here - a.pos, 3.0 * dt)
		elif a.state == 3:
			if a.prey == null or not a.prey.alive or a.timer <= 0.0:
				a.state = 0
				a.timer = randf_range(2.0, 5.0)
			else:
				_steer(a, a.prey.pos - a.pos, 3.5 * dt)
		elif randf() < dt * 0.12:
			for victim in _prey:
				if victim.alive and victim.pos.distance_squared_to(a.pos) < 196.0:
					a.state = 3
					a.prey = victim
					a.timer = 5.0
					break
	if a.timer <= 0.0 and a.state != 3:
		if a.state == 0:
			a.state = 1
			a.timer = randf_range(2.0, 6.0)
			a.head = a.head.rotated(a.dir, randf_range(-1.7, 1.7))
			# drift back towards the herd
			if a.group.members > 1 and a.dir.angle_to(a.group.dir) * R > 7.0:
				_steer(a, a.group.dir - a.dir, 4.0)
		else:
			a.state = 0
			a.timer = randf_range(1.0, 5.0)
	var target := 0.0
	match a.state:
		1:
			target = s.walk
			a.head = a.head.rotated(a.dir, sin(_time * 0.7 + a.phase * 20.0) * 0.4 * dt)
		2:
			target = s.run
		3:
			target = s.run * 0.8
			if a.prey != null and a.pos.distance_to(a.prey.pos) < 1.3:
				target = 0.0
		4:
			target = s.walk if curious and near_player > 3.2 else 0.0
			if not curious:
				a.state = 0
	a.speed = move_toward(a.speed, target, s.run * 2.5 * dt)
	if a.speed > 0.01:
		var moving := a.head
		var probe: Array = _advance(a.dir, moving, maxf(a.speed * dt, 0.9), R)
		var here_h := planet.ground_height(a.dir)
		var there := planet.ground_height(probe[0])
		if there < (0.12 if s.get("shore", false) else 0.45) or there - here_h > 1.3 or here_h - there > 2.0:
			a.head = a.head.rotated(a.dir, PI * 0.65 + randf() * 0.7)
			a.speed *= 0.3
		else:
			var step: Array = _advance(a.dir, a.head, a.speed * dt, R)
			a.dir = step[0]
			a.head = step[1]
	a.alt = planet.ground_height(a.dir)


func _update(a: Animal, s: Dictionary, dt: float, near: bool) -> void:
	var face := a.head
	var lift := 0.0
	var roll := 0.0
	var pitch := 0.0
	var gait := 1.0
	var up := a.dir
	match s.domain:
		"land":
			_walk(a, s, dt)
			face = a.head
			gait = clampf(a.speed / maxf(s.walk, 0.01), 0.0, 1.0)
			if s.has("hop") and a.speed > 0.05:
				lift = absf(sin((_time + a.phase * 9.0) * s.freq * 0.55)) * s.hop * clampf(a.speed, 0.0, 1.0)
			if s.has("waddle"):
				roll = sin((_time + a.phase * 9.0) * s.freq) * s.waddle * gait
			if s.get("sideways", false):
				face = a.head.rotated(a.dir, PI * 0.5)
			if near and a.scale > 0.0:
				up = a.dir.lerp(planet.ground_normal(a.dir), 0.45).normalized()
		"crawl":
			a.timer -= dt
			if a.timer <= 0.0:
				a.timer = randf_range(1.0, 4.0)
				a.group.head = a.group.head.rotated(a.group.dir, randf_range(-0.7, 0.7))
			var wish := a.group.head - a.dir * a.group.head.dot(a.dir)
			a.head = wish.normalized().rotated(a.dir, sin(_time * 3.0 + a.offset.z * 30.0) * 0.45)
			var step: Array = _advance(a.dir, a.head, s.walk * dt, R)
			if planet.ground_height(step[0]) < 0.6:
				a.group.head = -a.group.head
			else:
				a.dir = step[0]
			face = a.head
			a.alt = planet.ground_height(a.dir)
			up = planet.ground_normal(a.dir) if near else a.dir
		"flutter":
			a.timer -= dt
			if a.timer <= 0.0:
				a.timer = randf_range(0.3, 1.6)
				a.head = a.head.rotated(a.dir, randf_range(-2.2, 2.2))
				if a.dir.angle_to(a.group.dir) * R > 4.0:
					_steer(a, a.group.dir - a.dir, 4.0)
			var step: Array = _advance(a.dir, a.head, s.walk * dt, R)
			a.dir = step[0]
			a.head = step[1]
			face = a.head
			var wobble := sin(_time * 2.1 + a.offset.z) * 0.22 + sin(_time * 5.3 + a.offset.z * 2.0) * 0.07
			a.alt = move_toward(a.alt, maxf(planet.ground_height(a.dir), 0.0) + a.offset.x + wobble, dt * 1.5)
			if absf(a.alt - planet.ground_height(a.dir)) > 4.0:
				a.alt = maxf(planet.ground_height(a.dir), 0.0) + a.offset.x
		"air":
			a.offset.z += dt * s.walk / a.offset.x
			var t := a.group.dir.cross(Vector3.UP if absf(a.group.dir.y) < 0.9 else Vector3.RIGHT).normalized()
			var spoke := t.rotated(a.group.dir, a.offset.z)
			a.dir = (a.group.dir + spoke * (a.offset.x / R)).normalized()
			face = a.group.dir.cross(spoke)
			face = (face - a.dir * face.dot(a.dir)).normalized()
			up = a.dir
			a.alt = a.group.alt + a.offset.y + sin(_time * 0.6 + a.phase * 6.0) * 1.2
			roll = -0.3
		"water":
			_swim(a, s, dt)
			face = a.head
			up = a.dir
			if s.id == "jellyfish":
				gait = 0.0
				pitch = sin(_time * 0.4 + a.phase * 6.0) * 0.15
			else:
				gait = clampf(a.speed / maxf(s.run, 0.01) + 0.45, 0.0, 1.0)
	a.pos = a.dir * (R + a.alt + lift)
	var forward := (face - up * face.dot(up)).normalized()
	var basis := Basis(up.cross(-forward).normalized(), up, -forward)
	if roll != 0.0:
		basis = basis * Basis(Vector3.BACK, roll)
	if pitch != 0.0:
		basis = basis * Basis(Vector3.RIGHT, pitch)
	basis = basis * a.scale
	var o := a.pos
	a.out = PackedFloat32Array([
			basis.x.x, basis.y.x, basis.z.x, o.x,
			basis.x.y, basis.y.y, basis.z.y, o.y,
			basis.x.z, basis.y.z, basis.z.z, o.z,
			a.color.r, a.color.g, a.color.b, 1.0,
			a.phase, gait, 1.0, 0.0])


func _swim(a: Animal, s: Dictionary, dt: float) -> void:
	var here := player.head_position()
	var g := a.group
	var floor_h := planet.gen.height(a.dir)
	# one member of the group does the steering for all of them
	var leader := is_zero_approx(a.offset.length()) or a.phase < 2.0 / maxf(g.members, 2)
	if leader:
		var share: float = dt / maxf(1.0, g.members * 2.0 / maxf(g.members, 2))
		var ahead: Array = _advance(g.dir, g.head, 3.0, R)
		if planet.gen.height(ahead[0]) > -1.3:
			g.head = g.head.rotated(g.dir, 2.2 * share + 0.02)
		else:
			g.head = g.head.rotated(g.dir, sin(_time * 0.25 + g.angle) * 0.35 * share)
		if s.id == "shark" and player.in_water and a.pos.distance_to(here) < 24.0:
			# circles the swimmer at a respectful distance
			var to := here.normalized() - g.dir
			var side := g.dir.cross(to).normalized()
			var want := to if to.length() * R > 7.0 else side
			if want.length() > 0.0001:
				g.head = g.head.rotated(g.dir, clampf(g.head.signed_angle_to((want - g.dir * want.dot(g.dir)).normalized(), g.dir), -share, share))
			g.alt = move_toward(g.alt, here.length() - R - 1.2, share * 0.8)
		var step: Array = _advance(g.dir, g.head, s.walk * share, R)
		if planet.gen.height(step[0]) < -0.9:
			g.dir = step[0]
			g.head = step[1]
		else:
			g.head = -g.head
	var right := g.head.cross(g.dir).normalized()
	var swirl := Vector3(sin(_time * 0.9 + a.phase * 20.0), sin(_time * 0.7 + a.phase * 13.0), cos(_time * 0.8 + a.phase * 17.0)) * 0.3
	if a.group.members == 1:
		swirl = Vector3.ZERO
	var off := a.offset + swirl
	var goal := (g.dir + (right * off.x + g.head * off.z) / R).normalized()
	var flee := 0.0
	if s.role == "prey" and a.pos.distance_squared_to(here) < 6.0:
		var away := a.pos - here
		goal = (goal + (away - a.dir * away.dot(a.dir)).normalized() * (2.5 / R)).normalized()
		flee = 1.0
	var rate := clampf((2.0 + flee * 3.0) * dt, 0.0, 1.0)
	var next := a.dir.lerp(goal, rate).normalized()
	a.speed = lerpf(a.speed, next.angle_to(a.dir) * R / maxf(dt, 0.001), 0.2)
	a.dir = next
	a.head = g.head
	var depth := g.alt + off.y
	if s.id == "whale":
		depth = lerpf(maxf(floor_h * 0.75, -9.0), -0.55, 0.5 + 0.5 * sin(_time * 0.11 + g.angle))
	elif s.id == "jellyfish":
		depth += sin(_time * 0.8 + a.phase * 6.0) * 0.4
	var top := -0.3 if s.id != "whale" else -0.5
	a.alt = lerpf(a.alt if a.alt < 0.0 else depth, clampf(depth, minf(floor_h + 0.35, top), top), clampf(2.0 * dt, 0.0, 1.0))


func update(delta: float) -> void:
	_time += delta
	_frame += 1
	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		_spawn_timer = 0.45
		_spawn(false)
	var here := player.head_position()
	var forward := -player.camera.global_basis.z
	for i in SPECIES.size():
		var s: Dictionary = SPECIES[i]
		var list: Array = lists[i]
		var lim := _limits(s)
		var buffer := PackedFloat32Array()
		var far_buffer := PackedFloat32Array()
		var shown := 0
		var far_shown := 0
		var far_node := _far_nodes[i]
		var far_sq: float = _far_at[i] * _far_at[i]
		for k in range(list.size() - 1, -1, -1):
			var a: Animal = list[k]
			if not a.out.is_empty() and a.pos.distance_squared_to(here) > lim.z * lim.z:
				a.alive = false
				list.remove_at(k)
				_prey.erase(a)
				_predators.erase(a)
				a.group.members -= 1
				continue
			a.wait += delta
			var dist := a.pos.distance_to(here) if not a.out.is_empty() else 0.0
			var every := 1 if dist < 9.0 else (3 if dist < 26.0 else 6)
			if a.out.is_empty() or (_frame + k) % every == 0:
				_update(a, s, minf(a.wait, 0.2), dist < 18.0)
				a.wait = 0.0
			# skip what is behind the head or too small to see
			var view := a.pos - here
			var d := view.length()
			if d > (12.0 if s.domain == "crawl" else (24.0 if s.domain == "flutter" else 90.0)):
				continue
			if d > 6.0 and view.dot(forward) < -0.15 * d:
				continue
			if far_node != null and d * d > far_sq:
				far_buffer.append_array(a.out)
				far_shown += 1
			else:
				buffer.append_array(a.out)
				shown += 1
		var mm := _nodes[i].multimesh
		mm.visible_instance_count = shown
		if shown > 0:
			buffer.resize((int(s.count * CAPACITY) + 1) * 20)
			mm.buffer = buffer
		if far_node != null:
			var far_mm := far_node.multimesh
			far_mm.visible_instance_count = far_shown
			if far_shown > 0:
				far_buffer.resize((int(s.count * CAPACITY) + 1) * 20)
				far_mm.buffer = far_buffer
