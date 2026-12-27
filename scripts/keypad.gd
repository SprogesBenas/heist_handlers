extends CanvasLayer
# The keypad screen the Runner sees after pressing E at a wall keypad: a real keypad with the keys 0-9,
# DEL and ENTER. Click the keys, or type the digits, Backspace and Enter. Esc closes it.
# The keys that are part of this door's code look worn out, like on the wall keypad.

const PanelScript := preload("res://scripts/keypad_panel.gd")

signal submitted(door_id: int, code: String)
signal closed

var door_id := -1
var entry := ""
var notes := ""
var lock_time := 0.0
var title := Label.new()
var display := Label.new()
var info := Label.new()
var notes_label := Label.new()
var key_buttons := {}   # "0".."9" -> Button

func _ready() -> void:
	layer = 20
	# a full-screen layer that catches clicks, so clicking next to the keypad doesn't grab the mouse back
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.35)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(340, 0)
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	title.text = "DOOR KEYPAD"
	title.add_theme_font_size_override("font_size", 26)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	display.add_theme_font_size_override("font_size", 52)
	display.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.add_theme_font_size_override("font_size", 16)
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	notes_label.add_theme_font_size_override("font_size", 16)
	box.add_child(title)
	box.add_child(display)

	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	box.add_child(grid)
	for t in ["1", "2", "3", "4", "5", "6", "7", "8", "9", "DEL", "0", "ENTER"]:
		var b := Button.new()
		b.text = t
		b.custom_minimum_size = Vector2(100, 70)
		b.add_theme_font_size_override("font_size", 28 if t.length() == 1 else 20)
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_on_key.bind(t))
		grid.add_child(b)
		if t.is_valid_int():
			key_buttons[t] = b

	box.add_child(info)
	box.add_child(notes_label)
	visible = false

func open(id: int, worn: Array = []) -> void:
	door_id = id
	entry = ""
	lock_time = 0.0
	notes_label.text = notes
	notes_label.visible = notes != ""
	info.text = "Enter the 4-digit code. Esc to step back."
	info.modulate = Color.WHITE
	for t in key_buttons.keys():
		var is_worn: bool = worn.has(int(t))
		var b: Button = key_buttons[t]
		var sb := StyleBoxFlat.new()
		sb.bg_color = PanelScript.WORN_KEY if is_worn else PanelScript.CLEAN_KEY
		sb.set_corner_radius_all(6)
		for state in ["normal", "hover", "pressed"]:
			var s: StyleBoxFlat = sb.duplicate()
			if state == "hover":
				s.bg_color = s.bg_color.lightened(0.15)
			elif state == "pressed":
				s.bg_color = s.bg_color.darkened(0.25)
			b.add_theme_stylebox_override(state, s)
		var tc: Color = PanelScript.WORN_TEXT if is_worn else PanelScript.CLEAN_TEXT
		for c in ["font_color", "font_hover_color", "font_pressed_color"]:
			b.add_theme_color_override(c, tc)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	visible = true
	_refresh()

func close() -> void:
	visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	closed.emit()

# a wrong code: say so, but do NOT lock the keypad: the next code can be typed at once (the Runner is on the clock)
func show_wrong() -> void:
	lock_time = 0.0
	info.text = "WRONG CODE. Try the next one."
	info.modulate = Color(1, 0.3, 0.3)
	_refresh()

func _reset_info() -> void:
	if info.text.begins_with("WRONG"):
		info.text = "Enter the 4-digit code. Esc to step back."
		info.modulate = Color.WHITE

func _process(delta: float) -> void:
	lock_time = maxf(0.0, lock_time - delta)

func _on_key(t: String) -> void:
	if not visible or lock_time > 0.0:
		return
	if t == "DEL":
		_delete()
	elif t == "ENTER":
		_enter()
	elif entry.length() < 4:
		entry += t
		_reset_info()
		_refresh()

func _delete() -> void:
	entry = entry.substr(0, entry.length() - 1)
	_refresh()

func _enter() -> void:
	if entry.length() == 4:
		var code := entry
		entry = ""   # the entry is empty again at once: the next code can be typed while this one is being checked
		_refresh()
		submitted.emit(door_id, code)

func _input(event: InputEvent) -> void:
	if not visible or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	get_viewport().set_input_as_handled()
	var k: int = event.physical_keycode
	if Keys.is_back(event, true):
		close()
	elif lock_time > 0.0:
		return
	elif k == KEY_BACKSPACE:
		_delete()
	elif k == KEY_ENTER or k == KEY_KP_ENTER:
		_enter()
	elif event.unicode >= 48 and event.unicode <= 57 and entry.length() < 4:
		entry += char(event.unicode)
		_reset_info()
		_refresh()

func _refresh() -> void:
	var chars := PackedStringArray()
	for i in 4:
		chars.append(entry[i] if i < entry.length() else "_")
	display.text = " ".join(chars)
