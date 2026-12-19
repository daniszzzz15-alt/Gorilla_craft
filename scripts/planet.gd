class_name Planet
extends Node3D
## The visible and solid planet: a cube-sphere cut into chunks. Each chunk has three levels
## of detail, is hidden once it drops below the horizon, and is built on worker threads.
## Collision is answered from the same height data, so no physics engine is involved.

const R := WorldGen.R
const CHUNKS := 128                        # chunks along each cube face side (about 39 m each)
const QUADS: Array[int] = [32, 16, 8]      # grid resolution per level of detail
const DUG_QUADS := 96                      # finer grid of the nearest level where the ground was dug
const LOD_DIST: Array[float] = [24.0, 66.0]
const DETAIL_DIST := 14.0                  # grass and flowers
const VIEW_DIST := 150.0
const KEEP_DIST := 215.0                   # chunks farther than this are freed again
const CELLS := 12                          # tree / rock candidates per chunk side
const DETAIL_CELLS := 24                   # grass / flower candidates per chunk side
const CELL_SIZE := 4.0                     # collider hash
const MAX_JOBS := 3
const DIG_NODES := 160                     # nodes of the dig grid per chunk side (about 0.25 m)
const DIG_LIMIT := 7.0                     # how deep one can dig
const DSTEP := 2.0 / (CHUNKS * DIG_NODES)
const DN := CHUNKS * DIG_NODES + 1         # dig nodes per face side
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
	"bush": [["soft", Vector3(0, 0.28, 0), 0.62, 0.34]],       # hands and thrown stones hit it, the body walks through
	"dead_bush": [["soft", Vector3(0, 0.2, 0), 0.4, 0.22]],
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
## Small stones lying around: three shapes, picked up by hand (see Debris).
const PEBBLES := ["pebble_a", "pebble_b", "pebble_c"]
const PEBBLE_CHANCE := {
	B.BEACH: 0.2, B.MEADOW: 0.11, B.FOREST: 0.12, B.JUNGLE: 0.07, B.DESERT: 0.2,
	B.TAIGA: 0.12, B.SNOW: 0.06, B.MOUNTAIN: 0.25, B.PEAK: 0.12,
}
## Hit points and material of everything that can be broken. Materials: wood, stone, plant, coral.
const PROP_INFO := {
	"tree_oak": [110.0, "wood"], "tree_pine": [90.0, "wood"], "tree_snow": [90.0, "wood"],
	"tree_palm": [60.0, "wood"], "tree_jungle": [170.0, "wood"], "cactus": [35.0, "plant"],
	"bush": [14.0, "plant"], "dead_bush": [8.0, "plant"], "boulder": [260.0, "stone"],
	"rock_a": [70.0, "stone"], "rock_b": [55.0, "stone"], "rock_snow": [80.0, "stone"],
}
const SOIL := Color8(98, 72, 50)
const SOIL_DARK := Color8(62, 45, 33)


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
	var n := 32                # grid size of `heights`
	var dug := false           # the ground here was dug: the nearest level gets a finer grid
	var dead := false          # unloaded while a job was still running
	var cache := {}            # untouched heights and paint of a dug chunk, so that digging stays cheap
	var root: Node3D
	var terrain: MeshInstance3D
	var quads: Array = []
	var detail: Node3D
	var detail_mm := {}        # type -> MultiMesh of the low plants / pebbles
	var shown := -1
	var want_water := true
	var want_props := true
	var want_detail := true
	var casters: Array = []    # [position, type, scale, key] of props that throw shadows
	var props := {}            # key -> {type, q, i, pos, basis, s} of props that can be broken
	var pick := {}             # key -> [type, index, position, scale] of pebbles lying around
	var cols_by_key := {}      # key -> colliders of that prop
	var cell_keys: Array = []  # collider hash cells this chunk put colliders into


var gen: WorldGen
var chunks := {}                    # chunk id -> Chunk; only the ones near the player exist
var hit := false                    # result of the last push_out()
var hit_normal := Vector3.UP
var hit_col: Variant = null         # the prop collider that was hit, null for the ground
var caster_version := 0             # grows whenever new shadow casters appear
var removed_by_chunk := {}          # chunk id -> keys of props that were broken or picked up
var damage := {}                    # prop key -> damage taken so far

var _cells := {}                    # Vector3i -> colliders touching that cell
var _jobs: Array = []
var _queue: Array = []
var _meshes := {}
var _veg_mat: ShaderMaterial        # trees, bushes, cactus
var _small_mat: ShaderMaterial      # low plants: the same shader, reading the shadow map
var _rock_mat: ShaderMaterial
var _terrain_mat: ShaderMaterial
var _water_mat: ShaderMaterial
var _scan_eye := Vector3.ZERO
var _scanned := false
var _dug := {}                      # dig grid node -> metres the ground was lowered (negative) or raised
var _dug_lock := Mutex.new()
var _dug_chunks := {}               # ids of chunks that have been dug
var _dirty := {}                    # ids of chunks whose mesh must be rebuilt after digging
var _globe: Node3D


func setup(world_seed: int, land := 1) -> void:
	gen = WorldGen.new(world_seed, land)
	_terrain_mat = _material("terrain")
	_terrain_mat.set_shader_parameter("sea", R)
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
	for pebble in PEBBLES:
		_load(pebble)
	for bands: Array in LODS.values():
		for n: String in bands:
			if n != "":
				_load(n)


func set_shadow_map(map: Texture2D) -> void:
	_terrain_mat.set_shader_parameter("shadow_map", map)
	_small_mat.set_shader_parameter("shadow_map", map)


func casters_near(point: Vector3, radius: float) -> Array:
	var out: Array = []
	var dir := point.normalized()
	for c: Chunk in chunks.values():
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
		if model_name.begins_with("rock") or model_name.begins_with("boulder") or model_name.begins_with("pebble") \
				or model_name.begins_with("shard"):
			material = _rock_mat
		elif SHADED.has(model_name):
			material = _small_mat
		mesh.surface_set_material(0, material)
		_meshes[model_name] = mesh


## A prop model with the right material (for pieces that fly around as Debris).
func prop_mesh(model_name: String) -> Mesh:
	_load(model_name)
	return _meshes[model_name]


# ---------------------------------------------------------------- cube-sphere addressing

static func face_dir(face: int, a: float, b: float) -> Vector3:
	var f: Array = FACES[face]
	# the tan() spreads vertices evenly over the sphere instead of bunching them at cube corners
	return ((f[0] as Vector3) + (f[1] as Vector3) * tan(a * PI * 0.25) + (f[2] as Vector3) * tan(b * PI * 0.25)).normalized()


static func _face_of(d: Vector3) -> int:
	var a := d.abs()
	if a.x >= a.y and a.x >= a.z:
		return 0 if d.x > 0.0 else 1
	if a.y >= a.z:
		return 2 if d.y > 0.0 else 3
	return 4 if d.z > 0.0 else 5


## Face and face coordinates (a, b in -1..1) of a direction.
static func face_coords(d: Vector3) -> Array:
	var face := _face_of(d)
	var f: Array = FACES[face]
	var k := d.dot(f[0])
	return [face, atan(d.dot(f[1]) / k) * 4.0 / PI, atan(d.dot(f[2]) / k) * 4.0 / PI]


static func chunk_id(face: int, a: float, b: float) -> int:
	var ci := clampi(int((a + 1.0) * 0.5 * CHUNKS), 0, CHUNKS - 1)
	var cj := clampi(int((b + 1.0) * 0.5 * CHUNKS), 0, CHUNKS - 1)
	return (face * CHUNKS + cj) * CHUNKS + ci


func chunk_at(d: Vector3) -> Chunk:
	var fc := face_coords(d)
	return chunks.get(chunk_id(fc[0], fc[1], fc[2]))


## Height of the ground under direction d, matching the visible triangles when they are near.
func ground_height(d: Vector3) -> float:
	var face := _face_of(d)
	var f: Array = FACES[face]
	var k := d.dot(f[0])
	var a := atan(d.dot(f[1]) / k) * 4.0 / PI
	var b := atan(d.dot(f[2]) / k) * 4.0 / PI
	var c: Chunk = chunks.get(chunk_id(face, a, b))
	if c == null or c.heights.is_empty():
		return gen.height(d) + _dig_at(face, a, b)
	var n := c.n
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


## Moves a sphere out of the ground and props. Sets `hit`, `hit_normal` and `hit_col`.
func push_out(p: Vector3, r: float, body := false) -> Vector3:
	hit = false
	hit_col = null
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
		if col[0] == 0:       # capsule: [0, a, b, radius, 0, key, chunk]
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
				hit_col = col
		elif col[0] == 1:     # ellipsoid: [1, centre, up, radius, half_height, key, chunk, soft?]
			if body and col.size() > 7:
				continue          # soft things (bushes) let the head and chest through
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
				hit_col = col
				p = col[1] + v / k
	return p


## Colliders (props) touched by a sphere, without moving anything.
func overlap(p: Vector3, r: float) -> Array:
	var out: Array = []
	var list: Variant = _cells.get(Vector3i((p / CELL_SIZE).floor()))
	if list == null:
		return out
	for col: Array in list:
		if col[0] == 0:
			var a: Vector3 = col[1]
			var ab: Vector3 = col[2] - a
			var q := a + ab * clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
			var reach: float = col[3] + r
			if p.distance_squared_to(q) < reach * reach:
				out.append(col)
		elif col[0] == 1:
			var v: Vector3 = p - col[1]
			var up: Vector3 = col[2]
			var y := v.dot(up)
			var side := v - up * y
			var rx: float = col[3] + r
			var ry: float = col[4] + r
			if side.length_squared() / (rx * rx) + y * y / (ry * ry) < 1.0:
				out.append(col)
	return out


func is_underwater(p: Vector3) -> bool:
	return p.length() < R


# ---------------------------------------------------------------- digging

## Offset of the ground from its natural height, from the dig grid (thread safe).
func _dig_at(face: int, a: float, b: float) -> float:
	_dug_lock.lock()
	if _dug.is_empty():
		_dug_lock.unlock()
		return 0.0
	var fx := clampf((a + 1.0) / DSTEP, 0.0, DN - 1.001)
	var fy := clampf((b + 1.0) / DSTEP, 0.0, DN - 1.001)
	var x := int(fx)
	var y := int(fy)
	var u := fx - x
	var v := fy - y
	var base := (face * DN + y) * DN + x
	var h00: float = _dug.get(base, 0.0)
	var h10: float = _dug.get(base + 1, 0.0)
	var h01: float = _dug.get(base + DN, 0.0)
	var h11: float = _dug.get(base + DN + 1, 0.0)
	_dug_lock.unlock()
	return lerpf(lerpf(h00, h10, u), lerpf(h01, h11, u), v)


func dig_at(face: int, a: float, b: float) -> float:
	return _dig_at(face, a, b)


func dig_offset(d: Vector3) -> float:
	var fc := face_coords(d)
	return _dig_at(fc[0], fc[1], fc[2])


## Digs a bell-shaped hollow around `point` (and piles a little soil around it). `depth` is how much the
## ground sinks in the middle, in metres. Returns the dug depth at the centre afterwards, -1 if impossible.
func dig(point: Vector3, radius: float, depth: float) -> float:
	var d := point.normalized()
	var fc := face_coords(d)
	var face: int = fc[0]
	var a: float = fc[1]
	var b: float = fc[2]
	if absf(a) > 0.9995 or absf(b) > 0.9995:
		return -1.0                              # not across the seam between two cube faces
	var e := 0.002
	var ma := (face_dir(face, a + e, b) - face_dir(face, a - e, b)).length() * R / (2.0 * e)
	var mb := (face_dir(face, a, b + e) - face_dir(face, a, b - e)).length() * R / (2.0 * e)
	var reach := radius * 1.75
	var lo_a := a - reach / ma
	var hi_a := a + reach / ma
	var lo_b := b - reach / mb
	var hi_b := b + reach / mb
	# 1. remember what the height grids of the loaded chunks say now
	var touched: Array = []
	var ci0 := clampi(int(floor((lo_a + 1.0) * 0.5 * CHUNKS)), 0, CHUNKS - 1)
	var ci1 := clampi(int(floor((hi_a + 1.0) * 0.5 * CHUNKS)), 0, CHUNKS - 1)
	var cj0 := clampi(int(floor((lo_b + 1.0) * 0.5 * CHUNKS)), 0, CHUNKS - 1)
	var cj1 := clampi(int(floor((hi_b + 1.0) * 0.5 * CHUNKS)), 0, CHUNKS - 1)
	for cj in range(cj0, cj1 + 1):
		for ci in range(ci0, ci1 + 1):
			var id := (face * CHUNKS + cj) * CHUNKS + ci
			_dug_chunks[id] = true
			_dirty[id] = true
			var c: Chunk = chunks.get(id)
			if c == null:
				continue
			c.dug = true
			if c.heights.is_empty():
				continue
			var step := 2.0 / CHUNKS / c.n
			var x0 := maxi(int(floor((lo_a - c.a0) / step)), 0)
			var x1 := mini(int(ceil((hi_a - c.a0) / step)), c.n)
			var y0 := maxi(int(floor((lo_b - c.b0) / step)), 0)
			var y1 := mini(int(ceil((hi_b - c.b0) / step)), c.n)
			var list: Array = []
			for y in range(y0, y1 + 1):
				for x in range(x0, x1 + 1):
					var va := c.a0 + x * step
					var vb := c.b0 + y * step
					list.append([y * (c.n + 1) + x, va, vb, _dig_at(face, va, vb)])
			touched.append([c, list])
	# 2. move the nodes of the dig grid
	var ia0 := maxi(int(floor((lo_a + 1.0) / DSTEP)), 0)
	var ia1 := mini(int(ceil((hi_a + 1.0) / DSTEP)), DN - 1)
	var ib0 := maxi(int(floor((lo_b + 1.0) / DSTEP)), 0)
	var ib1 := mini(int(ceil((hi_b + 1.0) / DSTEP)), DN - 1)
	_dug_lock.lock()
	for ib in range(ib0, ib1 + 1):
		for ia in range(ia0, ia1 + 1):
			var da := (ia * DSTEP - 1.0 - a) * ma
			var db := (ib * DSTEP - 1.0 - b) * mb
			var dist := sqrt(da * da + db * db)
			var change := 0.0
			if dist < radius:
				var t := 1.0 - dist * dist / (radius * radius)
				change = -depth * t * t
			elif dist < reach:
				change = depth * 0.1 * sin(PI * (dist - radius) / (reach - radius))
			if change != 0.0:
				var key := (face * DN + ib) * DN + ia
				_dug[key] = clampf(float(_dug.get(key, 0.0)) + change, -DIG_LIMIT, 2.5)
	_dug_lock.unlock()
	# 3. the collision grids follow at once; the meshes are rebuilt a moment later
	for entry: Array in touched:
		var c: Chunk = entry[0]
		for v: Array in entry[1]:
			c.heights[v[0]] += _dig_at(face, v[1], v[2]) - float(v[3])
	return -_dig_at(face, a, b)


# ---------------------------------------------------------------- breaking and picking up

func prop_at(col: Array) -> Dictionary:
	var c: Chunk = chunks.get(col[6])
	if c == null:
		return {}
	return c.props.get(col[5], {})


## Hurts a prop. Returns what it was ({type, pos, basis, s, destroyed, fraction}) or {} if it is gone.
func hit_prop(col: Array, amount: float) -> Dictionary:
	var c: Chunk = chunks.get(col[6])
	if c == null:
		return {}
	var key: int = col[5]
	var p: Dictionary = c.props.get(key, {})
	if p.is_empty():
		return {}
	var hp: float = (PROP_INFO.get(p.type, [60.0, "stone"]) as Array)[0]
	var total: float = damage.get(key, 0.0) + amount
	damage[key] = total
	var out := p.duplicate()
	out["destroyed"] = total >= hp
	out["fraction"] = total / hp
	if total >= hp:
		_remove_prop(c, key)
	return out


func prop_material(type: String) -> String:
	return (PROP_INFO.get(type, [60.0, "stone"]) as Array)[1]


func _remove_prop(c: Chunk, key: int) -> void:
	if not removed_by_chunk.has(c.id):
		removed_by_chunk[c.id] = []
	removed_by_chunk[c.id].append(key)
	_hide_prop(c, key)


func _hide_prop(c: Chunk, key: int) -> void:
	for col: Array in c.cols_by_key.get(key, []):
		col[0] = -1                              # push_out skips it from now on
	c.cols_by_key.erase(key)
	var p: Dictionary = c.props.get(key, {})
	if not p.is_empty():
		var gone := Transform3D(Basis.from_scale(Vector3.ZERO), p.pos)
		for quad: Dictionary in c.quads:
			if quad.q == p.q and quad.mms.has(p.type):
				for mm: Variant in quad.mms[p.type]:
					if mm != null:
						(mm as MultiMesh).set_instance_transform(p.i, gone)
		c.props.erase(key)
	var before := c.casters.size()
	c.casters = c.casters.filter(func(e: Array) -> bool: return e[3] != key)
	if c.casters.size() != before:
		caster_version += 1
	if c.pick.has(key):
		var e: Array = c.pick[key]
		var mm: MultiMesh = c.detail_mm.get(e[0])
		if mm != null:
			mm.set_instance_transform(e[1], Transform3D(Basis.from_scale(Vector3.ZERO), e[2]))
		c.pick.erase(key)


## Nearest pebble within r of p: {type, pos, key, chunk} or {}.
func pickup_near(p: Vector3, r: float) -> Dictionary:
	var up := p.normalized()
	var t1 := up.cross(Vector3.UP if absf(up.y) < 0.9 else Vector3.RIGHT).normalized()
	var t2 := up.cross(t1)
	var ids := {}
	for off: Vector3 in [Vector3.ZERO, t1 * r, -t1 * r, t2 * r, -t2 * r]:
		var fc := face_coords((p + off).normalized())
		ids[chunk_id(fc[0], fc[1], fc[2])] = true
	var best := {}
	var best_d := r * r
	for id: int in ids:
		var c: Chunk = chunks.get(id)
		if c == null:
			continue
		for key: int in c.pick:
			var e: Array = c.pick[key]
			var d2 := (e[2] as Vector3).distance_squared_to(p)
			if d2 < best_d:
				best_d = d2
				best = {"type": e[0], "pos": e[2], "key": key, "chunk": id, "scale": e[3]}
	return best


func take_pickup(chunk_id_: int, key: int) -> void:
	var c: Chunk = chunks.get(chunk_id_)
	if c != null and c.pick.has(key):
		_remove_prop(c, key)


# ---------------------------------------------------------------- streaming

func _make_chunk(id: int) -> Chunk:
	var span := 2.0 / CHUNKS
	var c := Chunk.new()
	c.id = id
	c.face = id / (CHUNKS * CHUNKS)
	var rem := id % (CHUNKS * CHUNKS)
	c.a0 = -1.0 + span * (rem % CHUNKS)
	c.b0 = -1.0 + span * (rem / CHUNKS)
	c.center = face_dir(c.face, c.a0 + span * 0.5, c.b0 + span * 0.5)
	c.radius = c.center.angle_to(face_dir(c.face, c.a0, c.b0))
	c.radius = maxf(c.radius, c.center.angle_to(face_dir(c.face, c.a0 + span, c.b0 + span)))
	c.dug = _dug_chunks.has(id)
	c.root = Node3D.new()
	c.terrain = MeshInstance3D.new()
	c.terrain.material_override = _terrain_mat
	c.root.add_child(c.terrain)
	c.root.visible = false
	add_child(c.root)
	chunks[id] = c
	return c


func _unload(c: Chunk) -> void:
	c.dead = true
	for key: Vector3i in c.cell_keys:
		var list: Array = _cells.get(key, [])
		list = list.filter(func(col: Array) -> bool: return col[6] != c.id)
		if list.is_empty():
			_cells.erase(key)
		else:
			_cells[key] = list
	if not c.casters.is_empty():
		caster_version += 1
	c.root.queue_free()
	chunks.erase(c.id)


## Makes sure every chunk within sight exists, and frees the ones left far behind.
func _scan(eye: Vector3) -> void:
	_scan_eye = eye
	_scanned = true
	var dir := eye.normalized()
	var t1 := dir.cross(Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT).normalized()
	var t2 := dir.cross(t1)
	var reach := VIEW_DIST + 30.0
	var step := 12.0
	var n := int(ceil(reach / step))
	var want := {}
	for x in range(-n, n + 1):
		for y in range(-n, n + 1):
			if Vector2(x, y).length() * step > reach:
				continue
			var fc := face_coords((dir + (t1 * x + t2 * y) * (step / R)).normalized())
			want[chunk_id(fc[0], fc[1], fc[2])] = true
	for id: int in want:
		if not chunks.has(id):
			_make_chunk(id)
	var gone: Array = []
	for c: Chunk in chunks.values():
		if not want.has(c.id) and maxf(dir.angle_to(c.center) - c.radius, 0.0) * R > KEEP_DIST:
			gone.append(c)
	for c: Chunk in gone:
		_unload(c)


func _job(c: Chunk, lod: int) -> Dictionary:
	var job := {"c": c, "lod": lod, "water": c.want_water, "props": c.want_props,
			"detail": lod == 0 and c.want_detail, "rebuild": false}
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


static func _lod_for(dist: float) -> int:
	return 0 if dist < LOD_DIST[0] else (1 if dist < LOD_DIST[1] else 2)


## Builds everything around a point before showing it (start and teleport).
func prime(eye: Vector3) -> void:
	_scan(eye)
	var dir := eye.normalized()
	var jobs: Array = []
	for c: Chunk in chunks.values():
		var dist := maxf(dir.angle_to(c.center) - c.radius, 0.0) * R
		if dist > VIEW_DIST:
			continue
		var lod := _lod_for(dist)
		if c.meshes[lod] == null and not c.busy[lod]:
			jobs.append(_job(c, lod))
	_build_now(jobs)
	update_view(eye)


func update_view(eye: Vector3) -> void:
	if not _scanned or _scan_eye.distance_squared_to(eye) > 36.0:
		_scan(eye)
	var dir := eye.normalized()
	var horizon := acos(R / (R + maxf(eye.length() - R, 1.0)))
	_queue.clear()
	for c: Chunk in chunks.values():
		var angle := dir.angle_to(c.center)
		var dist := maxf(angle - c.radius, 0.0) * R
		var seen := dist < VIEW_DIST and angle - c.radius < horizon + acos(R / (R + maxf(c.max_h, 0.0) + 13.0))
		c.root.visible = seen
		if not seen:
			continue
		var lod := _lod_for(dist)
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


## The whole planet from far away: a coarse copy of it, built once.
func show_globe() -> void:
	if _globe == null:
		_globe = _build_globe()
		add_child(_globe)
	_globe.visible = true


func hide_globe() -> void:
	if _globe != null:
		_globe.visible = false


func _build_globe() -> Node3D:
	var results: Array = []
	results.resize(6)
	var group := WorkerThreadPool.add_group_task(func(face: int) -> void: results[face] = _globe_face(face), 6)
	WorkerThreadPool.wait_for_group_task_completion(group)
	var root := Node3D.new()
	for face in 6:
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, results[face][0])
		var land := MeshInstance3D.new()
		land.mesh = mesh
		land.material_override = _terrain_mat
		root.add_child(land)
		if results[face][1] != null:
			var sea := ArrayMesh.new()
			sea.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, results[face][1])
			var water := MeshInstance3D.new()
			water.mesh = sea
			water.material_override = _water_mat
			root.add_child(water)
	return root


func _globe_face(face: int) -> Array:
	const N := 96
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var hs := PackedFloat32Array()
	var sea_colors := PackedColorArray()
	var sea_verts := PackedVector3Array()
	for y in N + 1:
		for x in N + 1:
			var d := face_dir(face, -1.0 + 2.0 * x / N, -1.0 + 2.0 * y / N)
			var h := gen.height(d)
			hs.append(h)
			verts.append(d * (R + h - 4.0))
			normals.append(d)
			var paint := gen.ground_paint(d, h, gen.climate(d, h), 1.0)
			colors.append(paint[0])
			uvs.append(paint[1])
			uv2s.append(paint[2])
			sea_verts.append(d * R)
			sea_colors.append(Color(clampf(-h / 7.0, 0.0, 1.0), 0.0, 0.0))
	var index := PackedInt32Array()
	var sea_index := PackedInt32Array()
	for y in N:
		for x in N:
			var a := y * (N + 1) + x
			index.append_array([a, a + N + 1, a + N + 2, a, a + N + 2, a + 1])
			if minf(minf(hs[a], hs[a + 1]), minf(hs[a + N + 1], hs[a + N + 2])) < 0.35:
				sea_index.append_array([a, a + N + 1, a + N + 2, a, a + N + 2, a + 1])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = index
	var sea: Variant = null
	if not sea_index.is_empty():
		var sea_arrays: Array = []
		sea_arrays.resize(Mesh.ARRAY_MAX)
		sea_arrays[Mesh.ARRAY_VERTEX] = sea_verts
		sea_arrays[Mesh.ARRAY_COLOR] = sea_colors
		sea_arrays[Mesh.ARRAY_INDEX] = sea_index
		sea = sea_arrays
	return [arrays, sea]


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
	# chunks whose ground was dug get their nearest mesh rebuilt
	if _jobs.size() < MAX_JOBS + 1:
		for id: int in _dirty.keys():
			var c: Chunk = chunks.get(id)
			if c == null:
				_dirty.erase(id)
				continue
			if c.busy[0] or c.heights.is_empty():
				continue
			_dirty.erase(id)
			var job := {"c": c, "lod": 0, "water": false, "props": false, "detail": false, "rebuild": true}
			c.busy[0] = true
			job["task"] = WorkerThreadPool.add_task(_work.bind(job))
			_jobs.append(job)
			break
	while _jobs.size() < MAX_JOBS and not _queue.is_empty():
		var next: Array = _queue.pop_front()
		var c: Chunk = next[1]
		if not c.dead and not c.busy[next[2]]:
			var job := _job(c, next[2])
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
	var dug := c.dug
	var n: int = DUG_QUADS if (lod == 0 and dug) else QUADS[lod]
	var step := 2.0 / CHUNKS / n
	var w := n + 3                              # one extra ring so normals match across chunks
	var cache: Dictionary = c.cache if (lod == 0 and dug and c.cache.get("n", 0) == n) else {}
	var cached := not cache.is_empty()
	var pts := PackedVector3Array()
	var hs := PackedFloat32Array()
	var base_hs := PackedFloat32Array()
	var digs := PackedFloat32Array()
	pts.resize(w * w)
	hs.resize(w * w)
	digs.resize(w * w)
	if cached:
		base_hs = cache.hs
	else:
		base_hs.resize(w * w)
	for y in w:
		for x in w:
			var a := c.a0 + (x - 1) * step
			var b := c.b0 + (y - 1) * step
			var d := face_dir(c.face, a, b)
			var k := y * w + x
			if not cached:
				base_hs[k] = gen.height(d)
			var dg := _dig_at(c.face, a, b) if dug else 0.0
			digs[k] = dg
			var h := base_hs[k] + dg
			hs[k] = h
			pts[k] = d * (R + h)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var index := PackedInt32Array()
	var grid := PackedFloat32Array()
	var top := -100.0
	var save := dug and lod == 0 and not cached
	var paint_colors := PackedColorArray()
	var paint_uvs := PackedVector2Array()
	var paint_uv2s := PackedVector2Array()
	for y in n + 1:
		for x in n + 1:
			var k := (y + 1) * w + x + 1
			var p := pts[k]
			var d := p.normalized()
			var h := hs[k]
			var normal := (pts[k + 1] - pts[k - 1]).cross(pts[k + w] - pts[k - w]).normalized()
			verts.append(p)
			normals.append(normal)
			var color: Color
			var uv: Vector2
			var uv2: Vector2
			if cached:
				var q := y * (n + 1) + x
				color = (cache.col as PackedColorArray)[q]
				uv = (cache.uv as PackedVector2Array)[q]
				uv2 = (cache.uv2 as PackedVector2Array)[q]
			else:
				var paint := gen.ground_paint(d, base_hs[k], gen.climate(d, base_hs[k]), normal.dot(d))
				color = paint[0]
				uv = paint[1]
				uv2 = paint[2]
				if save:
					paint_colors.append(color)
					paint_uvs.append(uv)
					paint_uv2s.append(uv2)
			var dg := digs[k]
			if dg < -0.003 or dg > 0.02:
				# bare soil: dark and damp deep down, loose and lighter in the piles
				var t := smoothstep(0.003, 0.05, -dg) if dg < 0.0 else smoothstep(0.02, 0.09, dg)
				var soil := SOIL_DARK.lerp(SOIL, clampf(1.0 - -dg / 1.6, 0.0, 1.0)) if dg < 0.0 else SOIL
				color = color.lerp(Color(soil.r, soil.g, soil.b, 0.0), t)
				uv = uv.lerp(Vector2(0.0, 1.0), t)
				uv2 = uv2.lerp(Vector2.ZERO, t)
			colors.append(color)
			uvs.append(uv)
			uv2s.append(uv2)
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
		job["n"] = n
		if save:
			job["cache"] = {"n": n, "hs": base_hs, "col": paint_colors, "uv": paint_uvs, "uv2": paint_uv2s}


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


## Places props deterministically. Returns per-quadrant transform buffers, colliders, shadow casters
## and a list of the props that can be broken or picked up.
func _scatter(c: Chunk, cells: int, table: Dictionary, salt: int, is_detail: bool) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([gen.seed_value, c.id, salt])
	var size := 2.0 / CHUNKS / cells
	var quads: Array = [{}, {}, {}, {}]
	var colliders: Array = []
	var casters: Array = []
	var props: Array = []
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
			var biome := gen.biome(h, cl)
			var type := ""
			for e in table.get(biome, []):
				roll -= e[1]
				if roll < 0.0:
					type = e[0]
					break
			if is_detail and type == "" and h > 0.9:
				var chance: float = PEBBLE_CHANCE.get(biome, 0.0)
				if rng.randf() < chance:
					type = PEBBLES[rng.randi() % PEBBLES.size()]
			if type == "" or (type == "tree_palm" and cl.x < 0.42) or (type == "seaweed" and h > -1.7):
				continue
			if type.begins_with("tree") or type == "cactus":
				var t1 := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized()
				var e1 := (d + t1 * (1.0 / R)).normalized()
				var e2 := (d + d.cross(t1) * (1.0 / R)).normalized()
				if absf(gen.height(e1) - h) > 0.75 or absf(gen.height(e2) - h) > 0.75:
					continue                     # too steep for a tree
			var key := (c.id * 4 + salt) * 1024 + cy * cells + cx
			var side := d.cross(Vector3.FORWARD if absf(d.z) < 0.9 else Vector3.RIGHT).normalized().rotated(d, yaw)
			var basis := Basis(side, d, side.cross(d)).scaled(Vector3(s, s, s))
			var pebble := PEBBLES.has(type)
			var pos := d * (R + h - (0.03 if is_detail else 0.08 * s))
			if pebble:
				pos = d * (R + h + 0.02 * s)
			var q := 0
			if not is_detail:
				q = (1 if cx * 2 >= cells else 0) + (2 if cy * 2 >= cells else 0)
			# packed arrays are values: take it out, grow it, put it back
			var buf: PackedFloat32Array = quads[q].get(type, PackedFloat32Array())
			var at := buf.size() / 12
			buf.append_array(PackedFloat32Array([
					basis.x.x, basis.y.x, basis.z.x, pos.x,
					basis.x.y, basis.y.y, basis.z.y, pos.y,
					basis.x.z, basis.y.z, basis.z.z, pos.z]))
			quads[q][type] = buf
			if PROP_INFO.has(type) or pebble:
				props.append([key, q, type, at, pos, basis, s])
			if CASTERS.has(type):
				casters.append([pos, type, s, key])
			for shape in COLLIDERS.get(type, []):
				if shape[0] == "cap":
					colliders.append([0, pos + basis * (shape[1] as Vector3), pos + basis * (shape[2] as Vector3), shape[3] * s, 0.0, key, c.id])
				elif shape[0] == "soft":
					colliders.append([1, pos + basis * (shape[1] as Vector3), d, shape[2] * s, shape[3] * s, key, c.id, true])
				else:
					colliders.append([1, pos + basis * (shape[1] as Vector3), d, shape[2] * s, shape[3] * s, key, c.id])
	return {"quads": quads, "colliders": colliders, "casters": casters, "props": props}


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
	c.busy[lod] = false
	if c.dead:
		return
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, job.arrays)
	c.meshes[lod] = mesh
	c.max_h = job.top
	if job.has("grid"):
		c.heights = job.grid
		c.n = job.n
	if job.has("cache"):
		c.cache = job.cache
	if job.rebuild:
		# the finished mesh replaces the one on show; the other levels are rebuilt when they are needed
		c.meshes[1] = null
		c.meshes[2] = null
		if c.shown == 0:
			c.terrain.mesh = mesh
		elif c.shown > 0:
			c.shown = -1
		return
	if lod == 0 and c.dug and c.n != DUG_QUADS:
		_dirty[c.id] = true                       # first mesh of a dug chunk: refine it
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
			var node := _multimesh(_meshes[type], merged[type])
			c.detail.add_child(node)
			c.detail_mm[type] = node.multimesh
		for p: Array in job.detail_data.props:
			c.pick[p[0]] = [p[2], p[3], p[4], p[6]]
		for key: int in removed_by_chunk.get(c.id, []):
			if c.pick.has(key):
				_hide_prop(c, key)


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
		var mms := {}
		for type: String in quad:
			var models: Array = LODS.get(type, [type, "", ""])
			var list: Array = [null, null, null]
			for i in 3:
				if models[i] != "":
					var node := _multimesh(_meshes[models[i]], quad[type])
					bands[i].add_child(node)
					list[i] = node.multimesh
			mms[type] = list
		var dir := face_dir(c.face, c.a0 + span * (0.25 + 0.5 * (q % 2)), c.b0 + span * (0.25 + 0.5 * (q / 2)))
		c.quads.append({"q": q, "dir": dir, "bands": bands, "mms": mms})
	for p: Array in data.props:
		c.props[p[0]] = {"type": p[2], "q": p[1], "i": p[3], "pos": p[4], "basis": p[5], "s": p[6]}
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
		if not c.cols_by_key.has(col[5]):
			c.cols_by_key[col[5]] = []
		c.cols_by_key[col[5]].append(col)
		var lo := Vector3i(((centre - Vector3.ONE * reach) / CELL_SIZE).floor())
		var hi := Vector3i(((centre + Vector3.ONE * reach) / CELL_SIZE).floor())
		for x in range(lo.x, hi.x + 1):
			for y in range(lo.y, hi.y + 1):
				for z in range(lo.z, hi.z + 1):
					var key := Vector3i(x, y, z)
					if not _cells.has(key):
						_cells[key] = []
					_cells[key].append(col)
					c.cell_keys.append(key)
	# whatever was broken before this chunk was unloaded stays broken
	for key: int in removed_by_chunk.get(c.id, []):
		if c.props.has(key):
			_hide_prop(c, key)


## Totals for the on-screen / log statistics.
## Everything the player changed in the world, for the save file (plain numbers, so it is small).
func export_state() -> Dictionary:
	_dug_lock.lock()
	var dug := {}
	for key: int in _dug:
		if absf(float(_dug[key])) >= 0.002:
			dug[key] = snappedf(float(_dug[key]), 0.001)
	_dug_lock.unlock()
	var removed := {}
	for id: int in removed_by_chunk:
		removed[id] = (removed_by_chunk[id] as Array).duplicate()
	return {"dug": dug, "removed": removed, "damage": damage.duplicate()}


## Loads what export_state() wrote. Call before the first chunks are built.
func import_state(state: Dictionary) -> void:
	_dug_lock.lock()
	_dug = (state.get("dug", {}) as Dictionary).duplicate()
	_dug_lock.unlock()
	_dug_chunks.clear()
	for key: int in _dug:
		var ia := key % DN
		var ib := (key / DN) % DN
		var face := key / (DN * DN)
		var cis := {}
		var cjs := {}
		for off in [-1, 0, 1]:
			cis[clampi(clampi(ia + off, 0, DN - 1) / DIG_NODES, 0, CHUNKS - 1)] = true
			cjs[clampi(clampi(ib + off, 0, DN - 1) / DIG_NODES, 0, CHUNKS - 1)] = true
		for cj: int in cjs:
			for ci: int in cis:
				_dug_chunks[(face * CHUNKS + cj) * CHUNKS + ci] = true
	removed_by_chunk = {}
	for id: int in (state.get("removed", {}) as Dictionary):
		removed_by_chunk[id] = ((state.removed as Dictionary)[id] as Array).duplicate()
	damage = (state.get("damage", {}) as Dictionary).duplicate()


func stats() -> String:
	var seen := 0
	for c: Chunk in chunks.values():
		if c.root.visible:
			seen += 1
	return "chunks %d/%d, jobs %d, dug nodes %d" % [seen, chunks.size(), _jobs.size(), _dug.size()]
