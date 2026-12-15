class_name Shadows
extends Node
## Sun shadows without shadow mapping: every tree, rock, animal and hand near the player is
## stamped as a soft shape, projected along the sun, into a small texture the ground reads.

const SIZE := 512
const WIDTH := 72.0      # metres covered by the map
const MOVE := 5.0        # walk this far and it is centred again

var planet: Planet
var player: Player
var wildlife: Wildlife

var _viewport: SubViewport
var _canvas: Node2D
var _soft: Texture2D
var _leafy: Texture2D
var _center := Vector3.ZERO
var _x := Vector3.RIGHT
var _y := Vector3.BACK
var _n := Vector3.UP
var _sun := Vector3.UP
var _still: Array = []       # [pixel position, pixel half size, texture, strength]
var _moving: Array = []
var _version := -1
var _tick := 0


func setup(p: Planet, pl: Player, w: Wildlife) -> void:
	planet = p
	player = pl
	wildlife = w
	_soft = load("res://textures/shadow_soft.png")
	_leafy = load("res://textures/shadow_leaf.png")
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(SIZE, SIZE)
	_viewport.disable_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_viewport)
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.size = Vector2(SIZE, SIZE)
	_viewport.add_child(black)
	_canvas = Node2D.new()
	_canvas.draw.connect(_paint)
	_viewport.add_child(_canvas)


func texture() -> Texture2D:
	return _viewport.get_texture()


func update(sun: Vector3, force := false) -> void:
	_tick += 1
	if _tick % 2 != 0 and not force:
		return
	var up := player.head_position().normalized()
	var ground := up * (WorldGen.R + maxf(planet.ground_height(up), 0.0))
	if force or ground.distance_to(_center) > MOVE or planet.caster_version != _version or sun.angle_to(_sun) > 0.02:
		_recentre(ground, sun)
	_moving.clear()
	for e: Array in wildlife.shadow_casters(player.head_position(), 26.0):
		_stamp(_moving, e[0], e[1], e[1] * 0.6, _soft, 0.75)
	for hand in player.hands:
		_stamp(_moving, hand.global_position, 0.085, 0.06, _soft, 0.8)
	_canvas.queue_redraw()
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _recentre(ground: Vector3, sun: Vector3) -> void:
	_center = ground
	_n = ground.normalized()
	_sun = sun
	var flat := sun - _n * sun.dot(_n)
	_x = flat.normalized() if flat.length() > 0.01 else _n.cross(Vector3.FORWARD).normalized()
	_y = _n.cross(_x)
	_version = planet.caster_version
	RenderingServer.global_shader_parameter_set(&"shadow_center", _center)
	RenderingServer.global_shader_parameter_set(&"shadow_x", _x / WIDTH)
	RenderingServer.global_shader_parameter_set(&"shadow_y", _y / WIDTH)
	RenderingServer.global_shader_parameter_set(&"shadow_n", _n)
	_still.clear()
	for e: Array in planet.casters_near(_center, WIDTH * 0.6):
		var pos: Vector3 = e[0]
		var shape: Array = Planet.CASTERS[e[1]]
		var s: float = e[2]
		var up := pos.normalized()
		var crown: Vector3 = pos + up * (shape[0] * s)
		if shape[3] > 0.0:
			var a := _project(pos)
			var b := _project(crown)
			var wide: float = shape[3] * s * SIZE / WIDTH
			_still.append([(a + b) * 0.5, Vector2(absf(a.x - b.x) * 0.5 + wide * 2.0, wide * 1.8), _soft, 0.85])
		_stamp(_still, crown, shape[1] * s, shape[2] * s, _leafy if shape[4] else _soft, shape[5])


## Map pixel where the sun ray through p meets the ground plane.
func _project(p: Vector3) -> Vector2:
	var rel := p - _center
	var q := rel - _sun * (rel.dot(_n) / maxf(_sun.dot(_n), 0.2))
	return (Vector2(q.dot(_x), q.dot(_y)) / WIDTH + Vector2(0.5, 0.5)) * SIZE


## An ellipsoid of the given radius and half height casts an ellipse stretched away from the sun.
func _stamp(list: Array, centre: Vector3, radius: float, half: float, tex: Texture2D, strength: float) -> void:
	var sin_e := clampf(_sun.dot(_n), 0.2, 1.0)
	var cot := sqrt(1.0 - sin_e * sin_e) / sin_e
	var along := sqrt(radius * radius + half * half * cot * cot)
	list.append([_project(centre), Vector2(along, radius) * (SIZE / WIDTH), tex, strength])


func _paint() -> void:
	for list in [_still, _moving]:
		for e: Array in list:
			_canvas.draw_texture_rect(e[2], Rect2(e[0] - e[1], e[1] * 2.0), false, Color(1, 1, 1, e[3]))
