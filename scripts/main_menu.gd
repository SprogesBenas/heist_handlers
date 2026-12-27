extends Control
# The main menu. A 3D office behind everything with your character in it. On the left: Play (makes a Steam lobby at once; the code is shown in the
# waiting room), Join Game (type a friend's code), Edit Character, Exit to desktop. Gear icon top left = settings. Edit Character hides the buttons,
# moves the character to the left and opens the editor (same as the wardrobe: scripts/customizer.gd) on the right; Back or Esc returns.
# SECRET DEBUG MODE: type  D E B U G  on the main menu (again = off). It adds "Play LAN" (host) and a LAN address + "Join LAN" above Play.
# More debug things can be added in _build_debug_box().

const WAITING_ROOM := "res://scenes/waiting_room.tscn"
const PROFILE_PATH := "user://profile.cfg"      # your name is remembered here
const CustomizerScript := preload("res://scripts/customizer.gd")
const UITheme := preload("res://scripts/ui_theme.gd")   # the colours of all the menus live there
const ORANGE := UITheme.ORANGE
const ORANGE_DARK := UITheme.ORANGE_DARK
const DEBUG_WORD := "DEBUG"

# the camera: h_offset moves the picture sideways (more = the character moves to the left of the screen)
const CAM_POS := Vector3(0.0, 1.7, 6.6)
const CAM_TARGET := Vector3(0.0, 1.2, 0.0)
const CAM_FOV := 38.0
const CAM_FRAC_MAIN := 0.62   # where the character stands across the screen (0 = left edge, 1 = right edge): just left of the middle, clear of the buttons
const CAM_FRAC_EDIT := 0.265  # ...and further left while you edit him (the editor is on the right)

var name_edit := LineEdit.new()
var addr_edit := LineEdit.new()
var code_edit := LineEdit.new()
var status := Label.new()
var _vp: SubViewport
var _cam: Camera3D
var _pivot: Node3D
var _rig: CharacterRig
var _left_box: VBoxContainer
var _join_box: Control
var _debug_box: VBoxContainer
var _debug_tag: Label
var _edit_panel: Control
var _back_btn: Button
var _gear: Button
var _editing := false
var _debug := false
var _typed := ""
var _last_drag := -10.0
var _t := 0.0
var _cam_tween: Tween

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = _make_theme()

	# the 3D scene fills the whole window
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	svc.mouse_filter = Control.MOUSE_FILTER_STOP
	svc.gui_input.connect(_on_scene_input)
	add_child(svc)
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.msaa_3d = Viewport.MSAA_4X
	svc.add_child(_vp)
	_build_scene(_vp)

	get_viewport().size_changed.connect(_on_window_resized)
	_build_left()
	_build_edit_panel()
	_build_corners()

	Net.joined.connect(_show_lobby)
	Net.lobby_ready.connect(_show_lobby)
	Net.connection_failed.connect(func(): _set_status("Connection failed. Is the host running?", true))
	Net.server_lost.connect(func(): _set_status("Lost connection to the host.", true))
	Net.steam_error.connect(func(msg: String): _set_status(msg, true))

	# coming back from a heist: we are still connected, so go to the lobby
	if Net.is_online():
		_show_lobby()
	else:
		_set_status(Net.menu_message, true)
		Net.menu_message = ""

# =====================================================================================================================
# the buttons on the left
# =====================================================================================================================
func _build_left() -> void:
	_left_box = VBoxContainer.new()
	_left_box.add_theme_constant_override("separation", 14)
	_left_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_left_box)
	_left_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT, Control.PRESET_MODE_MINSIZE, 80)
	_left_box.grow_vertical = Control.GROW_DIRECTION_BOTH

	for part in [["HEIST", Color.WHITE], ["HANDLERS", ORANGE]]:
		var tl := Label.new()
		tl.text = part[0]
		tl.add_theme_font_size_override("font_size", 72)
		tl.add_theme_color_override("font_color", part[1])
		tl.add_theme_color_override("font_outline_color", UITheme.INK)
		tl.add_theme_constant_override("outline_size", 16)
		tl.add_theme_constant_override("line_spacing", 0)
		_left_box.add_child(tl)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 18)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left_box.add_child(gap)

	_build_debug_box()
	_left_box.add_child(_big_button("Play", _on_play, "BigButtonMain"))
	_left_box.add_child(_big_button("Join Game", _toggle_join))
	_build_join_box()
	_left_box.add_child(_big_button("Edit Character", _open_edit))
	_left_box.add_child(_big_button("Exit to desktop", func(): get_tree().quit(), "BigButtonExit"))

func _build_join_box() -> void:
	var card := PanelContainer.new()
	card.visible = false
	card.add_theme_stylebox_override("panel", UITheme.box(UITheme.CREAM, 16, 14))
	_left_box.add_child(card)
	_join_box = card
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	card.add_child(v)
	var l := Label.new()
	l.text = "Your friend's lobby code"
	v.add_child(l)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	code_edit.placeholder_text = "ABC123"
	code_edit.max_length = 12
	code_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	code_edit.custom_minimum_size = Vector2(170, 48)
	code_edit.add_theme_font_size_override("font_size", 24)
	code_edit.text_changed.connect(_on_code_changed)
	code_edit.text_submitted.connect(func(_t: String): _on_join_steam())
	row.add_child(code_edit)
	var go := Button.new()
	go.text = "Join"
	go.theme_type_variation = "PrimaryButton"
	go.custom_minimum_size = Vector2(110, 48)
	go.focus_mode = Control.FOCUS_NONE
	go.pressed.connect(_on_join_steam)
	row.add_child(go)

# ---------- the secret debug mode ----------
func _build_debug_box() -> void:
	_debug_box = VBoxContainer.new()
	_debug_box.visible = false
	_debug_box.add_theme_constant_override("separation", 10)
	_left_box.add_child(_debug_box)
	_debug_box.add_child(_big_button("Play LAN", _on_host_lan, "BigButtonDebug"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_debug_box.add_child(row)
	addr_edit.text = "127.0.0.1"
	addr_edit.custom_minimum_size = Vector2(190, 48)
	addr_edit.add_theme_font_size_override("font_size", 20)
	addr_edit.text_submitted.connect(func(_t: String): _on_join_lan())
	row.add_child(addr_edit)
	var jb := Button.new()
	jb.text = "Join LAN"
	jb.custom_minimum_size = Vector2(130, 48)
	jb.focus_mode = Control.FOCUS_NONE
	jb.pressed.connect(_on_join_lan)
	row.add_child(jb)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 10)
	_debug_box.add_child(gap)

func _set_debug(on: bool) -> void:
	_debug = on
	_debug_box.visible = on
	_debug_tag.visible = on
	_set_status("Debug mode ON" if on else "Debug mode off")

# =====================================================================================================================
# edit character
# =====================================================================================================================
func _build_edit_panel() -> void:
	var panel := PanelContainer.new()
	panel.visible = false
	panel.add_theme_stylebox_override("panel", UITheme.box(UITheme.CREAM, 24, 22))
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_left = -560.0
	panel.offset_right = -36.0
	panel.offset_top = 36.0
	panel.offset_bottom = -36.0
	_edit_panel = panel
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	var h := Label.new()
	h.text = "Edit character"
	h.add_theme_font_size_override("font_size", 34)
	v.add_child(h)
	var nl := Label.new()
	nl.text = "YOUR NAME"
	nl.add_theme_font_size_override("font_size", 14)
	nl.add_theme_color_override("font_color", ORANGE_DARK)
	v.add_child(nl)
	name_edit.text = _load_name()
	name_edit.max_length = 20
	name_edit.placeholder_text = "Your name"
	name_edit.text_changed.connect(func(_t: String): _save_name())
	v.add_child(name_edit)
	var cust: Control = CustomizerScript.new()
	cust.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cust.shirt_changed.connect(func(c: Color):
		if _rig != null:
			_rig.set_shirt_color(c))
	v.add_child(cust)

func _open_edit() -> void:
	if _editing:
		return
	_editing = true
	_join_box.visible = false
	_fade(_left_box, false)
	_edit_panel.visible = true
	_edit_panel.modulate.a = 0.0
	_back_btn.visible = true
	_back_btn.modulate.a = 0.0
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_edit_panel, "modulate:a", 1.0, 0.35)
	tw.tween_property(_back_btn, "modulate:a", 1.0, 0.35)
	_move_camera(_shift_for(CAM_FRAC_EDIT))

func _close_edit() -> void:
	if not _editing:
		return
	_editing = false
	_fade(_edit_panel, false)
	_fade(_back_btn, false)
	_left_box.visible = true
	_left_box.modulate.a = 0.0
	create_tween().tween_property(_left_box, "modulate:a", 1.0, 0.35)
	_move_camera(_shift_for(CAM_FRAC_MAIN))

func _fade(c: Control, show: bool) -> void:
	var tw := create_tween()
	tw.tween_property(c, "modulate:a", 1.0 if show else 0.0, 0.25)
	if not show:
		tw.tween_callback(func(): c.visible = false)

# the sideways camera shift that puts the character at this fraction of the screen width (works for any window shape)
func _shift_for(frac: float) -> float:
	var size := get_viewport_rect().size
	var aspect := size.x / maxf(size.y, 1.0)
	var half_width := tan(deg_to_rad(CAM_FOV) * 0.5) * CAM_POS.distance_to(Vector3.ZERO) * aspect
	return (0.5 - frac) * 2.0 * half_width

func _on_window_resized() -> void:
	if _cam != null and (_cam_tween == null or not _cam_tween.is_running()):
		_cam.h_offset = _shift_for(CAM_FRAC_EDIT if _editing else CAM_FRAC_MAIN)

func _move_camera(shift: float) -> void:
	if _cam_tween != null:
		_cam_tween.kill()
	_cam_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_cam_tween.tween_property(_cam, "h_offset", shift, 0.6)

# =====================================================================================================================
# gear, back button, status, debug tag
# =====================================================================================================================
func _build_corners() -> void:
	_gear = Button.new()
	_gear.icon = _gear_icon()
	_gear.expand_icon = true
	_gear.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER   # (a Button puts its icon at the left unless told otherwise)
	_gear.theme_type_variation = "GearButton"
	_gear.custom_minimum_size = Vector2(68, 68)
	_gear.focus_mode = Control.FOCUS_NONE
	_gear.tooltip_text = "Settings"
	_gear.pressed.connect(_on_settings)
	_gear.mouse_entered.connect(func(): _turn_gear(true))
	_gear.mouse_exited.connect(func(): _turn_gear(false))
	add_child(_gear)
	_gear.position = Vector2(28, 28)
	_gear.size = Vector2(68, 68)
	_gear.pivot_offset = Vector2(34, 34)

	_back_btn = _big_button("< Back", _close_edit, "BigButtonExit")
	_back_btn.visible = false
	add_child(_back_btn)
	_back_btn.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 36)

	status.add_theme_font_size_override("font_size", 20)
	status.add_theme_color_override("font_outline_color", Color.WHITE)
	status.add_theme_constant_override("outline_size", 8)
	status.add_theme_color_override("font_color", ORANGE_DARK)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(status)
	status.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 24)
	status.grow_horizontal = Control.GROW_DIRECTION_BOTH

	_debug_tag = Label.new()
	_debug_tag.text = "DEBUG MODE  (type DEBUG again to turn off)"
	_debug_tag.visible = false
	_debug_tag.add_theme_font_size_override("font_size", 18)
	_debug_tag.add_theme_color_override("font_color", Color.WHITE)
	_debug_tag.add_theme_color_override("font_outline_color", Color(0.75, 0.15, 0.1))
	_debug_tag.add_theme_constant_override("outline_size", 10)
	_debug_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_debug_tag)
	_debug_tag.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 14)
	_debug_tag.grow_horizontal = Control.GROW_DIRECTION_BOTH

func _turn_gear(on: bool) -> void:
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_gear, "rotation_degrees", 90.0 if on else 0.0, 0.4)

# a gear drawn as a picture (no file needed)
func _gear_icon() -> ImageTexture:
	var n := 96
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c := Vector2(n, n) * 0.5
	for x in n:
		for y in n:
			var p := Vector2(x + 0.5, y + 0.5) - c
			var r := p.length()
			var a := atan2(p.y, p.x)
			var tooth := smoothstep(-0.25, 0.25, cos(a * 8.0))   # 8 teeth
			var outer := 33.0 + 11.0 * tooth
			if r <= outer and r >= 14.0:
				img.set_pixel(x, y, UITheme.INK)
	return ImageTexture.create_from_image(img)

# =====================================================================================================================
# input
# =====================================================================================================================
func _on_scene_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0 and _pivot != null:
		_pivot.rotation.y += event.relative.x * 0.012
		_last_drag = _t

# Esc = back; typing DEBUG = the secret mode (only keys that no text field used)
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key := event as InputEventKey
	if key.keycode == KEY_ESCAPE:
		if _editing:
			_close_edit()
			get_viewport().set_input_as_handled()
		elif _join_box.visible:
			_join_box.visible = false
			get_viewport().set_input_as_handled()
		return
	if _editing:
		return
	if key.keycode >= KEY_A and key.keycode <= KEY_Z:
		_typed = (_typed + char(key.keycode)).right(DEBUG_WORD.length())
		if _typed == DEBUG_WORD:
			_typed = ""
			_set_debug(not _debug)

func _process(delta: float) -> void:
	_t += delta
	if _pivot != null and _t - _last_drag > 2.5:   # left alone: he slowly looks around
		_pivot.rotation.y = lerp_angle(_pivot.rotation.y, PI + sin(_t * 0.5) * 0.45, 1.0 - exp(-delta * 2.0))

# =====================================================================================================================
# look
# =====================================================================================================================
func _make_theme() -> Theme:
	var t := UITheme.make()
	# the big menu buttons: cream, they light up (orange, bigger, dark outline) when the mouse is on them
	var variants := {
		"BigButton": [UITheme.CREAM, ORANGE, UITheme.INK],
		"BigButtonMain": [ORANGE, Color(1.0, 0.72, 0.25), UITheme.INK],
		"BigButtonExit": [UITheme.CREAM, Color(1.0, 0.45, 0.4), UITheme.INK],
		"BigButtonDebug": [Color(0.8, 1.0, 0.8), Color(0.45, 0.9, 0.5), UITheme.INK],
	}
	for v in variants:
		var cols: Array = variants[v]
		t.set_type_variation(v, "Button")
		var n := UITheme.box(cols[0], 18, 14)
		n.content_margin_left = 30
		n.set_border_width_all(3)
		n.border_color = Color(UITheme.ORANGE_DARK, 0.5)
		n.shadow_color = Color(0, 0, 0, 0.18)
		n.shadow_size = 6
		n.shadow_offset = Vector2(0, 4)
		var h := n.duplicate()
		h.bg_color = cols[1]
		h.border_color = cols[2]
		h.set_border_width_all(4)
		var p := h.duplicate()
		p.bg_color = (cols[1] as Color).darkened(0.12)
		t.set_stylebox("normal", v, n)
		t.set_stylebox("hover", v, h)
		t.set_stylebox("pressed", v, p)
		t.set_stylebox("focus", v, n)
		t.set_stylebox("disabled", v, n)
		for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			t.set_color(c, v, UITheme.INK)
		t.set_font_size("font_size", v, 30)
	# the round gear button
	t.set_type_variation("GearButton", "Button")
	var gn := UITheme.box(UITheme.CREAM, 34, 10)
	gn.set_border_width_all(3)
	gn.border_color = ORANGE
	var gh := gn.duplicate()
	gh.bg_color = ORANGE
	gh.border_color = UITheme.INK
	t.set_stylebox("normal", "GearButton", gn)
	t.set_stylebox("hover", "GearButton", gh)
	t.set_stylebox("pressed", "GearButton", gh)
	t.set_stylebox("focus", "GearButton", gn)
	t.set_constant("icon_max_width", "GearButton", 44)
	return t

func _big_button(text: String, cb: Callable, variation := "BigButton") -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = variation
	b.custom_minimum_size = Vector2(340, 66)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	b.mouse_entered.connect(func(): _hover(b, true))
	b.mouse_exited.connect(func(): _hover(b, false))
	return b

func _hover(b: Button, on: bool) -> void:
	b.pivot_offset = Vector2(0.0, b.size.y * 0.5)
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(b, "scale", Vector2(1.08, 1.08) if on else Vector2.ONE, 0.18)

func _set_status(msg: String, is_error := false) -> void:
	status.text = msg
	status.add_theme_color_override("font_color", Color(0.8, 0.15, 0.1) if is_error else ORANGE_DARK)

# ---------- name ----------
func _load_name() -> String:
	var cf := ConfigFile.new()
	if cf.load(PROFILE_PATH) == OK:
		var n := str(cf.get_value("profile", "name", ""))
		if n.strip_edges() != "":
			return n
	if SteamManager.steam_ok:
		return Steam.getPersonaName()
	return "Player%d" % randi_range(100, 999)

func _save_name() -> void:
	var cf := ConfigFile.new()
	cf.set_value("profile", "name", name_edit.text)
	cf.save(PROFILE_PATH)

# ---------- buttons ----------
func _toggle_join() -> void:
	_join_box.visible = not _join_box.visible
	if _join_box.visible:
		code_edit.grab_focus()

# the lobby code is always shown in capitals
func _on_code_changed(text: String) -> void:
	var up := text.to_upper()
	if up != text:
		var col := code_edit.caret_column
		code_edit.text = up
		code_edit.caret_column = col

func _on_settings() -> void:
	var pm := Net.get_node_or_null("PauseMenu")
	if pm != null:
		pm.open_settings()

# hosting or joining worked: everybody goes to the waiting room (scripts/waiting_room.gd), where the lobby code is shown
func _show_lobby() -> void:
	Net.goto_scene(WAITING_ROOM)

func _on_play() -> void:
	_set_status("Creating your Steam lobby...")
	Net.host_steam(name_edit.text)

func _on_join_steam() -> void:
	if code_edit.text.strip_edges() == "":
		_set_status("Type the lobby code of your friend's game first.", true)
		return
	_set_status("Looking for the game...")
	Net.join_steam(code_edit.text, name_edit.text)

func _on_host_lan() -> void:
	var err: int = Net.host(name_edit.text)
	if err != OK:
		_set_status("Could not host (error %d). Is another window already hosting?" % err, true)
		return
	_show_lobby()

func _on_join_lan() -> void:
	_set_status("Connecting...")
	var err: int = Net.join(addr_edit.text, name_edit.text)
	if err != OK:
		_set_status("Could not start connecting (error %d)." % err, true)

# =====================================================================================================================
# the 3D scene: an office with props, and your character
# =====================================================================================================================
func _build_scene(vp: SubViewport) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.72, 0.87, 1.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1.0, 0.96, 0.9)
	env.ambient_light_energy = 0.75
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()   # comes in through the window
	sun.rotation_degrees = Vector3(-42, 28, 0)
	sun.light_energy = 0.9
	sun.light_color = Color(1.0, 0.95, 0.82)
	sun.shadow_enabled = true
	vp.add_child(sun)
	_cam = Camera3D.new()
	_cam.fov = CAM_FOV
	_cam.h_offset = _shift_for(CAM_FRAC_MAIN)
	_cam.transform = Transform3D(Basis.looking_at(CAM_TARGET - CAM_POS, Vector3.UP), CAM_POS)
	vp.add_child(_cam)
	_build_office(vp)

	_pivot = Node3D.new()
	_pivot.rotation.y = PI   # (the model faces away from the camera otherwise)
	vp.add_child(_pivot)
	_rig = CharacterRig.new()
	_pivot.add_child(_rig)
	if _rig.build():
		_rig.set_shirt_color(Net.my_shirt)
		_rig.set_face_owner(multiplayer.get_unique_id())   # your face, and the mouth moves when you talk
	else:
		_rig.queue_free()
		_rig = null

func _mat(color: Color, emit := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 1.0
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emit
	return m

func _block(parent: Node3D, size: Vector3, pos: Vector3, color: Color, emit := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = _mat(color, emit)
	mi.mesh = bm
	mi.position = pos
	parent.add_child(mi)
	return mi

# puts one of the game's models into the room: scaled to this height, its feet at pos, turned by yaw (degrees)
func _model(parent: Node3D, file: String, height: float, pos: Vector3, yaw := 0.0) -> Node3D:
	var path := "res://assets/%s.glb" % file
	if not ResourceLoader.exists(path):
		return null
	var inst := (load(path) as PackedScene).instantiate() as Node3D
	var bb := _bounds(inst, Transform3D.IDENTITY)
	if bb.size.y <= 0.0001:
		return null
	var s := height / bb.size.y
	var holder := Node3D.new()
	holder.position = pos
	holder.rotation_degrees.y = yaw
	inst.scale = Vector3.ONE * s
	inst.position = Vector3(-(bb.position.x + bb.size.x * 0.5) * s, -bb.position.y * s, -(bb.position.z + bb.size.z * 0.5) * s)
	holder.add_child(inst)
	parent.add_child(holder)
	return holder

func _bounds(n: Node, xf: Transform3D) -> AABB:
	var out := AABB()
	var have := false
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		out = xf * (n as MeshInstance3D).get_aabb()
		have = true
	for c in n.get_children():
		if c is Node3D:
			var b := _bounds(c, xf * (c as Node3D).transform)
			if b.size != Vector3.ZERO:
				out = b if not have else out.merge(b)
				have = true
	return out

func _picture(parent: Node3D, pos: Vector3, size: Vector2, color: Color) -> void:
	_block(parent, Vector3(size.x + 0.14, size.y + 0.14, 0.05), pos, Color(0.35, 0.22, 0.12))
	_block(parent, Vector3(size.x, size.y, 0.06), pos + Vector3(0, 0, 0.01), Color(0.98, 0.95, 0.88))
	_block(parent, Vector3(size.x * 0.8, size.y * 0.55, 0.07), pos + Vector3(0, -size.y * 0.1, 0.02), color)
	_block(parent, Vector3(size.x * 0.35, size.y * 0.18, 0.07), pos + Vector3(-size.x * 0.2, size.y * 0.3, 0.02), color.lightened(0.3))

func _plant(parent: Node3D, pos: Vector3, scale: float) -> void:
	var holder := Node3D.new()
	holder.position = pos
	holder.scale = Vector3.ONE * scale
	parent.add_child(holder)
	var pot := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.30
	cm.bottom_radius = 0.22
	cm.height = 0.45
	cm.radial_segments = 8
	cm.material = _mat(Color(0.85, 0.42, 0.25))
	pot.mesh = cm
	pot.position.y = 0.225
	holder.add_child(pot)
	var leaf_cols := [Color(0.25, 0.7, 0.3), Color(0.35, 0.8, 0.35), Color(0.2, 0.6, 0.35)]
	var spots := [Vector3(0, 0.85, 0), Vector3(0.25, 0.7, 0.1), Vector3(-0.25, 0.72, -0.05), Vector3(0.05, 1.1, 0.12), Vector3(-0.12, 0.95, 0.2)]
	for i in spots.size():
		var leaf := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.28 - i * 0.02
		sm.height = sm.radius * 2.0
		sm.radial_segments = 7
		sm.rings = 4
		sm.material = _mat(leaf_cols[i % 3])
		leaf.mesh = sm
		leaf.position = spots[i]
		holder.add_child(leaf)

func _build_office(vp: Node) -> void:
	var room := Node3D.new()
	vp.add_child(room)
	var W := 12.0     # width (x from -6 to 6)
	var H := 3.6      # ceiling height
	var BACK := -3.0  # z of the back wall
	var wall := Color(1.0, 0.93, 0.78)
	var trim := Color(0.95, 0.62, 0.25)
	# floor (wooden planks in two tones), rug, ceiling, walls
	for i in 12:
		_block(room, Vector3(1.0, 0.1, 14.0), Vector3(-5.5 + i, -0.05, 4.0), Color(0.86, 0.62, 0.38) if i % 2 == 0 else Color(0.8, 0.56, 0.33))
	_block(room, Vector3(W, 0.1, 0.2), Vector3(0, H + 0.05, BACK), Color(0.98, 0.97, 0.94))
	_block(room, Vector3(W, 0.1, 14.0), Vector3(0, H + 0.05, 4.0), Color(0.98, 0.97, 0.94))
	_block(room, Vector3(W, H, 0.2), Vector3(0, H * 0.5, BACK - 0.1), wall)                       # back wall
	_block(room, Vector3(0.2, H, 14.0), Vector3(-W * 0.5 - 0.1, H * 0.5, 4.0), Color(1.0, 0.88, 0.7))   # left wall
	_block(room, Vector3(0.2, H, 14.0), Vector3(W * 0.5 + 0.1, H * 0.5, 4.0), Color(1.0, 0.88, 0.7))    # right wall
	_block(room, Vector3(W, 0.9, 0.06), Vector3(0, 0.45, BACK + 0.03), trim)                       # painted lower wall
	_block(room, Vector3(W, 0.08, 0.1), Vector3(0, 0.92, BACK + 0.05), Color(1.0, 0.97, 0.9))
	# the rug under the character
	var rug := MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = 2.2
	rm.bottom_radius = 2.2
	rm.height = 0.04
	rm.radial_segments = 24
	rm.material = _mat(Color(0.35, 0.62, 0.85))
	rug.mesh = rm
	rug.position = Vector3(0, 0.02, 0.2)
	room.add_child(rug)
	var rug2 := MeshInstance3D.new()
	var rm2 := CylinderMesh.new()
	rm2.top_radius = 1.6
	rm2.bottom_radius = 1.6
	rm2.height = 0.05
	rm2.radial_segments = 24
	rm2.material = _mat(Color(1.0, 0.8, 0.35))
	rug2.mesh = rm2
	rug2.position = Vector3(0, 0.025, 0.2)
	room.add_child(rug2)

	# a big window with sky, sun and a frame
	var wx := 2.4
	var wy := 2.0
	_block(room, Vector3(3.3, 2.1, 0.08), Vector3(wx, wy, BACK + 0.04), Color(0.55, 0.85, 1.0), 1.4)
	_block(room, Vector3(1.4, 0.7, 0.09), Vector3(wx + 0.7, wy - 0.55, BACK + 0.045), Color(0.75, 0.93, 1.0), 1.2)   # a cloud
	_block(room, Vector3(0.5, 0.5, 0.09), Vector3(wx - 1.0, wy + 0.5, BACK + 0.045), Color(1.0, 0.92, 0.45), 2.0)   # the sun
	var fr := Color(0.98, 0.97, 0.94)
	_block(room, Vector3(3.5, 0.14, 0.14), Vector3(wx, wy + 1.1, BACK + 0.08), fr)
	_block(room, Vector3(3.5, 0.14, 0.14), Vector3(wx, wy - 1.1, BACK + 0.08), fr)
	_block(room, Vector3(0.14, 2.3, 0.14), Vector3(wx - 1.7, wy, BACK + 0.08), fr)
	_block(room, Vector3(0.14, 2.3, 0.14), Vector3(wx + 1.7, wy, BACK + 0.08), fr)
	_block(room, Vector3(0.1, 2.1, 0.12), Vector3(wx, wy, BACK + 0.08), fr)
	_block(room, Vector3(3.3, 0.1, 0.12), Vector3(wx, wy, BACK + 0.08), fr)
	# pictures, clock, shelf
	_picture(room, Vector3(-3.0, 2.2, BACK + 0.06), Vector2(1.2, 0.9), Color(0.35, 0.7, 0.45))
	_picture(room, Vector3(-1.3, 2.4, BACK + 0.06), Vector2(0.8, 1.1), Color(0.9, 0.45, 0.35))
	_picture(room, Vector3(5.0, 2.3, BACK + 0.06), Vector2(1.0, 0.8), Color(0.45, 0.55, 0.9))
	_block(room, Vector3(2.0, 0.08, 0.35), Vector3(-4.6, 1.6, BACK + 0.2), Color(0.55, 0.35, 0.2))
	_model(room, "box", 0.35, Vector3(-5.1, 1.64, BACK + 0.25), 10.0)
	_model(room, "box", 0.28, Vector3(-4.65, 1.64, BACK + 0.25), -8.0)
	_model(room, "table_lamp", 0.42, Vector3(-4.1, 1.64, BACK + 0.25), 0.0)
	# ceiling lights
	for lx in [-3.2, 0.0, 3.2]:
		_block(room, Vector3(1.6, 0.06, 0.6), Vector3(lx, H - 0.02, -0.5), Color(1.0, 0.98, 0.9), 2.0)

	# props: wardrobe + water dispenser on the left, a work desk on the right, plants
	_model(room, "wardrobe", 2.3, Vector3(-4.7, 0.0, BACK + 0.6), 0.0)
	_model(room, "water_dispenser", 1.5, Vector3(-3.3, 0.0, BACK + 0.45), 0.0)
	_plant(room, Vector3(-2.3, 0.0, BACK + 0.5), 1.2)
	_plant(room, Vector3(5.3, 0.0, 0.5), 1.0)
	_model(room, "pc_table", 0.78, Vector3(4.0, 0.0, -1.7), 0.0)
	_model(room, "monitor", 0.5, Vector3(4.0, 0.78, -2.0), 0.0)
	_model(room, "pc_keyboard", 0.04, Vector3(4.0, 0.78, -1.55), 0.0)
	_model(room, "pc_chair", 1.0, Vector3(4.0, 0.0, -0.8), 180.0)
	_model(room, "office_door", 2.3, Vector3(-5.99, 0.0, 0.2), 90.0)
