extends Control
# Phase 11: the shop after a heist. From here the team goes back to the waiting room.
#
# Look: a little low-poly shop in white and orange: a striped awning on top, shelves with item cards, flat colours, sharp corners,
# simple polygon icons. Everything is drawn by this script (no images), the colours are the constants below.
#
# Everybody sees the same screen (the session is in Net.session, which the host keeps up to date). Only the HOST can buy and
# send everybody back to the waiting room: the team talks about what to buy, the host clicks.

const SessionScript := preload("res://scripts/session.gd")
const MAIN_MENU := "res://scenes/main_menu.tscn"

const ORANGE := Color("#ff7a1a")
const ORANGE_DARK := Color("#d95a00")
const ORANGE_LIGHT := Color("#ffb877")
const PEACH := Color("#ffe3c8")
const CREAM := Color("#fff6ea")
const WHITE := Color("#ffffff")
const INK := Color("#3a2412")
const MUTED := Color("#8a7260")
const SHOP_WIDTH := 980.0

var _money: Label
var _next: Label
var _start: Button
var _buttons := {}   # item id -> Button
var _cards := {}     # item id -> PanelContainer
var _tier_tags := {} # item id -> Label
var _owned := {}     # category -> Label ("equipped: ...")

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = CREAM
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var deco := Control.new()
	deco.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(deco)
	deco.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	deco.draw.connect(func(): _draw_background(deco))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(SHOP_WIDTH, 0)
	box.add_theme_constant_override("separation", 10)
	center.add_child(box)
	Net.session_changed.connect(_refresh)
	Net.server_lost.connect(func(): get_tree().change_scene_to_file(MAIN_MENU))
	box.add_child(_awning())
	_build_shop(box)

# ---------- small helpers ----------
func _flat(bg: Color, border := Color(0, 0, 0, 0), border_w := 0, margin := 10) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_border_width_all(border_w)
	s.border_color = border
	s.set_corner_radius_all(0)   # sharp corners: low poly
	s.content_margin_left = margin
	s.content_margin_right = margin
	s.content_margin_top = margin
	s.content_margin_bottom = margin
	return s

func _label(text: String, size: int, color := INK) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _style_button(b: Button) -> void:
	b.add_theme_stylebox_override("normal", _flat(ORANGE, ORANGE_DARK, 0, 8))
	b.add_theme_stylebox_override("hover", _flat(Color("#ff9440"), ORANGE_DARK, 0, 8))
	b.add_theme_stylebox_override("pressed", _flat(ORANGE_DARK, ORANGE_DARK, 0, 8))
	b.add_theme_stylebox_override("disabled", _flat(Color("#efe4d8"), Color("#e2d3c2"), 2, 8))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, WHITE)
	b.add_theme_color_override("font_disabled_color", MUTED)
	b.add_theme_font_size_override("font_size", 16)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

# ---------- drawing: the awning, the background, the icons ----------
# the shop's striped awning with the pointed edge
func _awning() -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(SHOP_WIDTH, 78)
	c.draw.connect(func(): _draw_awning(c))
	return c

func _draw_awning(c: Control) -> void:
	var n := 14
	var w: float = c.size.x / n
	for i in n:
		var col := ORANGE if i % 2 == 0 else WHITE
		var x := i * w
		c.draw_colored_polygon(PackedVector2Array([Vector2(x, 0), Vector2(x + w, 0), Vector2(x + w, 46), Vector2(x + w * 0.5, 74), Vector2(x, 46)]), col)
	c.draw_rect(Rect2(0, 0, c.size.x, 8), ORANGE_DARK)

# big faint triangles behind the shop
func _draw_background(c: Control) -> void:
	var s := c.size
	var tris := [
		[Vector2(0.00, 0.55), Vector2(0.18, 1.00), Vector2(0.00, 1.00), 0],
		[Vector2(0.00, 0.30), Vector2(0.10, 0.62), Vector2(0.00, 0.70), 1],
		[Vector2(1.00, 0.25), Vector2(1.00, 0.70), Vector2(0.86, 0.50), 0],
		[Vector2(1.00, 0.70), Vector2(0.80, 1.00), Vector2(1.00, 1.00), 1],
		[Vector2(0.78, 1.00), Vector2(0.88, 0.80), Vector2(0.95, 1.00), 0],
		[Vector2(0.10, 1.00), Vector2(0.20, 0.82), Vector2(0.30, 1.00), 1],
	]
	for t in tris:
		var col := Color(1.0, 0.72, 0.42, 0.20) if int(t[3]) == 0 else Color(1.0, 0.50, 0.10, 0.10)
		c.draw_colored_polygon(PackedVector2Array([t[0] * s, t[1] * s, t[2] * s]), col)

func _hexagon(center: Vector2, r: float, rot := 0.0) -> PackedVector2Array:
	var p := PackedVector2Array()
	for i in 6:
		var a := rot + i * TAU / 6.0
		p.append(center + Vector2(cos(a), sin(a)) * r)
	return p

# a flat, low-poly icon for each kind of item (60 x 60)
func _icon(cat: String, tier: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(60, 60)
	c.draw.connect(func(): _draw_icon(c, cat, tier))
	return c

func _draw_icon(c: Control, cat: String, tier: int) -> void:
	c.draw_colored_polygon(_hexagon(Vector2(30, 30), 29.0, PI / 6.0), PEACH)
	for i in 3:   # three small diamonds: as many are filled as the item's tier (how good it is)
		var p := Vector2(20 + i * 10, 57)
		c.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -4), p + Vector2(4, 0), p + Vector2(0, 4), p + Vector2(-4, 0)]), ORANGE_DARK if i < tier else Color("#ffffff"))
	match cat:
		"bodycam":
			c.draw_colored_polygon(PackedVector2Array([Vector2(14, 19), Vector2(20, 12), Vector2(34, 12), Vector2(40, 19)]), ORANGE_DARK)
			c.draw_colored_polygon(PackedVector2Array([Vector2(9, 19), Vector2(51, 19), Vector2(51, 46), Vector2(9, 46)]), ORANGE)
			c.draw_colored_polygon(_hexagon(Vector2(30, 33), 11.0), INK)
			c.draw_colored_polygon(_hexagon(Vector2(30, 33), 6.0), WHITE)
			c.draw_rect(Rect2(41, 22, 6, 4), WHITE)
		"cables":
			c.draw_colored_polygon(PackedVector2Array([Vector2(24, 14), Vector2(44, 14), Vector2(44, 32), Vector2(24, 32)]), ORANGE_DARK)
			c.draw_rect(Rect2(28, 32, 4, 10), INK)
			c.draw_rect(Rect2(36, 32, 4, 10), INK)
			c.draw_polyline(PackedVector2Array([Vector2(34, 14), Vector2(34, 8), Vector2(16, 6), Vector2(12, 20), Vector2(20, 30), Vector2(14, 46), Vector2(22, 54)]), ORANGE, 4.0)
		"mic":
			c.draw_colored_polygon(PackedVector2Array([Vector2(23, 6), Vector2(37, 6), Vector2(43, 13), Vector2(43, 27), Vector2(37, 35), Vector2(23, 35), Vector2(17, 27), Vector2(17, 13)]), ORANGE)
			c.draw_rect(Rect2(22, 14, 16, 3), WHITE)
			c.draw_rect(Rect2(22, 21, 16, 3), WHITE)
			c.draw_rect(Rect2(28, 35, 4, 12), INK)
			c.draw_colored_polygon(PackedVector2Array([Vector2(16, 54), Vector2(44, 54), Vector2(39, 47), Vector2(21, 47)]), ORANGE_DARK)
		"cooling":
			c.draw_colored_polygon(PackedVector2Array([Vector2(8, 8), Vector2(52, 8), Vector2(52, 52), Vector2(8, 52)]), WHITE)
			c.draw_polyline(PackedVector2Array([Vector2(8, 8), Vector2(52, 8), Vector2(52, 52), Vector2(8, 52), Vector2(8, 8)]), ORANGE_DARK, 3.0)
			for i in 4:
				var a := i * PI / 2.0
				c.draw_colored_polygon(PackedVector2Array([Vector2(30, 30), Vector2(30, 30) + Vector2(0, -20).rotated(a), Vector2(30, 30) + Vector2(12, -15).rotated(a)]), ORANGE)
			c.draw_colored_polygon(_hexagon(Vector2(30, 30), 4.5), INK)

# ---------- the shop: shelves with item cards, grouped by what they are for ----------
func _build_shop(box: VBoxContainer) -> void:
	var head := HBoxContainer.new()
	box.add_child(head)
	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title_box)
	title_box.add_child(_label("ITEM SHOP", 44, ORANGE_DARK))
	title_box.add_child(_label("Gear for the crew. Only the host can buy.", 15, MUTED))
	var badge := PanelContainer.new()
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.add_theme_stylebox_override("panel", _flat(ORANGE, ORANGE_DARK, 4, 14))
	head.add_child(badge)
	_money = _label("", 28, WHITE)
	_money.autowrap_mode = TextServer.AUTOWRAP_OFF
	_money.custom_minimum_size = Vector2(130, 0)
	_money.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.add_child(_money)
	for cat in SessionScript.CATEGORY_ORDER:
		box.add_child(_shelf(cat))
	var foot := PanelContainer.new()
	foot.add_theme_stylebox_override("panel", _flat(WHITE, ORANGE, 4, 14))
	box.add_child(foot)
	var fbox := VBoxContainer.new()
	fbox.add_theme_constant_override("separation", 10)
	foot.add_child(fbox)
	_next = _label("", 15, INK)
	fbox.add_child(_next)
	_start = Button.new()
	_start.custom_minimum_size = Vector2(0, 56)
	_style_button(_start)
	_start.add_theme_font_size_override("font_size", 22)
	_start.pressed.connect(func(): Net.leave_shop())
	fbox.add_child(_start)
	_refresh()

# one shelf: an orange tab with the name, the items standing on a plank
func _shelf(cat: String) -> Control:
	var shelf := VBoxContainer.new()
	shelf.add_theme_constant_override("separation", 0)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	shelf.add_child(row)
	var tab := PanelContainer.new()
	tab.custom_minimum_size = Vector2(170, 0)
	tab.add_theme_stylebox_override("panel", _flat(ORANGE, ORANGE_DARK, 0, 12))
	row.add_child(tab)
	var tv := VBoxContainer.new()
	tv.alignment = BoxContainer.ALIGNMENT_CENTER
	tab.add_child(tv)
	tv.add_child(_label(String(SessionScript.CATEGORIES[cat]["name"]).to_upper(), 18, WHITE))
	var own := _label("", 12, Color("#fff0e0"))
	tv.add_child(own)
	_owned[cat] = own
	for it in SessionScript.ITEMS:
		if it["cat"] == cat:
			row.add_child(_card(it))
	var plank := ColorRect.new()
	plank.color = ORANGE_DARK
	plank.custom_minimum_size = Vector2(0, 8)
	shelf.add_child(plank)
	return shelf

func _card(it: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 150)
	_cards[it["id"]] = card
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	v.add_child(top)
	top.add_child(_icon(it["cat"], int(it["tier"])))
	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(names)
	names.add_child(_label(it["name"], 17))
	var tag := _label("", 12, ORANGE_DARK)
	names.add_child(tag)
	_tier_tags[it["id"]] = tag
	var info := _label(it["info"], 12, MUTED)
	info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(info)
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 36)
	_style_button(b)
	var item_id: String = it["id"]
	b.pressed.connect(func(): Net.session_buy(item_id))
	v.add_child(b)
	_buttons[item_id] = b
	return card

func _refresh() -> void:
	if _money == null:
		return
	var s := Net.session
	var host := multiplayer.is_server()
	_money.text = "$ %d" % int(s.get("money", 0))
	for cat in SessionScript.CATEGORY_ORDER:
		(_owned[cat] as Label).text = "using: %s" % SessionScript.owned_name(s, cat)
	for it in SessionScript.ITEMS:
		var id: String = it["id"]
		var b: Button = _buttons[id]
		var status := SessionScript.item_status(s, id)
		(_tier_tags[id] as Label).text = "TIER %d" % int(it["tier"])
		# the card you are using gets a thick orange border and an orange tint
		var card: PanelContainer = _cards[id]
		if status == 1:
			card.add_theme_stylebox_override("panel", _flat(PEACH, ORANGE, 4, 10))
		else:
			card.add_theme_stylebox_override("panel", _flat(WHITE, ORANGE_LIGHT, 2, 10))
		match status:
			0:
				b.text = "BUY   $%d" % int(it["price"])
				b.disabled = not host
			1:
				b.text = "IN USE"
				b.disabled = true
			2:
				b.text = "you have a better one"
				b.disabled = true
			_:
				b.text = "$%d   (not enough)" % int(it["price"])
				b.disabled = true
	var roles := Net.next_roles()
	var parts: Array = []
	for id in roles:
		parts.append("%s = %s" % [Net.players.get(id, "?"), roles[id]])
	_next.text = "Next heist roles:  " + ",  ".join(parts) + "\nThe next heist is a little harder (faster guards, more events, less time). The host picks the level in the waiting room."
	_start.text = "BACK TO THE WAITING ROOM" if host else "Waiting for the host..."
	_start.disabled = not host
