class_name SaveStore
extends RefCounted
## Worlds on disk: one folder per world in user://worlds with
##   world.json  name, seed and options          (small, read for the world list)
##   state.dat   what the player changed         (compressed; ground that was dug, things broken, loose objects)
##   thumb.png   a picture for the world list
## Files are written to a temporary name first, so a crash or a switched-off headset never leaves half a save.

const ROOT := "user://worlds"
const STATE_FILE := "state.dat"

static var _task := -1


static func _dir(id: String) -> String:
	return "%s/%s" % [ROOT, id]


static func list() -> Array[WorldInfo]:
	var out: Array[WorldInfo] = []
	var d := DirAccess.open(ROOT)
	if d == null:
		return out
	for name in d.get_directories():
		var w := read_meta(name)
		if w != null:
			out.append(w)
	out.sort_custom(func(a: WorldInfo, b: WorldInfo) -> bool: return maxi(a.played, a.created) > maxi(b.played, b.created))
	return out


static func read_meta(id: String) -> WorldInfo:
	var f := FileAccess.open("%s/world.json" % _dir(id), FileAccess.READ)
	if f == null:
		return null
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if not parsed is Dictionary:
		return null
	var w := WorldInfo.from_dict(parsed)
	w.id = id
	return w


static func create(title: String, world_seed: int, land: int, animals: int, start: int) -> WorldInfo:
	var w := WorldInfo.new()
	w.id = "w%d_%04d" % [int(Time.get_unix_time_from_system()), randi() % 10000]
	w.title = title.strip_edges() if not title.strip_edges().is_empty() else "Новый мир"
	w.world_seed = world_seed
	w.land = land
	w.animals = animals
	w.start = start
	w.created = int(Time.get_unix_time_from_system())
	write_meta(w)
	return w


static func write_meta(w: WorldInfo) -> bool:
	DirAccess.make_dir_recursive_absolute(_dir(w.id))
	return _write_text("%s/world.json" % _dir(w.id), JSON.stringify(w.to_dict(), "\t"))


static func _write_text(path: String, text: String) -> bool:
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	return DirAccess.rename_absolute(tmp, path) == OK


## Writes the state on a worker thread (the dictionary must not be touched afterwards).
static func write_state_async(w: WorldInfo, state: Dictionary) -> void:
	flush()
	var path := "%s/%s" % [_dir(w.id), STATE_FILE]
	DirAccess.make_dir_recursive_absolute(_dir(w.id))
	_task = WorkerThreadPool.add_task(_write_state.bind(path, state))


static func write_state(w: WorldInfo, state: Dictionary) -> void:
	write_state_async(w, state)
	flush()


## Waits until a state that is being written is on disk.
static func flush() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


static func _write_state(path: String, state: Dictionary) -> void:
	var tmp := path + ".tmp"
	var f := FileAccess.open_compressed(tmp, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		push_warning("cannot write %s" % tmp)
		return
	f.store_var(state)
	f.close()
	if FileAccess.file_exists(path):
		DirAccess.rename_absolute(path, path + ".bak")
	DirAccess.rename_absolute(tmp, path)


static func read_state(w: WorldInfo) -> Dictionary:
	flush()
	var path := "%s/%s" % [_dir(w.id), STATE_FILE]
	for candidate in [path, path + ".bak"]:
		if not FileAccess.file_exists(candidate):
			continue
		var f := FileAccess.open_compressed(candidate, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
		if f == null:
			continue
		var v: Variant = f.get_var()
		if v is Dictionary and (v as Dictionary).has("planet"):
			return v
	return {}


static func thumb_path(w: WorldInfo) -> String:
	return "%s/thumb.png" % _dir(w.id)


static func write_thumb(w: WorldInfo, img: Image) -> void:
	DirAccess.make_dir_recursive_absolute(_dir(w.id))
	img.save_png(thumb_path(w))


static func read_thumb(w: WorldInfo) -> Texture2D:
	var path := thumb_path(w)
	if not FileAccess.file_exists(path):
		return null
	var img := Image.load_from_file(path)
	return ImageTexture.create_from_image(img) if img != null else null


static func delete(w: WorldInfo) -> void:
	flush()
	var dir := _dir(w.id)
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	DirAccess.remove_absolute(dir)
