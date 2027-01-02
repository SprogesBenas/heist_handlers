extends RefCounted
# Turns a Locksmith file (title + plain text, see locksmith_data.gd) into something that looks real:
# emails = a mail program, chats / contacts / posts = a phone lying on a table, notes = sticky or torn paper,
# other photos = a print on the table, website = a browser. The words are the same as in the data.

const INK := Color(0.12, 0.13, 0.17)
const GREY := Color(0.45, 0.47, 0.52)
const BLUE := Color(0.16, 0.4, 0.75)
const FACES := [Color(0.85, 0.35, 0.3), Color(0.2, 0.55, 0.45), Color(0.5, 0.35, 0.75), Color(0.85, 0.55, 0.15), Color(0.2, 0.45, 0.8)]

# a wooden table (or a cork board) with one thing lying on it, slightly crooked
class Tabletop extends Control:
	var item: Control
	var item_width := 360.0
	var look := 0        # picks the surface, the angle, the place and what else lies there
	var surface := 0     # 0 wood, 1 dark wood, 2 cork, 3 green mat, 4 grey desk, 5 checked cloth, 6 blue jeans
	var shift := 0.0

	func _init(thing: Control, width: float, seed_value: int, on_cork := false) -> void:
		item = thing
		item_width = width
		look = seed_value
		var rng := RandomNumberGenerator.new()
		rng.seed = look
		surface = [2, 4, 3, 0][rng.randi_range(0, 3)] if on_cork else [0, 1, 3, 4, 5, 6][rng.randi_range(0, 5)]
		shift = rng.randf_range(-22.0, 22.0)
		var tilt := rng.randf_range(0.025, 0.1) * (1.0 if rng.randf() < 0.5 else -1.0)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		custom_minimum_size = Vector2(0, 380)
		mouse_filter = Control.MOUSE_FILTER_PASS
		add_child(item)
		item.rotation = tilt
		resized.connect(queue_redraw)

	func _process(_delta: float) -> void:
		var w := minf(item_width, size.x - 30.0)
		item.size = Vector2(w, item.get_combined_minimum_size().y)
		item.pivot_offset = item.size / 2.0
		item.position = Vector2((size.x - w) / 2.0 + shift, 24.0)
		var tall := maxf(380.0, item.size.y + 56.0)
		if not is_equal_approx(custom_minimum_size.y, tall):
			custom_minimum_size.y = tall

	func _draw() -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = look + 1
		var base: Color = [Color(0.45, 0.28, 0.16), Color(0.24, 0.15, 0.11), Color(0.68, 0.5, 0.33), Color(0.16, 0.36, 0.27), Color(0.56, 0.57, 0.6), Color(0.86, 0.84, 0.8), Color(0.22, 0.32, 0.5)][surface]
		draw_rect(Rect2(Vector2.ZERO, size), base)
		match surface:
			0, 1:   # planks
				var y := 0.0
				while y < size.y:
					draw_rect(Rect2(0, y, size.x, minf(68.0, size.y - y)), Color(1, 1, 1, rng.randf_range(0.0, 0.07)))
					draw_line(Vector2(0, y), Vector2(size.x, y), base.darkened(0.55), 3.0)
					for k in 4:
						var at := Vector2(rng.randf() * size.x, y + rng.randf_range(10.0, 58.0))
						draw_line(at, at + Vector2(rng.randf_range(40.0, 160.0), 0), base.darkened(0.4), 1.5)
					y += 68.0
			2, 4:   # speckles
				for k in int(size.x * size.y / 900.0):
					draw_circle(Vector2(rng.randf() * size.x, rng.randf() * size.y), rng.randf_range(1.0, 3.0), Color(base.darkened(0.35), 0.55))
			3:      # cutting mat grid
				for x in range(0, int(size.x), 40):
					draw_line(Vector2(x, 0), Vector2(x, size.y), Color(1, 1, 1, 0.13), 1.0)
				for y in range(0, int(size.y), 40):
					draw_line(Vector2(0, y), Vector2(size.x, y), Color(1, 1, 1, 0.13), 1.0)
			5:      # tablecloth
				for x in range(0, int(size.x), 72):
					draw_rect(Rect2(x, 0, 36, size.y), Color(0.8, 0.2, 0.2, 0.3))
				for y in range(0, int(size.y), 72):
					draw_rect(Rect2(0, y, size.x, 36), Color(0.8, 0.2, 0.2, 0.3))
			6:      # denim
				for k in int((size.x + size.y) / 7.0):
					draw_line(Vector2(k * 7.0, 0), Vector2(k * 7.0 - size.y, size.y), Color(1, 1, 1, 0.07), 1.5)
		# something else lying in the corner
		var c := Vector2(32.0 if rng.randf() < 0.5 else size.x - 32.0, size.y - rng.randf_range(35.0, 110.0))
		match rng.randi_range(0, 3):
			0:   # coffee ring
				draw_arc(c, 34.0, 0.3, 6.0, 32, Color(0.3, 0.17, 0.07, 0.55), 5.0)
			1:   # pen
				draw_line(c, c + Vector2(12, -120), Color(0.15, 0.3, 0.75), 10.0)
				draw_line(c, c + Vector2(-3, 30) * 0.5, Color(0.8, 0.82, 0.86), 6.0)
			2:   # coins
				for k in 3:
					draw_circle(c + Vector2(k * 9.0 - 9.0, -k * 17.0), 13.0, Color(0.85, 0.68, 0.25))
					draw_arc(c + Vector2(k * 9.0 - 9.0, -k * 17.0), 8.0, 0.0, TAU, 20, Color(0.6, 0.45, 0.1), 2.0)

static func build(doc: Dictionary) -> Control:
	var title: String = doc["title"]
	var stamp := ""
	var cut := title.rfind("  (")
	if cut != -1:
		stamp = title.substr(cut + 3).trim_suffix(")")
		title = title.substr(0, cut)
	var body: String = doc["body"]
	if body.begins_with("[PHOTO:"):
		return _photo(body, stamp)
	match str(doc["app"]):
		"email":
			return _email(title, body, stamp)
		"note":
			return _note(title, body)
		"web":
			return _web(title, body)
	return Tabletop.new(_card(Color.WHITE, [_label(title, 22), _label(body, 19)]), 420.0, hash(body))

# ---------- building blocks ----------
static func _label(text: String, size: int, color := INK) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l

static func _style(color: Color, radius := 0, pad := 12) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(pad)
	return s

static func _box(style: StyleBoxFlat, children: Array, gap := 8) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", style)
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	for c in children:
		v.add_child(c)
	p.add_child(v)
	return p

static func _card(color: Color, children: Array, radius := 4) -> PanelContainer:
	var s := _style(color, radius, 16)
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 10
	s.shadow_offset = Vector2(5, 6)
	return _box(s, children)

static func _row(children: Array) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	for c in children:
		h.add_child(c)
	return h

static func _avatar(who: String) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _style(FACES[absi(hash(who)) % FACES.size()], 22, 0))
	p.custom_minimum_size = Vector2(44, 44)
	p.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var l := _label(who.left(1).to_upper(), 22, Color.WHITE)
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(l)
	return p

# ---------- email ----------
static func _email(subject: String, body: String, stamp: String) -> Control:
	var parts: Array = [
		_box(_style(BLUE, 0, 8), [_label("o o o    Mail  -  Inbox", 16, Color.WHITE)]),
		_box(_style(Color.WHITE, 0, 14), [_label(subject, 23), _label("Reply    Forward    Archive    Delete", 14, BLUE)]),
	]
	for message in ("\n" + body).split("\nFrom: ", false):
		var lines: PackedStringArray = message.split("\n")
		var sender := lines[0]
		var to := ""
		var first := 1
		if lines.size() > 1 and lines[1].begins_with("To: "):
			to = lines[1].substr(4)
			first = 2
		var who := _box(_style(Color.WHITE, 0, 0), [_label(sender, 18), _label("to %s   -   %s" % [to, stamp], 14, GREY)], 0)
		who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var text := "\n".join(lines.slice(first)).strip_edges()
		parts.append(_box(_style(Color.WHITE, 0, 14), [_row([_avatar(sender), who]), _label(text, 18)], 10))
	var page := _box(_style(Color(0.85, 0.87, 0.9), 6, 3), parts, 2)
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return page

# ---------- website ----------
static func _web(title: String, body: String) -> Control:
	var blocks: PackedStringArray = body.split("\n\n")
	var head := title
	if blocks.size() > 1 and blocks[0] == blocks[0].to_upper():
		head = blocks[0]
		blocks.remove_at(0)
	var page := _box(_style(Color(0.82, 0.84, 0.87), 8, 3), [
		_box(_style(Color(0.82, 0.84, 0.87), 0, 6), [_box(_style(Color.WHITE, 12, 5), [_label("<  >     www.our-company.biz", 15, GREY)])]),
		_box(_style(Color(0.1, 0.22, 0.4), 0, 12), [_label("OUR COMPANY Ltd.", 20, Color.WHITE), _label("Home     Team     News     Contact", 14, Color(0.7, 0.82, 1.0))]),
		_box(_style(Color.WHITE, 0, 18), [_label(head, 24, BLUE), _label("\n\n".join(blocks), 18)], 14),
	], 0)
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return page

# ---------- notes ----------
static func _note(title: String, body: String) -> Control:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(body + title)
	var torn := title.begins_with("Torn")
	var paper: Color = Color(0.95, 0.93, 0.86) if torn else [Color(1.0, 0.9, 0.35), Color(1.0, 0.72, 0.78), Color(0.72, 0.92, 0.65), Color(0.65, 0.85, 1.0), Color(1.0, 0.75, 0.45)][rng.randi_range(0, 4)]
	var fixing := rng.randi_range(0, 2)   # tape, a pin, or just lying there
	var top := _box(_style([Color(1, 1, 1, 0.55), Color(0.85, 0.15, 0.15), Color(0, 0, 0, 0)][fixing], 11 if fixing == 1 else 0, 0), [])
	top.custom_minimum_size = [Vector2(110, 22), Vector2(22, 22), Vector2(20, 8)][fixing]
	top.size_flags_horizontal = [Control.SIZE_SHRINK_CENTER, Control.SIZE_SHRINK_CENTER, Control.SIZE_SHRINK_END][rng.randi_range(0, 2)]
	var card := _card(paper, [top, _label(body, rng.randi_range(22, 25), [Color(0.1, 0.13, 0.4), Color(0.1, 0.1, 0.1), Color(0.55, 0.08, 0.1)][rng.randi_range(0, 2)]), _label(" ", 24)], 0)
	return Tabletop.new(card, rng.randf_range(300.0, 350.0), rng.randi(), true)

# ---------- photos ----------
# a tall narrow phone: notch on top, home bar at the bottom, buttons on the side
static func _phone(children: Array, seed_value: int) -> Control:
	var space := Control.new()
	space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var glass := _box(_style(Color(0.93, 0.91, 0.87), 22, 0), children + [space], 0)
	glass.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var notch := _box(_style(Color(0.02, 0.02, 0.03), 8, 0), [])
	notch.custom_minimum_size = Vector2(80, 16)
	notch.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var home := _box(_style(Color(0.6, 0.6, 0.65), 3, 0), [])
	home.custom_minimum_size = Vector2(90, 5)
	home.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var colour: Color = [Color(0.07, 0.07, 0.09), Color(0.75, 0.76, 0.8), Color(0.45, 0.1, 0.12), Color(0.1, 0.2, 0.4), Color(0.85, 0.65, 0.6)][absi(seed_value) % 5]
	var shell := _style(colour, 40, 8)
	shell.shadow_color = Color(0, 0, 0, 0.45)
	shell.shadow_size = 14
	shell.shadow_offset = Vector2(8, 9)
	var body := _box(shell, [notch, glass, home], 7)
	body.custom_minimum_size = Vector2(0, 500)
	body.draw.connect(func():
		body.draw_rect(Rect2(-4, 90, 4, 34), colour)
		body.draw_rect(Rect2(-4, 132, 4, 34), colour)
		body.draw_rect(Rect2(body.size.x, 112, 4, 52), colour))
	return Tabletop.new(body, 250.0, seed_value)

static func _bar(text: String, stamp: String) -> PanelContainer:
	return _box(_style(Color(0.07, 0.37, 0.33), 0, 10), [_label(stamp, 12, Color(0.8, 0.9, 0.9)), _label(text, 19, Color.WHITE)], 2)

static func _photo(body: String, stamp: String) -> Control:
	var end := body.find("]")
	var seen := body.substr(8, end - 8)
	var rest := body.substr(end + 1).strip_edges()
	var lines: PackedStringArray = rest.split("\n", false)
	if rest.begins_with("Contacts"):
		var rows: Array = [_bar("Contacts", stamp)]
		for line in lines.slice(1):
			var cut := line.find("  ")
			var who := line.substr(0, cut)
			var number := _box(_style(Color.WHITE, 0, 0), [_label(who, 19), _label(line.substr(cut).strip_edges(), 17, GREY)], 0)
			number.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			rows.append(_box(_style(Color.WHITE, 0, 10), [_row([_avatar(who), number])]))
		return _phone(rows, hash(body))
	if rest.begins_with("Caption:"):
		var caption := rest.get_slice("\n", 0).trim_prefix("Caption:").strip_edges().trim_prefix("\"").trim_suffix("\"")
		var likes := rest.substr(rest.get_slice("\n", 0).length()).strip_edges()
		var picture := _box(_style(Color(0.35, 0.45, 0.58), 0, 26), [_label(seen, 17, Color.WHITE)])
		picture.custom_minimum_size = Vector2(0, 150)
		return _phone([_bar("Friendspace", stamp), picture,
			_box(_style(Color.WHITE, 0, 12), [_label(caption, 18), _label("<3  " + likes, 15, Color(0.8, 0.25, 0.35))])], hash(body))
	var chat := lines.size() > 1
	for line in lines:
		var colon := line.find(": ")
		chat = chat and colon > 0 and colon < 20
	if chat:
		var bubbles: Array = []
		var first := lines[0].get_slice(": ", 0)
		var names: Array = []
		for line in lines:
			var who := line.get_slice(": ", 0)
			if not names.has(who):
				names.append(who)
			var mine := who != first
			var parts: Array = [_label(line.substr(who.length() + 2), 18)]
			if not mine:
				parts.push_front(_label(who, 14, FACES[absi(hash(who)) % FACES.size()]))
			var bubble := _box(_style(Color(0.85, 0.97, 0.76) if mine else Color.WHITE, 12, 9), parts, 1)
			bubble.custom_minimum_size = Vector2(175, 0)
			bubble.size_flags_horizontal = Control.SIZE_SHRINK_END if mine else Control.SIZE_SHRINK_BEGIN
			bubbles.append(bubble)
		return _phone([_bar(", ".join(PackedStringArray(names)), stamp), _box(_style(Color(0.93, 0.91, 0.87), 0, 10), bubbles, 9),
			_box(_style(Color.WHITE, 16, 9), [_label("Message...", 15, GREY)])], hash(body))
	# any other photo: a print on the table
	var view := _box(_style(Color(0.32, 0.36, 0.42), 0, 24), [_label(seen, 19, Color.WHITE)])
	view.custom_minimum_size = Vector2(0, 190)
	return Tabletop.new(_card(Color.WHITE, [view, _label(rest, 19, Color(0.1, 0.13, 0.4))], 2), 300.0 + absi(hash(body)) % 80, hash(body))
