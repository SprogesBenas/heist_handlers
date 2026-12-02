extends Control
# A video call between the Handlers: a row of small "webcam" pictures under the Runner's feed, one for each OTHER Handler.
# Every tile is a live view into a copy of that Handler's real room, seen from a webcam on his main monitor. Whatever he does
# in his room, the others see: sitting, looking around, leaning in on a monitor, standing up, walking about, sprinting, crouching.
# (The copy is handler_room.gd in "preview" mode; the character is the normal character_rig.gd, which animates its own steps.)
# His position is sent about 20 times a second (Net.send_handler_pose); how loud he talks comes from Net.talk_of (Net sends it).
# His face (eyes, nose, mouth from the wardrobe) is on the character: the mouth moves with his voice and the face goes red when he shouts.
# The voices work exactly as before. When somebody talks his frame lights up and he bobs a little. The Runner is not in the call.
# Not shown yet: sabotage (mom, power out...), the phone in his hands.

const CharacterRigScript := preload("res://scripts/character_rig.gd")
const RoomScript := preload("res://scripts/handler_room.gd")
const TILE_SIZE := Vector2(256, 144)
const RENDER_SIZE := Vector2i(288, 162)
const TILE_FPS := 24.0           # how often a tile is redrawn (more = smoother motion, a bit heavier)
const SEND_INTERVAL := 0.05      # my own position goes out this often
const FOLLOW := 16.0             # how quickly the tile character follows the received position (higher = tighter, lower = smoother)
const TALK_ON := 0.15            # above this voice level the frame lights up
const ORANGE := Color("#ff7a1a")
# the webcam sits on top of his main monitor and looks into the room (room coordinates: the desk is at the back wall, z = -1.2)
const WEBCAM_POS := Vector3(1.5, 0.748 + 0.55 + 0.02, -1.42)   # on top of the SECOND monitor (where the grey block is, see handler_room.gd WEBCAM_HEIGHT)
const WEBCAM_TARGET := Vector3(0.0, 0.9, 0.2)   # what it looks at (the second monitor faces this way: towards the chair and the room)
const WEBCAM_FOV := 75.0         # vertical, degrees (wide, like a webcam)
const SEAT_POS := Vector3(0.85, -0.28, -0.80)    # where the character is when he sits (a little lowered, the chair hides his legs)
const LOOK_DOWN_AT_SCREEN := -0.3
const SIDE_MONITOR_YAW := -0.8   # facing the second monitor, radians

var _tiles: Array = []           # {id, vp, rig, level, time, phase, style, pos, yaw, look, t_pos, t_yaw, t_look, t_mode, t_crouch}
var _room = null                 # MY room (to read where I am)
var _render_timer := 0.0
var _send_timer := 0.0

# ids = the peer ids of the Handlers to show; my_room = my own handler_room.gd (his position is sent from here)
func setup(ids: Array, my_room = null) -> void:
	_room = my_room
	Net.handler_pose.connect(_on_pose)
	anchor_left = 0.0
	anchor_right = 1.0
	anchor_top = 0.72
	anchor_bottom = 1.0
	offset_left = 0.0
	offset_right = 0.0
	offset_top = 0.0
	offset_bottom = 0.0
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	add_child(row)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var phase := 0.0
	for id in ids:
		row.add_child(_make_tile(int(id), phase))
		phase += 1.7

func _make_tile(id: int, phase: float) -> Control:
	var role: String = Net.roles.get(id, "")
	var tile := Control.new()
	tile.custom_minimum_size = TILE_SIZE
	tile.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vp := SubViewport.new()
	vp.size = RENDER_SIZE
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	tile.add_child(vp)
	var rig = _build_stage(vp, role, id)
	var pic := TextureRect.new()
	pic.texture = vp.get_texture()
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_SCALE
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(pic)
	pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var frame := Panel.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.set_border_width_all(4)
	style.border_color = Color("#2a2a33")
	frame.add_theme_stylebox_override("panel", style)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(frame)
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var name_bg := ColorRect.new()
	name_bg.color = Color(0, 0, 0, 0.55)
	name_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(name_bg)
	name_bg.anchor_top = 1.0
	name_bg.anchor_bottom = 1.0
	name_bg.anchor_right = 1.0
	name_bg.offset_top = -24.0
	var lbl := Label.new()
	lbl.text = "%s  (%s)" % [Net.players.get(id, "?"), role]
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.position = Vector2(8, 1)
	name_bg.add_child(lbl)
	_tiles.append({"id": id, "vp": vp, "rig": rig, "level": 0.0, "time": phase * 3.0, "phase": phase, "style": style,
		"pos": SEAT_POS, "yaw": 0.0, "look": -0.1,
		"t_pos": SEAT_POS, "t_yaw": 0.0, "t_look": -0.1, "t_mode": 0, "t_crouch": false})
	return tile

# a copy of his room (walls, bed, wardrobe, door, desk) with the character in it, and the webcam
func _build_stage(vp: SubViewport, role: String, id: int) -> Node3D:
	var root := Node3D.new()
	vp.add_child(root)
	var room = RoomScript.new()
	root.add_child(room)
	room.setup_preview(role)
	var rig := CharacterRigScript.new()
	room.add_child(rig)
	if rig.build():
		rig.set_shirt_color(Net.shirt_of(id))
		rig.set_face_owner(id)   # his face from the wardrobe, and the mouth moves with his voice
		rig.position = SEAT_POS
	var cam := Camera3D.new()
	cam.fov = WEBCAM_FOV
	cam.near = 0.05
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.05, 0.07)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.85, 0.85, 0.9)
	env.ambient_light_energy = 0.6
	cam.environment = env
	room.add_child(cam)
	cam.transform = Transform3D(Basis.looking_at(WEBCAM_TARGET - WEBCAM_POS, Vector3.UP), WEBCAM_POS)   # (not look_at: the tile is not in the scene yet)
	return rig

# somebody's position arrived: it is only the target, the tile character glides there
func _on_pose(id: int, pos: Vector3, yaw: float, pitch: float, mode: int, crouch: bool) -> void:
	for t in _tiles:
		if int(t["id"]) != id:
			continue
		t["t_mode"] = mode
		t["t_crouch"] = crouch
		if mode == 3:   # walking about (room.gd Mode.WALK)
			t["t_pos"] = Vector3(pos.x, 0.0, pos.z)
			t["t_yaw"] = yaw
			t["t_look"] = pitch
		elif mode == 1:   # leaning in on the main monitor
			t["t_pos"] = SEAT_POS
			t["t_yaw"] = 0.0
			t["t_look"] = LOOK_DOWN_AT_SCREEN
		elif mode == 2:   # ...on the second monitor
			t["t_pos"] = SEAT_POS
			t["t_yaw"] = SIDE_MONITOR_YAW
			t["t_look"] = LOOK_DOWN_AT_SCREEN
		else:   # sitting and looking around
			t["t_pos"] = SEAT_POS
			t["t_yaw"] = yaw
			t["t_look"] = pitch

func _level_of(id: int) -> float:
	return Net.talk_of(id)   # (Net sends everybody's voice level all the time, see net.gd)

func _process(delta: float) -> void:
	# tell the others where I am and how loud I am
	_send_timer += delta
	if _send_timer >= SEND_INTERVAL:
		_send_timer = 0.0
		if _room != null and is_instance_valid(_room):
			Net.send_handler_pose(_room.walker.position, _room.yaw, _room.pitch, int(_room.mode), bool(_room.crouching))
	_render_timer += delta
	var render := false
	if _render_timer >= 1.0 / TILE_FPS:
		_render_timer = 0.0
		render = true
	var k := 1.0 - exp(-FOLLOW * delta)
	for t in _tiles:
		var level := lerpf(float(t["level"]), _level_of(int(t["id"])), clampf(delta * 12.0, 0.0, 1.0))
		t["level"] = level
		t["time"] = float(t["time"]) + delta
		var time: float = t["time"]
		# glide to the received position (the messages come in steps, this makes the walking smooth)
		t["pos"] = (t["pos"] as Vector3).lerp(t["t_pos"], k)
		t["yaw"] = lerp_angle(float(t["yaw"]), float(t["t_yaw"]), k)
		t["look"] = lerpf(float(t["look"]), float(t["t_look"]), k)
		var rig = t["rig"]
		if rig != null and rig.tumble != null:
			var bob := sin(time * 13.0) * 0.02 * level   # a little hop while he talks
			rig.position = (t["pos"] as Vector3) + Vector3(0.0, bob, 0.0)
			rig.rotation.y = float(t["yaw"])
			rig.look_pitch = float(t["look"])
			rig.set_stance(1 if (bool(t["t_crouch"]) and int(t["t_mode"]) == 3) else 0)
		((t["style"]) as StyleBoxFlat).border_color = ORANGE if level > TALK_ON else Color("#2a2a33")
		if render:
			(t["vp"] as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE
