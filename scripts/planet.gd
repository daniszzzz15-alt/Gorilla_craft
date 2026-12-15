class_name Planet
extends Node3D
## The visible and solid planet: a cube-sphere cut into chunks. Each chunk has three levels
## of detail, is hidden once it drops below the horizon, and is built on worker threads.
## Collision is answered from the same height data, so no physics engine is involved.

const R := WorldGen.R
const CHUNKS := 8                          # chunks along each cube face side
const QUADS: Array[int] = [32, 16, 8]      # grid resolution per level of detail
const LOD_DIST: Array[float] = [24.0, 66.0]
const DETAIL_DIST := 14.0                  # grass and flowers
const VIEW_DIST := 150.0
const CELLS := 12                          # tree / rock candidates per chunk side
const DETAIL_CELLS := 24                   # grass / flower candidates per chunk side
const CELL_SIZE := 4.0                     # collider hash
const MAX_JOBS := 3
## Per cube face: outward normal, u axis, v axis (u x v = normal).
const FACES := [
	[Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)],
	[Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)],
	[Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, -1)],
	[Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)],
	[Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)],
	[Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0)],
]
## Solid shapes of props in model space: ["cap", a, b, radius] or ["ell", centre, radius, half_height].
const COLLIDERS := {
	"tree_oak": [["cap", Vector3(0, -0.4, 0), Vector3(0, 4.4, 0), 0.34], ["ell", Vector3(0, 5.75, 0), 2.6, 1.75]],
	"tree_pine": [["cap", Vector3(0, -0.4, 0), Vector3(0, 2.4, 0), 0.28], ["ell", Vector3(0, 5.0, 0), 1.6, 3.5]],
	"tree_snow": [["cap", Vector3(0, -0.4, 0), Vector3(0, 2.4, 0), 0.28], ["ell", Vector3(0, 5.0, 0), 1.6, 3.5]],
	"tree_palm": [["cap", Vector3(0, -0.4, 0), Vector3(0.45, 3.0, 0), 0.2], ["cap", Vector3(0.45, 3.0, 0), Vector3(1.4, 5.85, 0), 0.16], ["ell", Vector3(1.42, 5.85, 0), 1.2, 0.45]],
	"tree_jungle": [["cap", Vector3(0, -0.5, 0), Vector3(0, 8.8, 0), 0.48], ["ell", Vector3(0, 10.45, 0), 3.6, 1.5]],
	"cactus": [["cap", Vector3(0, -0.3, 0), Vector3(0, 2.7, 0), 0.3]],
	"boulder": [["ell", Vector3(0, 0.85, 0), 1.45, 1.25]],
	"rock_a": [["ell", Vector3(0, 0.24, 0), 0.62, 0.46]],
	"rock_b": [["ell", Vector3(0, 0.13, 0), 0.76, 0.3]],
	"rock_snow": [["ell", Vector3(0, 0.3, 0), 0.78, 0.52]],
}
## Shadow shapes: [crown height, radius, half height, trunk radius, leafy, strength]
const CASTERS := {
	"tree_oak": [5.7, 3.1, 2.1, 0.36, true, 0.92],
	"tree_pine": [4.4, 2.0, 3.6, 0.3, true, 0.9],
	"tree_snow": [4.4, 2.0, 3.6, 0.3, true, 0.82],
	"tree_palm": [5.9, 2.6, 0.6, 0.2, true, 0.8],
	"tree_jungle": [10.4, 4.5, 1.8, 0.5, true, 0.94],
	"bush": [0.4, 0.8, 0.5, 0.0, true, 0.85],
	"cactus": [1.5, 0.36, 1.45, 0.0, false, 0.85],
	"boulder": [0.8, 1.45, 1.1, 0.0, false, 0.85],
	"rock_a": [0.24, 0.62, 0.42, 0.0, false, 0.75],
	"rock_b": [0.14, 0.78, 0.28, 0.0, false, 0.7],
	"rock_snow": [0.3, 0.78, 0.5, 0.0, false, 0.65],
}
## Model for each distance band (near, middle, far); "" = not drawn there. Types that are not
## listed are only drawn near.
const LODS := {
	"tree_oak": ["tree_oak", "tree_oak_mid", "tree_oak_far"],
	"tree_pine": ["tree_pine", "tree_pine_mid", "tree_pine_far"],
	"tree_snow": ["tree_snow", "tree_snow_mid", "tree_snow_far"],
	"tree_palm": ["tree_palm", "tree_palm_mid", "tree_palm_far"],
	"tree_jungle": ["tree_jungle", "tree_jungle_mid", "tree_jungle_far"],
	"boulder": ["boulder", "boulder", "boulder_far"],
	"cactus": ["cactus", "cactus_far", "cactus_far"],
	"bush": ["bush", "bush_far", ""],
	"rock_a": ["rock_a", "rock_a_far", ""],
	"rock_b": ["rock_b", "rock_b_far", ""],
	"rock_snow": ["rock_snow", "rock_snow_far", ""],
}
const NEAR_LOD := 24.0                     # distance bands of the prop quadrants
const MID_LOD := 58.0
var lod_scale := 1.0                       # the quality level shrinks the bands
## Low plants that do not cast shadows but stand in them.
const SHADED := ["fern", "flower_red", "flower_blue", "mushroom", "reeds", "dead_bush", "seaweed", "coral_pink", "coral_orange"]
const B := WorldGen.Biome
## Chance per candidate cell. (Grass is planted separately by grass.gd.)
const SCATTER := {
	B.OCEAN: [["seaweed", 0.1], ["rock_a", 0.03], ["boulder", 0.008]],
	B.REEF: [["coral_pink", 0.1], ["coral_orange", 0.1], ["seaweed", 0.16], ["rock_a", 0.05]],
	B.BEACH: [["tree_palm", 0.06], ["rock_b", 0.02]],
	B.MEADOW: [["tree_oak", 0.016], ["bush", 0.035], ["rock_b", 0.018], ["boulder", 0.004]],
	B.FOREST: [["tree_oak", 0.13], ["tree_pine", 0.06], ["bush", 0.075], ["rock_a", 0.018]],
	B.JUNGLE: [["tree_jungle", 0.1], ["tree_palm", 0.035], ["bush", 0.14]],
	B.DESERT: [["cactus", 0.03], ["dead_bush", 0.05], ["rock_b", 0.02], ["boulder", 0.006]],
	B.TAIGA: [["tree_pine", 0.15], ["tree_snow", 0.03], ["rock_a", 0.03]],
	B.SNOW: [["tree_snow", 0.045], ["rock_snow", 0.04]],
	B.MOUNTAIN: [["rock_a", 0.07], ["boulder", 0.03], ["tree_pine", 0.03]],
	B.PEAK: [["rock_snow", 0.07]],
}
const DETAIL := {
	B.REEF: [["seaweed", 0.04]],
	B.BEACH: [["reeds", 0.012]],
	B.MEADOW: [["flower_red", 0.03], ["flower_blue", 0.03], ["reeds", 0.004]],
	B.FOREST: [["fern", 0.085], ["mushroom", 0.014], ["flower_blue", 0.008]],
	B.JUNGLE: [["fern", 0.2], ["flower_red", 0.018]],
	B.TAIGA: [["fern", 0.03], ["mushroom", 0.01]],
}


class Chunk:
	var id := 0
	var face := 0
	var a0 := 0.0
	var b0 := 0.0
	var center := Vector3.UP
	var radius := 0.0          # angular radius seen from the planet centre
	var max_h := 10.0
	var meshes: Array = [null, null, null]
	var busy: Array[bool] = [false, false, false]
	var heights := PackedFloat32Array()
	var root: Node3D
	var terrain: MeshInstance3D
	var quads: Array = []
	var detail: Node3D
	var shown := -1
	var want_water := true
	var want_props := true
	var want_detail := true
	var casters: Array = []    # [position, type, scale] of props that throw shadows


var gen: WorldGen
var chunks: Array[Chunk] = []
var hit := false                    # result of the last push_out()
var hit_normal := Vector3.UP
var caster_version := 0             # grows whenever new shadow casters appear

var _cells := {}                    # Vector3i -> colliders touching that cell
var _jobs: Array = []
var _queue: Array = []
var _meshes := {}
var _veg_mat: ShaderMaterial        # trees, bushes, cactus
var _small_mat: ShaderMaterial      # low plants: the same shader, reading the shadow map
var _rock_mat: ShaderMaterial
var _terrain_mat: ShaderMaterial
var _water_mat: ShaderMaterial


func setup(world_seed: int) -> void:
	gen = WorldGen.new(world_seed)
	_terrain_mat = _material("terrain")
	_veg_mat = _material("veg")
	_small_mat = _material("veg")
	_small_mat.set_shader_parameter("receives", 1.0)
	_rock_mat = _material("rock")
	for mat: ShaderMaterial in [_veg_mat, _small_mat]:
		mat.set_shader_parameter("atlas", load("res://textures/foliage.png"))
		mat.set_shader_parameter("bark", load("res://textures/bark.png"))
	_rock_mat.set_shader_parameter("stone", load("res://textures/rock.png"))
	_rock_mat.set_shader_parameter("detail", load("res://textures/ground_detail.png"))
	_water_mat = _material("water")
	for pair in [["detail", "ground_detail"], ["litter", "litter"], ["caustics", "caustics"]]:
		_terrain_mat.set_shader_parameter(pair[0], load("res://textures/%s.png" % pair[1]))
	_water_mat.set_shader_parameter("normals", load("res://textures/water_normal.png"))
	for biome_table in [SCATTER, DETAIL]:
		for list in biome_table.values():
			for e in list:
				_load(e[0])
	for bands: Array in LODS.values():
		for n: String in bands:
			if n != "":
				_load(n)
	var span := 2.0 / CHUNKS
	for face in 6:
		for j in CHUNKS:
			for i in CHUNKS:
				var c := Chunk.new()
				c.id = chunks.size()
				c.face = face
				c.a0 = -1.0 + span * i
				c.b0 = -1.0 + span * j
				c.center = face_dir(face, c.a0 + span * 0.5, c.b0 + span * 0.5)
				c.radius = c.center.angle_to(face_dir(face, c.a0, c.b0))
				c.radius = maxf(c.radius, c.center.angle_to(face_dir(face, c.a0 + span, c.b0 + span)))
				c.root = Node3D.new()
				c.terrain = MeshInstance3D.new()
				c.terrain.material_override = _terrain_mat
				c.root.add_child(c.terrain)
				c.root.visible = false
				add_child(c.root)
				chunks.append(c)
	# the whole globe at the coarsest level, spread over all cores
	var all: Array = []
	for c in chunks:
		all.append(_job(c, 2))
	_build_now(all)


func set_shadow_map(map: Texture2D) -> void:
	_terrain_mat.set_shader_parameter("shadow_map", map)
	_small_mat.set_shader_parameter("shadow_map", map)


func casters_near(point: Vector3, radius: float) -> Array:
	var out: Array = []
	var dir := point.normalized()
	for c in chunks:
		if c.casters.is_empty() or maxf(dir.angle_to(c.center) - c.radius, 0.0) * R > radius:
			continue
		for e: Array in c.casters:
			if (e[0] as Vector3).distance_squared_to(point) < radius * radius:
				out.append(e)
	return out


func _exit_tree() -> void:
	for job in _jobs:
		WorkerThreadPool.wait_for_task_completion(job.task)
	_jobs.clear()


static func _material(shader_name: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/%s.gdshader" % shader_name)
	return m


static func load_model(model_name: String) -> Mesh:
	var inst: Node = (load("res://models/%s.glb" % model_name) as PackedScene).instantiate()
	var mesh: Mesh = (inst.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
	inst.free()
	return mesh


func _load(model_name: String) -> void:
	if not _meshes.has(model_name):
		var mesh := load_model(model_name)
		var material := _veg_mat
		if model_name.begins_with("rock") or model_name.begins_with("boulder"):
			material = _rock_mat
		elif SHADED.has(model_name):
			material = _small_mat
		mesh.surface_set_material(0, material)
		_meshes[model_name] = mesh


# ---------------------------------------------------------------- cube-sphere addressing

static func face_dir(face: int, a: float, b: float) -> Vector3:
	var f: Array = FACES[face]
	# the tan() spreads vertices evenly over the sphere instead of bunching them at cube corners
	return ((f[0] as Vector3) + (f[1] as Vector3) * tan(a * PI * 0.25) + (f[2] as Vector3) * tan(b * PI * 0.25)).normalized()


func _face_of(d: Vector3) -> int:
	var a := d.abs()
	if a.x >= a.y and a.x >= a.z:
		return 0 if d.x > 0.0 else 1
	if a.y >= a.z:
		return 2 if d.y > 0.0 else 3
	return 4 if d.z > 0.0 else 5


## Height of the ground under direction d, matching the visible triangles when they are near.
func ground_height(d: Vector3) -> float:
	var face := _face_of(d)
	var f: Array = FACES[face]
	var k := d.dot(f[0])
	var a := atan(d.dot(f[1]) / k) * 4.0 / PI
	var b := atan(d.dot(f[2]) / k) * 4.0 / PI
	var ci := clampi(int((a + 1.0) * 0.5 * CHUNKS), 0, CHUNKS - 1)
	var cj := clampi(int((b + 1.0) * 0.5 * CHUNKS), 0, CHUNKS - 1)
	var c := chunks[(face * CHUNKS + cj) * CHUNKS + ci]
	if c.heights.is_empty():
		return gen.height(d)
	var n: int = QUADS[0]
	var step := 2.0 / CHUNKS / n
	var fx := clampf((a - c.a0) / step, 0.0, n - 0.0001)
	var fy := clampf((b - c.b0) / step, 0.0, n - 0.0001)
	var x := int(fx)
	var y := int(fy)
	var u := fx - x
	var v := fy - y
	var i := y * (n + 1) + x
	var h00 := c.heights[i]
	var h11 := c.heights[i + n + 2]
	if v >= u:
		var h01 := c.heights[i + n + 1]
		return h00 + (h11 - h01) * u + (h01 - h00) * v
	var h10 := c.heights[i + 1]
	return h00 + (h10 - h00) * u + (h11 - h10) * v


func ground_normal(d: Vector3) -> Vector3:
	var t1 := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized()
	var t2 := d.cross(t1)
	var e := 0.35 / R
	var a := (d - t1 * e).normalized()
	var b := (d + t1 * e).normalized()
	var c := (d - t2 * e).normalized()
	var g := (d + t2 * e).normalized()
	var n := (b * (R + ground_height(b)) - a * (R + ground_height(a))).cross(
			g * (R + ground_height(g)) - c * (R + ground_height(c))).normalized()
	return n if n.dot(d) > 0.0 else -n


## Moves a sphere out of the ground and props. Sets `hit` and `hit_normal`.
func push_out(p: Vector3, r: float) -> Vector3:
	hit = false
	var d := p.normalized()
	var surface := R + ground_height(d)
	var above := p.length() - surface
	if above < r * 3.0:
		var n := ground_normal(d)
		var gap := above * maxf(n.dot(d), 0.35)
		if gap < r:
			hit = true
			hit_normal = n
			if above < -0.5:
				p = d * (surface + r)          # deep inside: lift straight out
			else:
				p += n * (r - gap)
	var list: Variant = _cells.get(Vector3i((p / CELL_SIZE).floor()))
	if list == null:
		return p
	for col: Array in list:
		if col[0] == 0:       # capsule: [0, a, b, radius]
			var a: Vector3 = col[1]
			var ab: Vector3 = col[2] - a
			var q := a + ab * clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
			var off := p - q
			var reach: float = col[3] + r
			var len2 := off.length_squared()
			if len2 < reach * reach and len2 > 0.000001:
				var n := off / sqrt(len2)
				p = q + n * reach
				hit = true
				hit_normal = n
		else:                 # ellipsoid: [1, centre, up, radius, half_height]
			var v: Vector3 = p - col[1]
			var up: Vector3 = col[2]
			var y := v.dot(up)
			var side := v - up * y
			var rx: float = col[3] + r
			var ry: float = col[4] + r
			var k := sqrt(side.length_squared() / (rx * rx) + y * y / (ry * ry))
			if k < 1.0 and k > 0.0001:
				hit = true
				hit_normal = (side / (rx * rx) + up * y / (ry * ry)).normalized()
				p = col[1] + v / k
	return p


func is_underwater(p: Vector3) -> bool:
	return p.length() < R


# ---------------------------------------------------------------- streaming

func _job(c: Chunk, lod: int) -> Dictionary:
	var job := {"c": c, "lod": lod, "water": c.want_water, "props": c.want_props,
			"detail": lod == 0 and c.want_detail}
	c.busy[lod] = true
	c.want_water = false
	c.want_props = false
	if lod == 0:
		c.want_detail = false
	return job


func _build_now(jobs: Array) -> void:
	if jobs.is_empty():
		return
	var group := WorkerThreadPool.add_group_task(func(i: int) -> void: _work(jobs[i]), jobs.size())
	WorkerThreadPool.wait_for_group_task_completion(group)
	for job in jobs:
		_apply(job)


## Builds everything around a point before showing it (start and teleport).
func prime(eye: Vector3) -> void:
	var dir := eye.normalized()
	var jobs: Array = []
	for c in chunks:
		var dist := maxf(dir.angle_to(c.center) - c.radius, 0.0) * R
		var lod := 0 if dist < LOD_DIST[0] else (1 if dist < LOD_DIST[1] else 2)
		if c.meshes[lod] == null and not c.busy[lod]:
			jobs.append(_job(c, lod))
	_build_now(jobs)
	update_view(eye)


func update_view(eye: Vector3) -> void:
	var dir := eye.normalized()
	var horizon := acos(R / (R + maxf(eye.length() - R, 1.0)))
	_queue.clear()
	for c in chunks:
		var angle := dir.angle_to(c.center)
		var dist := maxf(angle - c.radius, 0.0) * R
		var seen := dist < VIEW_DIST and angle - c.radius < horizon + acos(R / (R + maxf(c.max_h, 0.0) + 13.0))
		c.root.visible = seen
		if not seen:
			continue
		var lod := 0 if dist < LOD_DIST[0] else (1 if dist < LOD_DIST[1] else 2)
		if c.meshes[lod] == null and not c.busy[lod]:
			_queue.append([dist, c, lod])
		var show := lod
		if c.meshes[show] == null:
			for other in [1, 0, 2]:
				if c.meshes[other] != null:
					show = other
					break
		if show != c.shown and c.meshes[show] != null:
			c.terrain.mesh = c.meshes[show]
			c.shown = show
		if c.detail != null:
			c.detail.visible = dist < DETAIL_DIST
		for q: Dictionary in c.quads:
			var away: float = dir.angle_to(q.dir) * R
			_show_band(q, 0 if away < NEAR_LOD * lod_scale else (1 if away < MID_LOD * lod_scale else 2))
	_queue.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])


## Every chunk at its coarsest level, for looking at the planet from space.
func show_globe() -> void:
	_queue.clear()
	for c in chunks:
		c.root.visible = true
		if c.shown != 2:
			c.terrain.mesh = c.meshes[2]
			c.shown = 2
		if c.detail != null:
			c.detail.visible = false
		for q: Dictionary in c.quads:
			_show_band(q, 2)


static func _show_band(quad: Dictionary, band: int) -> void:
	for i in 3:
		(quad.bands[i] as Node3D).visible = i == band


func _process(_delta: float) -> void:
	var applied := 0
	for i in range(_jobs.size() - 1, -1, -1):
		var job: Dictionary = _jobs[i]
		if applied < 1 and WorkerThreadPool.is_task_completed(job.task):
			WorkerThreadPool.wait_for_task_completion(job.task)
			_jobs.remove_at(i)
			_apply(job)
			applied += 1
	while _jobs.size() < MAX_JOBS and not _queue.is_empty():
		var next: Array = _queue.pop_front()
		if not (next[1] as Chunk).busy[next[2]]:
			var job := _job(next[1], next[2])
			job["task"] = WorkerThreadPool.add_task(_work.bind(job))
			_jobs.append(job)


# ---------------------------------------------------------------- building (worker threads)

func _work(job: Dictionary) -> void:
	var c: Chunk = job.c
	_build_terrain(c, job.lod, job)
	if job.water:
		_build_water(c, job)
	if job.props:
		job["prop_data"] = _scatter(c, CELLS, SCATTER, 1, false)
	if job.detail:
		job["detail_data"] = _scatter(c, DETAIL_CELLS, DETAIL, 2, true)


func _build_terrain(c: Chunk, lod: int, job: Dictionary) -> void:
	var n: int = QUADS[lod]
	var step := 2.0 / CHUNKS / n
	var w := n + 3                              # one extra ring so normals match across chunks
	var pts := PackedVector3Array()
	var hs := PackedFloat32Array()
	pts.resize(w * w)
	hs.resize(w * w)
	for y in w:
		for x in w:
			var d := face_dir(c.face, c.a0 + (x - 1) * step, c.b0 + (y - 1) * step)
			var h := gen.height(d)
			hs[y * w + x] = h
			pts[y * w + x] = d * (R + h)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var index := PackedInt32Array()
	var grid := PackedFloat32Array()
	var top := -100.0
	for y in n + 1:
		for x in n + 1:
			var k := (y + 1) * w + x + 1
			var p := pts[k]
			var d := p.normalized()
			var h := hs[k]
			var normal := (pts[k + 1] - pts[k - 1]).cross(pts[k + w] - pts[k - w]).normalized()
			verts.append(p)
			normals.append(normal)
			var paint := gen.ground_paint(d, h, gen.climate(d, h), normal.dot(d))
			colors.append(paint[0])
			uvs.append(paint[1])
			uv2s.append(paint[2])
			grid.append(h)
			top = maxf(top, h)
	for y in n:
		for x in n:
			var a := y * (n + 1) + x
			index.append_array([a, a + n + 1, a + n + 2, a, a + n + 2, a + 1])
	# a skirt hanging from the border hides hairline gaps between levels of detail
	var border: Array[int] = []
	for x in n:
		border.append(x)
	for y in n:
		border.append(y * (n + 1) + n)
	for x in range(n, 0, -1):
		border.append(n * (n + 1) + x)
	for y in range(n, 0, -1):
		border.append(y * (n + 1))
	var drop := 0.8 + lod * 1.3
	var first := verts.size()
	for i in border:
		verts.append(verts[i] - verts[i].normalized() * drop)
		normals.append(normals[i])
		colors.append(colors[i])
		uvs.append(uvs[i])
		uv2s.append(uv2s[i])
	for s in border.size():
		var t := (s + 1) % border.size()
		index.append_array([border[s], border[t], first + t, border[s], first + t, first + s])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = index
	job["arrays"] = arrays
	job["top"] = top
	if lod == 0:
		job["grid"] = grid


func _build_water(c: Chunk, job: Dictionary) -> void:
	const M := 14
	var step := 2.0 / CHUNKS / M
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var hs := PackedFloat32Array()
	for y in M + 1:
		for x in M + 1:
			var d := face_dir(c.face, c.a0 + x * step, c.b0 + y * step)
			var h := gen.height(d)
			hs.append(h)
			verts.append(d * R)
			colors.append(Color(clampf(-h / 7.0, 0.0, 1.0), 0.0, 0.0))
	var index := PackedInt32Array()
	for y in M:
		for x in M:
			var a := y * (M + 1) + x
			if minf(minf(hs[a], hs[a + 1]), minf(hs[a + M + 1], hs[a + M + 2])) < 0.35:
				index.append_array([a, a + M + 1, a + M + 2, a, a + M + 2, a + 1])
	if index.is_empty():
		return
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = index
	job["water_arrays"] = arrays


## Places props deterministically. Returns per-quadrant transform buffers and colliders.
func _scatter(c: Chunk, cells: int, table: Dictionary, salt: int, is_detail: bool) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([gen.seed_value, c.id, salt])
	var size := 2.0 / CHUNKS / cells
	var quads: Array = [{}, {}, {}, {}]
	var colliders: Array = []
	var casters: Array = []
	for cy in cells:
		for cx in cells:
			var a := c.a0 + (cx + rng.randf_range(0.08, 0.92)) * size
			var b := c.b0 + (cy + rng.randf_range(0.08, 0.92)) * size
			var roll := rng.randf()
			var yaw := rng.randf() * TAU
			var s := rng.randf_range(0.75, 1.22)
			var d := face_dir(c.face, a, b)
			var h := gen.height(d)
			var cl := gen.climate(d, h)
			var type := ""
			for e in table.get(gen.biome(h, cl), []):
				roll -= e[1]
				if roll < 0.0:
					type = e[0]
					break
			if type == "" or (type == "tree_palm" and cl.x < 0.42) or (type == "seaweed" and h > -1.7):
				continue
			if type.begins_with("tree") or type == "cactus":
				var t1 := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized()
				var e1 := (d + t1 * (1.0 / R)).normalized()
				var e2 := (d + d.cross(t1) * (1.0 / R)).normalized()
				if absf(gen.height(e1) - h) > 0.75 or absf(gen.height(e2) - h) > 0.75:
					continue                     # too steep for a tree
			var side := d.cross(Vector3.FORWARD if absf(d.z) < 0.9 else Vector3.RIGHT).normalized().rotated(d, yaw)
			var basis := Basis(side, d, side.cross(d)).scaled(Vector3(s, s, s))
			var pos := d * (R + h - (0.03 if is_detail else 0.08 * s))
			var q := (1 if cx * 2 >= cells else 0) + (2 if cy * 2 >= cells else 0)
			# packed arrays are values: take it out, grow it, put it back
			var buf: PackedFloat32Array = quads[q].get(type, PackedFloat32Array())
			buf.append_array(PackedFloat32Array([
					basis.x.x, basis.y.x, basis.z.x, pos.x,
					basis.x.y, basis.y.y, basis.z.y, pos.y,
					basis.x.z, basis.y.z, basis.z.z, pos.z]))
			quads[q][type] = buf
			if CASTERS.has(type):
				casters.append([pos, type, s])
			for shape in COLLIDERS.get(type, []):
				if shape[0] == "cap":
					colliders.append([0, pos + basis * (shape[1] as Vector3), pos + basis * (shape[2] as Vector3), shape[3] * s])
				else:
					colliders.append([1, pos + basis * (shape[1] as Vector3), d, shape[2] * s, shape[3] * s])
	return {"quads": quads, "colliders": colliders, "casters": casters}


# ---------------------------------------------------------------- applying (main thread)

func _multimesh(mesh: Mesh, buffer: PackedFloat32Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = buffer.size() / 12
	mm.buffer = buffer
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	return node


func _apply(job: Dictionary) -> void:
	var c: Chunk = job.c
	var lod: int = job.lod
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, job.arrays)
	c.meshes[lod] = mesh
	c.busy[lod] = false
	c.max_h = job.top
	if job.has("grid"):
		c.heights = job.grid
	if job.has("water_arrays"):
		var wm := ArrayMesh.new()
		wm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, job.water_arrays)
		var water := MeshInstance3D.new()
		water.mesh = wm
		water.material_override = _water_mat
		c.root.add_child(water)
	if job.has("prop_data"):
		_apply_props(c, job.prop_data)
	if job.has("detail_data"):
		c.detail = Node3D.new()
		c.detail.visible = false
		c.root.add_child(c.detail)
		var merged := {}
		for quad: Dictionary in job.detail_data.quads:
			for type: String in quad:
				var buf: PackedFloat32Array = merged.get(type, PackedFloat32Array())
				buf.append_array(quad[type])
				merged[type] = buf
		for type: String in merged:
			c.detail.add_child(_multimesh(_meshes[type], merged[type]))


func _apply_props(c: Chunk, data: Dictionary) -> void:
	var span := 2.0 / CHUNKS
	for q in 4:
		var quad: Dictionary = data.quads[q]
		if quad.is_empty():
			continue
		var bands: Array = []
		for i in 3:
			var group := Node3D.new()
			group.visible = false
			c.root.add_child(group)
			bands.append(group)
		for type: String in quad:
			var models: Array = LODS.get(type, [type, "", ""])
			for i in 3:
				if models[i] != "":
					bands[i].add_child(_multimesh(_meshes[models[i]], quad[type]))
		var dir := face_dir(c.face, c.a0 + span * (0.25 + 0.5 * (q % 2)), c.b0 + span * (0.25 + 0.5 * (q / 2)))
		c.quads.append({"dir": dir, "bands": bands})
	if not data.casters.is_empty():
		c.casters = data.casters
		caster_version += 1
	for col: Array in data.colliders:
		var centre: Vector3
		var reach: float
		if col[0] == 0:
			centre = (col[1] + col[2]) * 0.5
			reach = (col[2] - col[1]).length() * 0.5 + col[3]
		else:
			centre = col[1]
			reach = maxf(col[3], col[4])
		reach += 0.4
		var lo := Vector3i(((centre - Vector3.ONE * reach) / CELL_SIZE).floor())
		var hi := Vector3i(((centre + Vector3.ONE * reach) / CELL_SIZE).floor())
		for x in range(lo.x, hi.x + 1):
			for y in range(lo.y, hi.y + 1):
				for z in range(lo.z, hi.z + 1):
					var key := Vector3i(x, y, z)
					if not _cells.has(key):
						_cells[key] = []
					_cells[key].append(col)


## Totals for the on-screen / log statistics.
func stats() -> String:
	var seen := 0
	for c in chunks:
		if c.root.visible:
			seen += 1
	return "chunks %d/%d, jobs %d" % [seen, chunks.size(), _jobs.size()]
