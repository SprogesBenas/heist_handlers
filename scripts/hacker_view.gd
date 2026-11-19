extends CanvasLayer
# The Hacker's screen: buttons only. He can't see the building. Every ability must be
# "charged" by solving an absurd captcha first; a button holds one charge at most, so he can
# solve captchas ahead of time and keep a button ready.

const ABILITIES := [
	{"name": "LIGHTS OUT", "info": "Kills the lights for a while", "needs_room": false},
	{"name": "OPEN DOOR", "info": "Unlocks and opens a door", "needs_room": true},
	{"name": "RING PHONE", "info": "A phone rings in a room, the guard goes to check", "needs_room": true},
]
const WORDS := ["BANANA", "OCTOPUS", "SPREADSHEET", "PLUMBING", "KAZOO", "WALRUS", "STAPLER", "CROISSANT", "TROMBONE", "ALGEBRA"]
const ABSURD := [
	"Your mouse movements are suspiciously smooth.",
	"Our records show you might be a very advanced toaster.",
	"Please confirm you are a human and not a human-shaped robot.",
	"This captcha was designed by a committee of squirrels.",
	"Robots are not allowed to open doors. Humans are. Allegedly.",
	"Fun fact: you have 3 seconds before the guard gets bored.",
]

var building
var rooms: Array = []
var charged := [false, false, false]
var buttons: Array = []
var status := Label.new()
var side_panel := PanelContainer.new()
var side_box := VBoxContainer.new()
var token := 0
var expected := ""
var answer_edit := LineEdit.new()
var result_label := Label.new()
var _main_vp: Viewport

func setup(b, room_list: Array) -> void:
	building = b
	rooms = room_list
	layer = 0
	_main_vp = get_viewport()
	_main_vp.disable_3d = true   # the Hacker sees nothing of the building

	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.07, 0.04)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var title := Label.new()
	title.text = "HACKER TERMINAL"
	title.add_theme_font_size_override("font_size", 30)
	title.position = Vector2(30, 90)
	add_child(title)
	status.add_theme_font_size_override("font_size", 20)
	status.position = Vector2(30, 135)
	add_child(status)

	var col := VBoxContainer.new()
	col.position = Vector2(30, 180)
	col.custom_minimum_size = Vector2(430, 0)
	col.add_theme_constant_override("separation", 14)
	add_child(col)
	for i in ABILITIES.size():
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(430, 100)
		btn.add_theme_font_size_override("font_size", 22)
		btn.pressed.connect(_on_ability.bind(i))
		col.add_child(btn)
		buttons.append(btn)

	side_panel.anchor_right = 1.0
	side_panel.anchor_bottom = 1.0
	side_panel.offset_left = 500.0
	side_panel.offset_top = 90.0
	side_panel.offset_right = -30.0
	side_panel.offset_bottom = -30.0
	side_panel.visible = false
	add_child(side_panel)
	side_box.add_theme_constant_override("separation", 14)
	side_panel.add_child(side_box)
	_refresh()

func _process(_delta: float) -> void:
	status.text = "Building lights: %s" % ("ON" if building.lights_on else "OFF")

func _refresh() -> void:
	for i in ABILITIES.size():
		var a: Dictionary = ABILITIES[i]
		var state := "READY  (click to use)" if charged[i] else "not charged  (click to solve a captcha)"
		buttons[i].text = "%s\n%s\n%s" % [a["name"], a["info"], state]
		buttons[i].modulate = Color(0.5, 1.0, 0.5) if charged[i] else Color.WHITE

func _clear_side() -> void:
	token += 1
	for c in side_box.get_children():
		c.queue_free()

func _on_ability(i: int) -> void:
	_clear_side()
	side_panel.visible = true
	if charged[i]:
		if ABILITIES[i]["needs_room"]:
			_show_picker(i)
		else:
			_use(i, 0)
	else:
		_start_captcha(i)

# ---------- using an ability ----------
func _show_picker(i: int) -> void:
	_label("%s: which room?" % ABILITIES[i]["name"], 26)
	_label("Ask the Runner what the plaque says.", 18)
	for r in rooms:
		var b := Button.new()
		b.text = r["name"]
		b.custom_minimum_size = Vector2(0, 56)
		b.add_theme_font_size_override("font_size", 22)
		b.pressed.connect(_use.bind(i, r["id"]))
		side_box.add_child(b)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(_close_side)
	side_box.add_child(cancel)

func _use(i: int, target: int) -> void:
	charged[i] = false
	building.request_hack(i + 1, target)
	_refresh()
	_clear_side()
	_label("%s sent!" % ABILITIES[i]["name"], 28)
	await get_tree().create_timer(1.5).timeout
	if is_inside_tree():
		_close_side()

func _close_side() -> void:
	_clear_side()
	side_panel.visible = false

func _label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side_box.add_child(l)
	return l

# ---------- the absurd captcha ----------
func _start_captcha(i: int) -> void:
	var my := token
	_label("ARE YOU HUMAN?  (charging %s)" % ABILITIES[i]["name"], 26)
	_label(ABSURD[randi() % ABSURD.size()], 18)
	var prompt := _label("", 22)
	var challenge := _label("", 48)
	answer_edit = LineEdit.new()
	answer_edit.add_theme_font_size_override("font_size", 28)
	answer_edit.text_submitted.connect(_on_submit.bind(i))
	side_box.add_child(answer_edit)
	result_label = _label("", 20)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(_close_side)
	side_box.add_child(cancel)

	match randi() % 3:
		0:
			var w: String = WORDS[randi() % WORDS.size()]
			var shown := ""
			for k in w.length():
				shown += (w[k] if randi() % 2 == 0 else w[k].to_lower()) + " "
			prompt.text = "Type this word BACKWARDS, in lowercase:"
			challenge.text = shown
			var rev := ""
			for k in range(w.length() - 1, -1, -1):
				rev += w[k]
			expected = rev.to_lower()
			answer_edit.grab_focus()
		1:
			var a := randi_range(3, 12)
			var b := randi_range(3, 12)
			var c := randi_range(2, 9)
			prompt.text = "Solve this. Yes, by hand:"
			challenge.text = "%d x %d - %d" % [a, b, c]
			expected = str(a * b - c)
			answer_edit.grab_focus()
		_:
			var n := "%05d" % randi_range(10000, 99999)
			prompt.text = "Memorize this number. You have 2 seconds."
			challenge.text = n
			expected = n
			answer_edit.editable = false
			await get_tree().create_timer(2.0).timeout
			if token != my:
				return   # the panel was closed or replaced while he was memorizing
			challenge.text = "?????"
			prompt.text = "Now type it."
			answer_edit.editable = true
			answer_edit.grab_focus()

func _on_submit(text: String, i: int) -> void:
	if text.strip_edges().to_lower() == expected.to_lower():
		charged[i] = true
		_refresh()
		_close_side()
	else:
		result_label.text = "Robot detected. Here's a new one."
		var my := token
		await get_tree().create_timer(0.8).timeout
		if is_inside_tree() and token == my:
			_clear_side()
			_start_captcha(i)

func _exit_tree() -> void:
	if is_instance_valid(_main_vp):
		_main_vp.disable_3d = false
