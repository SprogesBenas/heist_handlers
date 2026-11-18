extends CanvasLayer

var data
var list := Label.new()

func setup(d) -> void:
	data = d
	layer = 0
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.06, 0.09)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var title := Label.new()
	title.text = "LOCKSMITH  -  door codes"
	title.add_theme_font_size_override("font_size", 30)
	title.position = Vector2(30, 60)
	add_child(title)
	list.add_theme_font_size_override("font_size", 24)
	list.position = Vector2(30, 120)
	add_child(list)
	var hint := Label.new()
	hint.text = "TESTING: press 1-4 to reveal more about a code (the fake desktop replaces this next)"
	hint.add_theme_font_size_override("font_size", 18)
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -36.0
	add_child(hint)
	_refresh()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var row := -1
		match event.physical_keycode:
			KEY_1: row = 0
			KEY_2: row = 1
			KEY_3: row = 2
			KEY_4: row = 3
		if row >= 0 and row < data.order.size():
			data.reveal(data.order[row])
			_refresh()

func _refresh() -> void:
	var lines := PackedStringArray()
	for i in data.order.size():
		var id: int = data.order[i]
		lines.append("[%d]  %s   %s" % [i + 1, data.codes[id], data.clue_text(id, data.levels[id])])
	list.text = "\n\n".join(lines)
