extends CanvasLayer
# The Eyes' computer: all the cameras at once, and a big zoomed picture of the selected one.
# Aim with the arrows, zoom with the zoom key or the mouse wheel, and switch off a laser gate that the selected camera sees.

const TILE_SIZE := Vector2i(320, 180)
const ZOOM_SIZE := Vector2i(960, 540)
const TILE_FPS := 6.0
const ZOOM_FPS := 15.0
const FOV := 80.0
const ZOOMS := [1.0, 2.0, 4.0]
const AIM_REPEAT := 0.15   # while an arrow key is held, one step this often

# Mouse: click = select, drag = turn, wheel = zoom (inside its own picture), double click = full screen.
const COLS := 3
const ROWS := 2
const PER_PAGE := COLS * ROWS
const SIDE := 60.0         # width kept free at each side for the page / camera arrows
const BOTTOM := 112.0      # height kept free for the texts
const DRAG_STEP := 12.0    # pixels of dragging per aim step

var cs: Node
var gates: Node
var tiles: Array = []
var selected := 0
var page := 0
var full := false          # one camera over the whole screen
var zooms: Array = []      # camera -> index into ZOOMS
var aim_timer := 0.0
var hint := Label.new()
var gate_button := Button.new()
var big_sub := SubViewport.new()
var big_cam := Camera3D.new()
var big_back := ColorRect.new()
var big_rect := TextureRect.new()
var big_label := Label.new()
var prev_button := Button.new()
var next_button := Button.new()
var back_button := Button.new()
var _big_t := 0.0
var _drag := Vector2.INF    # where the drag has got to (INF = not dragging)
var _main_vp: Viewport

func setup(cam_system: Node, gate_system: Node) -> void:
	cs = cam_system
	gates = gate_system
	layer = 0
	_main_vp = get_viewport()
	_main_vp.disable_3d = true
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.04, 0.03)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var area := Control.new()   # the six pictures
	area.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	area.offset_left = SIDE
	area.offset_right = -SIDE
	area.offset_bottom = -BOTTOM
	area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(area)
	var n: int = cs.mounts.size()
	var shader: Shader = preload("res://shaders/feed.gdshader")
	for i in n:
		var sub := SubViewport.new()
		sub.size = TILE_SIZE
		sub.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(sub)
		var cam := _make_camera(sub)
		cam.global_transform = cs.mounts[i].global_transform
		var rect := _picture(sub.get_texture(), shader, 0.25)
		var cell := i % PER_PAGE
		rect.anchor_left = float(cell % COLS) / COLS
		rect.anchor_right = float(cell % COLS + 1) / COLS
		rect.anchor_top = float(cell / COLS) / ROWS
		rect.anchor_bottom = float(cell / COLS + 1) / ROWS
		rect.offset_left = 4.0
		rect.offset_top = 4.0
		rect.offset_right = -4.0
		rect.offset_bottom = -4.0
		rect.gui_input.connect(_on_picture_input.bind(i))
		area.add_child(rect)
		var label := Label.new()
		label.add_theme_font_size_override("font_size", 26)
		label.position = Vector2(8, 4)
		rect.add_child(label)
		var frame := ReferenceRect.new()                 # yellow border around the selected camera
		frame.editor_only = false
		frame.border_color = Color(1, 1, 0.3)
		frame.border_width = 4.0
		frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.add_child(frame)
		tiles.append({"sub": sub, "cam": cam, "rect": rect, "frame": frame, "label": label, "timer": float(i % PER_PAGE) / PER_PAGE / TILE_FPS})
		zooms.append(0)
	big_sub.size = ZOOM_SIZE
	big_sub.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(big_sub)
	big_cam = _make_camera(big_sub)
	big_back.color = bg.color
	big_back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	big_back.offset_bottom = -BOTTOM
	add_child(big_back)
	big_rect = _picture(big_sub.get_texture(), shader, 0.06)
	big_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	big_rect.offset_left = SIDE
	big_rect.offset_right = -SIDE
	big_rect.offset_bottom = -BOTTOM
	big_rect.gui_input.connect(_on_picture_input.bind(-1))
	big_back.add_child(big_rect)
	big_rect.offset_bottom = 0.0
	big_label.add_theme_font_size_override("font_size", 28)
	big_label.position = Vector2(12, 8)
	big_rect.add_child(big_label)
	_arrow(prev_button, "<", false, -1)
	_arrow(next_button, ">", true, 1)
	_button(back_button, "Back to all cameras", func(): _set_full(false))
	back_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	back_button.offset_left = -SIDE - 240.0
	back_button.offset_right = -SIDE - 8.0
	back_button.offset_top = 8.0
	back_button.offset_bottom = 48.0
	_button(gate_button, "", _switch_gate)
	gate_button.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	gate_button.grow_horizontal = Control.GROW_DIRECTION_BOTH
	gate_button.offset_top = -108.0
	gate_button.offset_bottom = -68.0
	Keys.live(hint, func(): return "click: select   |   drag: turn   |   wheel: zoom   |   double click: full screen   |   %s / right click: back" % Keys.label("interact"))
	hint.add_theme_font_size_override("font_size", 20)
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -60.0
	hint.offset_bottom = -28.0
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(hint)

func _button(b: Button, text: String, action: Callable) -> void:
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 22)
	b.pressed.connect(action)
	add_child(b)

func _arrow(b: Button, text: String, right: bool, step: int) -> void:
	_button(b, text, _arrow_pressed.bind(step))
	b.anchor_left = 1.0 if right else 0.0
	b.anchor_right = b.anchor_left
	b.anchor_top = 0.5
	b.anchor_bottom = 0.5
	b.offset_left = -SIDE + 6.0 if right else 6.0
	b.offset_right = -6.0 if right else SIDE - 6.0
	b.offset_top = -100.0
	b.offset_bottom = 40.0

# next / previous camera in full screen, next / previous page otherwise
func _arrow_pressed(step: int) -> void:
	if full:
		_select(clampi(selected + step, 0, tiles.size() - 1))
	else:
		page = clampi(page + step, 0, _pages() - 1)
		selected = page * PER_PAGE

func _pages() -> int:
	return maxi(1, ceili(float(tiles.size()) / PER_PAGE))

func _select(i: int) -> void:
	selected = i
	page = i / PER_PAGE
	_big_t = 0.0

func _set_full(on: bool) -> void:
	full = on
	_big_t = 0.0
	_drag = Vector2.INF

func _make_camera(sub: SubViewport) -> Camera3D:
	var cam := Camera3D.new()
	cam.keep_aspect = Camera3D.KEEP_WIDTH
	cam.fov = FOV
	cam.cull_mask = 5   # layers 1 and 3: the world and the Runner, not the camera hardware
	sub.add_child(cam)
	cam.current = true
	return cam

func _picture(tex: Texture2D, shader: Shader, grain: float) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = tex
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("grain", grain)
	rect.material = mat
	return rect

func _fov(i: int) -> float:
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(FOV) / 2.0) / ZOOMS[zooms[i]]))

# the gate the selected camera would work: the first one it sees
func _target_gate() -> int:
	var seen: Array = gates.seen_by(cs.mounts[selected])
	return -1 if seen.is_empty() else seen[0]

func _switch_gate() -> void:
	var g := _target_gate()
	if g >= 0:
		gates.request_off(g)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		for i in mini(tiles.size(), 9):
			if Keys.pressed(event, "cam%d" % (i + 1)):
				_select(i)
		if Keys.pressed(event, "zoom"):
			zooms[selected] = (zooms[selected] + 1) % ZOOMS.size()
		elif Keys.pressed(event, "gate"):
			_switch_gate()
		elif Keys.pressed(event, "interact") and full:
			_set_full(false)

# index = the small picture, -1 = the full screen one
func _on_picture_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseMotion:
		if _drag == Vector2.INF or (event.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			return
		var moved: Vector2 = event.global_position - _drag
		var dp := int(moved.x / DRAG_STEP)
		var dt := int(-moved.y / DRAG_STEP)
		if dp != 0 or dt != 0:
			_drag += Vector2(dp, -dt) * DRAG_STEP
			for k in maxi(absi(dp), absi(dt)):
				cs.request_aim(selected, signi(dp) if k < absi(dp) else 0, signi(dt) if k < absi(dt) else 0)
		return
	if not (event is InputEventMouseButton):
		return
	if not event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_drag = Vector2.INF
		return
	var i := selected if index < 0 else index
	match event.button_index:
		MOUSE_BUTTON_LEFT:
			_select(i)
			_drag = event.global_position
			if event.double_click and not full:
				_set_full(true)
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			_select(i)
			zooms[i] = clampi(zooms[i] + (1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1), 0, ZOOMS.size() - 1)
		MOUSE_BUTTON_RIGHT:
			if full:
				_set_full(false)

func _process(delta: float) -> void:
	_aim_input(delta)
	for i in tiles.size():
		var t: Dictionary = tiles[i]
		var shown: bool = i / PER_PAGE == page
		(t["rect"] as Control).visible = shown
		t["timer"] = float(t["timer"]) - delta
		if shown and not full and float(t["timer"]) <= 0.0:   # (not on screen: not drawn)
			t["timer"] = 1.0 / TILE_FPS
			(t["cam"] as Camera3D).global_transform = cs.mounts[i].global_transform
			(t["cam"] as Camera3D).fov = _fov(i)
			(t["sub"] as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE
		var label: Label = t["label"]
		label.text = "CAM %d" % (i + 1) + ("" if zooms[i] == 0 else "   %dx" % int(ZOOMS[zooms[i]]))
		label.add_theme_color_override("font_color", Color(1, 1, 0.3) if i == selected else Color.WHITE)
		(t["frame"] as ReferenceRect).visible = i == selected
	big_back.visible = full
	back_button.visible = full
	prev_button.visible = selected > 0 if full else page > 0
	next_button.visible = selected < tiles.size() - 1 if full else page < _pages() - 1
	if full:
		big_cam.global_transform = cs.mounts[selected].global_transform
		big_cam.fov = _fov(selected)
		_big_t -= delta
		if _big_t <= 0.0:
			_big_t = 1.0 / ZOOM_FPS
			big_sub.render_target_update_mode = SubViewport.UPDATE_ONCE
		big_label.text = "CAM %d    %dx" % [selected + 1, int(ZOOMS[zooms[selected]])]
	var g := _target_gate()
	gate_button.visible = g >= 0
	if g >= 0:
		gate_button.text = "CAM %d:  %s   (click or %s)" % [selected + 1, gates.status_text(g), Keys.label("gate")]
		var col := Color(1, 0.4, 0.4) if int(gates.gates[g]["state"]) == 0 else Color(0.4, 1, 0.5)
		gate_button.add_theme_color_override("font_color", col)
		gate_button.add_theme_color_override("font_hover_color", col)

# arrow keys turn the selected camera: left/right = sideways, up/down = tilt
func _aim_input(delta: float) -> void:
	var dp := int(Keys.down("aim_right")) - int(Keys.down("aim_left"))
	var dt := int(Keys.down("aim_up")) - int(Keys.down("aim_down"))
	if dp == 0 and dt == 0:
		aim_timer = 0.0
		return
	aim_timer -= delta
	if aim_timer <= 0.0:
		aim_timer = AIM_REPEAT
		cs.request_aim(selected, dp, dt)

func _exit_tree() -> void:
	if is_instance_valid(_main_vp):
		_main_vp.disable_3d = false
