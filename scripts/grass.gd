class_name Grass
extends Node3D
## Dense grass around the player. The sphere is cut into patches about six metres wide; those
## near the player are planted on worker threads and freed again when left behind. Blades are
## opaque geometry and every patch is one draw call.

const CELLS := 832         # patches along a cube face side (about six metres each)
const RANGE := 16.0        # grass is drawn this far from the eyes (at the highest quality)
const NEAR := 9.0          # beyond this a patch uses the simpler clump and thins out
const SIDE := 13           # clumps along a patch side
const MAX_JOBS := 2

var planet: Planet
var player: Player

var _meshes: Array[Mesh] = []
var _patches := {}         # Vector3i(face, i, j) -> {"node", "centre", "count"}
var _jobs := {}            # key -> {"task", "out"}
var _queue: Array = []
var _timer := 0.0
var _range := RANGE


func setup(p: Planet, pl: Player) -> void:
	planet = p
	player = pl
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/grass.gdshader")
	material.set_shader_parameter("reach", _range)
	for model_name in ["grass_clump", "grass_clump_far"]:
		var mesh := Planet.load_model(model_name)
		mesh.surface_set_material(0, material)
		_meshes.append(mesh)


func set_range(metres: float) -> void:
	_range = metres
	(_meshes[0].surface_get_material(0) as ShaderMaterial).set_shader_parameter("reach", metres)
	_timer = 0.0


func set_shadow_map(map: Texture2D) -> void:
	(_meshes[0].surface_get_material(0) as ShaderMaterial).set_shader_parameter("shadow_map", map)


## Plants everything around the player at once (start and teleport).
func prime() -> void:
	var keys: Array = []
	for key: Vector3i in _needed(player.head_position()):
		if not _patches.has(key) and not _jobs.has(key):
			keys.append(key)
	var out: Array = []
	out.resize(keys.size())
	if not keys.is_empty():
		var group := WorkerThreadPool.add_group_task(func(i: int) -> void: out[i] = _plant(keys[i]), keys.size())
		WorkerThreadPool.wait_for_group_task_completion(group)
		for i in keys.size():
			_add(keys[i], out[i])
	_timer = 0.0


## Grass around a dug spot is planted again (it skips the bare soil).
func invalidate(point: Vector3, radius: float) -> void:
	for key: Vector3i in _patches.keys():
		var patch: Dictionary = _patches[key]
		if (patch.centre as Vector3).distance_to(point) < radius + 8.0:
			if patch.node != null:
				patch.node.queue_free()
			_patches.erase(key)
	_timer = 0.0


func _exit_tree() -> void:
	for job: Dictionary in _jobs.values():
		WorkerThreadPool.wait_for_task_completion(job.task)
	_jobs.clear()


func _process(delta: float) -> void:
	for key: Vector3i in _jobs.keys():
		var job: Dictionary = _jobs[key]
		if WorkerThreadPool.is_task_completed(job.task):
			WorkerThreadPool.wait_for_task_completion(job.task)
			_jobs.erase(key)
			_add(key, job.out[0])
			break
	_timer -= delta
	if _timer <= 0.0:
		_timer = 0.2
		_refresh()
	while _jobs.size() < MAX_JOBS and not _queue.is_empty():
		var key: Vector3i = _queue.pop_back()
		if _patches.has(key) or _jobs.has(key):
			continue
		var out: Array = [null]
		_jobs[key] = {"out": out, "task": WorkerThreadPool.add_task(func() -> void: out[0] = _plant(key))}


func _refresh() -> void:
	var eye := player.head_position()
	var needed := _needed(eye)
	for key: Vector3i in _patches.keys():
		var patch: Dictionary = _patches[key]
		var dist: float = eye.distance_to(patch.centre)
		if dist > _range + 9.0:
			if patch.node != null:
				patch.node.queue_free()
			_patches.erase(key)
		elif patch.node != null:
			var mm: MultiMesh = patch.node.multimesh
			var near := dist < NEAR * _range / RANGE
			mm.mesh = _meshes[0 if near else 1]
			mm.visible_instance_count = patch.count if near else int(patch.count * 0.8)
	_queue = needed.filter(func(k: Vector3i) -> bool: return not _patches.has(k) and not _jobs.has(k))
	_queue.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
		return eye.distance_squared_to(_centre(a)) > eye.distance_squared_to(_centre(b)))


func _needed(eye: Vector3) -> Array:
	var up := eye.normalized()
	var t1 := up.cross(Vector3.UP if absf(up.y) < 0.9 else Vector3.RIGHT).normalized()
	var t2 := up.cross(t1)
	var keys := {}
	var step := 3.0
	var n := int(ceil((_range + 2.0) / step))
	for x in range(-n, n + 1):
		for y in range(-n, n + 1):
			if Vector2(x, y).length() * step > _range + 2.0:
				continue
			keys[_key((up + (t1 * x + t2 * y) * (step / WorldGen.R)).normalized())] = true
	return keys.keys()


static func _key(d: Vector3) -> Vector3i:
	var a := d.abs()
	var face := (0 if d.x > 0.0 else 1) if a.x >= a.y and a.x >= a.z else \
			((2 if d.y > 0.0 else 3) if a.y >= a.z else (4 if d.z > 0.0 else 5))
	var f: Array = Planet.FACES[face]
	var k := d.dot(f[0])
	var i := int((atan(d.dot(f[1]) / k) * 4.0 / PI + 1.0) * 0.5 * CELLS)
	var j := int((atan(d.dot(f[2]) / k) * 4.0 / PI + 1.0) * 0.5 * CELLS)
	return Vector3i(face, clampi(i, 0, CELLS - 1), clampi(j, 0, CELLS - 1))


func _centre(key: Vector3i) -> Vector3:
	var span := 2.0 / CELLS
	var d := Planet.face_dir(key.x, -1.0 + (key.y + 0.5) * span, -1.0 + (key.z + 0.5) * span)
	return d * (WorldGen.R + maxf(planet.gen.height(d), 0.0))


## Height and flatness of the ground exactly as the nearest terrain mesh has it (worker thread).
func _surface(face: int, a: float, b: float, cache: Dictionary) -> Vector2:
	var step: float = 2.0 / Planet.CHUNKS / Planet.QUADS[0]
	var fx := (a + 1.0) / step
	var fy := (b + 1.0) / step
	var x := int(fx)
	var y := int(fy)
	var u := fx - x
	var v := fy - y
	var h: PackedFloat32Array = []
	for corner: Vector2i in [Vector2i(x, y), Vector2i(x + 1, y), Vector2i(x, y + 1), Vector2i(x + 1, y + 1)]:
		if not cache.has(corner):
			cache[corner] = planet.gen.height(Planet.face_dir(face, -1.0 + corner.x * step, -1.0 + corner.y * step))
		h.append(cache[corner])
	var here := h[0] + (h[3] - h[2]) * u + (h[2] - h[0]) * v if v >= u else h[0] + (h[1] - h[0]) * u + (h[3] - h[1]) * v
	var metres := step * WorldGen.R * PI * 0.25
	var slope := Vector2(h[1] - h[0], h[2] - h[0]) / metres
	return Vector2(here, 1.0 / sqrt(1.0 + slope.length_squared()))


## Instance buffer of one patch (transform + colour), in random order so that thinning is even.
func _plant(key: Vector3i) -> PackedFloat32Array:
	var gen := planet.gen
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([gen.seed_value, key, 7])
	var span := 2.0 / CELLS
	var cache := {}
	var clumps: Array[PackedFloat32Array] = []
	for cy in SIDE:
		for cx in SIDE:
			var a := -1.0 + (key.y + (cx + rng.randf()) / SIDE) * span
			var b := -1.0 + (key.z + (cy + rng.randf()) / SIDE) * span
			var roll := rng.randf()
			var size := rng.randf_range(0.75, 1.3)
			var yaw := rng.randf() * TAU
			var d := Planet.face_dir(key.x, a, b)
			var ground := _surface(key.x, a, b, cache)
			var dug: float = planet.dig_at(key.x, a, b)
			if dug < -0.01 or dug > 0.05:
				continue                 # bare soil where the ground was dug
			var h := ground.x + dug
			if h < 0.55 or ground.y < 0.8:
				continue
			var paint := gen.ground_paint(d, h, gen.climate(d, h), ground.y)
			var colour: Color = paint[0]
			var grass: float = paint[1].x
			var sand: float = paint[1].y
			var snow: float = paint[2].y
			var tint := Color(colour.r * 1.12, colour.g * 1.14, colour.b * 1.0)
			if grass > 0.45 and roll < grass * (1.0 - colour.a * 0.6):
				size *= 0.55 + 0.55 * grass - 0.15 * colour.a
			elif (sand > 0.6 and h > 1.3 and roll < 0.04) or (snow > 0.6 and roll < 0.015):
				tint = Color(0.66, 0.56, 0.34)
				size *= 0.8
			else:
				continue
			var side := d.cross(Vector3.FORWARD if absf(d.z) < 0.9 else Vector3.RIGHT).normalized().rotated(d, yaw)
			var basis := Basis(side, d, side.cross(d)) * size
			var pos := d * (WorldGen.R + h - 0.015)
			clumps.append(PackedFloat32Array([
					basis.x.x, basis.y.x, basis.z.x, pos.x,
					basis.x.y, basis.y.y, basis.z.y, pos.y,
					basis.x.z, basis.y.z, basis.z.z, pos.z,
					tint.r, tint.g, tint.b, 1.0]))
	var buffer := PackedFloat32Array()
	while not clumps.is_empty():
		var pick := rng.randi() % clumps.size()
		buffer.append_array(clumps[pick])
		clumps[pick] = clumps[clumps.size() - 1]
		clumps.pop_back()
	return buffer


func _add(key: Vector3i, buffer: PackedFloat32Array) -> void:
	var patch := {"node": null, "centre": _centre(key), "count": buffer.size() / 16}
	if patch.count > 0:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = _meshes[0]
		mm.instance_count = patch.count
		mm.buffer = buffer
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		add_child(node)
		patch.node = node
	_patches[key] = patch
