class_name MenuUI
extends Control
## Every menu screen of the game on one 1280x720 canvas: splash, main menu, world list, world creation,
## settings, pause and the "creating world" card. On a PC it is drawn over the window and used with the
## mouse; in the headset VrUi shows the same canvas on a panel in front of you and points at it with a laser.

signal play_world(info: WorldInfo)
signal create_world(title: String, world_seed: int, land: int, animals: int, start: int)
signal preview(world_seed: int, land: int)
signal quit_game
signal resume_game
signal save_game
signal exit_to_menu
signal sfx(kind: String)
signal splash_finished
signal intro_changed(value: float)
signal settings_changed

enum Screen { NONE, SPLASH, MAIN, WORLDS, CREATE, SETTINGS, PAUSE, LOADING }

const W := 1280.0
const H := 720.0
const INK := Color("eef3fa")
const MUTED := Color("9aabc2")
const AMBER := Color("ffb23e")
const AMBER_DARK := Color("d98a14")
const TEAL := Color("4cc9b0")
const RED := Color("ff6b6b")
const GLASS := Color(0.035, 0.05, 0.085, 0.7)
const EDGE := Color(1, 1, 1, 0.12)
const TITLE := "GORILLA PLANET"
const TAGLINE := "Круглый мир, который можно сломать руками"

const ADJECTIVES := [["Тихий", "Тихая", "Тихое"], ["Дикий", "Дикая", "Дикое"], ["Зелёный", "Зелёная", "Зелёное"],
		["Далёкий", "Далёкая", "Далёкое"], ["Солнечный", "Солнечная", "Солнечное"], ["Туманный", "Туманная", "Туманное"],
		["Ледяной", "Ледяная", "Ледяное"], ["Золотой", "Золотая", "Золотое"], ["Бурный", "Бурная", "Бурное"],
		["Забытый", "Забытая", "Забытое"], ["Банановый", "Банановая", "Банановое"], ["Обезьяний", "Обезьянья", "Обезьянье"],
		["Лунный", "Лунная", "Лунное"], ["Пёстрый", "Пёстрая", "Пёстрое"]]
const NOUNS := [["Остров", 0], ["Берег", 0], ["Лес", 0], ["Мир", 0], ["Архипелаг", 0], ["Залив", 0], ["Хребет", 0],
		["Долина", 1], ["Гора", 1], ["Бухта", 1], ["Планета", 1], ["Страна", 1], ["Роща", 1], ["Пустошь", 1],
		["Озеро", 2], ["Побережье", 2], ["Царство", 2], ["Плато", 2]]

static var preloaded: Array = []          # models and textures kept in memory by the splash

var vr := false
var screen := Screen.NONE
var worlds: Array[WorldInfo] = []
var pause_info: WorldInfo

var _theme: Theme
var _styles := {}
var _roots := {}                          # Screen -> Control
var _return_to := Screen.MAIN
var _changing := false

# splash
var _splash_t := 0.0
var _splash_ready := false
var _loading := false
var _load_paths: Array[String] = []
var _load_total := 0
var _s_title: Label
var _s_title2: Label
var _s_sub: Label
var _s_bar: ColorRect
var _s_bar_bg: Panel
var _s_status: Label
var _s_prompt: Label
var _fade: ColorRect

# create
var _c_name: LineEdit
var _c_seed: LineEdit
var _c_land := 1
var _c_animals := 1
var _c_start := 0
var _c_start_label: Label
var _c_rng := RandomNumberGenerator.new()

# main / worlds / pause widgets
var _continue_title: Label
var _continue_sub: Label
var _worlds_badge: Label
var _list: VBoxContainer
var _worlds_empty: Control
var _save_button: Button
var _save_icon: Control
var _pause_title: Label
var _pause_sub: Label
var _loading_title: Label
var _loading_sub: Label
var _volume_value: Label
var _mouse_value: Label


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = Vector2.ZERO
	size = Vector2(W, H)
	custom_minimum_size = size
	_c_rng.randomize()
	_theme = Theme.new()
	_theme.default_font_size = 22
	theme = _theme
	_build_all()


# ---------------------------------------------------------------- small widget kit

static func _box(bg: Color, radius := 16, border := Color(0, 0, 0, 0), bw := 0, shadow := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(bw)
	if shadow > 0:
		s.shadow_color = Color(0, 0, 0, 0.35)
		s.shadow_size = shadow
		s.shadow_offset = Vector2(0, 3)
	s.anti_aliasing = true
	return s


func _kind_styles(kind: String) -> Dictionary:
	if _styles.has(kind):
		return _styles[kind]
	var d := {}
	match kind:
		"primary":
			d = {"normal": _box(AMBER, 16, Color(1, 0.85, 0.5, 0.6), 1, 8), "hover": _box(Color("ffc566"), 16, Color(1, 1, 1, 0.8), 2, 12),
					"pressed": _box(AMBER_DARK, 16), "focus": _box(Color("ffc566"), 16, Color(1, 1, 1, 0.9), 2),
					"disabled": _box(Color(1, 1, 1, 0.1), 16), "ink": Color(0.14, 0.08, 0.01)}
		"danger":
			d = {"normal": _box(Color(1, 0.3, 0.3, 0.16), 16, Color(1, 0.4, 0.4, 0.55), 1), "hover": _box(Color(1, 0.3, 0.3, 0.34), 16, Color(1, 0.55, 0.55, 0.9), 2),
					"pressed": _box(Color(1, 0.3, 0.3, 0.5), 16), "focus": _box(Color(1, 0.3, 0.3, 0.34), 16, Color(1, 1, 1, 0.8), 2),
					"disabled": _box(Color(1, 1, 1, 0.05), 16), "ink": Color("ffd9d9")}
		"ghost":
			d = {"normal": _box(Color(1, 1, 1, 0.0), 16), "hover": _box(Color(1, 1, 1, 0.1), 16, Color(1, 1, 1, 0.25), 1),
					"pressed": _box(Color(1, 1, 1, 0.18), 16), "focus": _box(Color(1, 1, 1, 0.1), 16, Color(1, 1, 1, 0.6), 2),
					"disabled": _box(Color(1, 1, 1, 0.0), 16), "ink": MUTED}
		"seg":
			d = {"normal": _box(Color(1, 1, 1, 0.07), 14, EDGE, 1), "hover": _box(Color(1, 1, 1, 0.16), 14, Color(1, 1, 1, 0.3), 1),
					"pressed": _box(TEAL, 14, Color(1, 1, 1, 0.5), 1), "focus": _box(Color(1, 1, 1, 0.16), 14, Color(1, 1, 1, 0.7), 2),
					"disabled": _box(Color(1, 1, 1, 0.04), 14), "ink": INK}
		_:
			d = {"normal": _box(Color(1, 1, 1, 0.08), 16, EDGE, 1), "hover": _box(Color(1, 1, 1, 0.17), 16, Color(AMBER.r, AMBER.g, AMBER.b, 0.8), 2, 8),
					"pressed": _box(Color(1, 1, 1, 0.26), 16), "focus": _box(Color(1, 1, 1, 0.17), 16, Color(1, 1, 1, 0.7), 2),
					"disabled": _box(Color(1, 1, 1, 0.04), 16), "ink": INK}
	_styles[kind] = d
	return d


func _label(text: String, font_size: int, color := INK, parent: Node = null, pos := Vector2.ZERO, width := 0.0) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.position = pos
	if width > 0.0:
		l.size = Vector2(width, font_size * 1.5)
	if parent != null:
		parent.add_child(l)
	return l


func _panel(rect: Rect2, radius := 28, fill := GLASS, parent: Node = null) -> Panel:
	var p := Panel.new()
	p.position = rect.position
	p.size = rect.size
	p.add_theme_stylebox_override("panel", _box(fill, radius, EDGE, 1, 18))
	if parent != null:
		parent.add_child(p)
	return p


func _button(text: String, kind: String, rect: Rect2, parent: Node = null, font_size := 24) -> Button:
	var b := Button.new()
	b.text = text
	b.position = rect.position
	b.size = rect.size
	b.custom_minimum_size = rect.size
	b.focus_mode = Control.FOCUS_NONE if vr else Control.FOCUS_ALL
	b.add_theme_font_size_override("font_size", font_size)
	var st := _kind_styles(kind)
	for k in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(k, st[k])
	var ink: Color = st["ink"]
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(k, ink if kind != "default" else INK)
	b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.3))
	b.pivot_offset = rect.size * 0.5
	b.resized.connect(func() -> void: b.pivot_offset = b.size * 0.5)
	b.mouse_entered.connect(_hover.bind(b))
	b.mouse_exited.connect(_unhover.bind(b))
	b.pressed.connect(func() -> void: sfx.emit("back" if kind == "ghost" else "click"))
	if parent != null:
		parent.add_child(b)
	return b


## Room on the left of a button for an icon.
func _pad_left(b: Button, px: float) -> void:
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	for k in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
		var base := b.get_theme_stylebox(k) as StyleBoxFlat
		if base == null:
			continue
		var st := base.duplicate() as StyleBoxFlat
		st.content_margin_left = px
		b.add_theme_stylebox_override(k, st)


func _hover(b: Control) -> void:
	if b is Button and (b as Button).disabled:
		return
	sfx.emit("tick")
	var t := create_tween()
	t.tween_property(b, "scale", Vector2(1.03, 1.03), 0.12).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _unhover(b: Control) -> void:
	var t := create_tween()
	t.tween_property(b, "scale", Vector2.ONE, 0.15).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _icon(kind: String, color: Color, center: Vector2, parent: Node, px := 28.0) -> Control:
	var ic := Icon.new(kind, color)
	ic.size = Vector2(px, px)
	ic.position = center - ic.size * 0.5
	parent.add_child(ic)
	return ic


## Row of toggle buttons of which exactly one is down.
func _segmented(options: Array, index: int, rect: Rect2, parent: Node, callback: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.position = rect.position
	row.size = rect.size
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)
	var group := ButtonGroup.new()
	var st := _kind_styles("seg")
	for i in options.size():
		var b := Button.new()
		b.text = str(options[i])
		b.toggle_mode = true
		b.button_group = group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, rect.size.y)
		b.focus_mode = Control.FOCUS_NONE if vr else Control.FOCUS_ALL
		b.add_theme_font_size_override("font_size", 21)
		for k in ["normal", "hover", "pressed", "focus", "disabled"]:
			b.add_theme_stylebox_override(k, st[k])
			b.add_theme_stylebox_override("hover_pressed", st["pressed"])
		for k in ["font_color", "font_hover_color", "font_focus_color"]:
			b.add_theme_color_override(k, INK)
		for k in ["font_pressed_color", "font_hover_pressed_color"]:
			b.add_theme_color_override(k, Color(0.03, 0.13, 0.11))
		b.button_pressed = i == index
		b.mouse_entered.connect(func() -> void: sfx.emit("tick"))
		b.toggled.connect(func(on: bool) -> void:
			if on:
				sfx.emit("click")
				callback.call(i))
		row.add_child(b)
	return row


func _slider(rect: Rect2, parent: Node, low: float, high: float, value: float, callback: Callable) -> HSlider:
	var s := HSlider.new()
	s.position = rect.position
	s.size = rect.size
	s.min_value = low
	s.max_value = high
	s.step = (high - low) / 100.0
	s.value = value
	s.focus_mode = Control.FOCUS_NONE if vr else Control.FOCUS_ALL
	var track := _box(Color(1, 1, 1, 0.14), 8)
	track.content_margin_top = 6
	track.content_margin_bottom = 6
	var fill := _box(AMBER, 8)
	fill.content_margin_top = 6
	fill.content_margin_bottom = 6
	s.add_theme_stylebox_override("slider", track)
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill)
	s.add_theme_icon_override("grabber", _knob(false))
	s.add_theme_icon_override("grabber_highlight", _knob(true))
	s.add_theme_icon_override("grabber_disabled", _knob(false))
	s.value_changed.connect(func(v: float) -> void: callback.call(v))
	s.drag_started.connect(func() -> void: sfx.emit("tick"))
	parent.add_child(s)
	return s


static func _knob(hot: bool) -> Texture2D:
	var img := Image.create(40, 40, false, Image.FORMAT_RGBA8)
	var c := Vector2(19.5, 19.5)
	for y in 40:
		for x in 40:
			var d := Vector2(x, y).distance_to(c)
			var a := clampf(19.0 - d, 0.0, 1.0)
			if a > 0.0:
				var col := Color(1, 1, 1) if hot else Color(1, 0.86, 0.6)
				if d > 15.5:
					col = Color(0.8, 0.5, 0.1)
				img.set_pixel(x, y, Color(col.r, col.g, col.b, a))
	return ImageTexture.create_from_image(img)


func _toggle(rect: Rect2, parent: Node, on: bool, callback: Callable) -> Button:
	var b := _button("Вкл" if on else "Выкл", "seg", rect, parent, 21)
	b.toggle_mode = true
	b.button_pressed = on
	b.pivot_offset = rect.size * 0.5
	for k in ["font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(k, Color(0.03, 0.13, 0.11))
	b.add_theme_stylebox_override("hover_pressed", _kind_styles("seg")["pressed"])
	b.toggled.connect(func(v: bool) -> void:
		b.text = "Вкл" if v else "Выкл"
		callback.call(v))
	return b


func _line_edit(rect: Rect2, parent: Node, text: String, hint: String, numeric := false) -> LineEdit:
	var e := LineEdit.new()
	e.position = rect.position
	e.size = rect.size
	e.text = text
	e.placeholder_text = hint
	e.max_length = 24
	e.editable = not vr
	e.focus_mode = Control.FOCUS_NONE if vr else Control.FOCUS_ALL
	e.add_theme_font_size_override("font_size", 24)
	e.add_theme_color_override("font_color", INK)
	e.add_theme_color_override("font_uneditable_color", INK)
	e.add_theme_color_override("font_placeholder_color", Color(1, 1, 1, 0.35))
	e.add_theme_color_override("caret_color", AMBER)
	e.add_theme_color_override("selection_color", Color(AMBER.r, AMBER.g, AMBER.b, 0.35))
	e.add_theme_stylebox_override("normal", _box(Color(0, 0, 0, 0.35), 14, EDGE, 1))
	e.add_theme_stylebox_override("focus", _box(Color(0, 0, 0, 0.45), 14, AMBER, 2))
	e.add_theme_stylebox_override("read_only", _box(Color(0, 0, 0, 0.35), 14, EDGE, 1))
	e.mouse_entered.connect(func() -> void: sfx.emit("tick"))
	parent.add_child(e)
	return e


# ---------------------------------------------------------------- building the screens

func _build_all() -> void:
	for s in [Screen.SPLASH, Screen.MAIN, Screen.WORLDS, Screen.CREATE, Screen.SETTINGS, Screen.PAUSE, Screen.LOADING]:
		var c := Control.new()
		c.name = Screen.keys()[s].capitalize()
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.size = Vector2(W, H)
		c.visible = false
		add_child(c)
		_roots[s] = c
	_build_splash(_roots[Screen.SPLASH])
	_build_main(_roots[Screen.MAIN])
	_build_worlds(_roots[Screen.WORLDS])
	_build_create(_roots[Screen.CREATE])
	_build_settings(_roots[Screen.SETTINGS])
	_build_pause(_roots[Screen.PAUSE])
	_build_loading(_roots[Screen.LOADING])
	_fade = ColorRect.new()
	_fade.color = Color.BLACK
	_fade.size = Vector2(W, H)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.visible = false
	add_child(_fade)


func _build_main(root: Control) -> void:
	_panel(Rect2(48, 36, 500, 650), 32, GLASS, root)
	_label("GORILLA", 84, INK, root, Vector2(92, 58))
	_label("PLANET", 84, AMBER, root, Vector2(92, 140))
	_label(TAGLINE, 17, MUTED, root, Vector2(96, 240))
	var line := ColorRect.new()
	line.color = Color(AMBER.r, AMBER.g, AMBER.b, 0.7)
	line.position = Vector2(96, 276)
	line.size = Vector2(64, 3)
	root.add_child(line)
	var y := 306.0
	var cont := _button("", "primary", Rect2(92, y, 412, 76), root)
	_continue_title = _label("Продолжить", 28, Color(0.14, 0.08, 0.01), cont, Vector2(70, 9))
	_continue_sub = _label("", 17, Color(0.3, 0.18, 0.03), cont, Vector2(70, 43))
	_icon("play", Color(0.14, 0.08, 0.01), Vector2(36, 38), cont, 32)
	cont.pressed.connect(_on_continue)
	y += 90.0
	var wb := _button("Мои миры", "default", Rect2(92, y, 412, 58), root)
	_icon("globe", INK, Vector2(36, 29), wb)
	_pad_left(wb, 70)
	_worlds_badge = _label("", 18, Color(0.03, 0.13, 0.11), wb, Vector2(352, 14), 40.0)
	_worlds_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wb.pressed.connect(func() -> void: go(Screen.WORLDS))
	y += 70.0
	var cb := _button("Создать мир", "default", Rect2(92, y, 412, 58), root)
	_pad_left(cb, 70)
	_icon("plus", INK, Vector2(36, 29), cb)
	cb.pressed.connect(func() -> void: go(Screen.CREATE))
	y += 70.0
	var sb := _button("Настройки", "default", Rect2(92, y, 412, 58), root)
	_pad_left(sb, 70)
	_icon("gear", INK, Vector2(36, 29), sb)
	sb.pressed.connect(func() -> void:
		_return_to = Screen.MAIN
		go(Screen.SETTINGS))
	y += 70.0
	var qb := _button("Выход", "ghost", Rect2(92, y, 412, 52), root)
	_pad_left(qb, 70)
	_icon("exit", MUTED, Vector2(36, 26), qb)
	qb.pressed.connect(func() -> void: quit_game.emit())
	_label("Oculus Quest 2 · Godot 4", 15, Color(1, 1, 1, 0.35), root, Vector2(96, 662))


func _on_continue() -> void:
	if worlds.is_empty():
		go(Screen.CREATE)
	else:
		play_world.emit(worlds[0])


func _build_worlds(root: Control) -> void:
	_panel(Rect2(48, 36, 740, 650), 32, GLASS, root)
	_label("Мои миры", 44, INK, root, Vector2(92, 54))
	var back := _button("Назад", "ghost", Rect2(92, 616, 170, 52), root, 22)
	_icon("back", MUTED, Vector2(34, 26), back, 24)
	_pad_left(back, 56)
	back.pressed.connect(func() -> void: go(Screen.MAIN))
	var add := _button("Создать новый", "primary", Rect2(560, 614, 200, 54), root, 21)
	add.pressed.connect(func() -> void: go(Screen.CREATE))
	var sc := ScrollContainer.new()
	sc.position = Vector2(80, 124)
	sc.size = Vector2(692, 476)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	root.add_child(sc)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 12)
	_list.custom_minimum_size = Vector2(668, 0)
	sc.add_child(_list)
	_worlds_empty = Control.new()
	_worlds_empty.position = Vector2(80, 230)
	_worlds_empty.size = Vector2(692, 200)
	_worlds_empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_worlds_empty)
	var l := _label("Миров пока нет", 32, INK, _worlds_empty, Vector2(0, 20), 692.0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var l2 := _label("Создай первый — он появится здесь", 20, MUTED, _worlds_empty, Vector2(0, 74), 692.0)
	l2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _fill_worlds() -> void:
	for c in _list.get_children():
		c.queue_free()
	_worlds_empty.visible = worlds.is_empty()
	for w in worlds:
		_list.add_child(_world_card(w))


func _world_card(w: WorldInfo) -> Control:
	var card := Panel.new()
	card.custom_minimum_size = Vector2(668, 140)
	card.add_theme_stylebox_override("panel", _box(Color(1, 1, 1, 0.07), 20, EDGE, 1))
	card.mouse_entered.connect(func() -> void:
		preview.emit(w.world_seed, w.land)
		card.add_theme_stylebox_override("panel", _box(Color(1, 1, 1, 0.13), 20, Color(AMBER.r, AMBER.g, AMBER.b, 0.7), 2)))
	card.mouse_exited.connect(func() -> void:
		card.add_theme_stylebox_override("panel", _box(Color(1, 1, 1, 0.07), 20, EDGE, 1)))
	var thumb := Thumb.new(w.world_seed, SaveStore.read_thumb(w))
	thumb.position = Vector2(16, 16)
	thumb.size = Vector2(192, 108)
	card.add_child(thumb)
	var title := _label(w.title, 28, INK, card, Vector2(228, 10), 420.0)
	title.clip_text = true
	var when := ("Играл: %s" % w.played_text()) if w.played > 0 else "Ещё не заходил"
	_label("%s  ·  в игре %s" % [when, w.playtime_text()], 17, MUTED, card, Vector2(228, 46), 420.0).clip_text = true
	var place := ("  ·  " + w.where) if w.where != "" else ""
	_label("сид %d  ·  %s%s" % [w.world_seed, WorldInfo.LAND_NAMES[w.land].to_lower(), place], 16, Color(1, 1, 1, 0.45), card, Vector2(228, 70), 420.0).clip_text = true
	var play := _button("Играть", "primary", Rect2(228, 96, 150, 36), card, 20)
	play.pressed.connect(func() -> void: play_world.emit(w))
	var del := _button("", "danger", Rect2(388, 96, 48, 36), card)
	_icon("trash", Color("ffd0d0"), Vector2(24, 18), del, 26)
	var sure := _button("Удалить", "danger", Rect2(388, 96, 130, 36), card, 20)
	var nope := _button("Отмена", "default", Rect2(526, 96, 120, 36), card, 20)
	sure.visible = false
	nope.visible = false
	del.pressed.connect(func() -> void:
		del.visible = false
		play.visible = false
		sure.visible = true
		nope.visible = true)
	nope.pressed.connect(func() -> void:
		del.visible = true
		play.visible = true
		sure.visible = false
		nope.visible = false)
	sure.pressed.connect(func() -> void:
		SaveStore.delete(w)
		sfx.emit("error")
		refresh_worlds())
	return card


func _build_create(root: Control) -> void:
	_panel(Rect2(48, 36, 690, 650), 32, GLASS, root)
	_label("Новый мир", 44, INK, root, Vector2(92, 54))
	var y := 130.0
	_label("Название", 17, MUTED, root, Vector2(96, y))
	_c_name = _line_edit(Rect2(92, y + 26, 536, 50), root, "", "Назови свой мир")
	_dice(root, Vector2(640, y + 26), func() -> void: _c_name.text = random_name())
	y += 90.0
	_label("Сид (число, по нему строится планета)", 17, MUTED, root, Vector2(96, y))
	_c_seed = _line_edit(Rect2(92, y + 26, 536, 50), root, "", "")
	_c_seed.text_changed.connect(_on_seed_text)
	_dice(root, Vector2(640, y + 26), func() -> void:
		_c_seed.text = str(_c_rng.randi_range(1, 999999))
		_push_preview(true))
	y += 90.0
	_label("Суша", 17, MUTED, root, Vector2(96, y))
	_segmented(WorldInfo.LAND_NAMES, _c_land, Rect2(92, y + 26, 600, 50), root, func(i: int) -> void:
		_c_land = i
		_push_preview(true))
	y += 90.0
	_label("Животные", 17, MUTED, root, Vector2(96, y))
	_segmented(WorldInfo.ANIMAL_NAMES, _c_animals, Rect2(92, y + 26, 600, 50), root, func(i: int) -> void: _c_animals = i)
	y += 90.0
	_label("Где начать", 17, MUTED, root, Vector2(96, y))
	var left := _button("", "default", Rect2(92, y + 26, 60, 50), root)
	_icon("arrow_l", INK, Vector2(30, 25), left, 24)
	var right := _button("", "default", Rect2(632, y + 26, 60, 50), root)
	_icon("arrow_r", INK, Vector2(30, 25), right, 24)
	_c_start_label = _label("", 24, INK, root, Vector2(162, y + 36), 460.0)
	_c_start_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.pressed.connect(func() -> void: _step_start(-1))
	right.pressed.connect(func() -> void: _step_start(1))
	var go_btn := _button("Создать и играть", "primary", Rect2(92, 616, 360, 54), root, 24)
	go_btn.pressed.connect(_on_create)
	var back := _button("Назад", "ghost", Rect2(472, 616, 160, 54), root, 22)
	back.pressed.connect(func() -> void: go(Screen.MAIN if worlds.is_empty() or _return_to != Screen.WORLDS else Screen.WORLDS))
	_step_start(0)


func _dice(root: Node, pos: Vector2, action: Callable) -> void:
	var b := _button("", "default", Rect2(pos, Vector2(56, 50)), root)
	_icon("dice", INK, Vector2(28, 25), b, 28)
	b.pressed.connect(func() -> void:
		sfx.emit("whoosh")
		action.call())
	b.tooltip_text = "Случайно"


func _step_start(dir: int) -> void:
	_c_start = posmod(_c_start + dir, WorldInfo.START_NAMES.size())
	_c_start_label.text = WorldInfo.START_NAMES[_c_start]


func _on_seed_text(t: String) -> void:
	var clean := ""
	for ch in t:
		if ch >= "0" and ch <= "9":
			clean += ch
	if clean != t:
		_c_seed.text = clean
		_c_seed.caret_column = clean.length()
	_push_preview(false)


func _seed_value() -> int:
	var t := _c_seed.text.strip_edges()
	return clampi(int(t), 1, 999999999) if t != "" else 1


func _push_preview(_now: bool) -> void:
	preview.emit(_seed_value(), _c_land)


func _on_create() -> void:
	var title := _c_name.text.strip_edges()
	if title == "":
		title = random_name()
	create_world.emit(title, _seed_value(), _c_land, _c_animals, _c_start)


func random_name() -> String:
	var noun: Array = NOUNS[_c_rng.randi() % NOUNS.size()]
	var adj: Array = ADJECTIVES[_c_rng.randi() % ADJECTIVES.size()]
	return "%s %s" % [adj[int(noun[1])], noun[0]]


## Fills the creation form with a fresh random world.
func reset_create() -> void:
	_c_name.text = random_name()
	_c_seed.text = str(_c_rng.randi_range(1, 999999))
	_push_preview(false)


func _build_settings(root: Control) -> void:
	_panel(Rect2(48, 36, 690, 650), 32, GLASS, root)
	_label("Настройки", 44, INK, root, Vector2(92, 54))
	var y := 140.0
	_label("Громкость", 22, INK, root, Vector2(96, y + 8))
	_volume_value = _label("%d%%" % roundi(Settings.volume * 100.0), 22, AMBER, root, Vector2(620, y + 8), 76.0)
	_volume_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_slider(Rect2(300, y + 6, 310, 36), root, 0.0, 1.0, Settings.volume, func(v: float) -> void:
		Settings.volume = v
		_volume_value.text = "%d%%" % roundi(v * 100.0)
		Settings.apply_audio()
		_settings_saved())
	y += 70.0
	_label("Графика", 22, INK, root, Vector2(96, y + 8))
	_segmented(["Авто", "Низкая", "Средняя", "Высокая"], Settings.quality + 1, Rect2(280, y, 424, 48), root, func(i: int) -> void:
		Settings.quality = i - 1
		_settings_saved())
	y += 70.0
	_label("Поворот", 22, INK, root, Vector2(96, y + 8))
	_segmented(["Рывками", "Плавно"], 0 if Settings.snap_turn else 1, Rect2(280, y, 424, 48), root, func(i: int) -> void:
		Settings.snap_turn = i == 0
		_settings_saved())
	y += 70.0
	if not vr:
		_label("Мышь", 22, INK, root, Vector2(96, y + 8))
		_mouse_value = _label("%.1f×" % Settings.mouse, 22, AMBER, root, Vector2(620, y + 8), 76.0)
		_mouse_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_slider(Rect2(300, y + 6, 310, 36), root, 0.3, 3.0, Settings.mouse, func(v: float) -> void:
			Settings.mouse = v
			_mouse_value.text = "%.1f×" % v
			_settings_saved())
		y += 70.0
	_label("Автосохранение", 22, INK, root, Vector2(96, y + 8))
	_toggle(Rect2(300, y, 150, 48), root, Settings.autosave, func(v: bool) -> void:
		Settings.autosave = v
		_settings_saved())
	y += 70.0
	_label("Подсказки", 22, INK, root, Vector2(96, y + 8))
	_toggle(Rect2(300, y, 150, 48), root, Settings.tips, func(v: bool) -> void:
		Settings.tips = v
		_settings_saved())
	var done := _button("Готово", "primary", Rect2(92, 616, 220, 54), root)
	done.pressed.connect(func() -> void: go(_return_to))


func _settings_saved() -> void:
	Settings.save_all()
	settings_changed.emit()


func _build_pause(root: Control) -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.02, 0.05, 0.0 if vr else 0.55)
	dim.size = Vector2(W, H)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(dim)
	_panel(Rect2(380, 70, 520, 580), 32, Color(0.035, 0.05, 0.085, 0.86), root)
	_label("Пауза", 52, INK, root, Vector2(380, 92), 520.0).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_title = _label("", 26, AMBER, root, Vector2(400, 164), 480.0)
	_pause_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_title.clip_text = true
	_pause_sub = _label("", 17, MUTED, root, Vector2(400, 202), 480.0)
	_pause_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var y := 256.0
	var cont := _button("Продолжить", "primary", Rect2(430, y, 420, 64), root, 26)
	cont.pressed.connect(func() -> void: resume_game.emit())
	y += 78.0
	_save_button = _button("Сохранить мир", "default", Rect2(430, y, 420, 58), root)
	_save_icon = _icon("save", INK, Vector2(36, 29), _save_button)
	_pad_left(_save_button, 70)
	_save_button.pressed.connect(func() -> void: save_game.emit())
	y += 70.0
	var st := _button("Настройки", "default", Rect2(430, y, 420, 58), root)
	st.pressed.connect(func() -> void:
		_return_to = Screen.PAUSE
		go(Screen.SETTINGS))
	y += 70.0
	var ex := _button("В главное меню", "danger", Rect2(430, y, 420, 58), root)
	ex.pressed.connect(func() -> void: exit_to_menu.emit())


func _build_loading(root: Control) -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.02, 0.05, 0.0 if vr else 0.72)
	dim.size = Vector2(W, H)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(dim)
	_panel(Rect2(380, 230, 520, 260), 32, Color(0.035, 0.05, 0.085, 0.9), root)
	var sp := Spinner.new()
	sp.position = Vector2(608, 258)
	sp.size = Vector2(64, 64)
	root.add_child(sp)
	_loading_title = _label("Создаю мир…", 36, INK, root, Vector2(380, 336), 520.0)
	_loading_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading_sub = _label("", 20, MUTED, root, Vector2(400, 392), 480.0)
	_loading_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading_sub.clip_text = true


# ---------------------------------------------------------------- splash

func _build_splash(root: Control) -> void:
	_s_title = _label("GORILLA", 112, INK, root, Vector2(96, 110))
	_s_title2 = _label("PLANET", 112, AMBER, root, Vector2(96, 226))
	for l in [_s_title, _s_title2]:
		l.add_theme_constant_override("outline_size", 10)
		l.add_theme_color_override("font_outline_color", Color(0, 0.02, 0.06, 0.7))
		l.visible_ratio = 0.0
	var rule := ColorRect.new()
	rule.name = "Rule"
	rule.color = AMBER
	rule.position = Vector2(100, 372)
	rule.size = Vector2(0, 4)
	root.add_child(rule)
	_s_sub = _label(TAGLINE, 23, MUTED, root, Vector2(100, 392))
	_s_sub.modulate.a = 0.0
	_s_bar_bg = _panel(Rect2(100, 520, 420, 8), 4, Color(1, 1, 1, 0.12), root)
	_s_bar_bg.add_theme_stylebox_override("panel", _box(Color(1, 1, 1, 0.12), 4))
	_s_bar = ColorRect.new()
	_s_bar.color = AMBER
	_s_bar.position = Vector2(100, 520)
	_s_bar.size = Vector2(0, 8)
	root.add_child(_s_bar)
	_s_status = _label("", 18, MUTED, root, Vector2(100, 540))
	_s_prompt = _label("Нажми любую кнопку", 28, INK, root, Vector2(100, 506))
	_s_prompt.modulate.a = 0.0


func start_splash() -> void:
	_splash_t = 0.0
	_splash_ready = false
	if not vr:
		_fade.visible = true
		_fade.color.a = 1.0
	_begin_loading()
	_show_only(Screen.SPLASH)
	intro_changed.emit(0.0)


func skip_splash() -> void:
	if screen == Screen.SPLASH and _splash_ready:
		_finish_splash()


func _begin_loading() -> void:
	_load_paths.clear()
	if not preloaded.is_empty():
		_load_total = 0
		return
	for m in AssetList.MODELS:
		_load_paths.append("res://models/%s.glb" % m)
	for t in AssetList.TEXTURES:
		_load_paths.append("res://textures/%s" % t)
	_load_total = _load_paths.size()
	for p in _load_paths:
		if ResourceLoader.exists(p):
			ResourceLoader.load_threaded_request(p)
	_loading = true


func _poll_loading() -> void:
	if not _loading:
		return
	var i := 0
	while i < _load_paths.size():
		var p := _load_paths[i]
		var st := ResourceLoader.load_threaded_get_status(p)
		if st == ResourceLoader.THREAD_LOAD_LOADED:
			preloaded.append(ResourceLoader.load_threaded_get(p))
			_load_paths.remove_at(i)
		elif st == ResourceLoader.THREAD_LOAD_FAILED or st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			_load_paths.remove_at(i)
		else:
			i += 1
	if _load_paths.is_empty():
		_loading = false


func _process(delta: float) -> void:
	if screen == Screen.SPLASH:
		_splash_step(delta)
	if _saved_flash > 0.0:
		_saved_flash -= delta
		if _saved_flash <= 0.0 and _save_button != null:
			_save_button.text = "Сохранить мир"
			(_save_icon as Icon).kind = "save"
			_save_icon.queue_redraw()


var _saved_flash := 0.0


func _splash_step(delta: float) -> void:
	_splash_t += delta
	var t := _splash_t
	_poll_loading()
	if not vr:
		_fade.color.a = clampf(1.0 - t / 0.9, 0.0, 1.0)
		_fade.visible = _fade.color.a > 0.001
	intro_changed.emit(smoothstep(0.0, 1.0, clampf((t - 0.35) / 2.6, 0.0, 1.0)))
	_s_title.visible_ratio = clampf((t - 1.4) / 0.8, 0.0, 1.0)
	_s_title2.visible_ratio = clampf((t - 2.2) / 0.8, 0.0, 1.0)
	var rule := _roots[Screen.SPLASH].get_node("Rule") as ColorRect
	rule.size.x = 220.0 * smoothstep(0.0, 1.0, clampf((t - 2.9) / 0.7, 0.0, 1.0))
	_s_sub.modulate.a = clampf((t - 3.1) / 0.9, 0.0, 1.0)
	var done_frac := 1.0 if _load_total == 0 else 1.0 - float(_load_paths.size()) / float(_load_total)
	var shown := lerpf(_s_bar.size.x / 420.0, done_frac, 1.0 - exp(-8.0 * delta))
	var bar_on := clampf((t - 2.2) / 0.5, 0.0, 1.0)
	if not _splash_ready:
		_s_bar.size.x = 420.0 * shown
		_s_bar.modulate.a = bar_on
		_s_bar_bg.modulate.a = bar_on
		_s_status.modulate.a = bar_on
		_s_status.text = "Загрузка мира… %d%%" % roundi(shown * 100.0)
		if t > 4.3 and not _loading and shown > 0.985:
			_splash_ready = true
			_s_bar.visible = false
			_s_bar_bg.visible = false
			_s_status.visible = false
	else:
		_s_prompt.modulate.a = 0.55 + 0.45 * sin(t * 3.2) if t > 0.0 else 0.0
		if t > 14.0:
			_finish_splash()


func _finish_splash() -> void:
	if screen != Screen.SPLASH:
		return
	_splash_ready = false
	_fade.visible = false
	sfx.emit("confirm")
	splash_finished.emit()


# ---------------------------------------------------------------- moving between screens

var _tweens := {}


func _show_only(s: Screen) -> void:
	for k in _roots:
		var c: Control = _roots[k]
		c.visible = k == s
		c.modulate.a = 1.0
		c.position = Vector2.ZERO
	screen = s


func go(s: Screen) -> void:
	if s == screen:
		return
	var old: Control = _roots.get(screen)
	var fresh: Control = _roots[s]
	var from := screen
	screen = s
	match s:
		Screen.WORLDS:
			refresh_worlds()
			if not worlds.is_empty():
				preview.emit(worlds[0].world_seed, worlds[0].land)
		Screen.CREATE:
			if _c_name.text == "":
				reset_create()
			else:
				_push_preview(true)
		Screen.MAIN:
			refresh_worlds()
			_preview_main()
	if _tweens.has(s) and _tweens[s] != null:
		(_tweens[s] as Tween).kill()
	fresh.visible = true
	fresh.modulate.a = 0.0
	fresh.position = Vector2(-26.0 if s != Screen.PAUSE else 0.0, 0.0)
	var t := create_tween().set_parallel(true)
	t.tween_property(fresh, "modulate:a", 1.0, 0.26)
	t.tween_property(fresh, "position:x", 0.0, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tweens[s] = t
	if old != null and from != Screen.NONE:
		if _tweens.has(from) and _tweens[from] != null:
			(_tweens[from] as Tween).kill()
		var o := create_tween()
		o.tween_property(old, "modulate:a", 0.0, 0.12)
		o.tween_callback(func() -> void:
			if screen != from:
				old.visible = false)
		_tweens[from] = o
	_focus_first(fresh)


func _focus_first(root: Control) -> void:
	if vr:
		return
	for c in root.get_children():
		if c is Button and (c as Button).visible and not (c as Button).disabled:
			(c as Button).grab_focus.call_deferred()
			return


func _preview_main() -> void:
	if worlds.is_empty():
		preview.emit(4217, 1)
	else:
		preview.emit(worlds[0].world_seed, worlds[0].land)


func refresh_worlds() -> void:
	worlds = SaveStore.list()
	if _list != null:
		_fill_worlds()
	if _worlds_badge != null:
		_worlds_badge.text = str(worlds.size()) if not worlds.is_empty() else ""
	if _continue_title != null:
		if worlds.is_empty():
			_continue_title.text = "Новая игра"
			_continue_sub.text = "Создай свой первый мир"
		else:
			_continue_title.text = "Продолжить"
			_continue_sub.text = "%s · %s" % [worlds[0].title, worlds[0].playtime_text()]
		_continue_sub.size = Vector2(330, 24)
		_continue_sub.clip_text = true


func show_main() -> void:
	refresh_worlds()
	_preview_main()
	_show_only(Screen.NONE)
	screen = Screen.NONE
	go(Screen.MAIN)


func show_pause(info: WorldInfo) -> void:
	pause_info = info
	_pause_title.text = info.title
	_pause_sub.text = "В игре: %s · сид %d" % [info.playtime_text(), info.world_seed]
	_show_only(Screen.NONE)
	screen = Screen.NONE
	go(Screen.PAUSE)


func show_loading(title: String, sub := "") -> void:
	_loading_title.text = title
	_loading_sub.text = sub
	_show_only(Screen.LOADING)


func hide_all() -> void:
	_show_only(Screen.NONE)
	for k in _roots:
		(_roots[k] as Control).visible = false


func flash_saved() -> void:
	if _save_button == null:
		return
	_save_button.text = "Сохранено"
	_save_icon.visible = true
	(_save_icon as Icon).kind = "check"
	_save_icon.queue_redraw()
	_saved_flash = 1.8
	sfx.emit("confirm")


func back() -> void:
	match screen:
		Screen.SETTINGS:
			go(_return_to)
		Screen.WORLDS, Screen.CREATE:
			go(Screen.MAIN)
		Screen.PAUSE:
			resume_game.emit()


func _input(event: InputEvent) -> void:
	if screen == Screen.SPLASH:
		if _splash_ready and event.is_pressed() and not event.is_echo() and (event is InputEventKey or event is InputEventMouseButton
				or event is InputEventJoypadButton or event is InputEventScreenTouch):
			_finish_splash()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel") and screen != Screen.NONE and screen != Screen.LOADING and screen != Screen.MAIN:
		back()
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- drawn parts

## Small pictures drawn with lines, so the menu needs no image files.
class Icon extends Control:
	var kind := "dice"
	var color := Color.WHITE

	func _init(k := "dice", c := Color.WHITE) -> void:
		kind = k
		color = c
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var u := minf(size.x, size.y) / 28.0
		var c := size * 0.5
		var w := 2.4 * u
		match kind:
			"dice":
				var box := StyleBoxFlat.new()
				box.draw_center = false
				box.set_border_width_all(maxi(2, roundi(2.2 * u)))
				box.border_color = color
				box.set_corner_radius_all(maxi(3, roundi(5 * u)))
				box.anti_aliasing = true
				draw_style_box(box, Rect2(c - Vector2(11, 11) * u, Vector2(22, 22) * u))
				for p in [Vector2(-5, -5), Vector2(5, -5), Vector2(0, 0), Vector2(-5, 5), Vector2(5, 5)]:
					draw_circle(c + p * u, 2.0 * u, color)
			"trash":
				draw_line(c + Vector2(-10, -7) * u, c + Vector2(10, -7) * u, color, w, true)
				draw_polyline(PackedVector2Array([c + Vector2(-4, -7) * u, c + Vector2(-4, -11) * u, c + Vector2(4, -11) * u, c + Vector2(4, -7) * u]), color, w, true)
				draw_polyline(PackedVector2Array([c + Vector2(-7.5, -4) * u, c + Vector2(-6.2, 10) * u, c + Vector2(6.2, 10) * u, c + Vector2(7.5, -4) * u]), color, w, true)
				draw_line(c + Vector2(-2.5, -1) * u, c + Vector2(-2.5, 7) * u, color, 1.8 * u, true)
				draw_line(c + Vector2(2.5, -1) * u, c + Vector2(2.5, 7) * u, color, 1.8 * u, true)
			"play":
				draw_colored_polygon(PackedVector2Array([c + Vector2(-7, -10) * u, c + Vector2(11, 0) * u, c + Vector2(-7, 10) * u]), color)
			"plus":
				draw_line(c + Vector2(-9, 0) * u, c + Vector2(9, 0) * u, color, w * 1.2, true)
				draw_line(c + Vector2(0, -9) * u, c + Vector2(0, 9) * u, color, w * 1.2, true)
			"gear":
				draw_arc(c, 6.5 * u, 0.0, TAU, 32, color, w, true)
				for i in 8:
					var a := TAU * i / 8.0
					draw_line(c + Vector2.from_angle(a) * 9.0 * u, c + Vector2.from_angle(a) * 12.0 * u, color, 3.4 * u, true)
				draw_circle(c, 2.4 * u, color)
			"globe":
				draw_arc(c, 11 * u, 0.0, TAU, 40, color, w, true)
				draw_line(c + Vector2(-11, 0) * u, c + Vector2(11, 0) * u, color, 1.8 * u, true)
				var pts := PackedVector2Array()
				for i in 25:
					var a := TAU * i / 24.0
					pts.append(c + Vector2(cos(a) * 5.0, sin(a) * 11.0) * u)
				draw_polyline(pts, color, 1.8 * u, true)
			"exit":
				draw_polyline(PackedVector2Array([c + Vector2(-2, -10) * u, c + Vector2(-10, -10) * u, c + Vector2(-10, 10) * u, c + Vector2(-2, 10) * u]), color, w, true)
				draw_line(c + Vector2(-3, 0) * u, c + Vector2(10, 0) * u, color, w, true)
				draw_polyline(PackedVector2Array([c + Vector2(5, -5) * u, c + Vector2(10, 0) * u, c + Vector2(5, 5) * u]), color, w, true)
			"save":
				var box2 := StyleBoxFlat.new()
				box2.draw_center = false
				box2.set_border_width_all(maxi(2, roundi(2.2 * u)))
				box2.border_color = color
				box2.set_corner_radius_all(maxi(2, roundi(3 * u)))
				box2.anti_aliasing = true
				draw_style_box(box2, Rect2(c - Vector2(10, 10) * u, Vector2(20, 20) * u))
				draw_rect(Rect2(c + Vector2(-5, -10) * u, Vector2(10, 6) * u), color)
				draw_rect(Rect2(c + Vector2(-5, 2) * u, Vector2(10, 8) * u), color, false, 1.8 * u)
			"check":
				draw_polyline(PackedVector2Array([c + Vector2(-9, 1) * u, c + Vector2(-3, 8) * u, c + Vector2(10, -8) * u]), Color("7ff0c8"), w * 1.3, true)
			"back", "arrow_l":
				draw_polyline(PackedVector2Array([c + Vector2(4, -9) * u, c + Vector2(-5, 0) * u, c + Vector2(4, 9) * u]), color, w * 1.2, true)
			"arrow_r":
				draw_polyline(PackedVector2Array([c + Vector2(-4, -9) * u, c + Vector2(5, 0) * u, c + Vector2(-4, 9) * u]), color, w * 1.2, true)


## A picture of a world for the list: its saved view, or a drawn little planet when there is none yet.
class Thumb extends Control:
	var world_seed := 1
	var tex: Texture2D

	func _init(s := 1, t: Texture2D = null) -> void:
		world_seed = s
		tex = t
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		if tex != null:
			draw_texture_rect(tex, r, false)
		else:
			var hue := fmod(world_seed * 0.6180339, 1.0)
			var top := Color(0.02, 0.03, 0.08)
			var bottom := Color(0.06, 0.09, 0.2)
			draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, 0), r.end, Vector2(0, r.end.y)]),
					PackedColorArray([top, top, bottom, bottom]))
			for i in 14:
				var h := fmod(sin(world_seed * 12.9898 + i * 78.233) * 43758.5453, 1.0)
				var h2 := fmod(sin(world_seed * 4.1414 + i * 31.7) * 24634.6345, 1.0)
				draw_circle(Vector2(absf(h) * size.x, absf(h2) * size.y * 0.7), 1.0, Color(1, 1, 1, 0.6))
			var pc := Vector2(size.x * 0.5, size.y * 0.62)
			draw_circle(pc, 50.0, Color.from_hsv(fmod(hue + 0.55, 1.0), 0.65, 0.6))
			draw_circle(pc + Vector2(-12, -10), 22.0, Color.from_hsv(fmod(hue + 0.25, 1.0), 0.6, 0.55))
			draw_circle(pc + Vector2(20, 14), 14.0, Color.from_hsv(fmod(hue + 0.12, 1.0), 0.5, 0.62))
			draw_arc(pc, 51.0, 0.0, TAU, 48, Color(0.55, 0.75, 1.0, 0.55), 3.0, true)
		draw_rect(r, Color(1, 1, 1, 0.18), false, 1.0)


## A quarter of a ring that turns while something is loading.
class Spinner extends Control:
	func _ready() -> void:
		pivot_offset = size * 0.5

	func _process(delta: float) -> void:
		rotation += delta * 5.0

	func _draw() -> void:
		var c := size * 0.5
		draw_arc(c, 24.0, 0.0, TAU, 40, Color(1, 1, 1, 0.12), 5.0, true)
		draw_arc(c, 24.0, 0.0, PI * 0.6, 16, Color("ffb23e"), 5.0, true)
