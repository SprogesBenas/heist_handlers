extends Node3D
# The phone: raised in front of the camera with P (when you are not at a monitor) and used with the arrow keys.
# Used by the Runner and by every Handler (they are created in player.gd and handler_room.gd).
#
# Home screen: arrow keys move, ENTER opens an app, ESC leaves an app (and puts the phone away from the home screen).
# Apps:
#   Messages = the group chat of everybody in the heist (type, ENTER sends)
#   Flappy   = a little flappy bird game (UP arrow or SPACE to flap)
#   (the others do nothing yet)
# Aunt Linda's incoming call covers everything:
#   call_mode 1 = ringing: LEFT arrow declines, RIGHT arrow answers
#   call_mode 2 = on the call (shows what she is saying)
#
# The model is assets/phone.glb. It is built lying flat (screen up, length along z), 1 unit long, so it is scaled to
# PHONE_LENGTH metres and turned so the screen faces you. The screen picture is a flat sprite in front of the model's
# screen, drawn from a small SubViewport with the phone's interface.

signal call_answered
signal call_declined

const MODEL_PATH := "res://assets/phone.glb"
const HidingBoxScript := preload("res://scripts/hiding_box.gd")
const PHONE_LENGTH := 0.36             # metres: twice the size of a real phone, so it is easy to read at arm's length (the model is 1.0 long, 0.54 wide, 0.06 thick)
const SCREEN_W_UNITS := 0.486          # the screen of the model: 0.486 wide, 0.9 long (model units)
const SCREEN_LIFT := 0.0535 * PHONE_LENGTH   # the screen is 0.05 model units above the middle of the phone, plus a little
const UI_W := 380
const UI_H := 700
const HELD_POS := Vector3(0.0, -0.12, -0.62)     # in camera space: held out at arm's length, low and in the middle of the view
const HIDDEN_POS := Vector3(0.0, -0.80, -0.62)
# the phone may not go through the floor, walls, furniture or the walls of a hiding box: it is pulled towards the camera until it fits.
# These points (in the phone's own space, around its middle) are the parts that are checked: the middle, the top, the bottom and the two hands.
const FIT_POINTS := [Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.2, 0.0), Vector3(0.0, -0.2, 0.0), Vector3(-0.22, 0.0, -0.05), Vector3(0.22, 0.0, -0.05)]
const FIT_GAP := 0.05                  # metres between the phone and the surface
const FIT_MIN := 0.12                  # the phone never comes closer to the camera than this fraction of its normal distance
const BOX_WALL_GAP := 0.04
# the others see what is on your phone: a small picture of the screen is sent a few times a second while the phone is up
const SHARE_W := 114
const SHARE_H := 210
const SHARE_INTERVAL := 0.2          # seconds between two pictures
const SHARE_QUALITY := 0.6           # JPEG quality (a picture is about 3 KB)
# the phone's flash (the flashlight is the phone's flash): a little lamp on the BACK of the phone, near the top, pointing away from you
const FLASH_POS := Vector3(-0.075, 0.14, -0.016)   # in the phone's own space (-Z = out of the back)
const FLASH_TILT := 8.0                            # degrees: the held phone is tilted back this much, the beam is turned back to level
# both hands hold the phone by its sides (the hands are the character's hand cubes). In the phone's own space: +Z towards you.
const TEEN_MODEL := "res://assets/character_teen.glb"
const HAND_X := 0.127
const HAND_Y := -0.06
const HAND_Z := -0.05
const HAND_SCALE := 0.8
const COLS := 3
const APPS := ["Messages", "Flappy"]
const MAX_CHARS := 100
const CHAT_KEEP := 200
const ROLE_COLORS := {"Runner": "ffaa44", "Handler": "6ab0ff", "Navigator": "6ab0ff", "Eyes": "6be07a", "Locksmith": "f2d95c", "Hacker": "c58aff"}
# flappy bird (the numbers are in phone-screen pixels)
const FL_GRAVITY := 1500.0
const FL_FLAP := -470.0
const FL_SPEED := 170.0
const FL_GAP := 190.0
const FL_PIPE_W := 66.0
const FL_SPACING := 220.0
const FL_GROUND_Y := 630.0
const FL_BIRD_X := 90.0
const FL_BIRD_W := 32.0
const FL_BIRD_H := 26.0
const APP_COLORS := [Color(0.25, 0.65, 0.95), Color(0.75, 0.85, 0.25)]

var is_open := false
var _base_pos := Vector3.ZERO       # where the phone wants to be (the slide tween moves this one); the real position is this, pulled in if something is in the way
var _fit := 1.0                     # 1 = the phone is where it wants to be, less = pulled towards the camera
var _follow := false                # true when the phone sits in front of a camera (not the copy that the character holds in his hands)
var _exclude: Array[RID] = []
var _exclude_ready := false
var _is_ghost := false
var _share_t := 0.0
var _screen_mat: StandardMaterial3D   # (ghost phones) the material of the glowing screen: it shows the picture that comes in
var _screen_tex: ImageTexture
var _flash := false                 # the flash is on (the lamp and the glow on the back are showing)
var _led: MeshInstance3D            # the bright little lamp on the back
var _glow: MeshInstance3D           # the soft glow round it
var _light: SpotLight3D             # only when this phone makes its own light (see add_light); the Runner's own light is handed over with attach_light
var call_mode := 0
var selected := 0
var _vp: SubViewport
var _home: Control
var _frames: Array = []
var _call: Control
var _call_sub: Label
var _call_line: Label
var _call_buttons: Control
var _tween: Tween
var app := ""                       # "" = home screen, "messages", "flappy"
static var chat_history: Array = [] # {name, role, text}: kept for the whole session, shared by every phone on this machine
var unread := 0
var _typed := ""
var _next_send := 0.0
var _chat: Control
var _chat_log: RichTextLabel
var _chat_input: Label
var _chat_title: Label
var _badge: Control
var _badge_label: Label
var _toast: Label
var _toast_t := 0.0
var _flappy: Control
var _fl_bird: ColorRect
var _fl_score: Label
var _fl_msg: Label
var _fl_pipes: Array = []
var _fl_state := 0                  # 0 ready, 1 playing, 2 dead
var _fl_y := 0.0
var _fl_v := 0.0
var _fl_points := 0
var _fl_dead_t := 0.0
var _fl_t := 0.0
static var flappy_best := 0

# ghost = true: only the model with a plain glowing screen, for the copy of the Runner that the Handlers see
# (his feed and the cameras). It has no interface and does not listen to anything.
# layer_bit: which visibility layer a ghost phone is on (1 = what the local camera sees, 2 = only the Runner's feed,
# 4 = only the camera tiles / the characters' layer). with_hands: false when the character's own hands are used instead.
func build(ghost := false, layer_bit := 1, with_hands := true) -> void:
	visible = false
	_is_ghost = ghost
	_base_pos = HELD_POS if ghost else HIDDEN_POS
	position = _base_pos
	_follow = (not ghost) or with_hands
	rotation_degrees = Vector3(-8.0, 0.0, 0.0)
	if ghost:
		_build_model(true, with_hands)
		_set_layers(self, layer_bit)
		_no_shadows(self)
		return
	_build_ui()
	_build_model()
	_no_shadows(self)
	set_call(0)
	_update_selection()
	_update_screens()
	Net.event_received.connect(_on_net_event)

func _build_model(ghost := false, with_hands := true) -> void:
	var scene := load(MODEL_PATH) as PackedScene
	if scene != null:
		var model := scene.instantiate() as Node3D
		# lying flat (screen = +Y, top end = +Z)  ->  standing up facing you (screen = +Z, top end = +Y)
		model.transform.basis = Basis(Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)).scaled(Vector3.ONE * PHONE_LENGTH)
		add_child(model)
	else:
		push_warning("phone.gd: %s is missing, using a plain box" % MODEL_PATH)
		var box := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.084, 0.155, 0.0093)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.1, 0.1, 0.12)
		bm.material = mat
		box.mesh = bm
		box.position = Vector3(0.0, 0.0, 0.0047)
		add_child(box)
	_build_flash_visuals()
	if ghost:
		var glow := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(SCREEN_W_UNITS * PHONE_LENGTH, 0.9 * PHONE_LENGTH)
		var gm := StandardMaterial3D.new()
		gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		gm.albedo_color = Color(0.35, 0.55, 0.95)
		quad.material = gm
		glow.mesh = quad
		glow.position = Vector3(0.0, 0.0, SCREEN_LIFT)
		_screen_mat = gm
		add_child(glow)
		if with_hands:
			_build_hands()
		return
	var sprite := Sprite3D.new()
	sprite.texture = _vp.get_texture()
	sprite.pixel_size = SCREEN_W_UNITS * PHONE_LENGTH / UI_W
	sprite.shaded = false
	sprite.double_sided = false
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	sprite.position = Vector3(0.0, 0.0, SCREEN_LIFT)
	add_child(sprite)
	_build_hands()

# two hands (the character's hand cubes) holding the phone by its sides
func _build_hands() -> void:
	var inst: Node = null
	var scene := load(TEEN_MODEL) as PackedScene
	if scene != null:
		inst = scene.instantiate()
	for side in [-1.0, 1.0]:
		var hand := MeshInstance3D.new()
		var src: MeshInstance3D = null
		if inst != null:
			src = inst.find_child("Hand_L" if side < 0.0 else "Hand_R", true, false) as MeshInstance3D
		if src != null:
			hand.mesh = src.mesh
		else:
			var bm := BoxMesh.new()
			bm.size = Vector3(0.157, 0.157, 0.157)
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color(0.95, 0.78, 0.65)
			bm.material = mat
			hand.mesh = bm
		hand.scale = Vector3.ONE * HAND_SCALE
		hand.position = Vector3(side * HAND_X, HAND_Y, HAND_Z)
		hand.rotation_degrees = Vector3(0.0, 0.0, -side * 8.0)
		add_child(hand)
	if inst != null:
		inst.queue_free()

# the lamp and the glow on the back of the phone (hidden until the flash is on)
func _build_flash_visuals() -> void:
	_led = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.013
	sm.height = 0.026
	var lm := StandardMaterial3D.new()
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.albedo_color = Color(1.0, 0.98, 0.85)
	sm.material = lm
	_led.mesh = sm
	_led.position = FLASH_POS
	_led.visible = false
	add_child(_led)
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.97, 0.8, 1.0))
	g.set_color(1, Color(1.0, 0.97, 0.8, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 64
	tex.height = 64
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	gm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	gm.albedo_texture = tex
	var qm := QuadMesh.new()
	qm.size = Vector2(0.2, 0.2)
	qm.material = gm
	_glow = MeshInstance3D.new()
	_glow.mesh = qm
	_glow.position = FLASH_POS + Vector3(0.0, 0.0, -0.012)
	_glow.visible = false
	add_child(_glow)

# the phone and the hands must not throw shadows: the beam starts right behind them
func _no_shadows(n: Node) -> void:
	if n is MeshInstance3D:
		(n as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in n.get_children():
		_no_shadows(c)

# The Runner's flashlight is the flash of his phone: the player's SpotLight3D is moved onto the back of the phone.
# (compensate_tilt: the held phone is tilted back a little, the beam is turned back to level)
func attach_light(light: SpotLight3D, compensate_tilt := true) -> void:
	if light.get_parent() != null:
		light.get_parent().remove_child(light)
	add_child(light)
	light.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(FLASH_TILT) if compensate_tilt else 0.0, 0.0, 0.0)), FLASH_POS + Vector3(0.0, 0.0, -0.02))

# a phone with a light of its own (the avatars in the waiting room, where there is no Player copy to take the light from)
func add_light(compensate_tilt := false) -> void:
	if _light != null:
		return
	_light = SpotLight3D.new()
	_light.light_energy = 3.0
	_light.shadow_enabled = true
	_light.shadow_bias = 0.275
	_light.shadow_normal_bias = 3.0
	_light.spot_range = 10.0
	_light.spot_angle = 30.0
	_light.visible = _flash
	attach_light(_light, compensate_tilt)

# the flash on / off: the lamp and the glow on the back (and the own light, if this phone has one)
func set_flash(on: bool) -> void:
	_flash = on
	if _led != null:
		_led.visible = on
		_glow.visible = on
	if _light != null:
		_light.visible = on

func _set_layers(n: Node, bit: int) -> void:
	if n is MeshInstance3D:
		(n as MeshInstance3D).layers = bit
	for c in n.get_children():
		_set_layers(c, bit)

# ---------- the interface (drawn in a SubViewport) ----------
func _build_ui() -> void:
	_vp = SubViewport.new()
	_vp.size = Vector2i(UI_W, UI_H)
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_vp)
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.09, 0.17)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vp.add_child(bg)

	_home = Control.new()
	_home.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vp.add_child(_home)
	_label(_home, "9:41", Vector2(20, 10), 22)
	_label(_home, "100%", Vector2(UI_W - 80, 10), 22)
	var clock := _label(_home, "9:41", Vector2(0, 70), 80)
	clock.size = Vector2(UI_W, 100)
	clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var date := _label(_home, "Tuesday", Vector2(0, 160), 26)
	date.size = Vector2(UI_W, 40)
	date.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for i in APPS.size():
		var col := i % COLS
		var row := i / COLS
		var x := 34 + col * 113
		var y := 235 + row * 108
		var frame := ColorRect.new()   # the highlight around the selected app
		frame.color = Color(1, 1, 1, 0.9)
		frame.position = Vector2(x - 6, y - 6)
		frame.size = Vector2(98, 98)
		_home.add_child(frame)
		_frames.append(frame)
		var icon := ColorRect.new()
		icon.color = APP_COLORS[i]
		icon.position = Vector2(x, y)
		icon.size = Vector2(86, 86)
		_home.add_child(icon)
		if APPS[i] == "Messages":
			_badge = ColorRect.new()
			(_badge as ColorRect).color = Color(0.95, 0.15, 0.15)
			_badge.position = Vector2(x + 62, y - 10)
			_badge.size = Vector2(30, 30)
			_badge.visible = false
			_home.add_child(_badge)
			_badge_label = _label(_badge, "1", Vector2(0, 0), 20)
			_badge_label.size = Vector2(30, 30)
			_badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var app_label := _label(_home, APPS[i], Vector2(x - 10, y + 88), 16)
		app_label.size = Vector2(106, 22)
		app_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var hint := _label(_home, "", Vector2(0, UI_H - 34), 15)
	Keys.live(hint, func(): return "%s: move   %s: open   %s: flash   %s: put away" % [Keys.group(["phone_left", "phone_right", "phone_up", "phone_down"], "arrows"), Keys.label("phone_open").to_upper(), Keys.label("flash"), Keys.label("back").to_upper()])
	hint.size = Vector2(UI_W, 24)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_build_chat()
	_build_flappy()
	_toast = Label.new()
	var toast_layer := CanvasLayer.new()
	toast_layer.layer = 40
	add_child(toast_layer)
	_toast.add_theme_font_size_override("font_size", 26)
	_toast.add_theme_color_override("font_outline_color", Color.BLACK)
	_toast.add_theme_constant_override("outline_size", 10)
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.offset_top = 24.0
	_toast.visible = false
	toast_layer.add_child(_toast)

	_call = Control.new()
	_call.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vp.add_child(_call)
	var cbg := ColorRect.new()
	cbg.color = Color(0.05, 0.14, 0.10)
	cbg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_call.add_child(cbg)
	var avatar := ColorRect.new()
	avatar.color = Color(0.85, 0.55, 0.65)
	avatar.position = Vector2(UI_W / 2.0 - 55, 90)
	avatar.size = Vector2(110, 110)
	_call.add_child(avatar)
	var initials := _label(_call, "AL", Vector2(UI_W / 2.0 - 55, 110), 60)
	initials.size = Vector2(110, 80)
	initials.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var who := _label(_call, "Aunt Linda", Vector2(0, 225), 44)
	who.size = Vector2(UI_W, 60)
	who.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_call_sub = _label(_call, "incoming call...", Vector2(0, 290), 24)
	_call_sub.size = Vector2(UI_W, 36)
	_call_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_call_line = _label(_call, "", Vector2(24, 350), 26)
	_call_line.size = Vector2(UI_W - 48, 220)
	_call_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_call_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_call_buttons = Control.new()
	_call.add_child(_call_buttons)
	var decline := ColorRect.new()
	decline.color = Color(0.85, 0.2, 0.2)
	decline.position = Vector2(20, UI_H - 120)
	decline.size = Vector2(160, 80)
	_call_buttons.add_child(decline)
	var dl := _label(_call_buttons, "< Decline", Vector2(20, UI_H - 100), 28)
	dl.size = Vector2(160, 40)
	dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var answer := ColorRect.new()
	answer.color = Color(0.2, 0.7, 0.3)
	answer.position = Vector2(UI_W - 180, UI_H - 120)
	answer.size = Vector2(160, 80)
	_call_buttons.add_child(answer)
	var al := _label(_call_buttons, "Answer >", Vector2(UI_W - 180, UI_H - 100), 28)
	al.size = Vector2(160, 40)
	al.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _label(parent: Node, text: String, pos: Vector2, font_size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", Color.WHITE)
	parent.add_child(l)
	return l

func _update_selection() -> void:
	for i in _frames.size():
		(_frames[i] as ColorRect).visible = i == selected

# ---------- calls (only Handlers get them) ----------
# mode 0 = no call, 1 = ringing, 2 = on the call (line = what she is saying)
func set_call(mode: int, line := "") -> void:
	call_mode = mode
	_call_buttons.visible = mode == 1
	_call_sub.text = "incoming call..." if mode == 1 else "on the call"
	_call_line.text = line
	_update_screens()

func _update_screens() -> void:
	_home.visible = call_mode == 0 and app == ""
	_chat.visible = call_mode == 0 and app == "messages"
	_flappy.visible = call_mode == 0 and app == "flappy"
	_call.visible = call_mode != 0

# true while the phone is eating the keyboard (typing a message, playing, on the call): the player must not walk around
func captures_keys() -> bool:
	return is_open and (app != "" or call_mode == 2)

# ---------- opening and closing ----------
func show_ghost(on: bool) -> void:
	visible = on


func toggle() -> void:
	if is_open:
		close()
	else:
		open()

func open() -> void:
	if is_open:
		return
	is_open = true
	visible = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_slide(HELD_POS)

func close() -> void:
	if not is_open:
		return
	is_open = false
	app = ""
	_fl_state = 0
	_update_screens()
	_slide(HIDDEN_POS)
	await get_tree().create_timer(0.2).timeout
	if not is_open:
		visible = false
		_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED

func _slide(target: Vector3) -> void:
	if _tween != null:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(self, "_base_pos", target, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

# keys while the phone is up. Returns true when the key was used (so the game does not also act on it)
func handle_key(event: InputEventKey) -> bool:
	if not is_open:
		return false
	var key := event.physical_keycode
	if Keys.is_back(event, app == "messages"):
		if call_mode == 0 and app != "":
			app = ""
			_fl_state = 0
			_update_screens()
		else:
			close()   # from the home screen (or during a call) Esc puts the phone away
		return true
	if call_mode == 1:
		if Keys.pressed(event, "phone_left"):
			call_declined.emit()
			return true
		if Keys.pressed(event, "phone_right"):
			call_answered.emit()
			return true
		return Keys.pressed(event, "phone_up") or Keys.pressed(event, "phone_down")
	if call_mode == 2:
		return true   # listening to Aunt Linda: nothing works
	if app == "messages":
		return _chat_key(event)
	if app == "flappy":
		if Keys.pressed(event, "phone_up") or Keys.pressed(event, "flap"):
			_flappy_flap()
		return true
	var col := selected % COLS
	var row := selected / COLS
	if Keys.pressed(event, "phone_open"):
		_open_app(selected)
		return true
	elif Keys.pressed(event, "phone_left"):
		col = maxi(col - 1, 0)
	elif Keys.pressed(event, "phone_right"):
		col = mini(col + 1, COLS - 1)
	elif Keys.pressed(event, "phone_up"):
		row = maxi(row - 1, 0)
	elif Keys.pressed(event, "phone_down"):
		row = mini(row + 1, (APPS.size() - 1) / COLS)
	else:
		return false   # (the phone key on the home screen: the owner puts the phone away)
	selected = mini(row * COLS + col, APPS.size() - 1)
	_update_selection()
	return true

func _open_app(i: int) -> void:
	match APPS[i]:
		"Messages":
			app = "messages"
			unread = 0
			_update_badge()
			_refresh_chat()
		"Flappy":
			app = "flappy"
			_flappy_reset()
		_:
			return   # the other apps do nothing yet
	_update_screens()

func _process(delta: float) -> void:
	if not _is_ghost and is_open and Net.is_online() and not multiplayer.get_peers().is_empty():
		_share_t += delta
		if _share_t >= SHARE_INTERVAL:
			_share_t = 0.0
			_share_frame()
	if _toast_t > 0.0:
		_toast_t -= delta
		if _toast_t <= 0.0:
			_toast.visible = false
	if _follow and visible:
		_fit_to_world(delta)
	if not is_open:
		return
	if app == "messages":
		_update_input()
	elif app == "flappy" and call_mode == 0:
		_flappy_step(delta)

# ---------- the others see your screen ----------
# a small JPEG of the interface goes to everybody (Net.phone_frame); their copy of your phone shows it on its glowing screen
func _share_frame() -> void:
	# Reading a picture back from the graphics card with get_image() makes the game WAIT for the card (a stutter, five times a
	# second). Where the renderer allows it, the picture is asked for and arrives a few frames later without anybody waiting.
	var rd := RenderingServer.get_rendering_device()
	if rd != null:
		var tex := RenderingServer.texture_get_rd_texture(_vp.get_texture().get_rid())
		if tex.is_valid() and rd.texture_get_data_async(tex, 0, _on_screen_data) == OK:
			return
	_send_screen(_vp.get_texture().get_image())   # (Compatibility renderer: no other way)

func _on_screen_data(data: PackedByteArray) -> void:
	if not is_open or data.size() != UI_W * UI_H * 4:
		return
	_send_screen(Image.create_from_data(UI_W, UI_H, false, Image.FORMAT_RGBA8, data))

func _send_screen(img: Image) -> void:
	if img == null or img.is_empty() or not Net.is_online():
		return
	img.resize(SHARE_W, SHARE_H, Image.INTERPOLATE_BILINEAR)
	img.convert(Image.FORMAT_RGB8)
	Net.send_phone_frame(img.save_jpg_to_buffer(SHARE_QUALITY))

# the live screen itself on this (ghost) phone: for your own reflection, which needs no copy of the picture at all
func set_screen_texture(tex: Texture2D) -> void:
	if _screen_mat == null or _screen_mat.albedo_texture == tex:
		return
	_screen_mat.albedo_texture = tex
	_screen_mat.albedo_color = Color.WHITE

# (ghost phones) a picture of the owner's screen arrived
func set_screen_image(img: Image) -> void:
	if _screen_mat == null or img == null or img.is_empty():
		return
	if _screen_tex == null or _screen_tex.get_size() != Vector2(img.get_size()):
		_screen_tex = ImageTexture.create_from_image(img)
	else:
		_screen_tex.update(img)
	_screen_mat.albedo_texture = _screen_tex
	_screen_mat.albedo_color = Color.WHITE

# ---------- keeping the phone out of walls ----------
# The phone is a child of the camera. Every point of it is checked on a line from the camera: if the line hits the floor, a wall or
# furniture before it reaches the point, the phone is pulled in along that line. In a hiding box (the box is one solid block, so a ray
# from inside it hits nothing) the inside of the box is the limit instead.
func _fit_to_world(delta: float) -> void:
	var cam := get_parent() as Node3D
	if cam == null or not cam.is_inside_tree():
		position = _base_pos
		return
	var cam_pos := cam.global_position
	var t := 1.0
	var box := _box_around(cam_pos)
	if box != null:
		var half := HidingBoxScript.SIZE.x / 2.0 - BOX_WALL_GAP
		var c: Vector3 = box.to_local(cam_pos)
		for o in FIT_POINTS:
			var p: Vector3 = box.to_local(cam.global_transform * (_base_pos + o))
			var lim := [half, HidingBoxScript.SIZE.y - BOX_WALL_GAP, half]
			var low := [-half, BOX_WALL_GAP, -half]
			for a in 3:
				if p[a] > lim[a] and p[a] - c[a] > 0.0001:
					t = minf(t, (lim[a] - c[a]) / (p[a] - c[a]))
				elif p[a] < low[a] and p[a] - c[a] < -0.0001:
					t = minf(t, (low[a] - c[a]) / (p[a] - c[a]))
	else:
		if not _exclude_ready:
			_exclude_ready = true
			var n: Node = get_parent()
			while n != null:
				if n is CollisionObject3D:
					_exclude.append((n as CollisionObject3D).get_rid())
				n = n.get_parent()
		var space := cam.get_world_3d().direct_space_state
		for o in FIT_POINTS:
			var pw: Vector3 = cam.global_transform * (_base_pos + o)
			var dist := cam_pos.distance_to(pw)
			if dist < 0.001:
				continue
			var q := PhysicsRayQueryParameters3D.create(cam_pos, pw, 1, _exclude)
			var hit := space.intersect_ray(q)
			if not hit.is_empty():
				t = minf(t, maxf(cam_pos.distance_to(hit["position"]) - FIT_GAP, 0.0) / dist)
	t = clampf(t, FIT_MIN, 1.0)
	if t < _fit:
		_fit = t                                           # something is in the way: pull in at once
	else:
		_fit = move_toward(_fit, t, delta * 6.0)           # the way is free again: ease back out
	position = _base_pos * _fit

# the hiding box the camera is inside of (null if none)
func _box_around(cam_pos: Vector3) -> Node3D:
	for b in get_tree().get_nodes_in_group("hiding_box"):
		var l: Vector3 = (b as Node3D).to_local(cam_pos)
		var half := HidingBoxScript.SIZE.x / 2.0
		if absf(l.x) < half and absf(l.z) < half and l.y > 0.0 and l.y < HidingBoxScript.SIZE.y:
			return b as Node3D
	return null

# ---------- the group chat ----------
func _build_chat() -> void:
	_chat = Control.new()
	_chat.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vp.add_child(_chat)
	var bg := ColorRect.new()
	bg.color = Color(0.09, 0.10, 0.14)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_chat.add_child(bg)
	var bar := ColorRect.new()
	bar.color = Color(0.13, 0.30, 0.55)
	bar.size = Vector2(UI_W, 74)
	_chat.add_child(bar)
	_label(_chat, "Group chat", Vector2(14, 6), 30)
	_chat_title = _label(_chat, "Heist Crew", Vector2(14, 44), 17)
	_chat_log = RichTextLabel.new()
	_chat_log.bbcode_enabled = true
	_chat_log.scroll_following = true
	_chat_log.position = Vector2(10, 82)
	_chat_log.size = Vector2(UI_W - 20, 510)
	_chat_log.add_theme_font_size_override("normal_font_size", 20)
	_chat_log.add_theme_color_override("default_color", Color.WHITE)
	_chat.add_child(_chat_log)
	var box := ColorRect.new()
	box.color = Color(0.18, 0.19, 0.26)
	box.position = Vector2(10, 604)
	box.size = Vector2(UI_W - 20, 48)
	_chat.add_child(box)
	_chat_input = _label(_chat, "> ", Vector2(18, 614), 22)
	var hint := _label(_chat, "type, ENTER: send     ESC: back", Vector2(0, 664), 16)
	hint.size = Vector2(UI_W, 24)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _chat_key(event: InputEventKey) -> bool:
	match event.physical_keycode:
		KEY_ENTER, KEY_KP_ENTER:
			_send()
			return true
		KEY_BACKSPACE:
			_typed = _typed.substr(0, _typed.length() - 1)
			return true
	var u := event.unicode
	if u >= 32 and u != 127 and _typed.length() < MAX_CHARS:
		_typed += String.chr(u)
	return true   # everything typed belongs to the chat

func _update_input() -> void:
	var tail := _typed if _typed.length() <= 26 else "..." + _typed.substr(_typed.length() - 23)
	_chat_input.text = "> " + tail + ("_" if int(Time.get_ticks_msec() / 500.0) % 2 == 0 else " ")

func _my_name() -> String:
	return str(Net.players.get(multiplayer.get_unique_id(), "Me")).replace("\n", " ")

func _my_role() -> String:
	return str(Net.roles.get(multiplayer.get_unique_id(), "Runner")).replace("\n", " ")

func _send() -> void:
	var text := _typed.strip_edges().replace("\n", " ")
	var now := Time.get_ticks_msec() / 1000.0
	if text == "" or now < _next_send:
		return
	_next_send = now + 0.4
	_typed = ""
	_add_message(_my_name(), _my_role(), text)
	Net.send_event("chat\n%s\n%s\n%s" % [_my_name(), _my_role(), text], 0.0)   # (the text travels inside the event's name)

func _add_message(sender: String, role: String, text: String) -> void:
	chat_history.append({"name": sender, "role": role, "text": text})
	if chat_history.size() > CHAT_KEEP:
		chat_history.pop_front()
	if app == "messages":
		_refresh_chat()

func _on_net_event(kind: String, _value: float) -> void:
	if not kind.begins_with("chat\n"):
		return
	var parts := kind.split("\n", true, 3)
	if parts.size() < 4:
		return
	_add_message(parts[1], parts[2], parts[3])
	if not (is_open and app == "messages" and call_mode == 0):
		unread += 1
		_update_badge()
		var shown: String = parts[3]
		if shown.length() > 50:
			shown = shown.substr(0, 50) + "..."
		_toast.text = "%s (%s): %s" % [parts[1], parts[2], shown]
		_toast.visible = true
		_toast_t = 4.0

func _update_badge() -> void:
	if _badge == null:
		return
	_badge.visible = unread > 0
	_badge_label.text = str(mini(unread, 9))

func _refresh_chat() -> void:
	_chat_title.text = "Heist Crew  -  %d online" % maxi(Net.players.size(), 1)
	var out := ""
	if chat_history.is_empty():
		out = "[color=#888888]No messages yet. Say hi to the crew![/color]"
	for m in chat_history:
		var col: String = ROLE_COLORS.get(m["role"], "cccccc")
		out += "[color=#%s]%s (%s)[/color]: %s\n" % [col, _esc(m["name"]), _esc(m["role"]), _esc(m["text"])]
	_chat_log.text = out

func _esc(t: String) -> String:
	return t.replace("[", "[lb]")

# ---------- flappy bird ----------
func _build_flappy() -> void:
	_flappy = Control.new()
	_flappy.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vp.add_child(_flappy)
	var sky := ColorRect.new()
	sky.color = Color(0.45, 0.78, 0.95)
	sky.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flappy.add_child(sky)
	for i in 3:
		var top := ColorRect.new()
		var bottom := ColorRect.new()
		top.color = Color(0.25, 0.65, 0.25)
		bottom.color = Color(0.25, 0.65, 0.25)
		_flappy.add_child(top)
		_flappy.add_child(bottom)
		_fl_pipes.append({"top": top, "bottom": bottom, "x": 0.0, "gap": 0.0, "scored": false})
	var ground := ColorRect.new()
	ground.color = Color(0.85, 0.75, 0.45)
	ground.position = Vector2(0, FL_GROUND_Y)
	ground.size = Vector2(UI_W, UI_H - FL_GROUND_Y)
	_flappy.add_child(ground)
	_fl_bird = ColorRect.new()
	_fl_bird.color = Color(1.0, 0.85, 0.15)
	_fl_bird.size = Vector2(FL_BIRD_W, FL_BIRD_H)
	_fl_bird.pivot_offset = _fl_bird.size / 2.0
	_flappy.add_child(_fl_bird)
	_fl_score = _label(_flappy, "0", Vector2(0, 40), 72)
	_fl_score.size = Vector2(UI_W, 90)
	_fl_score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fl_score.add_theme_color_override("font_outline_color", Color.BLACK)
	_fl_score.add_theme_constant_override("outline_size", 10)
	_fl_msg = _label(_flappy, "", Vector2(0, 250), 34)
	_fl_msg.size = Vector2(UI_W, 200)
	_fl_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fl_msg.add_theme_color_override("font_outline_color", Color.BLACK)
	_fl_msg.add_theme_constant_override("outline_size", 8)
	var back := _label(_flappy, "", Vector2(14, UI_H - 36), 18)
	Keys.live(back, func(): return "%s: back" % Keys.label("back").to_upper())
	back.add_theme_color_override("font_color", Color(0.3, 0.25, 0.1))

func _flappy_reset() -> void:
	_fl_state = 0
	_fl_y = UI_H * 0.42
	_fl_v = 0.0
	_fl_points = 0
	_fl_dead_t = 0.0
	for i in _fl_pipes.size():
		var p: Dictionary = _fl_pipes[i]
		p["x"] = UI_W + 120.0 + i * FL_SPACING
		p["gap"] = randf_range(170.0, FL_GROUND_Y - 170.0)
		p["scored"] = false
	_fl_msg.text = "FLAPPY\n%s: flap" % Keys.group(["phone_up"], "UP arrow")
	_flappy_draw()

func _flappy_flap() -> void:
	match _fl_state:
		0:
			_fl_state = 1
			_fl_v = FL_FLAP
			_fl_msg.text = ""
		1:
			_fl_v = FL_FLAP
		2:
			if _fl_dead_t > 0.5:
				_flappy_reset()

func _flappy_step(delta: float) -> void:
	_fl_t += delta
	if _fl_state == 0:
		_fl_y = UI_H * 0.42 + sin(_fl_t * 4.0) * 8.0
	elif _fl_state == 2:
		_fl_dead_t += delta
	else:
		_fl_v += FL_GRAVITY * delta
		_fl_y += _fl_v * delta
		var bird := Rect2(FL_BIRD_X, _fl_y, FL_BIRD_W, FL_BIRD_H)
		var dead := _fl_y < -20.0 or _fl_y + FL_BIRD_H >= FL_GROUND_Y
		for p in _fl_pipes:
			p["x"] = float(p["x"]) - FL_SPEED * delta
			if float(p["x"]) + FL_PIPE_W < 0.0:
				p["x"] = float(p["x"]) + _fl_pipes.size() * FL_SPACING
				p["gap"] = randf_range(170.0, FL_GROUND_Y - 170.0)
				p["scored"] = false
			var px: float = p["x"]
			var gap: float = p["gap"]
			if bird.intersects(Rect2(px, 0.0, FL_PIPE_W, gap - FL_GAP / 2.0)) or bird.intersects(Rect2(px, gap + FL_GAP / 2.0, FL_PIPE_W, FL_GROUND_Y)):
				dead = true
			if not p["scored"] and px + FL_PIPE_W < FL_BIRD_X:
				p["scored"] = true
				_fl_points += 1
		if dead:
			_fl_state = 2
			_fl_dead_t = 0.0
			flappy_best = maxi(flappy_best, _fl_points)
			_fl_msg.text = "GAME OVER\nScore %d   Best %d\nUP: again" % [_fl_points, flappy_best]
	_flappy_draw()

func _flappy_draw() -> void:
	_fl_bird.position = Vector2(FL_BIRD_X, _fl_y)
	_fl_bird.rotation = clampf(_fl_v / 700.0, -0.5, 1.2) if _fl_state != 0 else 0.0
	_fl_score.text = str(_fl_points)
	for p in _fl_pipes:
		var top: ColorRect = p["top"]
		var bottom: ColorRect = p["bottom"]
		var px: float = p["x"]
		var gap: float = p["gap"]
		top.position = Vector2(px, 0.0)
		top.size = Vector2(FL_PIPE_W, maxf(gap - FL_GAP / 2.0, 0.0))
		bottom.position = Vector2(px, gap + FL_GAP / 2.0)
		bottom.size = Vector2(FL_PIPE_W, maxf(FL_GROUND_Y - (gap + FL_GAP / 2.0), 0.0))
