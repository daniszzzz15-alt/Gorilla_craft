class_name Quality
extends Node
## Keeps the headset at its frame rate: if frames take too long the picture gets cheaper
## (shorter grass range, closer detail bands, lower render resolution), and it climbs back
## when there is room. The X button (left controller) picks a level by hand.

signal changed(level: int)

const NAMES := ["Низкая", "Средняя", "Высокая"]
const SCALE := [0.72, 0.86, 1.0]          # render resolution
const GRASS := [8.0, 12.0, 16.0]          # metres of grass
const BANDS := [0.62, 0.8, 1.0]           # distance bands of trees and rocks

var level := 2
var auto := true
var refresh := 72.0
var _age := 0.0
var _slow := 0.0
var _fine := 0.0
var _cooldown := 0.0
var _ceiling := 2
var _raised_at := -1000.0


func set_level(value: int, by_hand := false) -> void:
	value = clampi(value, 0, 2)
	if by_hand:
		auto = false
	if value != level:
		level = value
		changed.emit(level)


func cycle() -> void:
	set_level((level + 2) % 3 if level != 0 else 2, true)


func update(delta: float) -> void:
	_age += delta
	_cooldown -= delta
	if not auto or _age < 15.0:
		return
	var limit := 1.4 / refresh
	if delta > limit:
		_slow += delta
		_fine = 0.0
	else:
		_slow = maxf(_slow - delta * 2.0, 0.0)
		_fine += delta
	if _slow > 2.0 and level > 0 and _cooldown <= 0.0:
		if _age - _raised_at < 90.0:
			_ceiling = level - 1          # it was fine one step lower: stay there
		set_level(level - 1)
		_slow = 0.0
		_cooldown = 6.0
	elif _fine > 40.0 and level < _ceiling:
		_raised_at = _age
		set_level(level + 1)
		_fine = 0.0
