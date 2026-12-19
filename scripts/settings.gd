class_name Settings
extends RefCounted
## Player's settings, kept between runs in user://settings.cfg.

const PATH := "user://settings.cfg"

static var volume := 0.8            # 0..1
static var quality := -1            # -1 = chosen by the game, 0..2 = low, medium, high
static var snap_turn := true        # right stick turns in steps, otherwise smoothly
static var mouse := 1.0             # mouse sensitivity on a PC
static var autosave := true
static var tips := true             # hints on the wrist / screen


static func load_all() -> void:
	var cf := ConfigFile.new()
	if cf.load(PATH) != OK:
		return
	volume = clampf(float(cf.get_value("game", "volume", volume)), 0.0, 1.0)
	quality = clampi(int(cf.get_value("game", "quality", quality)), -1, 2)
	snap_turn = bool(cf.get_value("game", "snap_turn", snap_turn))
	mouse = clampf(float(cf.get_value("game", "mouse", mouse)), 0.3, 3.0)
	autosave = bool(cf.get_value("game", "autosave", autosave))
	tips = bool(cf.get_value("game", "tips", tips))


static func save_all() -> void:
	var cf := ConfigFile.new()
	cf.set_value("game", "volume", volume)
	cf.set_value("game", "quality", quality)
	cf.set_value("game", "snap_turn", snap_turn)
	cf.set_value("game", "mouse", mouse)
	cf.set_value("game", "autosave", autosave)
	cf.set_value("game", "tips", tips)
	cf.save(PATH)


static func apply_audio() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.0001)))
	AudioServer.set_bus_mute(0, volume <= 0.001)
