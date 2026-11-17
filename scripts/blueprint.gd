extends Control

var map: Array = []
var rot := 0
var mirror := false
var goal := Vector2i(-1, -1)
var time_left := -1.0
var cols := 0
var rows := 0
var pipes: Array = []

func setup(m: Array, rotation_steps: int, mirrored: bool, goal_cell: Vector2i) -> void:
	map = m
	rot = rotation_steps
	mirror = mirrored
	goal = goal_cell
	rows = map.size()
	cols = (map[0] as String).length()
	_make_pipes()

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
	var count := 0
	var tries := 0
	while count < 7 and tries < 200:
		tries += 1
		var c := randi_range(1, cols - 2)
		var r := randi_range(1, rows - 2)
		if _is_wall(c, r) or _is_door(c, r):
			continue
		var horizontal := randi() % 2 == 0
		var d := Vector2i(1, 0) if horizontal else Vector2i(0, 1)
		var len := 0
		var cc := c
		var rr := r
		while len < randi_range(3, 9) and not _is_wall(cc + d.x, rr + d.y) and not _is_door(cc + d.x, rr + d.y):
			cc += d.x
			rr += d.y
			len += 1
		if len < 3:
			continue
		var off := 0.2 if randi() % 2 == 0 else 0.8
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

	# timer (Navigator only)
	if time_left >= 0.0:
		var m := int(time_left) / 60
		var sec := int(time_left) % 60
		var tcol := Color(1, 0.35, 0.3) if time_left < 30.0 else line
		draw_string(ThemeDB.fallback_font, Vector2(margin, 40), "TIME LEFT  %02d:%02d" % [m, sec], HORIZONTAL_ALIGNMENT_LEFT, -1, 30, tcol)

func _seg(a: Vector2, b: Vector2, origin: Vector2, s: float, col: Color, width: float) -> void:
	draw_line(origin + _tf(a) * s, origin + _tf(b) * s, col, width)
