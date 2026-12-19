class_name MenuBackdrop
extends Node3D
## The 3D scene behind the menu: a night sky, a slowly turning planet (the world being picked, built from
## the very same generator as the game) with clouds and an atmosphere, and the gorilla floating in front.
## Everything is laid out for a camera at the origin looking down -Z with a vertical field of view of FOV.

const FOV := 36.0
const PR := 6.0                      # planet radius in scene units
const EX := 16.0                     # relief is exaggerated so hills and mountains show from far away
const N := 88                        # quads along one side of a cube face
const PLANET_AT := Vector3(3.4, -6.5, -14.5)
const SUN := Vector3(-0.5, 0.45, 0.74)

static var _cache := {}              # "seed:land" -> ArrayMesh (the last few, so going back to the menu is instant)
static var _cache_order: Array[String] = []

var camera: Camera3D                 # only on a PC; in the headset the player's own camera is used
var intro := 1.0 : set = _set_intro  # 0 nothing visible yet .. 1 everything in place
var gorilla_turn := -0.8             # radians: where the gorilla looks

var _pivot: Node3D
var _planet: MeshInstance3D
var _clouds: MeshInstance3D
var _atmo: MeshInstance3D
var _gorilla: Node3D
var _gorilla_base := Vector3.ZERO
var _planet_mat: ShaderMaterial
var _t := 0.0
var _pop := 1.0                      # 0..1 grows the planet after a change
var _group := -1
var _results: Array = []
var _building := ""
var _wanted := ""
var _wanted_args: Array = []
var _debounce := 0.0
var _shown := ""
var _parallax := Vector2.ZERO


func _init() -> void:
	name = "MenuBackdrop"


func _ready() -> void:
	_make_environment()
	_make_planet()
	_make_gorilla()
	_make_lights()
	_make_motes()
	if not (XRServer.primary_interface != null and get_viewport().use_xr):
		camera = Camera3D.new()
		camera.fov = FOV
		camera.keep_aspect = Camera3D.KEEP_HEIGHT
		camera.near = 0.05
		camera.far = 200.0
		add_child(camera)
		camera.current = true
	_set_intro(intro)


func _exit_tree() -> void:
	if _group >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_group)
		_group = -1


func _make_environment() -> void:
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/menu_sky.gdshader")
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.2, 0.26, 0.4)
	env.ambient_light_energy = 0.7
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


func _make_planet() -> void:
	_pivot = Node3D.new()
	_pivot.position = PLANET_AT
	# the pole leans up and away, so the camera sees the middle latitudes
	var axis := Vector3(0.42, 0.84, -0.34).normalized()
	_pivot.basis = Basis(Quaternion(Vector3.UP, axis))
	add_child(_pivot)
	_planet_mat = ShaderMaterial.new()
	_planet_mat.shader = load("res://shaders/menu_planet.gdshader")
	_planet_mat.set_shader_parameter("sun", SUN)
	_planet = MeshInstance3D.new()
	_planet.material_override = _planet_mat
	_planet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pivot.add_child(_planet)

	var sphere := SphereMesh.new()
	sphere.radius = PR * 1.035
	sphere.height = PR * 2.07
	sphere.radial_segments = 96
	sphere.rings = 48
	var cm := ShaderMaterial.new()
	cm.shader = load("res://shaders/menu_clouds.gdshader")
	cm.set_shader_parameter("sun", SUN)
	_clouds = MeshInstance3D.new()
	_clouds.mesh = sphere
	_clouds.material_override = cm
	_clouds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pivot.add_child(_clouds)

	var shell := SphereMesh.new()
	shell.radius = PR * 1.16
	shell.height = PR * 2.32
	shell.radial_segments = 64
	shell.rings = 32
	var am := ShaderMaterial.new()
	am.shader = load("res://shaders/menu_atmo.gdshader")
	am.set_shader_parameter("sun", SUN)
	_atmo = MeshInstance3D.new()
	_atmo.mesh = shell
	_atmo.material_override = am
	_atmo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_atmo.position = PLANET_AT
	add_child(_atmo)


func _make_gorilla() -> void:
	_gorilla = Node3D.new()
	add_child(_gorilla)
	var scene := load("res://models/menu_gorilla.glb") as PackedScene
	if scene == null:
		return
	var model := scene.instantiate() as Node3D
	_gorilla.add_child(model)
	# centre the model on its middle and size it to about 1.3 m
	var box := _bounds(model)
	var biggest := maxf(box.size.x, maxf(box.size.y, box.size.z))
	var s := 1.05 / maxf(biggest, 0.01)
	model.scale = Vector3.ONE * s
	model.position = -(box.position + box.size * 0.5) * s
	_gorilla_base = Vector3(1.0, 0.28, -3.3)
	_gorilla.position = _gorilla_base


static func _bounds(root: Node3D) -> AABB:
	var out := AABB()
	var first := true
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			var rel := Transform3D.IDENTITY
			var cur: Node = mi
			while cur != null and cur != root:
				if cur is Node3D:
					rel = (cur as Node3D).transform * rel
				cur = cur.get_parent()
			var b := rel * mi.get_aabb()
			out = b if first else out.merge(b)
			first = false
	return out


func _make_lights() -> void:
	var key := DirectionalLight3D.new()
	key.light_color = Color(1.0, 0.8, 0.6)
	key.light_energy = 2.6
	key.rotation = Vector3(deg_to_rad(-28.0), deg_to_rad(-38.0), 0.0)
	add_child(key)
	var rim := DirectionalLight3D.new()
	rim.light_color = Color(0.45, 0.65, 1.0)
	rim.light_energy = 3.2
	rim.rotation = Vector3(deg_to_rad(-12.0), deg_to_rad(158.0), 0.0)
	add_child(rim)


## A few specks of dust in the light, for depth.
func _make_motes() -> void:
	var p := CPUParticles3D.new()
	p.amount = 46
	p.lifetime = 14.0
	p.preprocess = 14.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(3.2, 1.6, 2.2)
	p.position = Vector3(0.4, 0.2, -3.2)
	p.direction = Vector3(0.2, 1.0, 0.0)
	p.spread = 40.0
	p.initial_velocity_min = 0.01
	p.initial_velocity_max = 0.05
	p.gravity = Vector3.ZERO
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.5
	var quad := QuadMesh.new()
	quad.size = Vector2(0.016, 0.016)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	var g := GradientTexture2D.new()
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(1.0, 0.5)
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.92, 0.75, 0.9))
	grad.set_color(1, Color(1.0, 0.92, 0.75, 0.0))
	g.gradient = grad
	g.width = 32
	g.height = 32
	m.albedo_texture = g
	quad.material = m
	p.mesh = quad
	p.color = Color(1, 1, 1, 0.8)
	add_child(p)


# ---------------------------------------------------------------- the planet being shown

## Shows the planet of this world. Quick repeated calls (typing a seed) only build the last one.
func show_world(world_seed: int, land: int, instant := false) -> void:
	var key := "%d:%d" % [world_seed, land]
	if key == _shown or key == _wanted:
		return
	_wanted = key
	_wanted_args = [world_seed, land]
	_debounce = 0.0 if (instant or _cache.has(key)) else 0.35


func _process(delta: float) -> void:
	_t += delta
	_planet.rotation.y += delta * 0.035
	_clouds.rotation.y = _t * 0.047
	_pop = minf(_pop + delta * 1.6, 1.0)
	var grow := 1.0 - pow(1.0 - _pop, 3.0)
	_planet.scale = Vector3.ONE * lerpf(0.9, 1.0, grow)
	_planet_mat.set_shader_parameter("appear", grow)
	if _gorilla != null:
		_gorilla.position = _gorilla_base + Vector3(0.0, sin(_t * 0.9) * 0.035 + (1.0 - intro) * -0.5, 0.0)
		_gorilla.rotation = Vector3(sin(_t * 0.6) * 0.02, gorilla_turn + sin(_t * 0.35) * 0.06, sin(_t * 0.7) * 0.025)
	if camera != null:
		camera.position = camera.position.lerp(Vector3(_parallax.x * 0.08, -_parallax.y * 0.05, 0.0), 1.0 - exp(-3.0 * delta))
	_pump_building(delta)


## Mouse position as -1..1 on both axes: the camera drifts a little with it (PC only).
func set_parallax(v: Vector2) -> void:
	_parallax = v


func _set_intro(v: float) -> void:
	intro = clampf(v, 0.0, 1.0)
	if _pivot == null:
		return
	var e := 1.0 - pow(1.0 - intro, 3.0)
	_pivot.position = PLANET_AT + Vector3(0.0, -9.0 * (1.0 - e), 0.0)
	_atmo.position = _pivot.position
	_atmo.visible = intro > 0.02
	if _gorilla != null:
		_gorilla.scale = Vector3.ONE * clampf(e * 1.5 - 0.5, 0.001, 1.0)
		_gorilla.visible = e > 0.35


func _pump_building(delta: float) -> void:
	if _group >= 0:
		if WorkerThreadPool.is_group_task_completed(_group):
			WorkerThreadPool.wait_for_group_task_completion(_group)
			_group = -1
			var mesh := _assemble(_results)
			_remember(_building, mesh)
			if _building == _wanted or _wanted.is_empty():
				_apply(_building, mesh)
			_building = ""
		return
	if _wanted == "" or _wanted == _shown:
		return
	if _cache.has(_wanted):
		_apply(_wanted, _cache[_wanted])
		return
	_debounce -= delta
	if _debounce > 0.0:
		return
	_building = _wanted
	var gen := WorldGen.new(int(_wanted_args[0]), int(_wanted_args[1]))
	_results = []
	_results.resize(6)
	_group = WorkerThreadPool.add_group_task(_face_job.bind(gen, _results), 6, -1, true, "menu planet")


func _apply(key: String, mesh: ArrayMesh) -> void:
	_planet.mesh = mesh
	_shown = key
	_pop = 0.0


static func _remember(key: String, mesh: ArrayMesh) -> void:
	if not _cache.has(key):
		_cache_order.append(key)
	_cache[key] = mesh
	while _cache_order.size() > 4:
		_cache.erase(_cache_order.pop_front())


static func _assemble(parts: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for part in parts:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, part)
	return mesh


## One cube face of the planet: positions, normals from neighbouring heights (the grid reaches one
## ring outside the face so that the edges have no seams) and colours: sea by depth, land by biome.
## Heights are smoothed first: the game's hills are far finer than a menu globe can show.
static func _face_job(face: int, gen: WorldGen, results: Array) -> void:
	const W := N + 3
	var dirs := PackedVector3Array()
	var raw := PackedFloat32Array()
	dirs.resize(W * W)
	raw.resize(W * W)
	for j in W:
		for i in W:
			var d := Planet.face_dir(face, -1.0 + 2.0 * (i - 1) / N, -1.0 + 2.0 * (j - 1) / N)
			dirs[j * W + i] = d
			raw[j * W + i] = gen.height(d)
	var hs := _blur(_blur(raw, W), W)
	var pos := PackedVector3Array()
	pos.resize(W * W)
	for k in W * W:
		var up := maxf(hs[k], 0.0)
		pos[k] = dirs[k] * PR * (1.0 + 10.0 * (1.0 - exp(-up / 10.0)) * EX / WorldGen.R)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	for j in range(1, N + 2):
		for i in range(1, N + 2):
			var k := j * W + i
			var d := dirs[k]
			var nrm := (pos[k + 1] - pos[k - 1]).cross(pos[k + W] - pos[k - W])
			if nrm.dot(d) < 0.0:
				nrm = -nrm
			normals.append(nrm.normalized() if nrm.length() > 0.0 else d)
			verts.append(pos[k])
			colors.append(_color(gen, d, hs[k]))
	var index := PackedInt32Array()
	for y in N:
		for x in N:
			var a := y * (N + 1) + x
			index.append_array([a, a + N + 1, a + N + 2, a, a + N + 2, a + 1])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = index
	results[face] = arrays


static func _blur(a: PackedFloat32Array, w: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(a.size())
	for j in w:
		for i in w:
			var sum := 0.0
			for dj in range(-1, 2):
				for di in range(-1, 2):
					sum += a[clampi(j + dj, 0, w - 1) * w + clampi(i + di, 0, w - 1)]
			out[j * w + i] = sum / 9.0
	return out


## RGB in display space; alpha 1 on open water (the shader adds the sun glint there).
static func _color(gen: WorldGen, d: Vector3, h: float) -> Color:
	var cl := gen.climate(d, h)
	var t := cl.x
	var m := cl.y
	var c := Color(0.36, 0.56, 0.2)                                         # meadow
	c = c.lerp(Color(0.12, 0.38, 0.14), smoothstep(-0.14, 0.04, m))        # wet: forest
	c = c.lerp(Color(0.8, 0.68, 0.44), smoothstep(0.64, 0.72, t) * (1.0 - smoothstep(-0.05, 0.05, m)))   # hot and dry: desert
	c = c.lerp(Color(0.05, 0.32, 0.12), smoothstep(0.56, 0.64, t) * smoothstep(0.1, 0.22, m))            # hot and wet: jungle
	c = c.lerp(Color(0.2, 0.38, 0.26), 1.0 - smoothstep(0.37, 0.44, t))     # cold: taiga
	c = c.lerp(Color(0.94, 0.96, 1.0), 1.0 - smoothstep(0.17, 0.23, t))     # polar: snow
	c = c.lerp(Color(0.5, 0.46, 0.42), smoothstep(5.0, 8.0, h))             # high: rock
	c = c.lerp(Color(0.95, 0.97, 1.0), smoothstep(8.5, 10.5, h))            # highest: snow caps
	if t > 0.22:
		c = c.lerp(Color(0.88, 0.8, 0.58), 1.0 - smoothstep(0.5, 1.1, h))   # beaches
	var depth := clampf(-h / 12.0, 0.0, 1.0)
	var sea := Color(0.1, 0.62, 0.7).lerp(Color(0.03, 0.17, 0.42), pow(depth, 0.45))
	var k := smoothstep(-0.35, 0.3, h)
	var out := sea.lerp(c, k)
	out = out.lerp(Color(0.75, 0.95, 0.95), smoothstep(0.9, 0.0, absf(h + 0.05)) * 0.3)
	out.a = 1.0 - k
	return out
