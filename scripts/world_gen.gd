class_name WorldGen
extends RefCounted
## The planet as pure maths: height, climate, biome and ground colour for any direction
## from the centre. Read-only after creation, so worker threads can share it.

const R := 3200.0

enum Biome { OCEAN, REEF, BEACH, MEADOW, FOREST, JUNGLE, DESERT, TAIGA, SNOW, MOUNTAIN, PEAK }
const NAMES: Array[String] = ["Океан", "Коралловый риф", "Пляж", "Луг", "Лес", "Джунгли", "Пустыня",
		"Тайга", "Снега", "Горы", "Снежные вершины"]

var seed_value: int
var land_bias := 0.0                 # more sea (negative) or more land (positive)
var _cont: FastNoiseLite
var _hill: FastNoiseLite
var _mmask: FastNoiseLite
var _ridge: FastNoiseLite
var _detail: FastNoiseLite
var _temp: FastNoiseLite
var _moist: FastNoiseLite

var _patch: FastNoiseLite

# display-space colours: muted, like real ground seen in afternoon light
var _meadow := Color8(92, 112, 48)
var _dry := Color8(138, 128, 70)
var _forest := Color8(66, 80, 38)
var _jungle := Color8(46, 74, 32)
var _desert := Color8(192, 158, 110)
var _taiga := Color8(88, 92, 62)
var _snow := Color8(226, 231, 240)
var _rock := Color8(120, 112, 101)
var _rock_dark := Color8(92, 85, 78)
var _sand := Color8(190, 171, 130)
var _bed := Color8(150, 139, 107)
var _deep := Color8(58, 74, 72)


## `land`: 0 many islands, 1 normal, 2 large continents.
func _init(s: int, land := 1) -> void:
	seed_value = s
	land_bias = [-0.26, 0.0, 0.3][clampi(land, 0, 2)]
	_cont = _noise(s, 1.0 / 800.0, 4)
	_hill = _noise(s + 1, 1.0 / 46.0, 3)
	_mmask = _noise(s + 2, 1.0 / 330.0, 2)
	_ridge = _noise(s + 3, 1.0 / 62.0, 3)
	_detail = _noise(s + 4, 1.0 / 9.0, 2)
	_temp = _noise(s + 5, 1.0 / 480.0, 2)
	_moist = _noise(s + 6, 1.0 / 400.0, 3)
	_patch = _noise(s + 7, 1.0 / 17.0, 3)


static func _noise(s: int, freq: float, octaves: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.seed = s
	n.frequency = freq
	n.fractal_octaves = octaves
	return n


## Metres above (positive) or below (negative) sea level.
func height(d: Vector3) -> float:
	var p := d * R
	var c: float = _cont.get_noise_3dv(p) * 1.6 + 0.05 + land_bias
	var h: float
	if c < 0.0:
		h = -13.0 * smoothstep(0.02, 0.5, -c) - 2.0 * smoothstep(0.0, 0.08, -c)
	else:
		h = 6.0 * c + 1.4 * smoothstep(0.0, 0.09, c)
	var land := smoothstep(0.0, 0.25, c)
	h += _hill.get_noise_3dv(p) * (3.4 * land + 0.7)
	var mask := smoothstep(0.04, 0.34, _mmask.get_noise_3dv(p)) * smoothstep(0.05, 0.3, c)
	if mask > 0.0:
		var r := maxf(1.0 - absf(_ridge.get_noise_3dv(p) * 1.7), 0.0)
		h += r * r * 25.0 * mask
	return h + _detail.get_noise_3dv(p) * 0.35


## x = temperature (0 polar .. 1 equator), y = moisture (-1 dry .. 1 wet).
func climate(d: Vector3, h: float) -> Vector2:
	var p := d * R
	var t := 1.0 - absf(d.y) + _temp.get_noise_3dv(p) * 0.4 - maxf(h, 0.0) * 0.008
	return Vector2(t, _moist.get_noise_3dv(p) * 1.7)


func biome(h: float, cl: Vector2) -> Biome:
	var t := cl.x
	var m := cl.y
	if h < -5.0:
		return Biome.OCEAN
	if h < -0.25:
		return Biome.REEF if t > 0.42 else Biome.OCEAN
	if h < 0.95:
		return Biome.SNOW if t < 0.22 else Biome.BEACH
	if h > 17.0:
		return Biome.PEAK
	if h > 11.0:
		return Biome.MOUNTAIN
	if t < 0.2:
		return Biome.SNOW
	if t < 0.4:
		return Biome.TAIGA
	if t > 0.64 and m < 0.0:
		return Biome.DESERT
	if t > 0.6 and m > 0.16:
		return Biome.JUNGLE
	if m > 0.03:
		return Biome.FOREST
	return Biome.MEADOW


func biome_at(d: Vector3) -> Biome:
	var h := height(d)
	return biome(h, climate(d, h))


## What the ground looks like: [colour in display space (alpha = leaf litter),
## Vector2(grass, sand), Vector2(rock, snow)]. up_dot is how flat the slope is.
func ground_paint(d: Vector3, h: float, cl: Vector2, up_dot: float) -> Array:
	var t := cl.x
	var m := cl.y
	var patch: float = _patch.get_noise_3dv(d * R)
	var c := _meadow.lerp(_dry, smoothstep(0.05, 0.45, patch))
	var w := Vector4(1, 0, 0, 0)          # grass, sand, rock, snow
	var litter := 0.0
	var f := smoothstep(-0.14, 0.04, m)
	c = c.lerp(_forest, f)
	litter = f * 0.85
	f = smoothstep(0.6, 0.68, t) * (1.0 - smoothstep(-0.05, 0.05, m))
	c = c.lerp(_desert, f)
	w = w.lerp(Vector4(0, 1, 0, 0), f)
	litter *= 1.0 - f
	f = smoothstep(0.56, 0.64, t) * smoothstep(0.1, 0.22, m)
	c = c.lerp(_jungle, f)
	w = w.lerp(Vector4(1, 0, 0, 0), f)
	litter = lerpf(litter, 0.6, f)
	f = 1.0 - smoothstep(0.37, 0.44, t)
	c = c.lerp(_taiga, f)
	litter = lerpf(litter, 0.55, f)
	f = 1.0 - smoothstep(0.17, 0.23, t)
	c = c.lerp(_snow, f)
	w = w.lerp(Vector4(0, 0, 0, 1), f)
	litter *= 1.0 - f
	f = smoothstep(10.0, 12.5, h + patch * 2.0)
	c = c.lerp(_rock, f)
	w = w.lerp(Vector4(0, 0, 1, 0), f)
	litter *= 1.0 - f
	f = smoothstep(15.5, 18.0, h + patch * 3.0)
	c = c.lerp(_snow, f)
	w = w.lerp(Vector4(0, 0, 0, 1), f)
	f = smoothstep(0.86, 0.7, up_dot + patch * 0.08)
	c = c.lerp(_rock_dark, f)
	w = w.lerp(Vector4(0, 0, 1, 0), f)
	litter *= 1.0 - f
	if t > 0.22:
		f = 1.0 - smoothstep(0.7, 1.2, h + patch * 0.5)
		c = c.lerp(_sand, f)
		w = w.lerp(Vector4(0, 1, 0, 0), f)
		litter *= 1.0 - f
	if h < 0.0:
		c = c.lerp(_bed, smoothstep(0.0, -0.6, h))
		c = c.lerp(_deep, smoothstep(-2.0, -11.0, h))
	var v := 1.0 + _detail.get_noise_3dv(d * R * 2.7) * 0.14 + patch * 0.1
	return [Color(c.r * v, c.g * v, c.b * v, clampf(litter * (0.7 + patch), 0.0, 1.0)),
			Vector2(w.x, w.y), Vector2(w.z, w.w)]
