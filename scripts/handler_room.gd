extends Node3D
# A Handler's bedroom, laid out like the sketch: the desk with the two monitors is in the top
# right corner, the Handler sits in front of it, and the door is on the far left wall.
#
# SEATED  he sits in the chair and looks around freely, 90 degrees to both sides.
#         Click a monitor (or press 1 / 2) to lean in and use it. Space stands him up.
#         Esc frees the mouse (so the window can be closed); a click takes it back.
# MAIN / SIDE  leaning in on the role screen (in front of him) or the Runner feed (angled, on his right).
#         The mouse and keyboard work on that screen. Tab switches screens, Esc leans back.
# WALK    he is out of the chair and can walk around the room (WASD + mouse). Looking at the
#         chair and pressing E sits him down again. The door is locked for now.
#
# The monitors show normal 2D screens rendered into SubViewports (left_vp = role screen,
# right_vp = Runner feed). Model orientation (worked out from the .glb files): the desk,
# monitors and chair all face +X in the models, so they live in one node turned to face the room.

enum Mode { SEATED, MAIN, SIDE, WALK }

const MODEL_DIR := "res://assets/"
const SCREEN_SIZE := Vector2(2.0, 1.12)    # the screen in the monitor model's own units (16:9)
const MONITOR_SCALE := 0.30                # makes each screen 0.6 m wide
const DESK_TOP := 0.748
const WEBCAM_HEIGHT := 0.55                # how far above the desk the webcam block sits (the top of the second monitor)
const LEFT_SIZE := Vector2i(1280, 720)
const RIGHT_SIZE := Vector2i(960, 540)
const FOCUS_DIST := 0.55                   # how close the camera gets to a monitor
const EYE := Vector3(0.85, 1.18, -0.80)    # his head when seated
const STAND_POS := Vector3(0.85, 0.0, -0.15)   # where he ends up when he stands up
const PlayerScript := preload("res://scripts/player.gd")   # the Handler walks with the Runner's numbers (speed, sprint, crouch, eye height, fov)
const LOOK_SENS := 0.0025
const Sab := preload("res://scripts/sabotage.gd")

# ---- sabotage events (phase 9) ----
signal sab_ended(type: int, failed: bool)     # the Handler fixed the problem (sabotage.gd logs it)
const MOM_KNOCK := 1.2                        # knocking, then the door opens
const MOM_WATCH := 7.0                        # how long mom stands in your doorway
const MOM_HIDE_TIME := 4.5                    # after the door opens you have this long to minimize the windows on BOTH monitors
const MOM_QUIET_FROM := 1.0                   # ...and this long to stop talking loudly (the Runner's whisper limit)
const SUSPEND_TIME := 30.0                    # screens black for this long if mom catches you
# The fuse box is NOT in your room: it is on the back wall of the hall outside your door. Its x differs per room.
const FUSE_X := {"Navigator": -5.3, "Eyes": -6.6, "Locksmith": -7.9, "Hacker": -5.8}
const DOOR_OPEN_ANGLE := 1.45
# mom's route: her room is at the far (west) end of the hall
const MOM_HOME := Vector3(-9.7, 0.0, 0.45)
const MOM_DOOR_OUT := Vector3(-4.6, 0.0, 0.45)     # in front of your (closed) door
const MOM_DOORWAY := Vector3(-4.0, 0.0, 0.45)
const MOM_LECTURE_POS := Vector3(-2.2, 0.0, 0.5)   # where she stands in your room to lecture you
const MOM_SPEED := 1.6
const MOM_SCALE := 1.0   # 1.0 = exactly as you made her (she is 2.39 m tall, the players 1.77 m, the door 2.1 m). 0.85 = fits the door
const LOUD_EXTEND := 15.0                           # being loud while she lectures you adds this many seconds
const LECTURE_LINES := [
	"EIGHT hours. You have been on that computer for EIGHT hours.",
	"When I was your age I played outside. With sticks.",
	"Your eyes are going to go square. SQUARE.",
	"And who are these 'friends' you keep whispering to?",
	"Aunt Linda's son has a real job, you know.",
	"Look at me when I am talking to you!",
	"Dinner is in an hour. You will eat it. Away from that thing.",
]
# The fan (a simple placeholder: two rectangles) lies in a different spot in every room. Stand up, take it and
# blow it at the PC tower while the PC is overheating.
const FAN_SPOTS := {
	"Navigator": Vector3(-1.6, 0.0, 1.2), "Eyes": Vector3(-1.2, 0.0, -0.45),
	"Locksmith": Vector3(1.6, 0.0, 1.2), "Hacker": Vector3(-1.0, 0.0, 1.3),
}
const BLOW_RATE := 0.33         # the PC cools down by this much per second while you blow the fan at it (it starts at 1.0)
# Aunt Linda: if you answer, she talks for a while. Every time you are loud while she talks she scolds you, and
# that scolding is one more message you have to sit through.
const LINDA_LINE_TIME := 3.0
const LINDA_LINES := [
	"Hello? Hello! Can you hear me? I am on the phone!",
	"I am calling because my knee predicted rain. Again.",
	"Your cousin Kevin bought a boat. A BOAT. He cannot swim.",
	"I made a casserole. Nobody asked. It is in the freezer. Forever.",
	"Do you know what a gigabyte is? Neither do I. I bought forty.",
	"Anyway, eat something. You sound pixelated.",
	"Love you, bye. Wait, one more thing. No. Bye.",
]
const LINDA_SCOLDS := [
	"Don't interrupt me, I am talking!",
	"Let me finish, young one!",
	"Shh. Aunt Linda is speaking.",
]
const PhoneScript := preload("res://scripts/phone.gd")   # your phone: P to raise it, arrow keys to use it
const M_NONE := 0
const M_EMERGE := 1      # her door opens, she steps out
const M_WALK := 2        # down the hall to your door
const M_KNOCK := 3
const M_OPENING := 4
const M_WATCH := 5       # standing in your doorway
const M_LECTURE := 6     # caught: in your room, screens black
const M_LEAVE := 7
const M_GONE := 8
# The microphone is plugged into the front of your PC (the tower beside the desk). The PC and the spot where the plug
# ends up lying differ per room.
const MIC_JACK := Vector3(0.42, 0.77, -1.18)    # where the cable leaves the microphone (room coordinates)
const MIC_HANG := Vector3(0.12, 0.70, -1.18)    # the cable drapes over the edge of the desk here
const TOWER_X := -0.12
const MIC_SPOTS := {
	"Navigator": {"tower_z": -1.45, "lie": Vector3(-0.35, 0.03, -0.75)},
	"Eyes": {"tower_z": -1.15, "lie": Vector3(-0.60, 0.03, -0.55)},
	"Locksmith": {"tower_z": -1.50, "lie": Vector3(-0.20, 0.03, -0.65)},
	"Hacker": {"tower_z": -1.30, "lie": Vector3(-0.45, 0.03, -0.70)},
}
const SIT_LIMIT := PI / 2.0                # 90 degrees to each side while seated

# your own models; their scales were never set in Blender, so they are fitted here
const BED_SCALE := 0.95     # bed.glb is 2.0 x 1.04 m, this makes it a normal single bed (1.9 m long)
const MIC_SCALE := 0.22     # pc_mic.glb is 0.88 tall, this makes the desk mic 19 cm tall
const MIC_FOOT := 0.0555    # the lowest point of pc_mic.glb (its legs), so it stands on the desk and doesn't float
const CLOCK_SCALE := 0.26   # pc_clock.glb is 1.0 wide, this makes the clock 26 cm wide
const CLOCK_ROLES := ["Navigator"]   # who has the countdown clock on the desk. Add "Eyes", "Locksmith" or "Hacker" to give it to them too.
const CLOCK_FACE_X := 0.2040   # where the clock's black display is, in the clock model's own units
const CLOCK_ON := Color(1.0, 0.08, 0.04)
const CLOCK_OFF := Color(0.14, 0.02, 0.02)    # the faint unlit segments of a digital clock
const SEGMENTS := {0: "abcdef", 1: "bc", 2: "abdeg", 3: "abcdg", 4: "bcfg", 5: "acdfg", 6: "acdefg", 7: "abc", 8: "abcdefg", 9: "abcdfg"}

# the wardrobe stands against the front wall (the one opposite the desk). Its x position differs per role, so the
# rooms are not identical. The desk and the bed are never blocked.
const PropsScript := preload("res://scripts/props.gd")
const WARDROBE_X := {"Navigator": -2.6, "Eyes": 1.2, "Locksmith": -0.6, "Hacker": -3.0}
const FRONT_WALL_Z := 1.65   # the inside face of the front wall

const WALL_COLORS := {
	"Navigator": Color(0.45, 0.52, 0.62),
	"Eyes": Color(0.45, 0.60, 0.50),
	"Locksmith": Color(0.65, 0.58, 0.45),
	"Hacker": Color(0.42, 0.36, 0.55),
}

var left_vp := SubViewport.new()
var right_vp := SubViewport.new()
var camera := Camera3D.new()
var walker := CharacterBody3D.new()
var mode: int = Mode.SEATED
var yaw := 0.0
var pitch := -0.1
var quads := {}        # Mode.MAIN / Mode.SIDE -> the screen quad of that monitor
var poses := {}        # Mode.MAIN / Mode.SIDE -> {pos, q, fov}
var prompt := Label.new()
var crosshair := Label.new()
var message := ""
var message_time := 0.0
var cursor_free := false   # Esc frees the mouse (to close the window); a click takes it back
var chair_body: StaticBody3D
var door_body: StaticBody3D
var door_pivot: Node3D
var lights: Array = []                     # for the power-out event later
var ceiling_mat := StandardMaterial3D.new()
var my_role := ""
var stamina := PlayerScript.STAMINA_MAX
var exhausted := false
var crouching := false
var stamina_bar := ProgressBar.new()
# sabotage state
var mic_unplugged := false
var mic_plug: StaticBody3D
var mic_cable := MeshInstance3D.new()
var mic_cable2 := MeshInstance3D.new()
var mic_port := Vector3.ZERO
var tower_led_mat := StandardMaterial3D.new()
var mic_spot := {}
var feed_frozen := false
var side_on := true
var side_body: StaticBody3D
var side_led_mat := StandardMaterial3D.new()
var fuse_body: StaticBody3D
var power_out := false
var dark_layer := CanvasLayer.new()
var dark_rect := ColorRect.new()
var fuse_marker := Label.new()
var covers: Array = []      # the fake-homework cover of each monitor: [left, right]
var suspended := false      # caught by mom: the PC screens are black
var door_open := false      # your door
var hall_door_pivot: Node3D
var hall_door_open := false # mom's door
var fuse_pos := Vector3.ZERO
var lecture_t := 0.0
var bubble_hold := 0.0
var mom_path: Array = []
var mom_clock := 0.0
var call_state := 0          # 0 none, 1 phone ringing, 2 listening to Aunt Linda
var call_t := 0.0
var call_queue: Array = []
var scold_i := 0
var ring_player := AudioStreamPlayer.new()
var phone: Node3D
var tower_body: StaticBody3D
var fan_node: Node3D
var fan_blades: MeshInstance3D
var fan_body: StaticBody3D
var fan_layer := 1
var fan_home := Vector3.ZERO
var fan_held := false
var heat := 0.0              # > 0: the PC is overheating
var heat_covers: Array = []
var note := ""
var note_t := 0.0
var suspend_left := 0.0
var mom_node: Node3D
var mom_bubble: Label      # mom's words, as a subtitle at the bottom of the screen
var mom_model: Node3D
var mom_parts := {}
var mom_rest := {}
var mom_walk_t := 0.0
var mom_state := 0          # see the M_ constants
var mom_failed := false
var knock_player := AudioStreamPlayer.new()
var alert_text := ""
var clock_digits: Array = []               # 4 digits, each: {"a": MeshInstance3D, "b": ...}
var clock_colon: Array = []
var clock_on_mat := StandardMaterial3D.new()
var clock_off_mat := StandardMaterial3D.new()
var clock_shown := -1                      # the second count the clock shows now

func setup(role: String) -> void:
	my_role = role
	left_vp.size = LEFT_SIZE
	right_vp.size = RIGHT_SIZE
	left_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	right_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(left_vp)
	add_child(right_vp)
	_build_room(WALL_COLORS.get(role, Color(0.5, 0.5, 0.5)))
	fuse_pos = Vector3(FUSE_X.get(my_role, -5.5), 1.5, -1.67)
	_build_hall()
	_build_door()
	_build_wardrobe()
	_build_desk()
	_build_sab_props()
	_build_walker()
	_build_camera()
	_build_overlay()
	_build_sab_ui()
	phone = PhoneScript.new()
	camera.add_child(phone)
	phone.build()
	phone.call_answered.connect(_answer_call)
	phone.call_declined.connect(_decline_call)
	Mic.loud_started.connect(_on_mic_loud)
	_set_mode(Mode.SEATED)

# A copy of the room for the video call (video_call.gd): only the walls, bed, wardrobe, door and desk. No player, no screens that
# update, no input, no sabotage. It lives in a tile's own little 3D world.
var preview := false
func setup_preview(role: String) -> void:
	preview = true
	my_role = role
	set_process(false)
	set_physics_process(false)
	set_process_input(false)
	set_process_unhandled_input(false)
	left_vp.size = Vector2i(64, 36)
	right_vp.size = Vector2i(64, 36)
	for pair in [[left_vp, Color(0.30, 0.42, 0.62)], [right_vp, Color(0.12, 0.14, 0.18)]]:
		var vp: SubViewport = pair[0]
		var glow := ColorRect.new()
		glow.color = pair[1]
		glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		vp.add_child(glow)
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		add_child(vp)
	_build_room(WALL_COLORS.get(role, Color(0.5, 0.5, 0.5)))
	_build_door()
	_build_wardrobe()
	_build_desk()

# the Hacker's second monitor has nothing to show
func _exit_tree() -> void:
	if preview:
		return
	_voice_mute(false)

func show_no_signal() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.07)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	right_vp.add_child(bg)
	var l := Label.new()
	l.text = "NO SIGNAL"
	l.add_theme_font_size_override("font_size", 64)
	l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	right_vp.add_child(l)

# ---------- building the room ----------
func _mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	return m

func _box(parent: Node3D, size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = _mat(color)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	parent.add_child(mi)
	return mi

# an invisible solid block he can't walk through
func _solid(parent: Node3D, size: Vector3, pos: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	body.position = pos
	parent.add_child(body)
	return body

func _wall(size: Vector3, pos: Vector3, color: Color) -> void:
	_box(self, size, pos, color)
	_solid(self, size, pos)

func _build_room(wall: Color) -> void:
	# the room is x -4 .. 2 (the door is on the left wall) and z -1.75 .. 1.65 (the desk is against the back wall)
	_box(self, Vector3(6.2, 0.1, 3.7), Vector3(-1.0, -0.05, -0.05), Color(0.26, 0.26, 0.30))   # floor
	_solid(self, Vector3(6.2, 0.2, 3.7), Vector3(-1.0, -0.1, -0.05))
	_box(self, Vector3(6.2, 0.1, 3.7), Vector3(-1.0, 2.75, -0.05), Color(0.85, 0.85, 0.85))    # ceiling
	_wall(Vector3(6.2, 2.7, 0.1), Vector3(-1.0, 1.35, -1.8), wall)    # back wall
	_wall(Vector3(6.2, 2.7, 0.1), Vector3(-1.0, 1.35, 1.7), wall)     # front wall
	_wall(Vector3(0.1, 2.7, 3.5), Vector3(2.05, 1.35, -0.05), wall)   # right wall
	# left wall, with the door opening between z = 0 and z = 0.9
	_wall(Vector3(0.1, 2.7, 1.8), Vector3(-4.05, 1.35, -0.9), wall)
	_wall(Vector3(0.1, 2.7, 0.85), Vector3(-4.05, 1.35, 1.325), wall)
	_box(self, Vector3(0.1, 0.6, 0.9), Vector3(-4.05, 2.4, 0.45), wall)

	_box(self, Vector3(2.0, 0.02, 1.4), Vector3(-0.8, 0.01, 0.4), Color(0.45, 0.2, 0.2))       # rug
	# bed against the back wall (your bed.glb: the pillow end is on the west side)
	_prop(self, "bed", Vector3(-2.8, 0.0, -1.25), Vector3.ONE * BED_SCALE, 0.0)
	_solid(self, Vector3(1.9, 0.55, 1.0), Vector3(-2.8, 0.275, -1.25))
	# ceiling lights
	ceiling_mat.albedo_color = Color(1, 1, 0.95)
	ceiling_mat.emission_enabled = true
	ceiling_mat.emission = Color(1, 1, 0.95)
	for lx in [-1.8, 0.9]:
		var panel := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(1.0, 0.04, 0.6)
		pm.material = ceiling_mat
		panel.mesh = pm
		panel.position = Vector3(lx, 2.69, 0.0)
		add_child(panel)
		var omni := OmniLight3D.new()
		omni.position = Vector3(lx, 2.4, 0.0)
		omni.omni_range = 7.0
		omni.light_energy = 1.1
		add_child(omni)
		lights.append(omni)

# The hall outside your door: x -9.2 .. -4.1. The fuse box is on its back wall, and mom's door is at the far end.
func _build_hall() -> void:
	var wall := Color(0.80, 0.74, 0.64)
	_box(self, Vector3(5.1, 0.1, 3.7), Vector3(-6.65, -0.05, -0.05), Color(0.42, 0.30, 0.20))     # floor
	_solid(self, Vector3(5.1, 0.2, 3.7), Vector3(-6.65, -0.1, -0.05))
	_box(self, Vector3(5.1, 0.1, 3.7), Vector3(-6.65, 2.75, -0.05), Color(0.85, 0.85, 0.85))      # ceiling
	_wall(Vector3(5.1, 2.7, 0.1), Vector3(-6.65, 1.35, -1.8), wall)   # back wall
	_wall(Vector3(5.1, 2.7, 0.1), Vector3(-6.65, 1.35, 1.7), wall)    # front wall
	# west wall, with mom's door opening between z = 0 and z = 0.9
	_wall(Vector3(0.1, 2.7, 1.8), Vector3(-9.15, 1.35, -0.9), wall)
	_wall(Vector3(0.1, 2.7, 0.85), Vector3(-9.15, 1.35, 1.325), wall)
	_box(self, Vector3(0.1, 0.6, 0.9), Vector3(-9.15, 2.4, 0.45), wall)
	_box(self, Vector3(1.8, 0.02, 1.2), Vector3(-6.6, 0.01, 0.45), Color(0.25, 0.3, 0.45))   # runner rug
	# mom's room behind her door (just enough to look like a room)
	var dark := Color(0.16, 0.13, 0.14)
	_box(self, Vector3(1.6, 0.1, 1.8), Vector3(-10.0, -0.05, 0.45), dark)
	_box(self, Vector3(1.6, 0.1, 1.8), Vector3(-10.0, 2.75, 0.45), dark)
	_box(self, Vector3(0.1, 2.7, 1.8), Vector3(-10.85, 1.35, 0.45), dark)
	_box(self, Vector3(1.6, 2.7, 0.1), Vector3(-10.0, 1.35, -0.5), dark)
	_box(self, Vector3(1.6, 2.7, 0.1), Vector3(-10.0, 1.35, 1.4), dark)
	hall_door_pivot = Node3D.new()
	hall_door_pivot.position = Vector3(-9.1, 0.0, 0.0)   # the hinge; swings into the hall
	add_child(hall_door_pivot)
	_solid(hall_door_pivot, Vector3(0.1, 2.1, 0.9), Vector3(0.0, 1.05, 0.45))
	_attach_door_model(hall_door_pivot)   # the same model as your own door
	var sign := Label3D.new()
	sign.text = "MOM"
	sign.font_size = 48
	sign.pixel_size = 0.004
	sign.rotation_degrees.y = 90.0
	sign.position = Vector3(0.05, 1.7, 0.45)
	hall_door_pivot.add_child(sign)
	# the fuse box
	_box(self, Vector3(0.4, 0.5, 0.15), fuse_pos, Color(0.35, 0.37, 0.4))
	var fuse_label := Label3D.new()
	fuse_label.text = "FUSES"
	fuse_label.font_size = 48
	fuse_label.pixel_size = 0.004
	fuse_label.position = Vector3(fuse_pos.x, fuse_pos.y, fuse_pos.z + 0.08)
	add_child(fuse_label)
	# lights (they go out with the power)
	for lx in [-5.5, -8.0]:
		var panel := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(1.0, 0.04, 0.6)
		pm.material = ceiling_mat
		panel.mesh = pm
		panel.position = Vector3(lx, 2.69, 0.0)
		add_child(panel)
		var omni := OmniLight3D.new()
		omni.position = Vector3(lx, 2.4, 0.0)
		omni.omni_range = 6.0
		omni.light_energy = 1.0
		add_child(omni)
		lights.append(omni)

func _load_scene(model_name: String) -> PackedScene:
	var path := MODEL_DIR + model_name + ".glb"
	if ResourceLoader.exists(path):
		return load(path)
	push_warning("Handler room: missing model " + path)
	return null

func _prop(parent: Node3D, model_name: String, pos: Vector3, scl: Vector3, yaw_deg: float) -> Node3D:
	var scene := _load_scene(model_name)
	if scene == null:
		return null
	var node: Node3D = scene.instantiate()
	node.position = pos
	node.scale = scl
	node.rotation_degrees.y = yaw_deg
	parent.add_child(node)
	return node

func _build_wardrobe() -> void:
	var wardrobe: Node3D = PropsScript.create("wardrobe")
	if wardrobe == null:
		return
	var dims: Vector3 = wardrobe.get_meta("dims")
	# props.create() makes the back face -Z; turned 180 degrees the back is on the +Z side, against the front wall
	wardrobe.rotation_degrees.y = 180.0
	wardrobe.position = Vector3(WARDROBE_X.get(my_role, -2.6), 0.0, FRONT_WALL_Z - dims.z / 2.0 - PropsScript.WALL_GAP)
	add_child(wardrobe)

func _build_door() -> void:
	door_pivot = Node3D.new()
	door_pivot.position = Vector3(-4.0, 0.0, 0.0)   # the hinge
	add_child(door_pivot)
	# the door: a solid block in the doorway that swings out of the way when it is opened
	door_body = _solid(door_pivot, Vector3(0.1, 2.1, 0.9), Vector3(0.0, 1.05, 0.45))
	_attach_door_model(door_pivot)

# the office_door.glb, used for both your door and mom's door
func _attach_door_model(pivot: Node3D) -> void:
	var scene := _load_scene("office_door")
	if scene == null:
		_box(pivot, Vector3(0.06, 2.1, 0.9), Vector3(0.0, 1.05, 0.45), Color(0.3, 0.17, 0.08))
		return
	# the model: width along Z (hinge at -0.6), height along Y (2.0), thickness along X (0.15)
	var model: Node3D = scene.instantiate()
	model.scale = Vector3(0.4, 1.05, 0.75)       # 6 cm thick, 2.1 m tall, 0.9 m wide
	model.position = Vector3(0.0, 0.0, 0.45)
	pivot.add_child(model)
	# the model has a handle on one face only: add a mirrored copy for the other face
	var handle := model.find_child("Sphere", true, false)
	if handle is Node3D:
		var other: Node3D = handle.duplicate()
		handle.get_parent().add_child(other)
		other.rotation_degrees.y = handle.rotation_degrees.y + 180.0

func _build_desk() -> void:
	# everything in here is in the models' own orientation: the user sits on the +X side.
	# turning the node by -90 degrees makes that +X side face the room (+Z).
	var asm := Node3D.new()
	asm.position = Vector3(0.8, 0.0, -1.2)
	asm.rotation_degrees.y = -90.0
	add_child(asm)
	# size fixes: the table is stretched to a believable desk, the rest is scaled evenly
	_prop(asm, "pc_table", Vector3.ZERO, Vector3(0.425, 0.68, 0.554), 0.0)
	_prop(asm, "pc_chair", Vector3(0.40, 0.0, -0.05), Vector3.ONE * 0.55, 0.0)
	_prop(asm, "pc_keyboard", Vector3(0.216, DESK_TOP, -0.065), Vector3.ONE * 0.318, 0.0)
	_prop(asm, "pc_mouse", Vector3(0.20, DESK_TOP, -0.41), Vector3.ONE * 0.38, 180.0)
	_prop(asm, "table_lamp", Vector3(-0.30, DESK_TOP + 0.003, 0.55), Vector3.ONE * 0.25, 0.0)
	# the microphone: on the desk to the left of the keyboard, its head turned a bit towards the chair
	_prop(asm, "pc_mic", Vector3(0.02, DESK_TOP - MIC_FOOT * MIC_SCALE, 0.38), Vector3.ONE * MIC_SCALE, 135.0)
	# the countdown clock: front right corner of the desk, display turned a bit towards the chair
	if CLOCK_ROLES.has(my_role):
		var clock := _prop(asm, "pc_clock", Vector3(0.20, DESK_TOP, -0.72), Vector3.ONE * CLOCK_SCALE, -45.0)
		if clock != null:
			_build_clock_digits(clock)
	# the main monitor is flat, straight in front of the chair; the second one is angled towards him
	quads[Mode.MAIN] = _monitor(asm, Vector3(-0.25, DESK_TOP, -0.05), 0.0, left_vp)
	quads[Mode.SIDE] = _monitor(asm, Vector3(-0.22, DESK_TOP, -0.70), -30.0, right_vp)
	# the webcam: a grey block on top of the second monitor (a placeholder until the real model exists). The video call's camera sits here.
	var cam_block := _box(asm, Vector3(0.06, 0.05, 0.14), Vector3(-0.22, DESK_TOP + WEBCAM_HEIGHT, -0.70), Color(0.5, 0.5, 0.52))
	cam_block.rotation_degrees.y = -30.0
	# the lamp's light
	var spot := SpotLight3D.new()
	spot.position = Vector3(-0.30, 1.03, 0.44)
	spot.rotation_degrees.x = -90.0
	spot.spot_angle = 60.0
	spot.spot_range = 1.5
	spot.light_energy = 2.0
	spot.light_color = Color(1.0, 0.88, 0.65)
	asm.add_child(spot)
	lights.append(spot)
	# solid furniture (room coordinates): the desk and the chair
	_solid(self, Vector3(1.8, 0.75, 0.85), Vector3(1.0, 0.375, -1.2))
	chair_body = _solid(self, Vector3(0.55, 0.95, 0.55), Vector3(0.85, 0.475, -0.80))

# ---------- the clock: red seven-segment digits drawn on the black display of pc_clock.glb ----------
# The display faces +X in the model, so the digits are boxes laid out along z (screen-right is -z).
func _build_clock_digits(clock: Node3D) -> void:
	clock_on_mat.albedo_color = CLOCK_ON
	clock_on_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED   # glows even when the lights go out
	clock_off_mat.albedo_color = CLOCK_OFF
	clock_off_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var t := 0.022            # segment thickness
	var w := 0.09             # digit width
	var h := 0.17             # digit height
	var cy := 0.15            # the display's centre height
	var h_mesh := BoxMesh.new()
	h_mesh.size = Vector3(0.004, t, w - 0.014)
	var v_mesh := BoxMesh.new()
	v_mesh.size = Vector3(0.004, h / 2.0 - 0.016, t)
	var dot_mesh := BoxMesh.new()
	dot_mesh.size = Vector3(0.004, 0.026, 0.026)
	# [letter, mesh, screen-x, y]
	var parts := [
		["a", h_mesh, 0.0, h / 2.0 - t / 2.0], ["g", h_mesh, 0.0, 0.0], ["d", h_mesh, 0.0, -h / 2.0 + t / 2.0],
		["f", v_mesh, -(w / 2.0 - t / 2.0), h / 4.0], ["b", v_mesh, w / 2.0 - t / 2.0, h / 4.0],
		["e", v_mesh, -(w / 2.0 - t / 2.0), -h / 4.0], ["c", v_mesh, w / 2.0 - t / 2.0, -h / 4.0],
	]
	for cx in [-0.235, -0.125, 0.125, 0.235]:
		var segs := {}
		for p in parts:
			var mi := MeshInstance3D.new()
			mi.mesh = p[1]
			mi.material_override = clock_off_mat
			mi.position = Vector3(CLOCK_FACE_X, cy + p[3], -(cx + p[2]))
			clock.add_child(mi)
			segs[p[0]] = mi
		clock_digits.append(segs)
	for dy in [0.045, -0.045]:
		var dot := MeshInstance3D.new()
		dot.mesh = dot_mesh
		dot.material_override = clock_off_mat
		dot.position = Vector3(CLOCK_FACE_X, cy + dy, 0.0)
		clock.add_child(dot)
		clock_colon.append(dot)
	clock_shown = -1
	set_time_left(900.0)

# shows the time left as MM:SS (the colon blinks every second)
func set_time_left(seconds: float) -> void:
	if clock_digits.is_empty():
		return
	var secs := clampi(ceili(seconds), 0, 5999)
	if secs == clock_shown:
		return
	clock_shown = secs
	var digits := [secs / 600, (secs / 60) % 10, (secs % 60) / 10, secs % 10]
	for i in 4:
		var lit: String = SEGMENTS[digits[i]]
		for letter in clock_digits[i].keys():
			clock_digits[i][letter].material_override = clock_on_mat if lit.contains(letter) else clock_off_mat
	for dot in clock_colon:
		dot.material_override = clock_on_mat if secs % 2 == 0 else clock_off_mat

func _monitor(parent: Node3D, pos: Vector3, yaw_deg: float, vp: SubViewport) -> MeshInstance3D:
	var node: Node3D = _prop(parent, "monitor", pos, Vector3.ONE * MONITOR_SCALE, yaw_deg)
	if node == null:
		node = Node3D.new()
		node.position = pos
		node.scale = Vector3.ONE * MONITOR_SCALE
		node.rotation_degrees.y = yaw_deg
		parent.add_child(node)
	# a quad laid over the model's black screen, showing the SubViewport
	var quad := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = SCREEN_SIZE
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = vp.get_texture()
	qm.material = mat
	quad.mesh = qm
	quad.position = Vector3(0.003, 1.0, 0.0)   # just in front of the screen, at its centre
	quad.rotation_degrees.y = 90.0              # the model's screen faces +X
	node.add_child(quad)
	return quad

func _build_walker() -> void:
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.28
	cap.height = 1.7
	cs.shape = cap
	cs.position.y = 0.85
	walker.add_child(cs)
	walker.position = STAND_POS
	add_child(walker)

# ---------- camera ----------
func _pose(pos: Vector3, target: Vector3, fov: float) -> Dictionary:
	return {"pos": pos, "q": Quaternion(Basis.looking_at(target - pos, Vector3.UP)), "fov": fov}

func _build_camera() -> void:
	camera.near = 0.05
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	add_child(camera)
	for m in [Mode.MAIN, Mode.SIDE]:
		var q: MeshInstance3D = quads[m]
		var c := to_local(q.global_position)
		var n: Vector3 = (global_transform.basis.inverse() * q.global_transform.basis.z).normalized()
		poses[m] = _pose(c + n * FOCUS_DIST, c, 60.0)
	camera.position = EYE
	camera.quaternion = Quaternion(Basis.from_euler(Vector3(pitch, yaw, 0.0)))
	camera.fov = _free_fov()
	camera.make_current()

func _process(delta: float) -> void:
	if preview:
		return   # (a copy for the video call: Godot turns processing back on when the node is ready, so check here too)
	var tpos: Vector3
	var tq: Quaternion
	var tfov := _free_fov()
	var rate_pos := 10.0
	var rate_rot := 30.0
	match mode:
		Mode.MAIN, Mode.SIDE:
			var p: Dictionary = poses[mode]
			tpos = p["pos"]
			tq = p["q"]
			tfov = p["fov"]
			rate_rot = 10.0
		Mode.WALK:
			tpos = walker.position + Vector3(0, PlayerScript.CROUCH_HEAD + PlayerScript.EYE_OFFSET if crouching else PlayerScript.STAND_EYE, 0)
			tq = Quaternion(Basis.from_euler(Vector3(pitch, yaw, 0.0)))
			rate_pos = 20.0
		_:
			tpos = EYE
			tq = Quaternion(Basis.from_euler(Vector3(pitch, yaw, 0.0)))
	camera.position = camera.position.lerp(tpos, 1.0 - exp(-rate_pos * delta))
	camera.quaternion = camera.quaternion.slerp(tq, 1.0 - exp(-rate_rot * delta))
	camera.fov = lerpf(camera.fov, tfov, 1.0 - exp(-10.0 * delta))
	_update_prompt(delta)
	_sab_process(delta)

# The camera's field of view when looking around freely (seated or walking). The Runner's camera has a VERTICAL fov of
# PlayerScript.FOV; this camera is set to a horizontal one (the monitors need that), so convert it. Same view = same sizes.
func _free_fov() -> float:
	var vs := get_viewport().get_visible_rect().size
	var aspect := vs.x / maxf(vs.y, 1.0)
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(PlayerScript.FOV) / 2.0) * aspect))

func _physics_process(delta: float) -> void:
	if preview:
		return
	if mode != Mode.WALK or cursor_free or Net.menu_open:
		walker.velocity = Vector3.ZERO
		crouching = false
		stamina = minf(stamina + PlayerScript.STAMINA_REGEN * delta, PlayerScript.STAMINA_MAX)
		_update_stamina_bar()
		return
	var dir := Vector2.ZERO
	if Keys.down("forward"): dir.y -= 1
	if Keys.down("back_move"): dir.y += 1
	if Keys.down("left"): dir.x -= 1
	if Keys.down("right"): dir.x += 1
	var typing: bool = phone != null and phone.captures_keys()   # typing in the phone chat must not walk you around
	if typing:
		dir = Vector2.ZERO
	var move := (Basis(Vector3.UP, yaw) * Vector3(dir.x, 0.0, dir.y)).normalized()
	# the same walking as the Runner's (player.gd): speed, Shift sprint with stamina, C / Ctrl crouch
	crouching = not typing and Keys.down("crouch")
	var moving := dir != Vector2.ZERO
	var sprint := moving and not crouching and not exhausted and stamina > 0.0 and Keys.down("sprint")
	var speed := PlayerScript.SPEED * (PlayerScript.CROUCH_SPEED_FACTOR if crouching else 1.0)
	if sprint:
		speed = PlayerScript.SPRINT_SPEED
		stamina = maxf(stamina - PlayerScript.SPRINT_DRAIN * delta, 0.0)
		if stamina <= 0.0:
			exhausted = true
	elif not moving:
		stamina = minf(stamina + PlayerScript.STAMINA_REGEN * delta, PlayerScript.STAMINA_MAX)
	if exhausted and stamina >= PlayerScript.STAMINA_RESUME:
		exhausted = false
	_update_stamina_bar()
	walker.velocity = Vector3(move.x * speed, 0.0, move.z * speed)
	walker.move_and_slide()

func _update_stamina_bar() -> void:
	stamina_bar.value = stamina
	stamina_bar.visible = mode == Mode.WALK
	stamina_bar.modulate = Color(1.0, 0.4, 0.3) if exhausted else Color(0.5, 1.0, 0.6)

# ---------- on-screen text ----------
func _build_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	prompt.add_theme_font_size_override("font_size", 20)
	prompt.add_theme_color_override("font_outline_color", Color.BLACK)
	prompt.add_theme_constant_override("outline_size", 6)
	prompt.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	prompt.offset_top = -40.0
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layer.add_child(prompt)
	crosshair.text = "+"
	crosshair.add_theme_font_size_override("font_size", 22)
	crosshair.add_theme_color_override("font_outline_color", Color.BLACK)
	crosshair.add_theme_constant_override("outline_size", 5)
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	crosshair.grow_horizontal = Control.GROW_DIRECTION_BOTH
	crosshair.grow_vertical = Control.GROW_DIRECTION_BOTH
	layer.add_child(crosshair)
	stamina_bar.show_percentage = false
	stamina_bar.max_value = PlayerScript.STAMINA_MAX
	stamina_bar.value = stamina
	stamina_bar.custom_minimum_size = Vector2(300, 14)
	stamina_bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	stamina_bar.offset_left = 20.0
	stamina_bar.offset_right = 320.0
	stamina_bar.offset_top = -92.0
	stamina_bar.offset_bottom = -78.0
	stamina_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stamina_bar.visible = false
	layer.add_child(stamina_bar)

func _update_prompt(delta: float) -> void:
	message_time = maxf(0.0, message_time - delta)
	var looking := mode == Mode.SEATED or mode == Mode.WALK
	crosshair.visible = looking and not cursor_free
	if looking and cursor_free:
		prompt.text = "Mouse is free: click in the game to go back   |   %s: menu" % Keys.label("back")
		return
	if alert_text != "":
		prompt.text = alert_text
		return
	if note_t > 0.0:
		prompt.text = note
		return
	if message_time > 0.0:
		prompt.text = message
		return
	var center := get_viewport().get_visible_rect().size / 2.0
	match mode:
		Mode.SEATED:
			var cp := _context_prompt(_look_target())
			if cp != "":
				prompt.text = cp
			elif _aimed_monitor(center) != -1:
				prompt.text = "Click: use this monitor   |   %s: stand up   |   %s: menu" % [Keys.label("stand"), Keys.label("back")]
			else:
				prompt.text = "Look around   |   %s / %s: use a monitor   |   %s: stand up   |   %s: menu" % [Keys.label("monitor1"), Keys.label("monitor2"), Keys.label("stand"), Keys.label("back")]
		Mode.WALK:
			var target = _look_target()
			if target == chair_body:
				prompt.text = "%s: sit down" % Keys.label("interact")
			elif target == door_body:
				prompt.text = Keys.label("interact") + (": close the door" if door_open else ": open the door")
			elif _context_prompt(target) != "":
				prompt.text = _context_prompt(target)
			else:
				prompt.text = "%s: walk   |   look at your chair and press %s to sit   |   %s: menu" % [Keys.group(["forward", "left", "back_move", "right"], "WASD"), Keys.label("interact"), Keys.label("back")]
		_:
			prompt.text = "%s: other monitor   |   Esc: lean back" % Keys.label("other_monitor")

func _say(text: String) -> void:
	message = text
	message_time = 2.0

# ---------- modes ----------
func _set_mode(m: int) -> void:
	mode = m
	if phone != null and (m == Mode.MAIN or m == Mode.SIDE):
		phone.close()   # the phone is only for when you are not at a monitor
	cursor_free = false
	_apply_mouse()

func _apply_mouse() -> void:
	if mode == Mode.MAIN or mode == Mode.SIDE or cursor_free:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _sit() -> void:
	_drop_fan()
	yaw = 0.0
	pitch = -0.1
	walker.position = STAND_POS
	_set_mode(Mode.SEATED)

func _stand() -> void:
	walker.position = STAND_POS
	yaw = 0.0          # he stands up facing the desk and the chair
	pitch = -0.1
	_set_mode(Mode.WALK)

func _enter_monitor(m: int) -> void:
	if suspended:
		_say("The screen is black. Mom took your computer.")
		return
	if power_out:
		_say("No power!")
		return
	_set_mode(m)

func _leave_monitor() -> void:
	var e := camera.basis.get_euler()
	pitch = clampf(e.x, -1.2, 1.2)
	yaw = clampf(e.y, -SIT_LIMIT, SIT_LIMIT)
	_set_mode(Mode.SEATED)

# ---------- input ----------
func _input(event: InputEvent) -> void:
	if preview or Net.menu_open:   # (the Esc menu is open: the room does not see the keys and clicks)
		return
	if event is InputEventKey and event.pressed and not event.echo and (mode == Mode.SEATED or mode == Mode.WALK) and not cursor_free:
		if phone.is_open and phone.handle_key(event):   # arrow keys, typing in the chat, the games, Esc
			get_viewport().set_input_as_handled()
			return
		if Keys.pressed(event, "phone"):   # raise / put away your phone
			phone.toggle()
			get_viewport().set_input_as_handled()
			return
	match mode:
		Mode.MAIN, Mode.SIDE:
			_input_monitor(event)
		Mode.SEATED:
			_input_seated(event)
		Mode.WALK:
			_input_walk(event)

func _look(event: InputEventMouseMotion, limited: bool) -> void:
	yaw -= event.relative.x * LOOK_SENS
	pitch = clampf(pitch - event.relative.y * LOOK_SENS, -1.2, 1.2)
	if limited:
		yaw = clampf(yaw, -SIT_LIMIT, SIT_LIMIT)
	else:
		yaw = wrapf(yaw, -PI, PI)

func _input_seated(event: InputEvent) -> void:
	if _handle_cursor(event):
		return
	if event is InputEventMouseMotion:
		_look(event, true)
	elif event is InputEventKey and event.pressed and not event.echo:
		if Keys.pressed(event, "stand"):
			_stand()
			get_viewport().set_input_as_handled()
		elif Keys.pressed(event, "monitor1"):
			_enter_monitor(Mode.MAIN)
			get_viewport().set_input_as_handled()
		elif Keys.pressed(event, "monitor2"):
			_enter_monitor(Mode.SIDE)
			get_viewport().set_input_as_handled()
		elif Keys.pressed(event, "interact"):
			if _interact():
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var center := get_viewport().get_visible_rect().size / 2.0
		var m := _aimed_monitor(center)
		if m != -1:
			_enter_monitor(m)

# Esc frees the mouse so the window can be closed; the next click in the game takes it back.
# Returns true when the event was used up (or while the mouse is free).
func _handle_cursor(event: InputEvent) -> bool:
	# (Esc is no longer used here: it opens the Esc menu, see pause_menu.gd)
	if cursor_free:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			cursor_free = false
			_apply_mouse()
			get_viewport().set_input_as_handled()
		return true
	return false

func _input_walk(event: InputEvent) -> void:
	if _handle_cursor(event):
		return
	if event is InputEventMouseMotion:
		_look(event, false)
	elif event is InputEventKey and event.pressed and not event.echo and Keys.pressed(event, "interact"):
		var target = _look_target()
		if target == chair_body:
			_sit()
		elif target == door_body:
			_toggle_door()
		else:
			_interact()
		get_viewport().set_input_as_handled()

func _input_monitor(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if Keys.is_back(event, true):
			_leave_monitor()
			get_viewport().set_input_as_handled()
			return
		if Keys.pressed(event, "other_monitor"):
			_set_mode(Mode.SIDE if mode == Mode.MAIN else Mode.MAIN)
			get_viewport().set_input_as_handled()
			return
	var vp: SubViewport = left_vp if mode == Mode.MAIN else right_vp
	if event is InputEventKey:
		vp.push_input(event.duplicate(), true)
	elif event is InputEventMouse:
		var p := _hit(quads[mode], vp, event.position)
		if p.x >= 0.0:
			var ev: InputEventMouse = event.duplicate()
			ev.position = p
			ev.global_position = p
			vp.push_input(ev, true)

# which monitor is the middle of the screen pointing at? (-1 = neither)
func _aimed_monitor(screen_pos: Vector2) -> int:
	for m in [Mode.MAIN, Mode.SIDE]:
		var vp: SubViewport = left_vp if m == Mode.MAIN else right_vp
		if _hit(quads[m], vp, screen_pos).x >= 0.0:
			return m
	return -1

# what is he looking at, within arm's reach? (the chair, the door...)
func _look_target() -> Object:
	var from := camera.global_position
	var to := from + (-camera.global_transform.basis.z) * 2.2
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.exclude = [walker.get_rid()]
	var result := get_world_3d().direct_space_state.intersect_ray(query)
	if result.is_empty():
		return null
	return result["collider"]

# where on a monitor's screen (in pixels of its SubViewport) is a point of the window pointing? (-1, -1) = not on it
func _hit(quad: MeshInstance3D, vp: SubViewport, screen_pos: Vector2) -> Vector2:
	var from := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	var t: Transform3D = quad.global_transform
	var hit = Plane(t.basis.z.normalized(), t.origin).intersects_ray(from, dir)
	if hit == null:
		return Vector2(-1, -1)
	var local: Vector3 = t.affine_inverse() * hit
	var u := local.x / SCREEN_SIZE.x + 0.5
	var v := 0.5 - local.y / SCREEN_SIZE.y
	if u < 0.0 or u > 1.0 or v < 0.0 or v > 1.0:
		return Vector2(-1, -1)
	return Vector2(u, v) * Vector2(vp.size)


# =====================================================================================================
# SABOTAGE EVENTS (phase 9). sabotage.gd decides WHEN; everything below is WHAT happens in this room.
# =====================================================================================================
func sab_start(type: int) -> void:
	match type:
		Sab.MIC:
			if not mic_unplugged:
				_set_mic_cable(true)
		Sab.FREEZE:
			if not feed_frozen:
				feed_frozen = true
				right_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED   # keeps showing the last picture
		Sab.POWER:
			if not power_out:
				_set_power(true)
		Sab.MOM:
			if mom_state == M_NONE:
				_start_mom()
		Sab.LINDA:
			if call_state == 0:
				call_state = 1
				call_t = 0.0
				ring_player.play()
				phone.set_call(1)
				warn("Your phone is ringing! Press %s, then %s declines and %s answers" % [Keys.label("phone"), Keys.label("phone_left"), Keys.label("phone_right")], 6.0)
		Sab.HEAT:
			if heat <= 0.0:
				heat = 1.0
				for c in heat_covers:
					c.visible = true
					(c.get_meta("bar") as ProgressBar).value = 1.0
				_apply_leds()

# the heist is over: put everything back
func sab_clear_all() -> void:
	_set_mic_cable(false)
	feed_frozen = false
	right_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	side_on = true
	_update_side_monitor()
	_set_power(false)
	call_state = 0
	ring_player.stop()
	phone.set_call(0)
	_end_heat()
	note_t = 0.0
	mom_node.visible = false
	mom_state = M_NONE
	mom_path = []
	door_open = false
	hall_door_open = false
	suspended = false
	_apply_screens()
	_set_homework(false)
	alert_text = ""
	_refresh_mute()

func _refresh_mute() -> void:
	_voice_mute(mic_unplugged)   # (being grounded or on the phone does NOT mute you: you can still talk to the team)

# the voice chat is created by net.gd at /root/Net/Voice (it is not an autoload)
func _voice_mute(on: bool) -> void:
	var v := get_node_or_null("/root/Net/Voice")
	if v != null:
		v.set_muted(on)

# ---------- building the props ----------
func _build_sab_props() -> void:
	# --- the PC: a tower beside the desk, with the microphone's plug in its front ---
	mic_spot = MIC_SPOTS.get(my_role, MIC_SPOTS["Navigator"])
	var tz: float = mic_spot["tower_z"]
	var fz := tz + 0.25   # z of the front panel
	_box(self, Vector3(0.22, 0.46, 0.5), Vector3(TOWER_X, 0.23, tz), Color(0.14, 0.14, 0.17))
	tower_body = _solid(self, Vector3(0.22, 0.46, 0.5), Vector3(TOWER_X, 0.23, tz))
	_box(self, Vector3(0.18, 0.40, 0.012), Vector3(TOWER_X, 0.23, fz + 0.004), Color(0.24, 0.24, 0.28))
	_box(self, Vector3(0.15, 0.025, 0.016), Vector3(TOWER_X, 0.40, fz + 0.01), Color(0.1, 0.1, 0.12))   # drive bays
	_box(self, Vector3(0.15, 0.025, 0.016), Vector3(TOWER_X, 0.35, fz + 0.01), Color(0.1, 0.1, 0.12))
	_box(self, Vector3(0.03, 0.03, 0.018), Vector3(TOWER_X - 0.05, 0.12, fz + 0.01), Color(0.75, 0.75, 0.78))   # power button
	var pc_led := MeshInstance3D.new()
	var led_mesh := BoxMesh.new()
	led_mesh.size = Vector3(0.016, 0.016, 0.016)
	tower_led_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	led_mesh.material = tower_led_mat
	pc_led.mesh = led_mesh
	pc_led.position = Vector3(TOWER_X + 0.05, 0.12, fz + 0.012)
	add_child(pc_led)
	_box(self, Vector3(0.05, 0.03, 0.02), Vector3(TOWER_X + 0.05, 0.24, fz + 0.012), Color.BLACK)   # the mic jack
	var jack_label := Label3D.new()
	jack_label.text = "MIC"
	jack_label.font_size = 24
	jack_label.pixel_size = 0.0025
	jack_label.position = Vector3(TOWER_X + 0.05, 0.285, fz + 0.016)
	add_child(jack_label)
	mic_port = Vector3(TOWER_X + 0.05, 0.24, fz + 0.035)
	# --- the plug and the cable from the microphone to the PC (two straight pieces) ---
	mic_plug = _solid(self, Vector3(0.05, 0.04, 0.05), mic_port)
	var pm := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.05, 0.04, 0.05)
	bm.material = _mat(Color(0.75, 0.2, 0.15))
	pm.mesh = bm
	mic_plug.add_child(pm)
	for mi in [mic_cable, mic_cable2]:
		var cm := BoxMesh.new()
		cm.material = _mat(Color(0.05, 0.05, 0.07))
		(mi as MeshInstance3D).mesh = cm
		add_child(mi)
	_set_mic_cable(false)
	_apply_leds()

	# --- the second monitor: something to look at / press E on, and a power LED ---
	var mon: Node3D = quads[Mode.SIDE].get_parent()
	side_body = StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.12, 1.3, 2.1)
	cs.shape = bs
	side_body.add_child(cs)
	side_body.position = Vector3(0.0, 1.0, 0.0)
	mon.add_child(side_body)
	var led := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(0.05, 0.07, 0.07)
	side_led_mat.emission_enabled = true
	lm.material = side_led_mat
	led.mesh = lm
	led.position = Vector3(0.03, 0.40, -0.92)
	mon.add_child(led)
	_update_side_monitor()

	# --- the fuse box gets something to aim at ---
	fuse_body = _solid(self, Vector3(0.4, 0.5, 0.15), fuse_pos)

	# --- mom (waiting outside the door) ---
	mom_node = Node3D.new()
	mom_node.position = MOM_HOME
	mom_node.rotation_degrees.y = -90.0   # she faces into the room (+X)
	mom_node.visible = false
	add_child(mom_node)
	_build_mom_model()
	_build_subtitle()
	_build_ring()
	_build_fan()
	knock_player.stream = _make_knock()
	add_child(knock_player)

# the cable runs from the microphone, over the edge of the desk, to wherever the plug is now (in the PC, or on the floor)
func _set_mic_cable(unplugged: bool) -> void:
	mic_unplugged = unplugged
	var p: Vector3 = mic_spot["lie"] if unplugged else mic_port
	mic_plug.position = p
	_lay_cable(mic_cable, MIC_JACK, MIC_HANG)
	_lay_cable(mic_cable2, MIC_HANG, p)
	_refresh_mute()

func _lay_cable(mi: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var dir := b - a
	(mi.mesh as BoxMesh).size = Vector3(0.02, 0.02, dir.length())
	mi.transform = Transform3D(Basis.looking_at(dir.normalized(), Vector3.UP), a + dir / 2.0)

func _update_side_monitor() -> void:
	_apply_screens()
	_apply_leds()

# "turn it off and on again"
func _apply_screens() -> void:
	var live := not suspended and not power_out
	quads[Mode.MAIN].visible = live
	quads[Mode.SIDE].visible = side_on and live

func _apply_leds() -> void:
	var off := Color(0.12, 0.12, 0.12)
	tower_led_mat.albedo_color = off if power_out else (Color(1.0, 0.1, 0.05) if heat > 0.0 else Color(0.2, 1.0, 0.3))
	side_led_mat.emission_enabled = not power_out
	if power_out:
		side_led_mat.albedo_color = off
	else:
		side_led_mat.albedo_color = Color(0.2, 1.0, 0.3) if side_on else Color(1.0, 0.15, 0.1)
		side_led_mat.emission = side_led_mat.albedo_color

func _toggle_door() -> void:
	if mom_state in [M_KNOCK, M_OPENING, M_WATCH, M_LECTURE, M_LEAVE]:
		_say("Mom is right there!")
		return
	door_open = not door_open

func _on_mic_loud() -> void:
	if call_state == 2:   # she scolds you, and the scolding is one more message you have to sit through
		call_queue.push_front(LINDA_SCOLDS[scold_i % LINDA_SCOLDS.size()])
		scold_i += 1
		call_t = maxf(call_t, LINDA_LINE_TIME - 0.8)
	if mom_state == M_LECTURE:
		suspend_left += LOUD_EXTEND
		_mom_say("DID YOU JUST RAISE YOUR VOICE?!\n+%d seconds!" % int(LOUD_EXTEND))
		bubble_hold = 2.5

func _toggle_side_monitor() -> void:
	side_on = not side_on
	_update_side_monitor()
	if side_on and feed_frozen:
		feed_frozen = false
		right_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		sab_ended.emit(Sab.FREEZE, false)

# mom: your character_woman.glb (put it in res://assets/). Same scale as the other characters, no resizing.
func _build_mom_model() -> void:
	var scene := _load_scene("character_woman")
	if scene == null:
		_build_mom_fallback()
		return
	var turn := Node3D.new()
	turn.rotation.y = PI   # like the Runner's rig: the model is built facing +Z, mom_node's front is -Z
	mom_node.add_child(turn)
	mom_model = scene.instantiate()
	mom_model.scale = Vector3.ONE * MOM_SCALE
	turn.add_child(mom_model)
	for n in ["Hand_L", "Hand_R", "Foot_L", "Foot_R"]:
		var p := mom_model.find_child(n, true, false)
		if p is Node3D:
			mom_parts[n] = p
			mom_rest[n] = (p as Node3D).position

# only used while character_woman.glb is missing
func _build_mom_fallback() -> void:
	var body := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.27
	capsule.height = 1.5
	capsule.material = _mat(Color(0.85, 0.35, 0.55))
	body.mesh = capsule
	body.position = Vector3(0.0, 0.75, 0.0)
	mom_node.add_child(body)
	var head := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.17
	sphere.height = 0.34
	sphere.material = _mat(Color(0.95, 0.78, 0.65))
	head.mesh = sphere
	head.position = Vector3(0.0, 1.68, 0.0)
	mom_node.add_child(head)
	_box(mom_node, Vector3(0.40, 0.14, 0.40), Vector3(0.0, 1.82, 0.02), Color(0.25, 0.14, 0.08))   # hair
	_box(mom_node, Vector3(0.05, 0.05, 0.05), Vector3(-0.08, 1.70, -0.16), Color.BLACK)             # eyes (front is -Z)
	_box(mom_node, Vector3(0.05, 0.05, 0.05), Vector3(0.08, 1.70, -0.16), Color.BLACK)
	_box(mom_node, Vector3(0.14, 0.03, 0.04), Vector3(0.0, 1.62, -0.16), Color(0.5, 0.1, 0.1))      # frown

# her walk: feet and hands swing, with the same stride as the other characters
func _mom_animate(moving: bool, step: float) -> void:
	if mom_parts.is_empty():
		return
	mom_walk_t += step if moving else 0.0
	var ph := mom_walk_t / 1.3 * TAU
	var sw := 1.0 if moving else 0.0
	for n in mom_parts:
		var side := 1.0 if n.ends_with("_L") else -1.0
		var p: Vector3 = mom_rest[n]
		if n.begins_with("Foot"):
			p.z += sin(ph) * 0.30 * side * sw
			p.y += maxf(0.0, cos(ph) * side) * 0.14 * sw
		else:
			p.z -= sin(ph) * 0.22 * side * sw
		(mom_parts[n] as Node3D).position = p

# the subtitle: bottom of the screen, above the hint line
func _build_subtitle() -> void:
	var layer_sub := CanvasLayer.new()
	layer_sub.layer = 6
	add_child(layer_sub)
	mom_bubble = Label.new()
	mom_bubble.add_theme_font_size_override("font_size", 32)
	mom_bubble.add_theme_color_override("font_color", Color(1.0, 0.88, 0.92))
	mom_bubble.add_theme_color_override("font_outline_color", Color.BLACK)
	mom_bubble.add_theme_constant_override("outline_size", 12)
	mom_bubble.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	mom_bubble.offset_top = -170.0
	mom_bubble.offset_bottom = -55.0
	mom_bubble.offset_left = 120.0
	mom_bubble.offset_right = -120.0
	mom_bubble.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mom_bubble.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	mom_bubble.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mom_bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mom_bubble.visible = false
	layer_sub.add_child(mom_bubble)

func _mom_say(text: String) -> void:
	mom_bubble.text = "MOM:  " + text.replace("\n", " ")

# Aunt Linda calls your phone (the ringtone plays from the room)
func _build_ring() -> void:
	ring_player.stream = _make_ring()
	ring_player.volume_db = -4.0
	add_child(ring_player)

# a looping ringtone: beep-beep, pause
func _make_ring() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 2.0)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / rate
		var v := 0.0
		for start in [0.0, 0.25]:
			var tt: float = t - start
			if tt >= 0.0 and tt < 0.18:
				v += sin(TAU * 880.0 * tt) * 0.5 + sin(TAU * 1100.0 * tt) * 0.3
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 24000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = n
	return w

func _answer_call() -> void:
	if call_state != 1:
		return
	call_state = 2
	ring_player.stop()
	call_queue = LINDA_LINES.duplicate()
	call_t = LINDA_LINE_TIME   # her first line starts right away
	scold_i = 0
	phone.set_call(2, "")

func _decline_call() -> void:
	if call_state != 1:
		return
	call_state = 0
	ring_player.stop()
	phone.set_call(0)
	sab_ended.emit(Sab.LINDA, false)

func _end_call() -> void:
	call_state = 0
	phone.set_call(0)
	mom_bubble.visible = false
	sab_ended.emit(Sab.LINDA, false)

func _sub(speaker: String, text: String) -> void:
	mom_bubble.text = "%s:  %s" % [speaker, text.replace("\n", " ")]

# a short message at the bottom of the screen for a few seconds (a warning from the game)
func warn(text: String, secs: float) -> void:
	note = text
	note_t = secs

# the fan: two rectangles for now (a casing and the blades)
func _build_fan() -> void:
	var spot: Vector3 = FAN_SPOTS.get(my_role, FAN_SPOTS["Navigator"])
	fan_home = Vector3(spot.x, 0.17, spot.z)
	fan_node = Node3D.new()
	fan_node.position = fan_home
	add_child(fan_node)
	_box(fan_node, Vector3(0.34, 0.34, 0.10), Vector3.ZERO, Color(0.75, 0.78, 0.82))
	fan_blades = _box(fan_node, Vector3(0.26, 0.05, 0.02), Vector3(0.0, 0.0, -0.07), Color(0.25, 0.30, 0.45))
	fan_body = _solid(fan_node, Vector3(0.36, 0.36, 0.14), Vector3.ZERO)
	fan_layer = fan_body.collision_layer

func _pick_fan() -> void:
	fan_held = true
	fan_body.collision_layer = 0   # (so the fan in your hand is not what you are looking at)
	fan_node.reparent(camera, false)
	fan_node.position = Vector3(0.26, -0.24, -0.55)
	fan_node.rotation_degrees = Vector3(0.0, -15.0, 0.0)

func _drop_fan() -> void:
	if not fan_held:
		return
	fan_held = false
	fan_node.reparent(self, false)
	fan_node.position = fan_home
	fan_node.rotation = Vector3.ZERO
	fan_body.collision_layer = fan_layer

# while you hold E and look at the PC with the fan in your hand, the PC cools down
func _blow(delta: float) -> void:
	var blowing := heat > 0.0 and mode == Mode.WALK and Keys.down("interact") and _look_target() == tower_body
	fan_blades.rotation.z += (25.0 if blowing else 3.0) * delta
	if not blowing:
		return
	heat = maxf(heat - BLOW_RATE * delta, 0.0)
	for c in heat_covers:
		(c.get_meta("bar") as ProgressBar).value = heat
	if heat <= 0.0:
		_end_heat()
		sab_ended.emit(Sab.HEAT, false)

func _end_heat() -> void:
	heat = 0.0
	_drop_fan()
	for c in heat_covers:
		c.visible = false
	_apply_leds()

func _make_knock() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.9)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / rate
		var v := 0.0
		for start in [0.0, 0.28, 0.56]:
			var tt: float = t - start
			if tt >= 0.0:
				v += sin(TAU * 140.0 * tt) * exp(-tt * 28.0) + (randf() * 2.0 - 1.0) * 0.4 * exp(-tt * 60.0)
		data.encode_s16(i * 2, int(clampf(v * 0.8, -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w

# ---------- the screens that cover the view: power cut, homework, grounded ----------
func _build_sab_ui() -> void:
	# power out: almost black, with just the fuse box glowing
	dark_layer.layer = 3
	dark_rect.color = Color(0.0, 0.0, 0.0, 0.94)
	dark_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dark_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dark_layer.add_child(dark_rect)
	fuse_marker.text = "[ FUSES ]"
	fuse_marker.add_theme_font_size_override("font_size", 26)
	fuse_marker.add_theme_color_override("font_color", Color(1.0, 0.25, 0.2))
	fuse_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dark_layer.add_child(fuse_marker)
	dark_layer.visible = false
	add_child(dark_layer)

	# every monitor gets a minimize button (top right) and a fake homework window to show instead
	covers = [_make_cover(left_vp), _make_cover(right_vp)]
	heat_covers = [_make_heat(left_vp), _make_heat(right_vp)]


# the red "OVERHEATING" warning that appears on both screens
func _make_heat(vp: SubViewport) -> Control:
	var cl := CanvasLayer.new()
	cl.layer = 99
	vp.add_child(cl)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.visible = false
	cl.add_child(root)
	var tint := ColorRect.new()
	tint.color = Color(1.0, 0.15, 0.05, 0.35)
	tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(tint)
	var lbl := Label.new()
	lbl.text = "OVERHEATING!\nGet the fan and blow it at the PC"
	lbl.add_theme_font_size_override("font_size", 44)
	lbl.add_theme_color_override("font_color", Color.WHITE)
	lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	lbl.add_theme_constant_override("outline_size", 12)
	lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(lbl)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.value = 1.0
	bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	bar.offset_left = -200.0
	bar.offset_right = 200.0
	bar.offset_top = -120.0
	bar.offset_bottom = -90.0
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bar)
	root.set_meta("bar", bar)
	return root

func _make_cover(vp: SubViewport) -> Control:
	var cl := CanvasLayer.new()
	cl.layer = 100   # above whatever the role puts on its screen
	vp.add_child(cl)
	# the cover: a fake homework document
	var cover := Control.new()
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cover.visible = false
	cl.add_child(cover)
	var page := ColorRect.new()
	page.color = Color(0.93, 0.94, 0.96)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cover.add_child(page)
	var bar := ColorRect.new()
	bar.color = Color(0.17, 0.35, 0.65)
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	bar.offset_bottom = 34.0
	cover.add_child(bar)
	var title := Label.new()
	title.text = "Homework_FINAL_v3.docx - Word"
	title.add_theme_font_size_override("font_size", 18)
	title.position = Vector2(12, 4)
	cover.add_child(title)
	var head := Label.new()
	head.text = "Algebra II - Chapter 7 Review"
	head.add_theme_font_size_override("font_size", 34)
	head.add_theme_color_override("font_color", Color(0.1, 0.1, 0.1))
	head.position = Vector2(60, 70)
	cover.add_child(head)
	for i in 10:
		var line := ColorRect.new()
		line.color = Color(0.75, 0.75, 0.78)
		line.position = Vector2(60, 140 + i * 34)
		line.size = Vector2(vp.size.x - 120 - (i % 4) * 90, 12)
		cover.add_child(line)
	# a taskbar to bring the real window back
	var restore := Button.new()
	restore.text = "Click to reopen your window"
	restore.focus_mode = Control.FOCUS_NONE
	restore.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	restore.offset_left = 8.0
	restore.offset_right = 300.0
	restore.offset_top = -40.0
	restore.offset_bottom = -8.0
	restore.pressed.connect(func(): cover.visible = false)
	cover.add_child(restore)
	# the minimize button, always there, like a real window
	var mini := Button.new()
	mini.text = "_"
	mini.focus_mode = Control.FOCUS_NONE
	mini.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	mini.offset_left = -50.0
	mini.offset_right = -6.0
	mini.offset_top = 4.0
	mini.offset_bottom = 36.0
	mini.pressed.connect(func(): cover.visible = true)
	cl.add_child(mini)
	return cover

func _homework_up() -> bool:
	return covers.size() == 2 and covers[0].visible and covers[1].visible

func _set_homework(on: bool) -> void:
	for c in covers:
		c.visible = on

# ---------- power out ----------
func _set_power(off: bool) -> void:
	power_out = off
	dark_layer.visible = off
	_apply_screens()   # the monitors switch off with the power
	_apply_leds()
	ceiling_mat.emission_enabled = not off
	for l in lights:
		if is_instance_valid(l):
			l.visible = not off
	if off and (mode == Mode.MAIN or mode == Mode.SIDE):
		_leave_monitor()

# ---------- E on something that is broken ----------
func _context_prompt(target: Object) -> String:
	if fan_held and heat > 0.0:
		return "Hold %s: blow the fan at the PC" % Keys.label("interact") if target == tower_body else "Aim the fan at the PC (the tower beside your desk) and hold %s" % Keys.label("interact")
	if target == fan_body and heat > 0.0:
		return "%s: pick up the fan" % Keys.label("interact")
	if target == null:
		return ""
	if target == mic_plug and mic_unplugged:
		return "%s: plug the mic cable back in" % Keys.label("interact")
	if target == side_body:
		return Keys.label("interact") + (": turn this monitor off" if side_on else ": turn this monitor on")
	if target == fuse_body and power_out:
		return "%s: flip the breaker" % Keys.label("interact")

	return ""

func _interact() -> bool:
	var t = _look_target()
	if t == null:
		return false
	if t == mic_plug and mic_unplugged:
		_set_mic_cable(false)
		sab_ended.emit(Sab.MIC, false)
		return true
	if t == side_body:
		_toggle_side_monitor()
		return true
	if t == fan_body and heat > 0.0 and not fan_held:
		_pick_fan()
		return true
	if t == fuse_body and power_out:
		_set_power(false)
		sab_ended.emit(Sab.POWER, false)
		return true
	return false

# ---------- mom ----------
# Mom's room is at the far end of the hall. She comes out of her door, walks to YOUR door and:
#  - your door OPEN: she walks straight in and catches you. No knock, no warning.
#  - your door CLOSED: she knocks, opens it and watches for MOM_WATCH s. Minimize the windows on both screens and whisper.
# Caught: the PC screens go black for SUSPEND_TIME s while she lectures you. You can still talk to the team,
# but every time you are loud while she is in the room it takes LOUD_EXTEND s longer.
func _start_mom() -> void:
	mom_failed = false
	mom_node.position = MOM_HOME
	mom_node.visible = true
	_mom_say("ARE YOU DOING\nYOUR HOMEWORK?!")
	_face(Vector3.RIGHT)
	hall_door_open = true
	_mom_to(M_EMERGE)

func _mom_to(state: int) -> void:
	mom_state = state
	mom_clock = 0.0

func _face(dir: Vector3) -> void:
	mom_node.rotation.y = atan2(-dir.x, -dir.z)

# walks mom along mom_path; true once she has arrived
func _mom_walk(delta: float) -> bool:
	if mom_path.is_empty():
		_mom_animate(false, 0.0)
		return true
	var target: Vector3 = mom_path[0]
	var to := target - mom_node.position
	to.y = 0.0
	var step := MOM_SPEED * delta
	if to.length() <= step:
		mom_node.position = target
		mom_path.pop_front()
		_mom_animate(not mom_path.is_empty(), step)
		return mom_path.is_empty()
	_face(to)
	mom_node.position += to.normalized() * step
	mom_node.position.y = absf(sin(mom_walk_t / 1.3 * TAU)) * 0.04
	_mom_animate(true, step)
	return false

func _mom_caught(why: String) -> void:
	mom_failed = true
	suspended = true
	suspend_left = SUSPEND_TIME
	lecture_t = 0.0
	bubble_hold = 3.0
	_mom_say(why)
	door_open = true
	mom_node.visible = true
	mom_path = [MOM_DOORWAY, MOM_LECTURE_POS]
	_apply_screens()
	if mode == Mode.MAIN or mode == Mode.SIDE:
		_leave_monitor()
	_mom_to(M_LECTURE)

func _mom_process(delta: float) -> void:
	mom_clock += delta
	match mom_state:
		M_EMERGE:
			if mom_clock >= 0.7:   # her door is open, she steps out
				mom_path = [MOM_DOOR_OUT]
				_mom_to(M_WALK)
		M_WALK:
			if _mom_walk(delta):
				if door_open:
					_mom_caught("YOUR DOOR WAS OPEN!\nI SAW EVERYTHING!")
				else:
					knock_player.play()
					alert_text = "Knock knock... someone is at your door!"
					_mom_to(M_KNOCK)
		M_KNOCK:
			if mom_clock >= MOM_KNOCK:
				door_open = true
				mom_path = [MOM_DOORWAY]
				_mom_to(M_OPENING)
		M_OPENING:
			if _mom_walk(delta) and mom_clock >= 0.6:
				alert_text = "MOM IS WATCHING!   Whisper and minimize the windows on BOTH screens (_ at the top right)"
				_mom_to(M_WATCH)
		M_WATCH:
			if mom_clock > MOM_HIDE_TIME and not _homework_up():
				alert_text = ""
				_mom_caught("WHAT IS ON YOUR SCREEN?!")
			elif mom_clock > MOM_QUIET_FROM and Mic.is_loud:
				alert_text = ""
				_mom_caught("WHY ARE YOU SHOUTING?!")
			elif mom_clock >= MOM_WATCH:
				alert_text = "Phew. She is gone. (click reopen on your screens)"
				_mom_say("Hmph. Fine. Dinner is at six.")
				mom_path = [MOM_DOOR_OUT, MOM_HOME]
				_mom_to(M_LEAVE)
		M_LECTURE:
			_mom_walk(delta)
			suspend_left -= delta
			lecture_t += delta
			alert_text = "Grounded: %d s left.  Your screens are black. Stay QUIET or it gets longer!" % ceili(maxf(suspend_left, 0.0))
			if bubble_hold > 0.0:
				bubble_hold -= delta
			else:
				_mom_say(LECTURE_LINES[int(lecture_t / 4.0) % LECTURE_LINES.size()])
			if suspend_left <= 0.0:
				suspended = false
				_apply_screens()
				_set_homework(false)
				alert_text = ""
				_mom_say("We are NOT done\ntalking about this.")
				mom_path = [MOM_DOORWAY, MOM_DOOR_OUT, MOM_HOME]
				_mom_to(M_LEAVE)
		M_LEAVE:
			if door_open and mom_node.position.x < -4.4:
				door_open = false   # she pulls your door shut behind her
			if _mom_walk(delta):
				hall_door_open = false
				_mom_to(M_GONE)
		M_GONE:
			if mom_clock >= 0.6:
				mom_node.visible = false
				mom_state = M_NONE
				alert_text = ""
				sab_ended.emit(Sab.MOM, mom_failed)

func _sab_process(delta: float) -> void:
	# both doors swing towards where they should be
	door_pivot.rotation.y = move_toward(door_pivot.rotation.y, DOOR_OPEN_ANGLE if door_open else 0.0, 3.5 * delta)
	hall_door_pivot.rotation.y = move_toward(hall_door_pivot.rotation.y, DOOR_OPEN_ANGLE if hall_door_open else 0.0, 3.5 * delta)
	# the power cut: show where the fuse box is on the screen
	if power_out:
		var world := global_transform * fuse_pos
		if camera.is_position_behind(world):
			fuse_marker.visible = false
		else:
			fuse_marker.visible = true
			fuse_marker.position = camera.unproject_position(world) - fuse_marker.size / 2.0
	if mom_state != M_NONE:
		_mom_process(delta)
	note_t = maxf(note_t - delta, 0.0)
	if call_state == 1:
		call_t += delta
	elif call_state == 2:   # listening to Aunt Linda: one message after the other
		call_t += delta
		if call_t >= LINDA_LINE_TIME:
			call_t = 0.0
			if call_queue.is_empty():
				_end_call()
			else:
				var line: String = call_queue.pop_front()
				_sub("AUNT LINDA", line)
				phone.set_call(2, line)
	if fan_held:
		_blow(delta)
	if heat > 0.0:
		tower_led_mat.albedo_color = Color(1.0, 0.1, 0.05) if int(Time.get_ticks_msec() / 150.0) % 2 == 0 else Color(0.25, 0.02, 0.0)
	mom_bubble.visible = (mom_node.visible and mom_state in [M_OPENING, M_WATCH, M_LECTURE, M_LEAVE]) or call_state == 2
