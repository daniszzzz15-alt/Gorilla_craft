class_name WorldInfo
extends RefCounted
## What is known about one saved world without loading it: its name, how it was made and when it was played.

const LAND_NAMES: Array[String] = ["Архипелаг", "Обычный", "Материки"]
const ANIMAL_NAMES: Array[String] = ["Мало", "Обычно", "Много"]
## What the ground under the player is when a new world starts (-1: a meadow or wood by the sea).
const START_BIOMES: Array[int] = [-1, WorldGen.Biome.FOREST, WorldGen.Biome.BEACH, WorldGen.Biome.JUNGLE,
		WorldGen.Biome.DESERT, WorldGen.Biome.TAIGA, WorldGen.Biome.SNOW, WorldGen.Biome.MOUNTAIN]
const START_NAMES: Array[String] = ["У моря", "Лес", "Пляж", "Джунгли", "Пустыня", "Тайга", "Снега", "Горы"]

var id := ""
var title := "Новый мир"
var world_seed := 1
var land := 1                      # 0 many islands, 1 normal, 2 large continents
var animals := 1                   # 0 few, 1 normal, 2 many
var start := 0                     # index into START_BIOMES
var created := 0                   # unix time
var played := 0
var playtime := 0.0                # seconds
var has_state := false
var where := ""                    # biome name where the player was last
var pos := Vector3.ZERO            # direction from the planet's centre where the player was
var facing := Vector3.ZERO


func to_dict() -> Dictionary:
	return {"v": 1, "id": id, "title": title, "seed": world_seed, "land": land, "animals": animals, "start": start,
			"created": created, "played": played, "playtime": playtime, "has_state": has_state, "where": where,
			"pos": [pos.x, pos.y, pos.z], "facing": [facing.x, facing.y, facing.z]}


static func from_dict(d: Dictionary) -> WorldInfo:
	var w := WorldInfo.new()
	w.id = str(d.get("id", ""))
	w.title = str(d.get("title", "Мир"))
	w.world_seed = int(d.get("seed", 1))
	w.land = clampi(int(d.get("land", 1)), 0, 2)
	w.animals = clampi(int(d.get("animals", 1)), 0, 2)
	w.start = clampi(int(d.get("start", 0)), 0, START_BIOMES.size() - 1)
	w.created = int(d.get("created", 0))
	w.played = int(d.get("played", 0))
	w.playtime = float(d.get("playtime", 0.0))
	w.has_state = bool(d.get("has_state", false))
	w.where = str(d.get("where", ""))
	w.pos = _vec(d.get("pos"))
	w.facing = _vec(d.get("facing"))
	return w


static func _vec(a: Variant) -> Vector3:
	if a is Array and (a as Array).size() == 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return Vector3.ZERO


func start_biome() -> int:
	return START_BIOMES[start]


## "2 ч 14 мин" or "35 мин" or "меньше минуты".
func playtime_text() -> String:
	var minutes := int(playtime / 60.0)
	if minutes < 1:
		return "меньше минуты"
	if minutes < 60:
		return "%d мин" % minutes
	return "%d ч %02d мин" % [minutes / 60, minutes % 60]


func played_text() -> String:
	if played <= 0:
		return "ещё не играл"
	var t := Time.get_datetime_dict_from_unix_time(played + int(Time.get_time_zone_from_system().bias) * 60)
	return "%02d.%02d.%d %02d:%02d" % [t.day, t.month, t.year, t.hour, t.minute]
