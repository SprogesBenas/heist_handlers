extends Control
# Draws a prompt text as little key caps and mouse pictures. Use: KeyPrompts.skin(label), then keep setting label.text
# as before: "Click: pick up  |  Right click: throw  |  Esc: menu".

const SIZE := 17          # text size
const HIGH := 34.0        # height of one chip
const KEYS_KNOWN := ["Esc", "Tab", "Space", "Shift", "Ctrl", "WASD", "Enter"]

var source: Label

static func skin(label: Label) -> void:
	var drawer: Control = load("res://scripts/key_prompts.gd").new()
	drawer.source = label
	drawer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	drawer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.self_modulate.a = 0.0   # (the plain text is not shown; the chips are)
	label.add_child(drawer)

func _process(_delta: float) -> void:
	queue_redraw()

func _draw() -> void:
	if source.text == "":
		return
	var lines := source.text.split("\n")
	var screen := get_viewport_rect().size.x
	for i in lines.size():
		var y := size.y - (lines.size() - i) * (HIGH + 4.0)
		var w := width_of(lines[i])
		var x := (size.x - w) / 2.0
		if source.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT or source.grow_horizontal == Control.GROW_DIRECTION_BEGIN:
			x = size.x - w
		x = clampf(x, 10.0 - global_position.x, maxf(10.0 - global_position.x, screen - 10.0 - w - global_position.x))
		draw_line_of(self, lines[i], Vector2(x, y))

# [icon ("L", "R", a key name or ""), words]
static func parts(line: String) -> Array:
	var out: Array = []
	for seg in line.replace("  -  ", "   |   ").split("|", false):
		var s := seg.strip_edges()
		var icon := ""
		var words := s
		for p in [["Hold left click", "L", "hold"], ["Hold click", "L", "hold"], ["Right click", "R", ""], ["Click", "L", ""]]:
			if s.begins_with(p[0]):
				icon = p[1]
				words = (p[2] + " " + s.substr(str(p[0]).length()).lstrip(": ")).strip_edges()
				break
		var colon := s.find(": ")
		if icon == "" and colon > 0:
			var head := s.substr(0, colon).get_slice(" / ", 0)
			if head.length() == 1 or KEYS_KNOWN.has(head):
				icon = head
				words = s.substr(colon + 2)
		out.append([icon, words])
	return out

static func _icon_width(icon: String) -> float:
	if icon == "":
		return 0.0
	if icon == "L" or icon == "R":
		return 22.0
	return maxf(24.0, ThemeDB.fallback_font.get_string_size(icon, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 12.0)

static func width_of(line: String) -> float:
	var w := 0.0
	for p in parts(line):
		var icon := _icon_width(p[0])
		w += 20.0 + icon + (8.0 if icon > 0.0 else 0.0) + ThemeDB.fallback_font.get_string_size(p[1], HORIZONTAL_ALIGNMENT_LEFT, -1, SIZE).x + 8.0
	return w - 8.0

# a key cap, or a mouse with one button lit; "at" = top left, 24 px high
static func draw_icon(c: CanvasItem, icon: String, at: Vector2) -> void:
	var w := _icon_width(icon)
	var dark := Color(0.12, 0.12, 0.15)
	var style := StyleBoxFlat.new()
	style.set_border_width_all(2)
	style.border_color = dark
	if icon == "L" or icon == "R":
		style.bg_color = Color(0.95, 0.95, 0.97)
		style.set_corner_radius_all(11)
		c.draw_style_box(style, Rect2(at - Vector2(0, 3), Vector2(w, 30)))
		var lit := StyleBoxFlat.new()
		lit.bg_color = Color(1.0, 0.62, 0.12)
		lit.corner_radius_top_left = 10 if icon == "L" else 0
		lit.corner_radius_top_right = 10 if icon == "R" else 0
		c.draw_style_box(lit, Rect2(at + Vector2(2 if icon == "L" else 11, -1), Vector2(9, 12)))
		c.draw_line(at + Vector2(11, -2), at + Vector2(11, 11), dark, 2.0)
		c.draw_line(at + Vector2(1, 11), at + Vector2(w - 1, 11), dark, 2.0)
	else:
		style.bg_color = Color(0.95, 0.95, 0.97)
		style.set_corner_radius_all(5)
		style.border_width_bottom = 5
		c.draw_style_box(style, Rect2(at, Vector2(w, 26)))
		c.draw_string(ThemeDB.fallback_font, at + Vector2(0, 17), icon, HORIZONTAL_ALIGNMENT_CENTER, w, 15, dark)

static func draw_line_of(c: CanvasItem, line: String, at: Vector2) -> void:
	var font := ThemeDB.fallback_font
	var x := at.x
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.06, 0.06, 0.09, 0.72)
	back.set_corner_radius_all(10)
	for p in parts(line):
		var icon := _icon_width(p[0])
		var gap := 8.0 if icon > 0.0 else 0.0
		var words := font.get_string_size(p[1], HORIZONTAL_ALIGNMENT_LEFT, -1, SIZE).x
		var w := 20.0 + icon + gap + words
		c.draw_style_box(back, Rect2(x, at.y, w, HIGH))
		if icon > 0.0:
			draw_icon(c, p[0], Vector2(x + 10.0, at.y + 4.0))
		c.draw_string(font, Vector2(x + 10.0 + icon + gap, at.y + 23.0), p[1], HORIZONTAL_ALIGNMENT_LEFT, -1, SIZE, Color.WHITE)
		x += w + 8.0
