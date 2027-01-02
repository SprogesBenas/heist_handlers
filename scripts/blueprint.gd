extends Control

var map: Array = []
var rot := 0
var mirror := false
var goal := Vector2i(-1, -1)
var cols := 0
var rows := 0
var pipes: Array = []
var seed_value := 0
var gate_marks: Array = []   # the level's GATES
var lock_marks := {}         # door cell -> lock colour

func set_marks(gates: Array, locks: Dictionary) -> void:
	gate_marks = gates
	lock_marks = locks
var cams: Dictionary = {}      # camera number -> cell
var cam_facing: Array = []     # "N" / "E" / "S" / "W" for camera 1, 2, 3...

# ---- the Navigator's own drawings on the plan (only on his screen) ----
const BAR_H := 58.0            # the tool bar along the top
const ERASE_RADIUS := 14.0
const PALETTE := [Color(1.0, 0.3, 0.3), Color(1.0, 0.62, 0.15), Color(1.0, 0.92, 0.25), Color(0.35, 1.0, 0.45), Color(0.3, 0.9, 1.0), Color(1.0, 0.45, 0.9)]
const WIDTHS := [3.0, 7.0]
var strokes: Array = []        # each: {"color": Color, "width": float, "points": PackedVector2Array}
var pen_color := 0
var pen_width := 0
var eraser_on := false         # the Eraser button (the right mouse button always erases)
var action := ""               # "draw" or "erase" while a mouse button is held
var hover := Vector2(-100, -100)

func setup(m: Array, rotation_steps: int, mirrored: bool, goal_cell: Vector2i, pipe_seed: int) -> void:
	map = m
	rot = rotation_steps
	mirror = mirrored
	goal = goal_cell
	rows = map.size()
	cols = (map[0] as String).length()
	seed_value = pipe_seed
	_make_pipes()
	Net.desk_data.connect(_on_desk_data)

# the plan is shared: what one Handler draws or turns, the others find on the computer too
func _share() -> void:
	Net.send_desk_data("plan", [rot, mirror, strokes])

func _on_desk_data(kind: String, data: Variant) -> void:
	if kind != "plan" or not (data is Array) or data.size() != 3:
		return
	rot = data[0]
	mirror = data[1]
	strokes = data[2]
	queue_redraw()

# where the plan sits on the screen: [origin, pixels per cell]
func _layout() -> Array:
	var fw := float(rows if rot % 2 == 1 else cols)
	var fh := float(cols if rot % 2 == 1 else rows)
	var avail := Vector2(size.x - 60.0, size.y - 90.0)
	var s := minf(avail.x / fw, avail.y / fh)
	return [Vector2(30.0, 60.0) + (avail - Vector2(fw, fh) * s) / 2.0, s]

# the other way round from _tf: from the turned picture back to map cells
func _untf(p: Vector2) -> Vector2:
	var w := float(rows if rot % 2 == 1 else cols)
	var h := float(cols if rot % 2 == 1 else rows)
	for i in rot:
		p = Vector2(p.y, w - p.x)
		var t := w
		w = h
		h = t
	if mirror:
		p.x = float(cols) - p.x
	return p

# turn the plan a quarter, or flip it: the drawings stay on the same spots of the building
func change_view(turn: bool) -> void:
	var before := _layout()
	var cells: Array = []
	for st in strokes:
		var list := PackedVector2Array()
		for q in (st["points"] as PackedVector2Array):
			list.append(_untf((q - (before[0] as Vector2)) / float(before[1])))
		cells.append(list)
	if turn:
		rot = (rot + 1) % 4
	else:
		# flip what you SEE left to right (after a quarter turn that is the other axis of the map)
		mirror = not mirror
		if rot % 2 == 1:
			rot = (rot + 2) % 4
	var after := _layout()
	for i in strokes.size():
		var list := PackedVector2Array()
		for c in (cells[i] as PackedVector2Array):
			list.append((after[0] as Vector2) + _tf(c) * float(after[1]))
		strokes[i]["points"] = list
	queue_redraw()
	_share()

# the Navigator sees where the numbered cameras are (and which way each one looks)
func set_cameras(cells: Dictionary, facing: Array) -> void:
	cams = cells
	cam_facing = facing

func _process(_delta: float) -> void:
	queue_redraw()

func _is_wall(c: int, r: int) -> bool:
	if r < 0 or r >= rows or c < 0 or c >= cols:
		return false
	return (map[r] as String)[c] == "#"

func _is_door(c: int, r: int) -> bool:
	if r < 0 or r >= rows or c < 0 or c >= cols:
		return false
	return (map[r] as String)[c] == "D"

func _make_pipes() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var count := 0
	var tries := 0
	while count < 7 and tries < 200:
		tries += 1
		var c := rng.randi_range(1, cols - 2)
		var r := rng.randi_range(1, rows - 2)
		if _is_wall(c, r) or _is_door(c, r):
			continue
		var horizontal := rng.randi() % 2 == 0
		var d := Vector2i(1, 0) if horizontal else Vector2i(0, 1)
		var len := 0
		var cc := c
		var rr := r
		while len < rng.randi_range(3, 9) and not _is_wall(cc + d.x, rr + d.y) and not _is_door(cc + d.x, rr + d.y):
			cc += d.x
			rr += d.y
			len += 1
		if len < 3:
			continue
		var off := 0.2 if rng.randi() % 2 == 0 else 0.8
		var a := Vector2(c + 0.5, r + off) if horizontal else Vector2(c + off, r + 0.5)
		var b := Vector2(cc + 0.5, rr + off) if horizontal else Vector2(cc + off, rr + 0.5)
		pipes.append([a, b])
		count += 1

# apply the random mirror + rotation to a point given in cell units
func _tf(p: Vector2) -> Vector2:
	var w := float(cols)
	var h := float(rows)
	if mirror:
		p.x = w - p.x
	for i in rot:
		p = Vector2(h - p.y, p.x)
		var t := w
		w = h
		h = t
	return p

func _draw() -> void:
	var bg := Color(0.04, 0.17, 0.45)
	var line := Color(0.92, 0.96, 1.0)
	draw_rect(Rect2(Vector2.ZERO, size), bg)

	var fw := float(rows if rot % 2 == 1 else cols)
	var fh := float(cols if rot % 2 == 1 else rows)
	var margin := 30.0
	var top := 60.0
	var avail := Vector2(size.x - margin * 2.0, size.y - top - margin)
	var s := minf(avail.x / fw, avail.y / fh)
	var origin := Vector2(margin, top) + (avail - Vector2(fw, fh) * s) / 2.0

	# walls: draw only the edges that face a non-wall cell
	for r in rows:
		for c in cols:
			if not _is_wall(c, r):
				continue
			if not _is_wall(c, r - 1):
				_seg(Vector2(c, r), Vector2(c + 1, r), origin, s, line, 2.0)
			if not _is_wall(c, r + 1):
				_seg(Vector2(c, r + 1), Vector2(c + 1, r + 1), origin, s, line, 2.0)
			if not _is_wall(c - 1, r):
				_seg(Vector2(c, r), Vector2(c, r + 1), origin, s, line, 2.0)
			if not _is_wall(c + 1, r):
				_seg(Vector2(c + 1, r), Vector2(c + 1, r + 1), origin, s, line, 2.0)

	# doors: a thin line across the opening
	for r in rows:
		for c in cols:
			if _is_door(c, r):
				if _is_wall(c - 1, r) and _is_wall(c + 1, r):
					_seg(Vector2(c, r + 0.5), Vector2(c + 1, r + 0.5), origin, s, line, 4.0)
				else:
					_seg(Vector2(c + 0.5, r), Vector2(c + 0.5, r + 1), origin, s, line, 4.0)

	# decorative pipes
	var dim := Color(line.r, line.g, line.b, 0.35)
	for p in pipes:
		_seg(p[0], p[1], origin, s, dim, 1.0)
		draw_circle(origin + _tf(p[0]) * s, 3.0, dim)
		draw_circle(origin + _tf(p[1]) * s, 3.0, dim)

	# the goal (no start marker, on purpose)
	if goal.x >= 0:
		var g := origin + _tf(Vector2(goal.x + 0.5, goal.y + 0.5)) * s
		var rad := s * 0.8
		draw_arc(g, rad, 0.0, TAU, 32, line, 3.0)
		draw_line(g + Vector2(-rad, -rad) * 0.6, g + Vector2(rad, rad) * 0.6, line, 3.0)
		draw_line(g + Vector2(-rad, rad) * 0.6, g + Vector2(rad, -rad) * 0.6, line, 3.0)
		draw_string(ThemeDB.fallback_font, g + Vector2(rad + 6.0, 6.0), "TARGET", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, line)

	# laser gates (dashed red) and locked doors (their colour and first letter)
	for gm in gate_marks:
		var half := Vector2(float(gm["len"]) / 4.0, 0.0) if int(gm["axis"]) == 0 else Vector2(0.0, float(gm["len"]) / 4.0)
		var at: Vector2 = gm["pos"]
		draw_dashed_line(origin + _tf(at - half) * s, origin + _tf(at + half) * s, Color(1.0, 0.25, 0.25), 4.0, s * 0.3)
	for cell in lock_marks:
		var lp := origin + _tf(Vector2(cell.x + 0.5, cell.y + 0.5)) * s
		var col := Color(0.2, 0.9, 0.35) if lock_marks[cell] == "green" else Color(0.3, 0.6, 1.0)
		draw_circle(lp, s * 0.45, col)
		draw_string(ThemeDB.fallback_font, lp + Vector2(-s * 0.45, 5.0), str(lock_marks[cell]).left(1).to_upper(), HORIZONTAL_ALIGNMENT_CENTER, s * 0.9, 16, Color.BLACK)

	# the numbered cameras
	var face_dirs := {"N": Vector2(0, -1), "E": Vector2(1, 0), "S": Vector2(0, 1), "W": Vector2(-1, 0),
		"NE": Vector2(0.7, -0.7), "NW": Vector2(-0.7, -0.7), "SE": Vector2(0.7, 0.7), "SW": Vector2(-0.7, 0.7)}
	for n in cams:
		var cell: Vector2i = cams[n]
		var centre := Vector2(cell.x + 0.5, cell.y + 0.5)
		var p := origin + _tf(centre) * s
		var r := s * 0.55
		draw_circle(p, r, Color(0.05, 0.08, 0.12))
		draw_arc(p, r, 0.0, TAU, 24, line, 2.0)
		draw_string(ThemeDB.fallback_font, p + Vector2(-r, 7.0), str(n), HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, 20, line)
		var f: String = cam_facing[n - 1] if n - 1 < cam_facing.size() else "S"
		if face_dirs.has(f):
			var d: Vector2 = (_tf(centre + face_dirs[f]) - _tf(centre)).normalized()
			var side := Vector2(-d.y, d.x)
			var tip := p + d * (r + s * 0.9)
			draw_line(p + d * r + side * r * 0.5, tip, line, 2.0)
			draw_line(p + d * r - side * r * 0.5, tip, line, 2.0)

	_draw_notes()

# ---------- drawing on the plan ----------
# left mouse: draw (or erase with the Eraser button on)   right mouse: erase   Ctrl+Z: undo last line
func _tool_rects() -> Dictionary:
	var r := {}
	var x := 30.0
	for i in PALETTE.size():
		r["color%d" % i] = Rect2(x, 12.0, 34.0, 34.0)
		x += 42.0
	x += 14.0
	r["eraser"] = Rect2(x, 12.0, 90.0, 34.0)
	x += 98.0
	r["size"] = Rect2(x, 12.0, 112.0, 34.0)
	x += 120.0
	r["undo"] = Rect2(x, 12.0, 76.0, 34.0)
	x += 84.0
	r["clear"] = Rect2(x, 12.0, 76.0, 34.0)
	x += 90.0
	r["rotate"] = Rect2(x, 12.0, 90.0, 34.0)
	x += 98.0
	r["flip"] = Rect2(x, 12.0, 76.0, 34.0)
	return r

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var pos: Vector2 = event.position
		if event.pressed:
			if pos.y < BAR_H:
				if event.button_index == MOUSE_BUTTON_LEFT:
					_click_tool(pos)
			elif event.button_index == MOUSE_BUTTON_RIGHT or (event.button_index == MOUSE_BUTTON_LEFT and eraser_on):
				action = "erase"
				_erase_at(pos)
			elif event.button_index == MOUSE_BUTTON_LEFT:
				action = "draw"
				strokes.append({"color": PALETTE[pen_color], "width": WIDTHS[pen_width], "points": PackedVector2Array([pos])})
		else:
			if action != "":
				_share()
			action = ""
		accept_event()
	elif event is InputEventMouseMotion:
		hover = event.position
		var left: bool = (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
		var right: bool = (event.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0
		if action != "" and not left and not right:
			action = ""   # the button was let go outside the monitor
			_share()
		if action == "erase":
			_erase_at(event.position)
		elif action == "draw" and not strokes.is_empty() and event.position.y >= BAR_H:
			var pts: PackedVector2Array = strokes[strokes.size() - 1]["points"]
			if pts[pts.size() - 1].distance_to(event.position) >= 2.5:
				pts.append(event.position)
				strokes[strokes.size() - 1]["points"] = pts

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.ctrl_pressed and Keys.pressed(event, "undo"):
		undo()

func _click_tool(pos: Vector2) -> void:
	var rects := _tool_rects()
	for i in PALETTE.size():
		if rects["color%d" % i].has_point(pos):
			pen_color = i
			eraser_on = false
	if rects["eraser"].has_point(pos):
		eraser_on = not eraser_on
	elif rects["size"].has_point(pos):
		pen_width = (pen_width + 1) % WIDTHS.size()
	elif rects["undo"].has_point(pos):
		undo()
	elif rects["clear"].has_point(pos):
		strokes.clear()
		_share()
	elif rects["rotate"].has_point(pos):
		change_view(true)
	elif rects["flip"].has_point(pos):
		change_view(false)

func undo() -> void:
	if not strokes.is_empty():
		strokes.pop_back()
		_share()

# removes every line that passes near the point
func _erase_at(p: Vector2) -> void:
	for i in range(strokes.size() - 1, -1, -1):
		var pts: PackedVector2Array = strokes[i]["points"]
		var hit := false
		if pts.size() == 1:
			hit = pts[0].distance_to(p) <= ERASE_RADIUS
		else:
			for k in pts.size() - 1:
				if Geometry2D.get_closest_point_to_segment(p, pts[k], pts[k + 1]).distance_to(p) <= ERASE_RADIUS:
					hit = true
					break
		if hit:
			strokes.remove_at(i)

func _draw_notes() -> void:
	for st in strokes:
		var pts: PackedVector2Array = st["points"]
		var col: Color = st["color"]
		var w: float = st["width"]
		if pts.size() == 1:
			draw_circle(pts[0], w / 2.0, col)
		else:
			draw_polyline(pts, col, w, true)
			draw_circle(pts[0], w / 2.0, col)
			draw_circle(pts[pts.size() - 1], w / 2.0, col)
	# the tool bar
	draw_rect(Rect2(0, 0, size.x, BAR_H), Color(0.03, 0.11, 0.3))
	var font := ThemeDB.fallback_font
	var rects := _tool_rects()
	for i in PALETTE.size():
		var rc: Rect2 = rects["color%d" % i]
		draw_rect(rc, PALETTE[i])
		if i == pen_color and not eraser_on:
			draw_rect(rc.grow(4.0), Color(1, 1, 1), false, 3.0)
	_draw_button(rects["eraser"], "Eraser", eraser_on)
	_draw_button(rects["size"], "Pen: " + ("thin" if pen_width == 0 else "thick"), false)
	_draw_button(rects["undo"], "Undo", false)
	_draw_button(rects["clear"], "Clear", false)
	_draw_button(rects["rotate"], "Rotate", false)
	_draw_button(rects["flip"], "Flip", false)
	var hint_x: float = rects["flip"].end.x + 16.0
	draw_string(font, Vector2(hint_x, 36.0), "Left mouse: draw    Right mouse: erase    Ctrl+%s: undo" % Keys.label("undo"), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.75, 0.85, 1.0, 0.8))
	# the pen / eraser outline under the mouse
	if hover.y >= BAR_H:
		if eraser_on or action == "erase":
			draw_arc(hover, ERASE_RADIUS, 0.0, TAU, 20, Color(1, 1, 1, 0.8), 2.0)
		else:
			draw_arc(hover, WIDTHS[pen_width] / 2.0 + 2.0, 0.0, TAU, 14, PALETTE[pen_color], 1.5)

func _draw_button(rc: Rect2, text: String, on: bool) -> void:
	draw_rect(rc, Color(0.2, 0.4, 0.8) if on else Color(0.08, 0.22, 0.5))
	draw_rect(rc, Color(0.92, 0.96, 1.0), false, 2.0)
	draw_string(ThemeDB.fallback_font, rc.position + Vector2(0.0, 23.0), text, HORIZONTAL_ALIGNMENT_CENTER, rc.size.x, 18, Color(0.92, 0.96, 1.0))

func _seg(a: Vector2, b: Vector2, origin: Vector2, s: float, col: Color, width: float) -> void:
	draw_line(origin + _tf(a) * s, origin + _tf(b) * s, col, width)
