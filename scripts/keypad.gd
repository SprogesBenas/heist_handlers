extends CanvasLayer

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

func _ready() -> void:
	layer = 20
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(420, 0)
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	title.text = "DOOR KEYPAD"
	title.add_theme_font_size_override("font_size", 26)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	display.add_theme_font_size_override("font_size", 56)
	display.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.add_theme_font_size_override("font_size", 18)
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	notes_label.add_theme_font_size_override("font_size", 18)
	box.add_child(title)
	box.add_child(display)
	box.add_child(info)
	box.add_child(notes_label)
	visible = false

func open(id: int) -> void:
	door_id = id
	entry = ""
	lock_time = 0.0
	notes_label.text = notes
	notes_label.visible = notes != ""
	info.text = "Type the 4 digits, Enter to confirm, Esc to cancel"
	info.modulate = Color.WHITE
	visible = true
	_refresh()

func close() -> void:
	visible = false
	closed.emit()

func show_wrong() -> void:
	entry = ""
	lock_time = 1.0
	info.text = "WRONG CODE"
	info.modulate = Color(1, 0.3, 0.3)
	_refresh()

func _process(delta: float) -> void:
	lock_time = maxf(0.0, lock_time - delta)

func _input(event: InputEvent) -> void:
	if not visible or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	get_viewport().set_input_as_handled()
	var k: int = event.physical_keycode
	if k == KEY_ESCAPE:
		close()
	elif lock_time > 0.0:
		return
	elif k == KEY_BACKSPACE:
		entry = entry.substr(0, entry.length() - 1)
		_refresh()
	elif k == KEY_ENTER or k == KEY_KP_ENTER:
		if entry.length() == 4:
			lock_time = 1.0
			submitted.emit(door_id, entry)
	elif event.unicode >= 48 and event.unicode <= 57 and entry.length() < 4:
		entry += char(event.unicode)
		_refresh()

func _refresh() -> void:
	var chars := PackedStringArray()
	for i in 4:
		chars.append(entry[i] if i < entry.length() else "_")
	display.text = " ".join(chars)
