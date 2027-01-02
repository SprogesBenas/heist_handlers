extends Control
# The Hacker's ridiculous captchas, drawn with flat shapes. Doing one correctly only passes with PASS_CHANCE;
# otherwise a different one comes up. To add one: a title in TITLES and its cases in _start, _draw and _gui_input.

signal passed

const PASS_CHANCE := 0.4
const CARD := Vector2(400, 560)
const BODY := Rect2(20, 118, 360, 360)
const VERIFY := Rect2(250, 496, 130, 46)
const CLOSE := Rect2(364, 6, 30, 30)
const HOLD_TIME := 4.0      # seconds to hold the button
const PET_NEEDED := 2500.0  # pixels of petting
const BLUE := Color(0.26, 0.52, 0.96)
const INK := Color(0.15, 0.16, 0.2)
const TITLES := [
	["Select all squares with a", "SAD POTATO"],
	["Select all ducks that have", "COMMITTED A CRIME"],
	["Select all squares containing", "YOUR FUTURE"],
	["Please confirm that", "YOU ARE NOT A ROBOT"],
	["Slide the cheese to", "THE HUNGRY MOUSE"],
	["Turn the cat until it is", "EMOTIONALLY UPRIGHT"],
	["Type the letters", "THE WIZARD SNEEZED"],
	["Hold the button to prove", "YOU HAVE PATIENCE"],
	["Pet the hamster until", "IT TRUSTS YOU"],
	["Choose the sock that", "YOU TRUST THE MOST"],
]
const WORDS := ["blorp", "snorf", "wiggle", "yeet", "gnome", "pickle", "honk", "moist"]
const FAILS := ["Hmm. That was too human.", "The potato disagrees.", "Suspicious. Very suspicious.", "Our squirrel said no.", "Correct, but we don't like you.", "Verification emotionally rejected."]

var type := -1
var picks: Array = []        # tile -> chosen
var answers: Array = []      # tile -> it is one of the wanted ones (grids); the sock's colour
var value := 0.0             # slider / turns / hold / petting
var word := ""
var edit := LineEdit.new()
var note := ""
var note_color := Color.RED
var wait := 0.0              # > 0: showing the result
var won := false
var dodges := 0
var box := Vector2.ZERO      # the "not a robot" box
var _last := Vector2.INF

func _ready() -> void:
	custom_minimum_size = CARD
	size = CARD
	edit.position = BODY.position + Vector2(30, 250)
	edit.size = Vector2(300, 50)
	edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	edit.add_theme_font_size_override("font_size", 28)
	edit.add_theme_color_override("font_color", INK)
	edit.add_theme_color_override("caret_color", INK)
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color.WHITE
	frame.border_color = BLUE
	frame.set_border_width_all(3)
	edit.add_theme_stylebox_override("normal", frame)
	edit.text_submitted.connect(func(_t): _verify())
	add_child(edit)
	_start()

func _start() -> void:
	var t := randi() % TITLES.size()
	type = t if t != type else (t + 1) % TITLES.size()
	note = ""
	value = 0.0
	dodges = 0
	won = false
	_last = Vector2.INF
	box = BODY.position + Vector2(40, 160)
	picks = []
	picks.resize(9)
	picks.fill(false)
	answers = []
	for i in 9:
		answers.append(randf() < 0.4)
	answers[randi() % 9] = true   # (there is always one to find)
	if type == 5:
		value = randi_range(1, 7)   # eighths of a turn away from upright
	word = WORDS[randi() % WORDS.size()]
	edit.text = ""
	edit.visible = type == 6
	if edit.visible and is_inside_tree():
		edit.grab_focus()
	queue_redraw()

func _tile(i: int) -> Rect2:
	return Rect2(BODY.position + Vector2(i % 3, i / 3) * 120.0 + Vector2(3, 3), Vector2(114, 114))

func _sock(i: int) -> Rect2:
	return Rect2(BODY.position + Vector2(i % 2, i / 2) * 180.0 + Vector2(5, 5), Vector2(170, 170))

func _has_verify() -> bool:
	return type in [0, 1, 2, 4, 5, 6, 9]   # the others finish by themselves

func _verify() -> void:
	if wait > 0.0:
		return
	var ok := true
	match type:
		0, 1:
			ok = picks == answers
		2, 9:
			ok = picks.has(true)
		4:
			ok = value > 0.93
		5:
			ok = int(value) % 8 == 0
		6:
			ok = edit.text.strip_edges().to_lower() == word
	if not ok:
		note = "That's not it."
		note_color = Color(0.85, 0.15, 0.15)
		queue_redraw()
		return
	won = randf() < PASS_CHANCE
	note = "VERIFIED (barely)" if won else FAILS[randi() % FAILS.size()]
	note_color = Color(0.1, 0.6, 0.2) if won else Color(0.85, 0.15, 0.15)
	wait = 1.2
	queue_redraw()

func _process(delta: float) -> void:
	if wait > 0.0:
		wait -= delta
		if wait <= 0.0:
			if won:
				passed.emit()
			else:
				_start()
		return
	if type == 7:
		var holding := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and BODY.has_point(_last)
		value = value + delta if holding else 0.0
		queue_redraw()
		if value >= HOLD_TIME:
			_verify()

func _gui_input(event: InputEvent) -> void:
	if wait > 0.0 or not (event is InputEventMouse):
		return
	var at: Vector2 = event.position
	if event is InputEventMouseMotion:
		var down: bool = (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
		if type == 3 and dodges < 3 and at.distance_to(box + Vector2(20, 20)) < 45.0:   # the box runs away
			dodges += 1
			box = BODY.position + Vector2(randf_range(10, 110), randf_range(20, 290))
		elif type == 4 and down:
			value = clampf((at.x - BODY.position.x - 50.0) / 260.0, 0.0, 1.0)
		elif type == 8 and down and BODY.has_point(at):
			if _last != Vector2.INF:
				value += minf(at.distance_to(_last), 40.0)
			if value >= PET_NEEDED:
				_verify()
		_last = at
		queue_redraw()
		return
	var e := event as InputEventMouseButton
	if e.button_index != MOUSE_BUTTON_LEFT:
		return
	if not e.pressed:
		if type == 7:
			_last = Vector2.INF
		return
	_last = at
	note = ""
	if CLOSE.has_point(at):
		queue_free()
		return
	if _has_verify() and VERIFY.has_point(at):
		_verify()
		return
	match type:
		0, 1, 2:
			for i in 9:
				if _tile(i).has_point(at):
					picks[i] = not picks[i]
		3:
			if Rect2(box, Vector2(40, 40)).has_point(at):
				_verify()
		4:
			if BODY.has_point(at):
				value = clampf((at.x - BODY.position.x - 50.0) / 260.0, 0.0, 1.0)
		5:
			if BODY.has_point(at):
				value = int(value + (1 if at.x > CARD.x / 2.0 else 7)) % 8
		9:
			for i in 4:
				if _sock(i).has_point(at):
					picks.fill(false)
					picks[i] = true
	queue_redraw()

# ---------- drawing ----------
func _text(at: Vector2, s: String, fs: int, color := INK, width := -1.0) -> void:
	draw_string(ThemeDB.fallback_font, at, s, HORIZONTAL_ALIGNMENT_CENTER if width > 0.0 else HORIZONTAL_ALIGNMENT_LEFT, width, fs, color)

func _oval(c: Vector2, r: Vector2, color: Color, angle := 0.0) -> void:
	var pts := PackedVector2Array()
	for k in 24:
		pts.append(c + (Vector2(cos(TAU * k / 24.0), sin(TAU * k / 24.0)) * r).rotated(angle))
	draw_colored_polygon(pts, color)

func _eyes(c: Vector2, gap: float, r := 4.0) -> void:
	for side in [-1.0, 1.0]:
		draw_circle(c + Vector2(side * gap, 0), r, INK)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, CARD), Color.WHITE)
	draw_rect(Rect2(Vector2.ZERO, CARD), Color(0.7, 0.72, 0.76), false, 3.0)
	draw_rect(Rect2(10, 10, 380, 98), BLUE)
	_text(Vector2(26, 46), TITLES[type][0], 20, Color.WHITE)
	_text(Vector2(26, 86), TITLES[type][1], 28, Color.WHITE)
	_text(Vector2(CLOSE.position.x + 8, CLOSE.position.y + 23), "x", 24, Color.WHITE)
	match type:
		0, 1, 2:
			for i in 9:
				_draw_tile(i)
		3:
			draw_rect(Rect2(box, Vector2(260, 40)), Color(0.95, 0.96, 0.97))
			draw_rect(Rect2(box + Vector2(4, 4), Vector2(32, 32)), Color.WHITE)
			draw_rect(Rect2(box + Vector2(4, 4), Vector2(32, 32)), INK, false, 2.0)
			_text(box + Vector2(52, 27), "I'm not a robot", 22)
		4:
			var y := BODY.position.y + 180.0
			var x := BODY.position.x + 50.0
			draw_rect(Rect2(x, y - 6, 260, 12), Color(0.85, 0.86, 0.9))
			var m := Vector2(x + 280, y - 50)   # the mouse
			_oval(m, Vector2(34, 26), Color(0.6, 0.6, 0.65))
			draw_circle(m + Vector2(-18, -24), 13, Color(0.9, 0.6, 0.65))
			draw_circle(m + Vector2(16, -26), 13, Color(0.9, 0.6, 0.65))
			_eyes(m + Vector2(-8, -4), 8)
			var c := Vector2(x + 260 * value, y)   # the cheese
			draw_colored_polygon(PackedVector2Array([c + Vector2(-32, 20), c + Vector2(32, 20), c + Vector2(32, -22)]), Color(1.0, 0.8, 0.2))
			for hole in [Vector2(14, 6), Vector2(22, -6), Vector2(-4, 12)]:
				draw_circle(c + hole, 4, Color(0.85, 0.62, 0.1))
			_text(Vector2(BODY.position.x, y + 70), "drag the cheese", 18, Color.GRAY, BODY.size.x)
		5:
			var c := BODY.get_center()
			draw_set_transform(c, int(value) % 8 * PI / 4.0)
			for side in [-1.0, 1.0]:
				draw_colored_polygon(PackedVector2Array([Vector2(side * 90, -20), Vector2(side * 80, -125), Vector2(side * 20, -75)]), Color(0.95, 0.6, 0.2))
			draw_circle(Vector2.ZERO, 92, Color(0.95, 0.6, 0.2))
			_eyes(Vector2(0, -18), 34, 11)
			draw_colored_polygon(PackedVector2Array([Vector2(-10, 10), Vector2(10, 10), Vector2(0, 24)]), Color(0.9, 0.4, 0.5))
			draw_arc(Vector2(-14, 26), 14, 0, PI, 10, INK, 3.0)
			draw_arc(Vector2(14, 26), 14, 0, PI, 10, INK, 3.0)
			for side in [-1.0, 1.0]:
				for k in 3:
					draw_line(Vector2(side * 35, 12 + k * 10), Vector2(side * 115, k * 18 - 4), INK, 2.0)
			draw_set_transform(Vector2.ZERO)
			_text(Vector2(BODY.position.x, BODY.end.y - 6), "click left or right side to turn", 18, Color.GRAY, BODY.size.x)
		6:
			draw_rect(Rect2(BODY.position + Vector2(10, 40), Vector2(340, 170)), Color(0.9, 0.93, 0.88))
			var rng := RandomNumberGenerator.new()
			rng.seed = hash(word)
			for k in word.length():
				draw_set_transform(BODY.position + Vector2(40 + k * 280.0 / word.length(), 140 + rng.randf_range(-30, 30)), rng.randf_range(-0.6, 0.6))
				_text(Vector2.ZERO, word[k], rng.randi_range(46, 72), Color.from_hsv(rng.randf(), 0.7, 0.45))
			draw_set_transform(Vector2.ZERO)
			for k in 9:
				draw_line(BODY.position + Vector2(rng.randf_range(10, 350), rng.randf_range(40, 210)), BODY.position + Vector2(rng.randf_range(10, 350), rng.randf_range(40, 210)), Color(0.3, 0.35, 0.45, 0.6), 2.0)
		7:
			var c := BODY.get_center()
			draw_circle(c, 110, Color(0.9, 0.2, 0.2) if value == 0.0 else Color(0.65, 0.1, 0.1))
			draw_arc(c, 130, -PI / 2.0, -PI / 2.0 + TAU * value / HOLD_TIME, 64, BLUE, 14.0)
			_text(Vector2(BODY.position.x, c.y + 10), "HOLD" if value == 0.0 else ["patience...", "more patience...", "almost human..."][mini(int(value / HOLD_TIME * 3.0), 2)], 26, Color.WHITE, BODY.size.x)
		8:
			var k := clampf(value / PET_NEEDED, 0.0, 1.0)
			var c := BODY.get_center()
			_oval(c, Vector2(120, 100), Color(0.85, 0.62, 0.35))
			_oval(c + Vector2(0, 40), Vector2(70, 55), Color(1.0, 0.9, 0.75))
			for side in [-1.0, 1.0]:
				draw_circle(c + Vector2(side * 80, -80), 28, Color(0.85, 0.62, 0.35))
				draw_circle(c + Vector2(side * 56, 15), 26, Color(1.0, 0.75, 0.55))
				if k > 0.7:   # happy eyes
					draw_arc(c + Vector2(side * 36, -20), 14, PI, TAU, 10, INK, 5.0)
				else:
					draw_circle(c + Vector2(side * 36, -22), 13, INK)
					draw_line(c + Vector2(side * 56, -52 + k * 30), c + Vector2(side * 16, -40), INK, 5.0)
			draw_circle(c + Vector2(0, 8), 8, Color(0.8, 0.35, 0.4))
			draw_rect(Rect2(BODY.position + Vector2(30, 335), Vector2(300, 18)), Color(0.85, 0.86, 0.9))
			draw_rect(Rect2(BODY.position + Vector2(30, 335), Vector2(300 * k, 18)), Color(0.95, 0.35, 0.55))
			_text(Vector2(BODY.position.x, BODY.position.y + 22), "hold the mouse and stroke", 18, Color.GRAY, BODY.size.x)
		9:
			for i in 4:
				var r := _sock(i)
				draw_rect(r, Color(0.93, 0.95, 0.98))
				var col: Color = [Color(0.9, 0.25, 0.25), Color(0.2, 0.6, 0.35), Color(0.55, 0.3, 0.75), Color(0.95, 0.65, 0.1)][i]
				var p := r.position
				draw_rect(Rect2(p + Vector2(55, 20), Vector2(50, 90)), col)
				_oval(p + Vector2(100, 122), Vector2(52, 28), col, 0.25)
				draw_rect(Rect2(p + Vector2(55, 20), Vector2(50, 16)), Color.WHITE)
				match i:
					0: _eyes(p + Vector2(80, 70), 12, 6)
					1:
						for k in 3:
							draw_rect(Rect2(p + Vector2(55, 48 + k * 20), Vector2(50, 7)), Color.WHITE)
					2: draw_circle(p + Vector2(124, 126), 9, Color(0.95, 0.8, 0.7))   # a toe sticks out
					3: draw_line(p + Vector2(62, 80), p + Vector2(98, 66), INK, 6.0)
				if picks[i]:
					draw_rect(r, BLUE, false, 5.0)
	if _has_verify():
		draw_rect(VERIFY, BLUE)
		_text(Vector2(VERIFY.position.x, VERIFY.position.y + 31), "VERIFY", 22, Color.WHITE, VERIFY.size.x)
	_text(Vector2(20, 512), "reCAPTCHA-ish", 16, Color.GRAY)
	_text(Vector2(20, 532), "Privacy - Terms - Squirrels", 12, Color.GRAY)
	if note != "":
		draw_rect(Rect2(20, 440, 360, 44), Color(1, 1, 1, 0.95))
		_text(Vector2(20, 470), note, 22, note_color, 360.0)

func _draw_tile(i: int) -> void:
	var r := _tile(i)
	var c := r.get_center()
	var wanted: bool = answers[i]
	match type:
		0:   # potatoes
			draw_rect(r, Color(0.75, 0.88, 0.95))
			_oval(c, Vector2(36, 46), Color(0.76, 0.57, 0.32), (i % 3 - 1) * 0.3)
			_eyes(c + Vector2(0, -8), 12)
			if wanted:
				draw_arc(c + Vector2(0, 24), 12, PI, TAU, 10, INK, 3.0)
				_oval(c + Vector2(17, 4), Vector2(4, 7), Color(0.2, 0.55, 0.95))   # a tear
			else:
				draw_arc(c + Vector2(0, 10), 12, 0, PI, 10, INK, 3.0)
		1:   # ducks
			draw_rect(r, Color(0.45, 0.7, 0.9))
			_oval(c + Vector2(-6, 22), Vector2(40, 26), Color(1.0, 0.85, 0.15))
			var h := c + Vector2(10, -12)
			draw_circle(h, 24, Color(1.0, 0.85, 0.15))
			_oval(h + Vector2(27, 6), Vector2(15, 7), Color(1.0, 0.5, 0.1))
			if wanted:   # burglar mask and loot
				draw_rect(Rect2(h + Vector2(-22, -14), Vector2(44, 14)), INK)
				for side in [-1.0, 1.0]:
					draw_circle(h + Vector2(side * 9 + 3, -7), 4, Color.WHITE)
				draw_circle(c + Vector2(-32, 2), 17, Color(0.55, 0.4, 0.25))
				_text(c + Vector2(-38, 10), "$", 22, Color.WHITE)
			else:
				_eyes(h + Vector2(5, -6), 8, 3)
		2:   # your future: fog
			draw_rect(r, Color(0.55, 0.57, 0.62))
			var rng := RandomNumberGenerator.new()
			rng.seed = i * 77 + 5
			for k in 6:
				draw_circle(r.position + Vector2(rng.randf_range(20, 94), rng.randf_range(20, 94)), rng.randf_range(10, 20), Color(0.8, 0.82, 0.86, 0.5))
			_text(Vector2(r.position.x, c.y + 12), ["?", "?", "rent", "?", "socks", "?", "?", "soup", "?"][i], 28, Color(1, 1, 1, 0.8), r.size.x)
	if picks[i]:
		draw_rect(r.grow(-2), BLUE, false, 5.0)
		draw_circle(r.position + Vector2(18, 18), 13, BLUE)
		draw_polyline(PackedVector2Array([r.position + Vector2(11, 18), r.position + Vector2(17, 24), r.position + Vector2(26, 12)]), Color.WHITE, 3.0)
