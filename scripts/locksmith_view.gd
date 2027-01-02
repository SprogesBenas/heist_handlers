extends CanvasLayer

const DocView := preload("res://scripts/doc_view.gd")

var data
var list_box := VBoxContainer.new()
var window := PanelContainer.new()
var app_title := Label.new()
var reader_title := Label.new()
var reader_body := Label.new()
var reader_box := VBoxContainer.new()
var reader_scroll: ScrollContainer
var shown: Control      # the file being looked at, drawn by doc_view.gd
var current_app := ""
var search := LineEdit.new()
var token := 0

func setup(d) -> void:
	Net.desk_data.connect(_on_desk_data)
	data = d
	layer = 0

	var bg := ColorRect.new()
	bg.color = Color(0.09, 0.13, 0.2)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	# --- the doors on the left: he works out each door's code and keeps his own notes ---
	var pad := PanelContainer.new()
	pad.anchor_bottom = 1.0
	pad.offset_left = 20.0
	pad.offset_top = 60.0
	pad.offset_right = 450.0
	pad.offset_bottom = -20.0
	add_child(pad)
	var pad_scroll := ScrollContainer.new()
	pad_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pad.add_child(pad_scroll)
	var pad_box := VBoxContainer.new()
	pad_box.add_theme_constant_override("separation", 14)
	pad_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad_scroll.add_child(pad_box)
	var pad_title := Label.new()
	pad_title.text = "DOORS"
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
		var head := HBoxContainer.new()
		var swatch := ColorRect.new()
		swatch.color = data.colors.get(id, Color(0.6, 0.6, 0.6))
		swatch.custom_minimum_size = Vector2(18, 28)
		head.add_child(swatch)
		var name_label := Label.new()
		name_label.text = "  " + str(data.rooms[id])
		name_label.add_theme_font_size_override("font_size", 22)
		head.add_child(name_label)
		row.add_child(head)
		var note := LineEdit.new()
		note.placeholder_text = "the code, when you find it"
		_share_note(note)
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

	# --- search: lists every file, in every app, that contains the typed letters ---
	search.placeholder_text = "Search all files (try a room name)..."
	search.clear_button_enabled = true
	search.add_theme_font_size_override("font_size", 20)
	search.anchor_right = 1.0
	search.offset_left = 470.0
	search.offset_top = 200.0
	search.offset_right = -450.0
	search.offset_bottom = 244.0
	search.text_changed.connect(_on_search_changed)
	add_child(search)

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
	reader_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rscroll.add_child(reader_box)
	reader_box.add_child(reader_body)
	reader_scroll = rscroll

func _open_app(app_id: String, app_name: String) -> void:
	current_app = app_id
	search.text = ""
	token += 1
	window.visible = true
	app_title.text = app_name
	reader_title.text = ""
	_show_text("Pick a file.")
	_rebuild_list()

func _on_search_changed(_text: String) -> void:
	if search.text.strip_edges() != "":
		window.visible = true
	elif current_app == "":
		window.visible = false
	_rebuild_list()

func _app_name(app_id: String) -> String:
	for a in data.apps:
		if a["id"] == app_id:
			return a["name"]
	return app_id

# with a search typed: every file (any app) whose title or text contains it, ignoring capitals.
# without: the files of the open app.
func _rebuild_list() -> void:
	for c in list_box.get_children():
		c.queue_free()
	var q: String = search.text.strip_edges().to_lower()
	var found := 0
	for doc in data.docs:
		if q == "":
			if doc["app"] != current_app:
				continue
		elif (doc["title"] + "\n" + doc["body"]).to_lower().find(q) == -1:
			continue
		found += 1
		var b := Button.new()
		var prefix := "[%s]  " % _app_name(doc["app"]) if q != "" else ""
		b.text = prefix + ("[read]  " if doc["read"] else "") + doc["title"]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size = Vector2(240, 0)
		b.add_theme_font_size_override("font_size", 16)
		b.pressed.connect(_open_doc.bind(doc))
		list_box.add_child(b)
	if q != "":
		app_title.text = "Search: %d file%s" % [found, "" if found == 1 else "s"]
		if found == 0:
			var none := Label.new()
			none.text = "No file contains that."
			list_box.add_child(none)
	else:
		app_title.text = _app_name(current_app)

func _open_doc(doc: Dictionary) -> void:
	token += 1
	var my_token := token
	reader_title.text = doc["title"]
	_show_text("Opening...")
	await get_tree().create_timer(doc["delay"]).timeout
	if my_token != token or not is_inside_tree():
		return   # he clicked something else while this one was loading
	reader_body.visible = false
	shown = DocView.build(doc)
	reader_box.add_child(shown)
	doc["read"] = true
	_rebuild_list()

func _show_text(text: String) -> void:
	if is_instance_valid(shown):
		shown.queue_free()
	reader_scroll.scroll_vertical = 0
	reader_body.text = text
	reader_body.visible = true

# ---------- the notes under the doors are shared: the computer is used by whoever sits down ----------
var _notes: Array = []   # the note fields, in door order (the same on every machine)

func _share_note(field: LineEdit) -> void:
	var index := _notes.size()
	_notes.append(field)
	field.text_changed.connect(func(text: String): Net.send_desk_data("note", [index, text]))

func _on_desk_data(kind: String, data: Variant) -> void:
	if kind == "note" and data is Array and data.size() == 2 and int(data[0]) >= 0 and int(data[0]) < _notes.size():
		(_notes[int(data[0])] as LineEdit).text = str(data[1])
