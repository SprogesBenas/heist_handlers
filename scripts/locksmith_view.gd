extends CanvasLayer

var data
var list_box := VBoxContainer.new()
var window := PanelContainer.new()
var app_title := Label.new()
var reader_title := Label.new()
var reader_body := Label.new()
var current_app := ""
var token := 0

func setup(d) -> void:
	data = d
	layer = 0

	var bg := ColorRect.new()
	bg.color = Color(0.09, 0.13, 0.2)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	# --- door codes notepad on the left: he fills in the notes himself ---
	var pad := PanelContainer.new()
	pad.anchor_bottom = 1.0
	pad.offset_left = 20.0
	pad.offset_top = 60.0
	pad.offset_right = 450.0
	pad.offset_bottom = -20.0
	add_child(pad)
	var pad_box := VBoxContainer.new()
	pad_box.add_theme_constant_override("separation", 14)
	pad.add_child(pad_box)
	var pad_title := Label.new()
	pad_title.text = "DOOR CODES"
	pad_title.add_theme_font_size_override("font_size", 26)
	pad_box.add_child(pad_title)
	var intro := Label.new()
	intro.text = data.intro
	intro.add_theme_font_size_override("font_size", 16)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.custom_minimum_size = Vector2(390, 0)
	pad_box.add_child(intro)
	for id in data.order:
		var row := VBoxContainer.new()
		var head := Label.new()
		head.text = "%s    \"%s\"" % [data.codes[id], data.labels[id]]
		head.add_theme_font_size_override("font_size", 22)
		row.add_child(head)
		var note := LineEdit.new()
		note.placeholder_text = "whose code is it? which door?"
		note.add_theme_font_size_override("font_size", 18)
		note.custom_minimum_size = Vector2(390, 0)
		row.add_child(note)
		pad_box.add_child(row)

	# --- app icons (kept clear of the Runner feed in the top right) ---
	var bar := HBoxContainer.new()
	bar.anchor_right = 1.0
	bar.offset_left = 470.0
	bar.offset_top = 100.0
	bar.offset_right = -450.0
	bar.offset_bottom = 180.0
	bar.add_theme_constant_override("separation", 12)
	add_child(bar)
	for app in data.apps:
		var b := Button.new()
		b.text = app["name"]
		b.custom_minimum_size = Vector2(0, 70)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 22)
		b.pressed.connect(_open_app.bind(app["id"], app["name"]))
		bar.add_child(b)

	# --- app window: file list on the left, reader on the right ---
	window.anchor_right = 1.0
	window.anchor_bottom = 1.0
	window.offset_left = 470.0
	window.offset_top = 310.0
	window.offset_right = -20.0
	window.offset_bottom = -20.0
	window.visible = false
	add_child(window)
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 12)
	window.add_child(hbox)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(260, 0)
	hbox.add_child(left)
	app_title.add_theme_font_size_override("font_size", 22)
	left.add_child(app_title)
	var lscroll := ScrollContainer.new()
	lscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(lscroll)
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lscroll.add_child(list_box)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(right)
	reader_title.add_theme_font_size_override("font_size", 22)
	right.add_child(reader_title)
	var rscroll := ScrollContainer.new()
	rscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(rscroll)
	reader_body.add_theme_font_size_override("font_size", 20)
	reader_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reader_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reader_body.custom_minimum_size = Vector2(300, 0)
	rscroll.add_child(reader_body)

func _open_app(app_id: String, app_name: String) -> void:
	current_app = app_id
	token += 1
	window.visible = true
	app_title.text = app_name
	reader_title.text = ""
	reader_body.text = "Pick a file."
	_rebuild_list()

func _rebuild_list() -> void:
	for c in list_box.get_children():
		c.queue_free()
	for doc in data.docs:
		if doc["app"] != current_app:
			continue
		var b := Button.new()
		b.text = ("[read]  " if doc["read"] else "") + doc["title"]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size = Vector2(240, 0)
		b.add_theme_font_size_override("font_size", 16)
		b.pressed.connect(_open_doc.bind(doc))
		list_box.add_child(b)

func _open_doc(doc: Dictionary) -> void:
	token += 1
	var my_token := token
	reader_title.text = doc["title"]
	reader_body.text = "Opening..."
	await get_tree().create_timer(doc["delay"]).timeout
	if my_token != token or not is_inside_tree():
		return   # he clicked something else while this one was loading
	reader_body.text = doc["body"]
	doc["read"] = true
	_rebuild_list()
