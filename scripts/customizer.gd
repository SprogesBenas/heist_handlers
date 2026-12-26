extends VBoxContainer
# The character customiser of the main menu: the same options as the wardrobe in the waiting room (torso colour, eyes, nose, mouth).
# It changes Net.my_shirt / Net.my_face (saved on this PC, sent to everybody when you are in a game), so the preview and the lobby follow.
# Tabs: Torso | Eyes | Nose | Mouth, then "Random face" and "Reset face".

const SHIRT_PRESETS := [
	Color(0.9, 0.1, 0.1), Color(1.0, 0.5, 0.05), Color(1.0, 0.85, 0.1), Color(0.2, 0.75, 0.25), Color(0.1, 0.75, 0.75),
	Color(0.235, 0.015, 0.906), Color(0.55, 0.2, 0.85), Color(1.0, 0.45, 0.7), Color(0.95, 0.95, 0.95), Color(0.5, 0.5, 0.52), Color(0.08, 0.08, 0.1),
]

signal shirt_changed(color: Color)

var _style_label := {}      # face key -> [Label, names]
var _sliders := {}          # face key -> HSlider
var _syncing := false
var _picker: ColorPickerButton
var _shirt_sent_at := 0.0

func _ready() -> void:
	add_theme_constant_override("separation", 10)
	var tabs := TabContainer.new()
	tabs.focus_mode = Control.FOCUS_NONE
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(tabs)
	_build_torso_tab(tabs)
	_add_face_tab(tabs, "Eyes", "eyes", FaceDecor.EYE_NAMES, [["eye_gap", "Spacing"], ["eye_y", "Height"], ["eye_size", "Size"]])
	_add_face_tab(tabs, "Nose", "nose", FaceDecor.NOSE_NAMES, [["nose_y", "Height"], ["nose_size", "Size"]])
	_add_face_tab(tabs, "Mouth", "mouth", FaceDecor.MOUTH_NAMES, [["mouth_y", "Height"], ["mouth_size", "Size"]])
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	add_child(row)
	row.add_child(_button("Random face", func(): _set_face(FaceDecor.random_face())))
	row.add_child(_button("Reset face", func(): _set_face(FaceDecor.default_face())))
	_sync()

func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(cb)
	return b

func _build_torso_tab(tabs: TabContainer) -> void:
	var tab := VBoxContainer.new()
	tab.name = "Torso"
	tab.add_theme_constant_override("separation", 10)
	tabs.add_child(tab)
	var sub := Label.new()
	sub.text = "Torso colour"
	tab.add_child(sub)
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	tab.add_child(grid)
	for c in SHIRT_PRESETS:
		var sw := Button.new()
		sw.custom_minimum_size = Vector2(38, 38)
		sw.focus_mode = Control.FOCUS_NONE
		var sb := StyleBoxFlat.new()
		sb.bg_color = c
		sb.set_border_width_all(2)
		sb.border_color = Color(0, 0, 0, 0.6)
		sb.set_corner_radius_all(6)
		for state in ["normal", "hover", "pressed"]:
			sw.add_theme_stylebox_override(state, sb)
		sw.pressed.connect(func(): _pick_shirt(c))
		grid.add_child(sw)
	var custom_row := HBoxContainer.new()
	custom_row.add_theme_constant_override("separation", 8)
	tab.add_child(custom_row)
	var custom := Label.new()
	custom.text = "Any colour:"
	custom_row.add_child(custom)
	_picker = ColorPickerButton.new()
	_picker.custom_minimum_size = Vector2(80, 30)
	_picker.focus_mode = Control.FOCUS_NONE
	_picker.edit_alpha = false
	_picker.color = Net.my_shirt
	_picker.color_changed.connect(func(c: Color):
		shirt_changed.emit(c)   # (you see it at once, it is saved at most ~8 times a second)
		var now := Time.get_ticks_msec() / 1000.0
		if now - _shirt_sent_at >= 0.12:
			_shirt_sent_at = now
			Net.set_my_shirt(c))
	_picker.popup_closed.connect(func(): _pick_shirt(_picker.color))
	custom_row.add_child(_picker)

func _pick_shirt(c: Color) -> void:
	Net.set_my_shirt(c)
	shirt_changed.emit(c)
	if _picker != null and _picker.color != c:
		_picker.color = c

func _add_face_tab(tabs: TabContainer, tab_name: String, style_key: String, names: Array, sliders: Array) -> void:
	var tab := VBoxContainer.new()
	tab.name = tab_name
	tab.add_theme_constant_override("separation", 10)
	tabs.add_child(tab)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	tab.add_child(row)
	var prev := Button.new()
	prev.text = "<"
	prev.custom_minimum_size = Vector2(44, 36)
	prev.focus_mode = Control.FOCUS_NONE
	prev.pressed.connect(func(): _step_style(style_key, -1, names.size()))
	row.add_child(prev)
	var lbl := Label.new()
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(lbl)
	var nxt := Button.new()
	nxt.text = ">"
	nxt.custom_minimum_size = Vector2(44, 36)
	nxt.focus_mode = Control.FOCUS_NONE
	nxt.pressed.connect(func(): _step_style(style_key, 1, names.size()))
	row.add_child(nxt)
	_style_label[style_key] = [lbl, names]
	for pair in sliders:
		var key: String = pair[0]
		var r: Vector2 = FaceDecor.RANGES[key]
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 8)
		tab.add_child(line)
		var nl := Label.new()
		nl.text = pair[1]
		nl.custom_minimum_size = Vector2(80, 0)
		line.add_child(nl)
		var sl := HSlider.new()
		sl.min_value = r.x
		sl.max_value = r.y
		sl.step = (r.y - r.x) / 200.0
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sl.focus_mode = Control.FOCUS_NONE
		sl.value_changed.connect(func(v: float): _change(key, v))
		line.add_child(sl)
		_sliders[key] = sl

func _change(key: String, value) -> void:
	if _syncing:
		return
	var f: Dictionary = Net.my_face.duplicate()
	f[key] = value
	Net.set_my_face(f)
	_sync()

func _step_style(key: String, step: int, count: int) -> void:
	_change(key, posmod(int(Net.my_face.get(key, 0)) + step, count))

func _set_face(f: Dictionary) -> void:
	Net.set_my_face(f)
	_sync()

func _sync() -> void:
	_syncing = true
	for key in _style_label:
		var pair: Array = _style_label[key]
		var names: Array = pair[1]
		var i := clampi(int(Net.my_face.get(key, 0)), 0, names.size() - 1)
		(pair[0] as Label).text = "%s  (%d/%d)" % [names[i], i + 1, names.size()]
	for key in _sliders:
		(_sliders[key] as HSlider).set_value_no_signal(float(Net.my_face.get(key, 0.0)))
	_syncing = false
