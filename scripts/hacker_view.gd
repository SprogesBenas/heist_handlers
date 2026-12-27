extends CanvasLayer
# The Hacker's screen: buttons only. He can't see the building. Every ability must be
# "charged" by solving an absurd captcha first; a button holds one charge at most, so he can
# solve captchas ahead of time and keep a button ready.

const ABILITIES := [
	{"name": "LIGHTS OUT", "info": "Kills the lights for 5 seconds", "kind": "instant"},
	{"name": "OPEN DOOR", "info": "Opens a door. Needs its code", "kind": "door", "mode": 1},
	{"name": "HOLD DOOR", "info": "Holds a door shut for 3 seconds. Needs its code", "kind": "door", "mode": 2},
	{"name": "RING PHONE", "info": "Call a number: the phone rings in its room", "kind": "phone"},
]
const MAX_LOG := 14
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
var charged := [false, false, false, false]
var buttons: Array = []
var status := Label.new()
var side_panel := PanelContainer.new()
var side_box := VBoxContainer.new()
var token := 0
var expected := ""
var answer_edit := LineEdit.new()
var result_label := Label.new()
var _main_vp: Viewport
var phones: Array = []                 # the phone numbers (he doesn't know which room is which)
var phone_label := Label.new()
var radio_box := VBoxContainer.new()   # the guard radio log, newest line on top
var code_edit := LineEdit.new()
var waiting_for := -1                  # the ability whose door code is being checked

func setup(b, room_list: Array) -> void:
	Net.desk_data.connect(_on_desk_data)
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
	col.position = Vector2(30, 175)
	col.custom_minimum_size = Vector2(430, 0)
	col.add_theme_constant_override("separation", 8)
	add_child(col)
	for i in ABILITIES.size():
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(430, 84)
		btn.add_theme_font_size_override("font_size", 22)
		btn.pressed.connect(_on_ability.bind(i))
		col.add_child(btn)
		buttons.append(btn)

	phone_label.add_theme_font_size_override("font_size", 18)
	phone_label.position = Vector2(30, 540)
	add_child(phone_label)

	side_panel.anchor_right = 1.0
	side_panel.anchor_bottom = 1.0
	side_panel.offset_left = 480.0
	side_panel.offset_top = 90.0
	side_panel.offset_right = -400.0
	side_panel.offset_bottom = -30.0
	side_panel.visible = false
	add_child(side_panel)
	side_box.add_theme_constant_override("separation", 14)
	side_panel.add_child(side_box)

	# the guard radio: every line the guards and the control room say
	var radio_panel := PanelContainer.new()
	radio_panel.anchor_left = 1.0
	radio_panel.anchor_right = 1.0
	radio_panel.anchor_bottom = 1.0
	radio_panel.offset_left = -380.0
	radio_panel.offset_right = -30.0
	radio_panel.offset_top = 90.0
	radio_panel.offset_bottom = -30.0
	add_child(radio_panel)
	var radio_col := VBoxContainer.new()
	radio_col.add_theme_constant_override("separation", 8)
	radio_panel.add_child(radio_col)
	var radio_title := Label.new()
	radio_title.text = "GUARD RADIO"
	radio_title.add_theme_font_size_override("font_size", 24)
	radio_col.add_child(radio_title)
	radio_box.add_theme_constant_override("separation", 8)
	radio_col.add_child(radio_box)
	var quiet := Label.new()
	quiet.name = "Quiet"
	quiet.text = "(quiet for now)"
	quiet.modulate = Color(1, 1, 1, 0.5)
	radio_box.add_child(quiet)
	building.radio_message.connect(_on_radio)
	building.hack_result.connect(_on_hack_result)
	_refresh()

# the computer is shared: a button charged by one Handler is charged for the next one too
func _on_desk_data(kind: String, data: Variant) -> void:
	if kind == "charge" and data is Array and data.size() == 2 and int(data[0]) >= 0 and int(data[0]) < charged.size():
		charged[int(data[0])] = bool(data[1])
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
	if not charged[i]:
		_start_captcha(i)
		return
	match ABILITIES[i]["kind"]:
		"instant":
			_use_instant(i)
		"door":
			_show_door_picker(i)
		"phone":
			_show_phone_picker(i)

func set_phones(numbers: Array) -> void:
	phones = numbers
	phone_label.text = "PHONE NUMBERS\n" + "\n".join(PackedStringArray(numbers)) + "\n(Which room? Call one and ask around.)"

# ---------- the radio log ----------
func _on_radio(text: String, at: float) -> void:
	var quiet := radio_box.get_node_or_null("Quiet")
	if quiet != null:
		quiet.queue_free()
	var l := Label.new()
	l.text = "[%d:%02d]  %s" % [int(at) / 60, int(at) % 60, text]
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(340, 0)
	l.add_theme_font_size_override("font_size", 17)
	l.modulate = Color(0.5, 0.95, 1.0) if text.begins_with("Control") else Color(1.0, 0.8, 0.35)
	radio_box.add_child(l)
	radio_box.move_child(l, 0)
	while radio_box.get_child_count() > MAX_LOG:
		radio_box.get_child(radio_box.get_child_count() - 1).queue_free()
		radio_box.remove_child(radio_box.get_child(radio_box.get_child_count() - 1))

# ---------- using an ability ----------
func _use_instant(i: int) -> void:
	charged[i] = false
	Net.send_desk_data("charge", [i, false])
	building.request_hack(1, 0)
	_refresh()
	_clear_side()
	_label("%s sent!" % ABILITIES[i]["name"], 28)
	await get_tree().create_timer(1.5).timeout
	if is_inside_tree():
		_close_side()

func _show_phone_picker(i: int) -> void:
	_label("RING PHONE: which number?", 26)
	_label("The phone rings in its room and a guard goes to check. You don't know which room it is: ask the others, or ask the Locksmith to look the number up.", 17)
	for k in phones.size():
		var b := Button.new()
		b.text = "CALL  %s" % phones[k]
		b.custom_minimum_size = Vector2(0, 56)
		b.add_theme_font_size_override("font_size", 22)
		b.pressed.connect(_use_phone.bind(i, k))
		side_box.add_child(b)
	_cancel_button()

func _use_phone(i: int, index: int) -> void:
	charged[i] = false
	Net.send_desk_data("charge", [i, false])
	building.request_hack(3, index)
	_refresh()
	_clear_side()
	_label("Calling %s ..." % phones[index], 28)
	await get_tree().create_timer(1.5).timeout
	if is_inside_tree():
		_close_side()

func _show_door_picker(i: int) -> void:
	_label("%s: which door?" % ABILITIES[i]["name"], 26)
	_label("Ask the Runner what the plaque says. You will need the door's code from the Locksmith.", 17)
	for r in rooms:
		var b := Button.new()
		b.text = r["name"]
		b.custom_minimum_size = Vector2(0, 52)
		b.add_theme_font_size_override("font_size", 22)
		b.pressed.connect(_show_code_entry.bind(i, r["id"], r["name"]))
		side_box.add_child(b)
	_cancel_button()

func _show_code_entry(i: int, door_id: int, door_name: String) -> void:
	_clear_side()
	_label("%s: %s" % [ABILITIES[i]["name"], door_name], 26)
	_label("Type the 4-digit code of this door. A wrong code adds an alarm point.", 17)
	code_edit = LineEdit.new()
	code_edit.max_length = 4
	code_edit.placeholder_text = "0000"
	code_edit.add_theme_font_size_override("font_size", 40)
	code_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	code_edit.text_submitted.connect(_submit_code.bind(i, door_id))
	side_box.add_child(code_edit)
	result_label = _label("", 22)
	var go := Button.new()
	go.text = "ENTER"
	go.custom_minimum_size = Vector2(0, 56)
	go.add_theme_font_size_override("font_size", 24)
	go.pressed.connect(func(): _submit_code(code_edit.text, i, door_id))
	side_box.add_child(go)
	_cancel_button()
	code_edit.grab_focus()

func _submit_code(text: String, i: int, door_id: int) -> void:
	if waiting_for != -1:
		return
	var code := text.strip_edges()
	if code.length() != 4 or not code.is_valid_int():
		result_label.text = "The code has 4 digits."
		return
	waiting_for = i
	result_label.text = "Checking..."
	building.request_door_code(ABILITIES[i]["mode"], door_id, code)

func _on_hack_result(ok: bool) -> void:
	if waiting_for == -1:
		return
	var i := waiting_for
	waiting_for = -1
	if ok:
		charged[i] = false
		Net.send_desk_data("charge", [i, false])
		_refresh()
		_clear_side()
		_label("ACCESS GRANTED", 30)
		await get_tree().create_timer(1.5).timeout
		if is_inside_tree():
			_close_side()
	else:
		if is_instance_valid(result_label):
			result_label.text = "WRONG CODE (+1 alarm). Try again."
		if is_instance_valid(code_edit):
			code_edit.text = ""
			code_edit.grab_focus()

func _cancel_button() -> void:
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(_close_side)
	side_box.add_child(cancel)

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
		Net.send_desk_data("charge", [i, true])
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
