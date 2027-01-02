extends Node3D
# The Handlers' room: ONE shared room with four computers (Navigator, Eyes, Locksmith, Hacker) and an empty wall kept for later.
# Every Handler can use any computer, one person per computer. You see the others walking about and sitting at their desks.
#
# SEATED  in a chair, looking around. Click a monitor (or press the monitor keys) to use it. The stand key gets you up.
# MAIN / SIDE  leaning in on the role screen / the Runner feed. Mouse and keys work on that screen.
# WALK    walking about, with the very same controller as the Runner and the waiting room (player.tscn).
#         Look at a free chair and press use to sit down. Pick things up and throw them.
#
# A role screen only RUNS for you while you sit at its computer (the others show a picture that is refreshed once a second):
# that keeps four screens cheap, and held keys (camera aiming) can't reach a computer you are not at.
# Random events (sabotage.gd): a mic cable comes out, a feed freezes, the power fails (fuse room), a PC overheats (fan),
# Aunt Linda calls.

enum Mode { SEATED, MAIN, SIDE, WALK }

const MODEL_DIR := "res://assets/"
const SCREEN_SIZE := Vector2(2.0, 1.12)    # the screen in the monitor model's own units (16:9)
const MONITOR_SCALE := 0.30                # makes each screen 0.6 m wide
const DESK_TOP := 0.748
const WEBCAM_HEIGHT := 0.55                # how far above the desk the webcam block sits (the top of the second monitor)
const LEFT_SIZE := Vector2i(1280, 720)
const RIGHT_SIZE := Vector2i(960, 540)
const FOCUS_DIST := 0.55                   # how close the camera gets to a monitor
const PlayerScript := preload("res://scripts/player.gd")   # the Handler walks with the Runner's numbers (speed, sprint, crouch, eye height, fov)
const LOOK_SENS := 0.0025
const EYE := Vector3(0.05, 1.18, 0.40)        # his head when seated, seen from the desk
const STAND_AT := Vector3(0.05, 0.0, 1.40)    # where he stands up
const CHAIR_AT := Vector3(0.05, 0.0, 0.80)    # the chair, pushed back from the desk
const AVATAR_SEAT := CHAIR_AT                 # a seated colleague sits here (posed in _pose_seated)
# A seated colleague, measured from the desk. LEAN = working on a screen: up close to it (the head is 1.05 m wide, so these
# keep it a few centimetres in front of the glass). RELAXED = just sitting and looking around: leaned back in the chair.
const HEAD_AT_MAIN := Vector3(0.05, 1.29, 0.32)
const HEAD_AT_SIDE := Vector3(0.45, 1.29, 0.31)
const HEAD_RELAXED := Vector3(0.05, 1.60, 0.97)
const HIP_HEIGHT := 0.52                      # on the seat (0.44 m high)
const SIT_LIMIT := PI / 2.0
const SEND_INTERVAL := 0.066
const IDLE_REFRESH := 1.0
const ROOM_HALF := Vector2(4.0, 3.0)          # the room is 8 x 6 m
const MIC_SCALE := 0.22
const MIC_FOOT := 0.0555
const CLOCK_SCALE := 0.26
const CLOCK_FACE_X := 0.2040
const CLOCK_ON := Color(1.0, 0.08, 0.04)
const CLOCK_OFF := Color(0.14, 0.02, 0.02)
const SEGMENTS := {0: "abcdef", 1: "bc", 2: "abdeg", 3: "abcdg", 4: "bcfg", 5: "acdfg", 6: "acdefg", 7: "abc", 8: "abcdefg", 9: "abcdfg"}
const PhoneScript := preload("res://scripts/phone.gd")
const BoardScript := preload("res://scripts/whiteboard.gd")
const CarryScript := preload("res://scripts/carry.gd")
const PlayerScene := preload("res://scenes/player.tscn")
const Sab := preload("res://scripts/sabotage.gd")
const Outline := preload("res://scripts/outline.gd")
const Prox := preload("res://scripts/proximity.gd")
const HeldScript := preload("res://scripts/held.gd")
const KeyPrompts := preload("res://scripts/key_prompts.gd")
const SPAWN_AT := Vector3(0.0, 0.0, 0.4)    # everybody starts on his feet around this spot
const BOOT_TIME := 3.5                      # seconds a monitor takes to start again after being switched on
const BODY_WIDE := 1.25                     # how wide a colleague is for bumping and pushing (standing / in his chair)
const BODY_WIDE_SEATED := 0.7
const SPAWN_GAP := 0.9                      # sideways distance between two people
const DOOR_Z := Vector2(1.45, 2.55)     # the doorway to the fuse room, in the right wall
const COOL_TIME := 2.5                  # seconds of fan to cool a PC
const LINDA_LINES := ["Sweetie! It's your Aunt Linda!", "...and then my neighbour's cat, you won't believe it...", "Anyway. Call your mother. Byeee!"]
const RigScript := preload("res://scripts/character_rig.gd")
# the computers: two against the back wall, one on each side wall. The front wall has the whiteboard.
const DESKS := [
	{"name": "Navigator", "pos": Vector3(-1.9, 0.0, -2.45), "yaw": 0.0, "color": Color(0.35, 0.6, 1.0)},
	{"name": "Eyes", "pos": Vector3(1.5, 0.0, -2.45), "yaw": 0.0, "color": Color(0.3, 0.9, 0.45)},
	{"name": "Locksmith", "pos": Vector3(-3.45, 0.0, 0.6), "yaw": 90.0, "color": Color(1.0, 0.85, 0.2)},
	{"name": "Hacker", "pos": Vector3(3.45, 0.0, -0.2), "yaw": -90.0, "color": Color(0.8, 0.45, 1.0)},
]

signal sab_ended(type: int, failed: bool)   # (kept for sabotage.gd, which is switched off)

var desk_vp := {}            # desk name -> the role screen's SubViewport
var right_vp := SubViewport.new()       # the Runner feed: rendered ONCE, shown on the second monitor of every desk but the Hacker's
var camera := Camera3D.new()
var me: PlayerScript        # me on foot
var carry: Node3D
var events: Node            # sabotage.gd
var lamps: Array = []
var desk_fx: Array = []     # desk -> {plug, cable, led, hot, frozen, ...}
var fan_index := -1
var cool := 0.0
var power_out := false
var dark := CanvasLayer.new()
var call_state := 0         # Aunt Linda: 0 none, 1 ringing, 2 talking
var call_t := 0.0
var call_line := 0
var ring_player := AudioStreamPlayer.new()
var _sent_stance := 0
var mode: int = Mode.SEATED
var desk := 0                # the computer I am sitting at (only meaningful while not walking)
var yaw := 0.0               # seated: relative to the desk. walking: in the room
var pitch := -0.1
var stations: Array = []     # desk index -> its Node3D
var quads: Array = []        # desk index -> {Mode.MAIN: quad, Mode.SIDE: quad}
var chairs: Array = []       # desk index -> StaticBody3D
var views := {}              # desk name -> the node that runs that computer's program
var others := {}             # peer id -> {rig, label, pos, yaw, look, mode, desk, crouch, ...}
var prompt := Label.new()
var crosshair := Label.new()
var message := ""
var message_time := 0.0
var cursor_free := false
var phone: Node3D
var clock_digits: Array = []
var clock_colon: Array = []
var clock_on_mat := StandardMaterial3D.new()
var clock_off_mat := StandardMaterial3D.new()
var clock_shown := -1
var _send_t := 0.0
var _refresh_t := 0.0
var _cursor := Vector2.ZERO
var _age := 0.0
var board: Node3D           # the whiteboard on the front wall
var _outlined: Variant       # the thing with the white outline
var holding_item := ""       # the shop item in my hand (set by building.gd)
var item_click := Callable() # uses it
var _my_held: Node3D
var _held_sent := ""
var _held_t := 0.0
var _late := Node.new()     # poses the colleagues AFTER their own walking animation ran

func setup() -> void:
	for d in DESKS:
		var vp := SubViewport.new()
		vp.size = LEFT_SIZE
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(vp)
		desk_vp[d["name"]] = vp
	right_vp.size = RIGHT_SIZE
	right_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(right_vp)
	_build_room()
	for i in DESKS.size():
		_build_desk(i)
	carry = CarryScript.new()
	add_child(carry)
	carry.setup("room")
	carry.bodies = _bodies
	board = BoardScript.new()
	add_child(board)
	board.build(ROOM_HALF.y, carry)
	_build_fuse_room()
	for i in DESKS.size():
		_build_desk_fx(i)
	_build_fan()
	_late.process_priority = 100
	_late.set_script(_late_script())
	_late.set("room", self)
	add_child(_late)
	_build_overlay()
	# everybody starts standing in the middle of the room, side by side (the same order on every machine)
	var ids := _handler_ids()
	desk = maxi(ids.find(multiplayer.get_unique_id()), 0) % DESKS.size()
	_build_camera()
	me = PlayerScene.instantiate()
	me.show_dot = false
	me.aim_check = func(c): return c.has_meta("desk") or _use_text(c) != ""
	me.lobby_mode = true       # (nothing is sent as the Runner's state)
	me.avatar_bumping = true   # colleagues are solid and can be pushed (player.gd _bump_avatars)
	me.position = _spawn_point(ids.find(multiplayer.get_unique_id()), ids.size())
	add_child(me)
	phone = me.phone           # ONE phone, moved to whichever camera I look through
	phone.call_answered.connect(_on_answered)
	phone.call_declined.connect(_on_declined)
	_build_ring()
	for id in ids:
		if id != multiplayer.get_unique_id():
			_add_other(id, ids.find(id) % DESKS.size(), _spawn_point(ids.find(id), ids.size()))
	Net.handler_pose.connect(_on_pose)
	Net.desk_data.connect(_on_desk_data)
	_set_mode(Mode.WALK)
	var voice := get_node_or_null("/root/Net/Voice")
	if voice != null:
		voice.placer = _voice_at

func _spawn_point(n: int, count: int) -> Vector3:
	return SPAWN_AT + Vector3((n - (count - 1) / 2.0) * SPAWN_GAP, 0.0, 0.0)

# what thrown things bounce off (carry.gd)
func _bodies() -> Array:
	var out: Array = []
	for id in others:
		var o: Dictionary = others[id]
		var rig: Node3D = o["rig"]
		out.append([id, rig.global_position, o["mode"] == Mode.WALK and o.get("stance", 0) == PlayerScript.Stance.STUMBLE])
	return out

# where a colleague's voice comes from; the Runner is not in the room (null = plain sound)
func _voice_at(id: int) -> Variant:
	if not others.has(id):
		return null
	return (others[id]["rig"] as Node3D).parts["Head"].global_position

func _handler_ids() -> Array:
	var out: Array = []
	for id in Net.roles:
		if Net.roles[id] != "Runner":
			out.append(id)
	out.sort()
	return out

# the program of one computer (built by building.gd inside desk_vp[name])
func add_view(desk_name: String, node: Node) -> void:
	views[desk_name] = node

func _using(i: int) -> bool:
	return mode != Mode.WALK and desk == i

# who is at this computer? (0 = nobody else)
func _taken_by(i: int) -> int:
	for id in others:
		var o: Dictionary = others[id]
		if o["mode"] != Mode.WALK and o["desk"] == i:
			return id
	return 0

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

func _wall(size: Vector3, pos: Vector3, color: Color) -> void:
	_box(self, size, pos, color)
	_solid(self, size, pos)

func _build_room() -> void:
	var w := ROOM_HALF.x
	var d := ROOM_HALF.y
	var wall := Color(0.50, 0.55, 0.62)
	_box(self, Vector3(w * 2.0, 0.1, d * 2.0), Vector3(0, -0.05, 0), Color(0.26, 0.26, 0.30))
	_solid(self, Vector3(w * 2.0, 0.2, d * 2.0), Vector3(0, -0.1, 0))
	_box(self, Vector3(w * 2.0, 0.1, d * 2.0), Vector3(0, 2.75, 0), Color(0.85, 0.85, 0.85))
	_wall(Vector3(w * 2.0, 2.7, 0.1), Vector3(0, 1.35, -d - 0.05), wall)
	_wall(Vector3(w * 2.0, 2.7, 0.1), Vector3(0, 1.35, d + 0.05), wall)     # the whiteboard wall
	_wall(Vector3(0.1, 2.7, d * 2.0), Vector3(-w - 0.05, 1.35, 0), wall)
	# the right wall has the doorway to the fuse room
	_wall(Vector3(0.1, 2.7, DOOR_Z.x + d), Vector3(w + 0.05, 1.35, (DOOR_Z.x - d) / 2.0), wall)
	_wall(Vector3(0.1, 2.7, d - DOOR_Z.y), Vector3(w + 0.05, 1.35, (DOOR_Z.y + d) / 2.0), wall)
	_box(self, Vector3(0.1, 0.6, DOOR_Z.y - DOOR_Z.x), Vector3(w + 0.05, 2.4, (DOOR_Z.x + DOOR_Z.y) / 2.0), wall)
	_box(self, Vector3(3.0, 0.02, 2.2), Vector3(0.0, 0.01, 0.4), Color(0.45, 0.2, 0.2))   # rug
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(1, 1, 0.95)
	glow.emission_enabled = true
	glow.emission = Color(1, 1, 0.95)
	for lx in [-2.0, 2.0]:
		var panel := _box(self, Vector3(1.0, 0.04, 0.6), Vector3(lx, 2.69, 0.0), Color.WHITE)
		panel.material_override = glow
		var omni := OmniLight3D.new()
		omni.position = Vector3(lx, 2.4, 0.0)
		omni.omni_range = 7.0
		omni.light_energy = 1.1
		add_child(omni)
		lamps.append([omni, panel])

func _build_desk(i: int) -> void:
	var info: Dictionary = DESKS[i]
	var station := Node3D.new()
	station.position = info["pos"]
	station.rotation_degrees.y = info["yaw"]
	add_child(station)
	stations.append(station)
	var asm := Node3D.new()           # the models' own orientation: the user sits on their +X side
	asm.rotation_degrees.y = -90.0
	station.add_child(asm)
	_prop(asm, "pc_table", Vector3.ZERO, Vector3(0.425, 0.68, 0.554), 0.0)
	_prop(asm, "pc_chair", Vector3(CHAIR_AT.z, 0.0, -0.05), Vector3.ONE * 0.55, 0.0)
	_prop(asm, "pc_keyboard", Vector3(0.216, DESK_TOP, -0.065), Vector3.ONE * 0.318, 0.0)
	_prop(asm, "pc_mouse", Vector3(0.20, DESK_TOP, -0.41), Vector3.ONE * 0.38, 180.0)
	_prop(asm, "pc_mic", Vector3(0.02, DESK_TOP - MIC_FOOT * MIC_SCALE, 0.38), Vector3.ONE * MIC_SCALE, 135.0)
	if i == 0:   # one countdown clock for the room, on the first desk
		var clock := _prop(asm, "pc_clock", Vector3(0.20, DESK_TOP, -0.72), Vector3.ONE * CLOCK_SCALE, -45.0)
		if clock != null:
			_build_clock_digits(clock)
	var side_vp: SubViewport = right_vp   # every desk sees the Runner
	quads.append({
		Mode.MAIN: _monitor(asm, Vector3(-0.25, DESK_TOP, -0.05), 0.0, desk_vp[info["name"]]),
		Mode.SIDE: _monitor(asm, Vector3(-0.22, DESK_TOP, -0.70), -30.0, side_vp),
	})
	var sign := Label3D.new()
	sign.text = str(info["name"]).to_upper()
	sign.modulate = info["color"]
	sign.font_size = 64
	sign.pixel_size = 0.004
	sign.outline_size = 12
	sign.position = Vector3(0.1, 1.75, -0.5)
	station.add_child(sign)
	_solid(station, Vector3(1.8, 0.75, 0.85), Vector3(0.2, 0.375, 0.0))
	var chair := _solid(station, Vector3(0.55, 0.95, 0.55), Vector3(0.05, 0.475, CHAIR_AT.z))
	chair.set_meta("desk", i)
	chairs.append(chair)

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

func _build_fuse_room() -> void:
	var x0 := ROOM_HALF.x + 0.1
	var x1 := x0 + 2.2
	var z0 := 0.6
	var z1 := ROOM_HALF.y
	var wall := Color(0.38, 0.36, 0.34)
	var mid := Vector3((x0 + x1) / 2.0, 0.0, (z0 + z1) / 2.0)
	_box(self, Vector3(x1 - x0 + 0.2, 0.1, z1 - z0), mid + Vector3(0, -0.05, 0), Color(0.2, 0.2, 0.22))
	_solid(self, Vector3(x1 - x0 + 0.2, 0.2, z1 - z0), mid + Vector3(0, -0.1, 0))
	_box(self, Vector3(x1 - x0, 0.1, z1 - z0), mid + Vector3(0, 2.75, 0), Color(0.6, 0.6, 0.6))
	_wall(Vector3(x1 - x0, 2.7, 0.1), Vector3(mid.x, 1.35, z0 - 0.05), wall)
	_wall(Vector3(x1 - x0, 2.7, 0.1), Vector3(mid.x, 1.35, z1 + 0.05), wall)
	_wall(Vector3(0.1, 2.7, z1 - z0), Vector3(x1 + 0.05, 1.35, mid.z), wall)
	_box(self, Vector3(0.12, 0.7, 0.55), Vector3(x1 - 0.06, 1.35, mid.z), Color(0.35, 0.38, 0.4))    # the fuse box
	_box(self, Vector3(0.05, 0.16, 0.08), Vector3(x1 - 0.14, 1.35, mid.z), Color(0.85, 0.1, 0.1))   # the breaker
	var body := _solid(self, Vector3(0.25, 0.75, 0.6), Vector3(x1 - 0.12, 1.35, mid.z))
	body.set_meta("fuse", true)
	var sign := Label3D.new()
	sign.text = "FUSES"
	sign.pixel_size = 0.004
	sign.font_size = 56
	sign.outline_size = 10
	sign.position = Vector3(x1 - 0.15, 1.95, mid.z)
	sign.rotation.y = -PI / 2.0
	add_child(sign)
	var bulb := OmniLight3D.new()          # its own emergency light: on even in a power cut
	bulb.light_color = Color(1.0, 0.45, 0.35)
	bulb.omni_range = 3.0
	bulb.position = Vector3(mid.x, 2.4, mid.z)
	add_child(bulb)
	dark.layer = 1
	var veil := ColorRect.new()
	veil.color = Color(0.0, 0.0, 0.03, 0.72)
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dark.add_child(veil)
	dark.visible = false
	add_child(dark)

# what can go wrong at a computer: its little tower (mic plug, heat) and its second screen
func _build_desk_fx(i: int) -> void:
	var st: Node3D = stations[i]
	_box(st, Vector3(0.16, 0.34, 0.3), Vector3(-0.66, DESK_TOP + 0.17, -0.2), Color(0.14, 0.14, 0.17))
	var tower := _solid(st, Vector3(0.2, 0.38, 0.34), Vector3(-0.66, DESK_TOP + 0.19, -0.2))
	tower.set_meta("tower", i)
	var led := _box(st, Vector3(0.025, 0.025, 0.01), Vector3(-0.62, DESK_TOP + 0.28, -0.045), Color.GREEN)
	led.material_override = _mat(Color.GREEN)
	var cable := _box(st, Vector3(1.0, 0.012, 0.012), Vector3.ZERO, Color(0.05, 0.05, 0.06))
	var plug := _box(st, Vector3(0.06, 0.045, 0.06), Vector3.ZERO, Color(0.85, 0.2, 0.15))
	var plug_body := _solid(st, Vector3(0.14, 0.12, 0.14), Vector3.ZERO)
	plug_body.set_meta("plug", i)
	var screen := _solid(st, Vector3(0.45, 0.35, 0.08), st.to_local((quads[i][Mode.SIDE] as Node3D).global_position))
	screen.global_transform = (quads[i][Mode.SIDE] as Node3D).global_transform
	screen.set_meta("screen", i)
	var heat_layer := CanvasLayer.new()
	heat_layer.layer = 20
	heat_layer.visible = false
	(desk_vp[DESKS[i]["name"]] as SubViewport).add_child(heat_layer)
	var red := ColorRect.new()
	red.color = Color(0.45, 0.02, 0.0, 0.93)
	red.set_anchors_preset(Control.PRESET_FULL_RECT)
	heat_layer.add_child(red)
	var words := Label.new()
	words.text = "PC OVERHEATING\nhold the fan at the tower"
	words.add_theme_font_size_override("font_size", 64)
	words.set_anchors_preset(Control.PRESET_FULL_RECT)
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	words.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	heat_layer.add_child(words)
	var mat: StandardMaterial3D = (quads[i][Mode.SIDE] as MeshInstance3D).mesh.material
	var boot := SubViewport.new()   # the start-up screen
	boot.size = Vector2i(480, 270)
	boot.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(boot)
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.05, 0.14)
	bg.size = Vector2(boot.size)
	boot.add_child(bg)
	var word := Label.new()
	word.text = "STARTING UP..."
	word.add_theme_font_size_override("font_size", 40)
	word.size = Vector2(boot.size.x, 130)
	word.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	word.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	boot.add_child(word)
	for part in [[Color(0.2, 0.24, 0.35), 320.0], [Color(0.3, 0.85, 1.0), 0.0]]:
		var bar := ColorRect.new()
		bar.color = part[0]
		bar.position = Vector2(80, 165)
		bar.size = Vector2(part[1], 18)
		boot.add_child(bar)
	var black := Image.create(4, 4, false, Image.FORMAT_RGB8)
	desk_fx.append({"boot_vp": boot, "boot_bar": boot.get_child(boot.get_child_count() - 1), "black": ImageTexture.create_from_image(black),
		"screen": 0, "boot_t": 0.0, "mine": false, "plug": plug, "plug_body": plug_body, "cable": cable, "led": led, "heat": heat_layer, "frozen": false, "hot": false,
		"side_mat": mat, "side_tex": mat.albedo_texture})
	_set_plug(i, false)

func _set_plug(i: int, out: bool) -> void:
	var fx: Dictionary = desk_fx[i]
	var mic := Vector3(-0.38, DESK_TOP + 0.02, 0.02)
	var at := Vector3(-0.42, DESK_TOP + 0.03, 0.36) if out else Vector3(-0.66, DESK_TOP + 0.1, -0.02)
	(fx["plug"] as Node3D).position = at
	(fx["plug_body"] as Node3D).position = at
	var cable: MeshInstance3D = fx["cable"]
	var d := at - mic
	var x := d.normalized()
	var z := x.cross(Vector3.UP).normalized()
	cable.transform = Transform3D(Basis(x * d.length(), z.cross(x), z), (mic + at) / 2.0)

func _build_fan() -> void:
	var fan := Node3D.new()
	_box(fan, Vector3(0.18, 0.03, 0.14), Vector3(0, -0.14, 0), Color(0.25, 0.27, 0.3))
	_box(fan, Vector3(0.03, 0.14, 0.03), Vector3(0, -0.07, 0), Color(0.25, 0.27, 0.3))
	for a in [0.0, PI / 3.0, -PI / 3.0]:
		var blade := _box(fan, Vector3(0.24, 0.05, 0.012), Vector3(0, 0.04, 0), Color(0.55, 0.8, 0.95))
		blade.rotation.z = a
	fan_index = carry.add_item("fan", fan, Vector3(0.24, 0.3, 0.14), Transform3D(Basis.IDENTITY, Vector3(3.3, 0.16, 2.6)))

func _build_ring() -> void:
	var rate := 22050
	var data := PackedByteArray()
	data.resize(rate * 2 * 2)
	for s in rate * 2:
		var on := (s % rate) < rate / 3
		data.encode_s16(s * 2, int((sin(TAU * 880.0 * s / rate) + sin(TAU * 988.0 * s / rate)) * 4000.0) if on else 0)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_end = rate * 2
	ring_player.stream = wav
	add_child(ring_player)

# ---------- events ----------
func attach_events(s: Node) -> void:
	events = s
	s.started.connect(_on_event_started)
	s.ended.connect(_on_event_ended)

func _desk_of(id: int) -> int:
	return desk if id == multiplayer.get_unique_id() or not others.has(id) else others[id]["desk"]

func _handler_at(target: int) -> int:
	var ids := _handler_ids()
	return ids[target] if target >= 0 and target < ids.size() else 0

func _on_event_started(type: int, target: int, _serial: int) -> void:
	match type:
		Sab.MIC:
			var id := _handler_at(target)
			var i := _desk_of(id)
			desk_fx[i]["mic_target"] = target
			_set_plug(i, true)
		Sab.FREEZE:
			var mat: StandardMaterial3D = desk_fx[target]["side_mat"]
			var img := right_vp.get_texture().get_image()
			if img != null and not img.is_empty():
				mat.albedo_texture = ImageTexture.create_from_image(img)
			desk_fx[target]["frozen"] = true
		Sab.POWER:
			_set_power(true)
		Sab.HEAT:
			desk_fx[target]["hot"] = true
			(desk_fx[target]["heat"] as CanvasLayer).visible = true
			(desk_vp[DESKS[target]["name"]] as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE
		Sab.LINDA:
			if _handler_at(target) == multiplayer.get_unique_id():
				call_state = 1
				call_t = 0.0
				ring_player.play()
				phone.set_call(1)
				_say("Your phone is ringing! %s, then %s declines and %s answers" % [Keys.label("phone"), Keys.label("phone_left"), Keys.label("phone_right")], 6.0)

func _on_event_ended(type: int, target: int) -> void:
	match type:
		Sab.MIC:
			for i in desk_fx.size():
				if desk_fx[i].get("mic_target", -1) == target:
					desk_fx[i]["mic_target"] = -1
					_set_plug(i, false)
		Sab.FREEZE:
			_reset_monitor(target)
		Sab.POWER:
			_set_power(false)
		Sab.HEAT:
			desk_fx[target]["hot"] = false
			(desk_fx[target]["heat"] as CanvasLayer).visible = false
			(desk_vp[DESKS[target]["name"]] as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE
		Sab.LINDA:
			if _handler_at(target) == multiplayer.get_unique_id():
				call_state = 0
				ring_player.stop()
				phone.set_call(0)

func clear_events() -> void:
	for i in desk_fx.size():
		desk_fx[i]["mic_target"] = -1
		_set_plug(i, false)
		_reset_monitor(i)
		desk_fx[i]["hot"] = false
		(desk_fx[i]["heat"] as CanvasLayer).visible = false
	_set_power(false)
	call_state = 0
	ring_player.stop()
	phone.set_call(0)

func _set_power(off: bool) -> void:
	power_out = off
	dark.visible = off
	for l in lamps:
		(l[0] as Node3D).visible = not off
		(l[1] as Node3D).visible = not off
	for q in quads:
		for m in q:
			((q[m] as MeshInstance3D).mesh.material as StandardMaterial3D).albedo_color = Color.BLACK if off else Color.WHITE
	if off and (mode == Mode.MAIN or mode == Mode.SIDE):
		_leave_monitor()

func _on_answered() -> void:
	if call_state == 1:
		call_state = 2
		call_t = 0.0
		call_line = 0
		ring_player.stop()
		phone.set_call(2, LINDA_LINES[0])

func _on_declined() -> void:
	if call_state == 1:   # she simply calls again
		ring_player.stop()
		phone.set_call(0)
		call_state = 3
		call_t = 0.0

func _update_events(delta: float) -> void:
	var blink := int(Time.get_ticks_msec() / 200) % 2 == 0
	for i in desk_fx.size():
		var mat: StandardMaterial3D = (desk_fx[i]["led"] as MeshInstance3D).material_override
		mat.albedo_color = (Color(1.0, 0.1, 0.05) if blink else Color(0.2, 0.0, 0.0)) if desk_fx[i]["hot"] else Color(0.1, 0.9, 0.2)
	if call_state == 2:
		call_t += delta
		if call_t > 3.0:
			call_t = 0.0
			call_line += 1
			if call_line >= LINDA_LINES.size():
				events.fix(Sab.LINDA, _handler_ids().find(multiplayer.get_unique_id()))
			else:
				phone.set_call(2, LINDA_LINES[call_line])
	elif call_state == 3:
		call_t += delta
		if call_t > 3.0:
			call_state = 1
			ring_player.play()
			phone.set_call(1)
	# the fan cools a hot PC: hold it, look at the tower and hold use
	var target = _look_target() if mode == Mode.WALK else null
	var cooling: bool = target != null and target.has_meta("tower") and carry.mine() == fan_index and desk_fx[target.get_meta("tower")]["hot"] and (Keys.down("interact") or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)) and not Net.menu_open
	cool = cool + delta if cooling else 0.0
	if cool >= COOL_TIME:
		cool = 0.0
		events.fix(Sab.HEAT, target.get_meta("tower"))

# use (or click) on something that is broken or can be picked up; true if it did something
func _use(target: Object) -> bool:
	if target == null:
		return false
	if target is CarryScript.Item:
		carry.take(target.index)
		return true
	if events == null:
		return false
	if target.has_meta("plug"):
		var t: int = desk_fx[target.get_meta("plug")].get("mic_target", -1)
		if t >= 0:
			events.fix(Sab.MIC, t)
			return true
	if target.has_meta("screen") and desk_fx[target.get_meta("screen")]["frozen"]:
		_switch_monitor(target.get_meta("screen"))
		return true
	if target.has_meta("fuse") and power_out:
		events.fix(Sab.POWER, 0)
		return true
	return false

func _use_text(target: Object) -> String:
	if target == null:
		return ""
	var use := "Click"
	if target is CarryScript.Item:
		var what: String = ("sponge" if target.data == BoardScript.SPONGE else BoardScript.NAMES[target.data] + " crayon") if target.kind == "crayon" else target.kind
		return "%s: pick up the %s" % [use, what]
	if target.has_meta("plug") and desk_fx[target.get_meta("plug")].get("mic_target", -1) >= 0:
		return "%s: plug the mic cable back in" % use
	if target.has_meta("screen") and desk_fx[target.get_meta("screen")]["frozen"]:
		return "%s: %s" % [use, ["turn the frozen monitor off", "turn the monitor on", "starting up..."][desk_fx[target.get_meta("screen")]["screen"]]]
	if target.has_meta("fuse") and power_out:
		return "%s: flip the breaker" % use
	if target.has_meta("tower") and desk_fx[target.get_meta("tower")]["hot"]:
		if carry.mine() == fan_index:
			return "Hold %s: cooling... %d%%" % [use, int(cool / COOL_TIME * 100.0)]
		return "It's overheating: fetch the fan"
	return ""

# ---------- camera ----------
func _desk_yaw(i: int) -> float:
	return deg_to_rad(DESKS[i]["yaw"])

func _at_desk(i: int, local: Vector3) -> Vector3:
	return (stations[i] as Node3D).transform * local

func _build_camera() -> void:
	camera.near = 0.05
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	add_child(camera)
	camera.position = _at_desk(desk, EYE)
	camera.quaternion = Quaternion(Basis.from_euler(Vector3(pitch, _desk_yaw(desk), 0.0)))
	camera.fov = _free_fov()
	camera.make_current()

# where the camera goes to look at one of my two screens
func _screen_pose(m: int) -> Dictionary:
	var q: MeshInstance3D = quads[desk][m]
	var c := to_local(q.global_position)
	var n: Vector3 = (global_transform.basis.inverse() * q.global_transform.basis.z).normalized()
	return {"pos": c + n * FOCUS_DIST, "q": Quaternion(Basis.looking_at(-n, Vector3.UP)), "fov": 60.0}

func _process(delta: float) -> void:
	_age += delta
	var tpos: Vector3
	var tq: Quaternion
	var tfov := _free_fov()
	var rate_pos := 10.0
	var rate_rot := 30.0
	match mode:
		Mode.MAIN, Mode.SIDE:
			var p := _screen_pose(mode)
			tpos = p["pos"]
			tq = p["q"]
			tfov = p["fov"]
			rate_rot = 10.0
		Mode.WALK:   # (his own camera is in use; keep the desk camera where he is for the next time he sits)
			tpos = to_local(me.camera.global_position)
			tq = (global_transform.basis.inverse() * me.camera.global_transform.basis).get_rotation_quaternion()
			rate_pos = 1000.0
		_:
			tpos = _at_desk(desk, EYE)
			tq = Quaternion(Basis.from_euler(Vector3(pitch, _desk_yaw(desk) + yaw, 0.0)))
	camera.position = camera.position.lerp(tpos, 1.0 - exp(-rate_pos * delta))
	camera.quaternion = camera.quaternion.slerp(tq, 1.0 - exp(-rate_rot * delta))
	camera.fov = lerpf(camera.fov, tfov, 1.0 - exp(-10.0 * delta))
	_update_screens(delta)
	_update_others(delta)
	if mode == Mode.WALK:
		_update_walking(delta)
	# where the aim alone would put the eye: no wobble, so lines on the board never shake
	var tall: float = PlayerScript.CROUCH_HEAD + PlayerScript.EYE_OFFSET if me.stance == PlayerScript.Stance.CROUCH else PlayerScript.STAND_EYE
	var eye: Vector3 = me.global_position + Vector3(0, tall, 0) + Basis(Vector3.UP, me.global_rotation.y) * me._eye_lean_offset(me.head.rotation.x)
	board.update(delta, Transform3D(Basis.from_euler(Vector3(me.head.rotation.x, me.global_rotation.y, 0.0)), eye), mode == Mode.WALK)
	carry.show_mine(delta, me.camera if mode == Mode.WALK else null)
	var aimed = _look_target() if mode == Mode.WALK else null
	_outlined = Outline.move(_outlined, aimed if aimed is CarryScript.Item else null)
	_update_events(delta)
	_update_prompt(delta)
	_update_monitors(delta)
	_update_held(delta)
	_send_t += delta
	if _send_t >= SEND_INTERVAL:
		_send_t = 0.0
		var look := Vector2(yaw, pitch)
		if mode == Mode.MAIN or mode == Mode.SIDE:
			look = _cursor_on_screen()
		if mode == Mode.WALK:
			look = Vector2(me.rotation.y, me.head.rotation.x)
		Net.send_handler_pose(me.position, look.x, look.y, mode, me.stance == PlayerScript.Stance.CROUCH, desk)

# where my mouse is on the screen I am using: -1..1 across and down (kept when it leaves the screen)
func _cursor_on_screen() -> Vector2:
	var vp := _screen_vp(mode)
	var px := _hit(quads[desk][mode], vp, get_viewport().get_mouse_position())
	if px.x >= 0.0:
		_cursor = px / Vector2(vp.size) * 2.0 - Vector2.ONE
	return _cursor

func _update_walking(_delta: float) -> void:
	var v: Vector3 = carry.hit_on(me.global_position, multiplayer.get_unique_id())
	var down_dir := Vector3.ZERO
	if v != Vector3.ZERO and me.rock_hit(v):   # something thrown knocks me over, like a rock
		carry.put_back()
		down_dir = v
	if me.stance != _sent_stance:
		_sent_stance = me.stance
		Net.send_desk_data("stance", [multiplayer.get_unique_id(), me.stance, down_dir])

func _on_desk_data(kind: String, data: Variant) -> void:
	if kind == "held" and data is Array and data.size() == 2 and others.has(int(data[0])):
		others[int(data[0])]["held"] = str(data[1])
		return
	if kind == "monitor" and data is Array and data.size() == 2:
		_show_monitor(clampi(int(data[0]), 0, DESKS.size() - 1), int(data[1]))
		return
	if kind == "stance" and data is Array and data.size() == 3 and others.has(int(data[0])):
		var o: Dictionary = others[int(data[0])]
		o["stance"] = int(data[1])
		if data[2] != Vector3.ZERO:
			o["rig"].throw(data[2])

# only the computer I sit at runs; the other screens are redrawn once a second
func _update_screens(delta: float) -> void:
	_refresh_t += delta
	var refresh := _refresh_t >= IDLE_REFRESH
	if refresh:
		_refresh_t = 0.0
	var settling := _age < 1.0   # (at the start every program gets a moment to lay itself out)
	for i in DESKS.size():
		var desk_name: String = DESKS[i]["name"]
		var live := settling or _using(i)
		var vp: SubViewport = desk_vp[desk_name]
		if views.has(desk_name):
			(views[desk_name] as Node).process_mode = Node.PROCESS_MODE_INHERIT if live else Node.PROCESS_MODE_DISABLED
		if live:
			vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		elif refresh or vp.render_target_update_mode == SubViewport.UPDATE_ALWAYS:
			vp.render_target_update_mode = SubViewport.UPDATE_ONCE

func _free_fov() -> float:
	var vs := get_viewport().get_visible_rect().size
	var aspect := vs.x / maxf(vs.y, 1.0)
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(PlayerScript.FOV) / 2.0) * aspect))

# ---------- the other Handlers ----------
func _add_other(id: int, start_desk: int, at: Vector3) -> void:
	var rig := RigScript.new()
	rig.stands_alone = true   # (or a knocked-out colleague's body is pulled to the middle of the room)
	add_child(rig)
	if not rig.build():
		rig.queue_free()
		return
	_show_to_walkers(rig)   # (before the face: it takes over the head's layer)
	rig.set_shirt_color(Net.shirt_of(id))
	rig.set_face_owner(id)
	var label := Label3D.new()
	label.text = str(Net.players.get(id, "?"))
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = 0.003
	label.font_size = 48
	label.outline_size = 12
	add_child(label)
	var proxy := AnimatableBody3D.new()
	proxy.sync_to_physics = false
	proxy.collision_layer = PlayerScript.AVATAR_MASK
	proxy.collision_mask = 0
	proxy.set_meta("avatar_vel", Vector3.ZERO)
	proxy.set_meta("avatar_pos", at)
	proxy.add_to_group("kickers")
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	proxy.add_child(cs)
	add_child(proxy)
	others[id] = {"proxy": proxy, "last": to_global(at), "rig": rig, "label": label, "desk": start_desk, "mode": Mode.WALK, "crouch": false, "pos": at, "yaw": 0.0, "look": -0.1}
	rig.position = others[id]["pos"]
	rig.rotation.y = others[id]["yaw"]

# The character model is on the layer a walking player's camera skips (so he doesn't see his own body). Colleagues must be seen.
func _show_to_walkers(n: Node) -> void:
	if n is MeshInstance3D:
		(n as MeshInstance3D).layers = 1
	for c in n.get_children():
		_show_to_walkers(c)

func _on_pose(id: int, pos: Vector3, their_yaw: float, their_pitch: float, their_mode: int, their_crouch: bool, their_desk: int) -> void:
	if not others.has(id):
		return
	var o: Dictionary = others[id]
	o["mode"] = their_mode
	o["desk"] = clampi(their_desk, 0, DESKS.size() - 1)
	o["crouch"] = their_crouch
	if their_mode == Mode.WALK:
		o["pos"] = Vector3(pos.x, 0.0, pos.z)
		o["yaw"] = their_yaw
		o["look"] = their_pitch
	else:
		o["pos"] = _at_desk(o["desk"], AVATAR_SEAT)
		o["yaw"] = _desk_yaw(o["desk"])
		if their_mode == Mode.SEATED:    # where he looks around
			o["turn"] = their_yaw
			o["look"] = their_pitch
		else:                            # on a screen these two carry his cursor (-1..1 across and down the screen)
			o["cursor"] = Vector2(their_yaw, their_pitch)
		# two people pressed use on the same chair at once: the one with the higher number gets up again
		if _using(o["desk"]) and id < multiplayer.get_unique_id():
			_stand()
			_say("Somebody was quicker: that computer is taken.")

func _update_others(delta: float) -> void:
	var k := 1.0 - exp(-14.0 * delta)
	for id in others.keys():
		var o: Dictionary = others[id]
		var rig = o["rig"]
		if not Net.players.has(id):   # he left the game
			carry.forget(id)
			rig.queue_free()
			(o["proxy"] as Node).queue_free()
			if o.has("held_node"):
				(o["held_node"] as Node).queue_free()
			(o["label"] as Node).queue_free()
			others.erase(id)
			continue
		rig.position = (rig.position as Vector3).lerp(o["pos"], k)
		rig.rotation.y = lerp_angle(rig.rotation.y, o["yaw"], k)
		rig.look_pitch = o["look"]
		rig.set_stance(o.get("stance", 0) if o["mode"] == Mode.WALK else 0)
		rig.wall_fit = o["mode"] == Mode.WALK
		(o["label"] as Node3D).position = (rig.position as Vector3) + Vector3(0, 2.05, 0)
		_update_proxy(o, delta)

# the solid body follows the colleague and says how fast he is going
func _update_proxy(o: Dictionary, delta: float) -> void:
	var proxy: AnimatableBody3D = o["proxy"]
	var gp: Vector3 = (o["rig"] as Node3D).global_position
	var vel := (gp - (o["last"] as Vector3)) / maxf(delta, 0.001)
	o["last"] = gp
	var smooth: Vector3 = (o.get("vel", Vector3.ZERO) as Vector3).lerp(Vector3(vel.x, 0.0, vel.z), 0.35)
	o["vel"] = smooth
	proxy.set_meta("avatar_vel", smooth)
	proxy.set_meta("avatar_pos", gp)
	var walking: bool = o["mode"] == Mode.WALK
	var tall := 1.1 if o["crouch"] else 1.8
	var wide := BODY_WIDE if walking else BODY_WIDE_SEATED
	var cs := proxy.get_child(0) as CollisionShape3D
	cs.disabled = walking and o.get("stance", 0) == PlayerScript.Stance.STUMBLE   # lying down: walk in and kick
	(cs.shape as BoxShape3D).size = Vector3(wide, tall, wide)
	cs.global_position = gp + Vector3(0, tall / 2.0, 0)

func _late_script() -> GDScript:
	var s := GDScript.new()
	s.source_code = "extends Node\nvar room\nfunc _process(delta):\n\troom._late_pose(delta)\n"
	s.reload()
	return s

# runs after the rigs have animated themselves
func _late_pose(delta: float) -> void:
	for id in others:
		var o: Dictionary = others[id]
		if o["mode"] != Mode.WALK:
			_pose_seated(o)
		carry.show_theirs(id, o["rig"], delta)

# sitting: leaned back in the chair, or leaning in to the screen he works on, with the head following his cursor.
# The feet rest on the seat in front of him (short legs), the hands lie in his lap or on the keyboard and mouse.
func _pose_seated(o: Dictionary) -> void:
	var rig = o["rig"]
	var station: Node3D = stations[o["desk"]]
	var focused: bool = o["mode"] == Mode.MAIN or o["mode"] == Mode.SIDE
	var k := 1.0 - exp(-8.0 * get_process_delta_time())
	o["lean"] = lerpf(o.get("lean", 0.0), 1.0 if focused else 0.0, k)
	var lean_in: float = o["lean"]
	var side: bool = o["mode"] == Mode.SIDE
	o["near"] = (o.get("near", HEAD_AT_MAIN) as Vector3).lerp(HEAD_AT_SIDE if side else HEAD_AT_MAIN, k)
	var head_at: Vector3 = HEAD_RELAXED.lerp(o["near"], lean_in)

	var turn := 0.0      # + is to his left
	var nod := 0.0       # + is down
	if focused:
		var quad: MeshInstance3D = quads[o["desk"]][o["mode"]]
		var cursor: Vector2 = o.get("cursor", Vector2.ZERO)
		var size: Vector2 = SCREEN_SIZE
		var target: Vector3 = station.to_local(quad.to_global(Vector3(cursor.x * size.x / 2.0, -cursor.y * size.y / 2.0, 0.0)))
		var d := target - head_at
		turn = atan2(-d.x, -d.z)
		nod = atan2(-d.y, Vector2(d.x, d.z).length())
	else:
		turn = clampf(float(o.get("turn", 0.0)), -1.4, 1.4)
		nod = clampf(-float(o["look"]), -0.9, 1.0)
		# the head travels a little with the eyes: down and forward to look down, sideways to look round
		head_at += Vector3(-sin(turn) * 0.07, -maxf(nod, 0.0) * 0.09, -maxf(nod, 0.0) * 0.1) * (1.0 - lean_in)
	o["turn_now"] = lerp_angle(o.get("turn_now", turn), turn, k)
	o["nod_now"] = lerp_angle(o.get("nod_now", nod), nod, k)

	var head: Node3D = rig.parts["Head"]
	var space: Node3D = head.get_parent()
	var to_parts := space.global_transform.affine_inverse() * station.global_transform
	var mid := Vector3(0.0, 0.5, 0.0)
	var turned := Basis.from_euler(Vector3(o["nod_now"], o["turn_now"], 0.0))
	head.transform = Transform3D(turned, to_parts * head_at - turned * mid)
	# the torso pivots at the hips: back against the chair, or forward to the screen (in the rig's own space forward is +Z)
	var tilt := Basis(Vector3.RIGHT, lerpf(-0.12, 0.65, lean_in))
	var hips := to_parts * Vector3(CHAIR_AT.x, HIP_HEIGHT, lerpf(0.82, 0.90, lean_in))
	(rig.parts["Body"] as Node3D).transform = Transform3D(tilt, hips + tilt * Vector3(0.0, 0.082, 0.0))
	var places := {
		"Hand_L": Vector3(-0.24, 0.66, 0.70).lerp(Vector3(-0.22, 0.83, 0.24), lean_in),
		"Hand_R": Vector3(0.34, 0.66, 0.70).lerp(Vector3(0.41, 0.83, 0.20), lean_in)}
	for n in places:
		(rig.parts[n] as Node3D).transform = Transform3D(Basis.IDENTITY, to_parts * (places[n] as Vector3))
	for foot in [["Foot_L", -0.07], ["Foot_R", 0.17]]:
		var node := rig.parts[foot[0]] as Node3D
		var at := to_parts * Vector3(foot[1], 0.49, lerpf(0.56, 0.62, lean_in))
		var middle := _middle_of(node)     # (the foot's shape does not sit on its own origin)
		node.transform = Transform3D(Basis.IDENTITY, at - middle)

# the centre of a part's shape, in the part's own space
func _middle_of(part: Node3D) -> Vector3:
	var list: Array = part.find_children("*", "MeshInstance3D", true, false)
	if part is MeshInstance3D:
		list.append(part)
	if list.is_empty():
		return Vector3.ZERO
	var m: MeshInstance3D = list[0]
	var c := m.mesh.get_aabb().get_center()
	return c if m == part else m.transform * c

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
	crosshair.text = " "
	crosshair.draw.connect(func():
		crosshair.draw_circle(crosshair.size / 2.0, 4.0, Color(0, 0, 0, 0.25))
		crosshair.draw_circle(crosshair.size / 2.0, 2.5, Color(1, 1, 1, 0.6)))
	crosshair.add_theme_font_size_override("font_size", 22)
	crosshair.add_theme_color_override("font_outline_color", Color.BLACK)
	crosshair.add_theme_constant_override("outline_size", 5)
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	crosshair.grow_horizontal = Control.GROW_DIRECTION_BOTH
	crosshair.grow_vertical = Control.GROW_DIRECTION_BOTH
	layer.add_child(crosshair)
	KeyPrompts.skin.call_deferred(prompt)

func _update_prompt(delta: float) -> void:
	message_time = maxf(0.0, message_time - delta)
	var looking := mode == Mode.SEATED or mode == Mode.WALK
	crosshair.visible = looking and not cursor_free
	if looking and cursor_free:
		prompt.text = "Mouse is free: click in the game to go back   |   %s: menu" % Keys.label("back")
		return
	if message_time > 0.0:
		prompt.text = message
		return
	var center := get_viewport().get_visible_rect().size / 2.0
	match mode:
		Mode.SEATED:
			if _aimed_monitor(center) != -1:
				prompt.text = "Click: use this monitor   |   Right click: stand up   |   %s: menu" % Keys.label("back")
			else:
				prompt.text = "%s computer   |   Click a monitor to use it   |   Right click: stand up" % DESKS[desk]["name"]
		Mode.WALK:
			var target = _look_target()
			var holding: int = carry.mine()
			var on_board: bool = board.held >= 0 and board.aim(me.camera.global_position, -me.camera.global_transform.basis.z).x >= 0.0
			if _use_text(target) != "":
				prompt.text = _use_text(target)
			elif target != null and target.has_meta("desk"):
				var i: int = target.get_meta("desk")
				var who := _taken_by(i)
				prompt.text = "%s computer is taken by %s" % [DESKS[i]["name"], Net.players.get(who, "?")] if who != 0 else "Click: sit at the %s computer" % DESKS[i]["name"]
			elif on_board:
				prompt.text = "Hold left click to %s   |   Right click: throw   |   Click away from the board: put it back" % ("wipe" if board.held == BoardScript.SPONGE else "draw")
			elif holding >= 0:
				prompt.text = "Click: put it down   |   Right click: throw"
			else:
				prompt.text = "%s: walk   |   Click a free chair to sit   |   %s: menu" % [Keys.group(["forward", "left", "back_move", "right"], "WASD"), Keys.label("back")]
		_:
			prompt.text = "Click beside the screen: lean back   |   %s: other monitor" % Keys.label("other_monitor")

func _say(text: String, secs := 2.5) -> void:
	message = text
	message_time = secs

# ---------- modes ----------
func _set_mode(m: int) -> void:
	var was := mode
	mode = m
	if me != null:
		_use_body(m == Mode.WALK, was)
	if phone != null and (m == Mode.MAIN or m == Mode.SIDE):
		phone.close()
	cursor_free = false
	_apply_mouse()

# on foot: the walking character and his camera; in a chair: the desk camera (the character is put away)
func _use_body(walking: bool, was: int) -> void:
	me.visible = walking
	me.process_mode = Node.PROCESS_MODE_INHERIT if walking else Node.PROCESS_MODE_DISABLED
	me.collision_layer = 1 if walking else 0
	me.hint_label.get_parent().visible = walking
	var cam: Camera3D = me.camera if walking else camera
	if phone.get_parent() != cam:
		phone.reparent(cam, false)
	if not walking and was == Mode.WALK:
		camera.global_transform = me.camera.global_transform
	cam.make_current()

func _apply_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if (mode == Mode.MAIN or mode == Mode.SIDE or cursor_free) else Input.MOUSE_MODE_CAPTURED

func _sit(i: int) -> void:
	if _taken_by(i) != 0:
		_say("That computer is taken.")
		return
	if me.stance == PlayerScript.Stance.STUMBLE or me.stance == PlayerScript.Stance.ROLL:
		return
	carry.put_back()
	desk = i
	yaw = 0.0
	pitch = -0.1
	_set_mode(Mode.SEATED)

func _stand() -> void:
	me.position = _at_desk(desk, STAND_AT)
	me.velocity = Vector3.ZERO
	me.rotation.y = _desk_yaw(desk)
	me.head.rotation.x = -0.1
	yaw = _desk_yaw(desk)
	pitch = -0.1
	_set_mode(Mode.WALK)

func _leave_monitor() -> void:
	var e := camera.basis.get_euler()
	pitch = clampf(e.x, -1.2, 1.2)
	yaw = clampf(wrapf(e.y - _desk_yaw(desk), -PI, PI), -SIT_LIMIT, SIT_LIMIT)
	_set_mode(Mode.SEATED)

# ---------- input ----------
func _input(event: InputEvent) -> void:
	if Net.menu_open:
		return
	if event is InputEventKey and event.pressed and not event.echo and mode == Mode.SEATED and not cursor_free:
		if phone.is_open and phone.handle_key(event):
			get_viewport().set_input_as_handled()
			return
		if Keys.pressed(event, "phone"):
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
	yaw = clampf(yaw, -SIT_LIMIT, SIT_LIMIT) if limited else wrapf(yaw, -PI, PI)

func _input_seated(event: InputEvent) -> void:
	if _handle_cursor(event):
		return
	if event is InputEventMouseMotion:
		_look(event, true)
	elif event is InputEventKey and event.pressed and not event.echo:
		if Keys.pressed(event, "stand"):
			_stand()
		elif Keys.pressed(event, "interact") and desk_fx[desk]["frozen"]:
			_switch_monitor(desk)
		elif Keys.pressed(event, "monitor1") and not power_out:
			_set_mode(Mode.MAIN)
		elif Keys.pressed(event, "monitor2") and not power_out:
			_set_mode(Mode.SIDE)
		else:
			return
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var m := _aimed_monitor(get_viewport().get_visible_rect().size / 2.0)
		if m == Mode.SIDE and desk_fx[desk]["frozen"]:
			_switch_monitor(desk)
		elif m != -1 and not power_out:
			_set_mode(m)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		_stand()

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

# on foot, looking around, crouching and the phone are the character's own (player.gd); here: using, drawing, throwing
func _input_walk(event: InputEvent) -> void:
	if me.stance == PlayerScript.Stance.STUMBLE:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if Keys.pressed(event, "interact"):
			_click_on_foot(false)
			get_viewport().set_input_as_handled()
		elif Keys.pressed(event, "rock") and carry.mine() >= 0:
			carry.throw(me.camera)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_click_on_foot(true)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT and carry.mine() >= 0:
		carry.throw(me.camera)
		get_viewport().set_input_as_handled()

# click (or the use key): sit, use, pick up; with something in the hand: draw on the board, otherwise put it down
func _click_on_foot(mouse: bool) -> void:
	var target = _look_target()
	if target != null and target.has_meta("desk"):
		_sit(target.get_meta("desk"))
		return
	if _use(target) or (target != null and target.has_meta("tower")):
		return
	if item_click.is_valid() and item_click.call():
		return
	if mouse and board.held >= 0 and board.aim(me.camera.global_position, -me.camera.global_transform.basis.z).x >= 0.0:
		board.press()
	elif carry.mine() >= 0:
		carry.put_back()

func _input_monitor(event: InputEvent) -> void:
	if mode == Mode.SIDE and event is InputEventKey and event.pressed and not event.echo and Keys.pressed(event, "interact") and desk_fx[desk]["frozen"]:
		_switch_monitor(desk)
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if Keys.is_back(event, true):
			_leave_monitor()
			get_viewport().set_input_as_handled()
			return
		if Keys.pressed(event, "other_monitor"):
			_set_mode(Mode.SIDE if mode == Mode.MAIN else Mode.MAIN)
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton and event.pressed and (event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT):
		if mode == Mode.SIDE and desk_fx[desk]["frozen"] and _hit(quads[desk][mode], right_vp, event.position).x >= 0.0:
			_switch_monitor(desk)
			return
		if _hit(quads[desk][mode], _screen_vp(mode), event.position).x < 0.0:   # beside the screen
			var other := _aimed_monitor(event.position)
			if other != -1:
				_set_mode(other)
			else:
				_leave_monitor()
			get_viewport().set_input_as_handled()
			return
	var vp := _screen_vp(mode)
	if event is InputEventKey:
		vp.push_input(event.duplicate(), true)
	elif event is InputEventMouse:
		var p := _hit(quads[desk][mode], vp, event.position)
		if p.x >= 0.0:
			var ev: InputEventMouse = event.duplicate()
			ev.position = p
			ev.global_position = p
			vp.push_input(ev, true)

func _screen_vp(m: int) -> SubViewport:
	if m == Mode.MAIN:
		return desk_vp[DESKS[desk]["name"]]
	return right_vp

func _aimed_monitor(screen_pos: Vector2) -> int:
	for m in [Mode.MAIN, Mode.SIDE]:
		if _hit(quads[desk][m], _screen_vp(m), screen_pos).x >= 0.0:
			return m
	return -1

func _look_target() -> Object:
	var cam: Camera3D = me.camera if mode == Mode.WALK else camera
	var from := cam.global_position
	var query := PhysicsRayQueryParameters3D.create(from, from - cam.global_transform.basis.z * 2.3)
	query.exclude = [me.get_rid()]
	var result := get_world_3d().direct_space_state.intersect_ray(query)
	return null if result.is_empty() else result["collider"]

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

# ---------- a frozen monitor: switch it off, switch it on, wait for it to start ----------
# screen: 0 = as it is (frozen or fine), 1 = off, 2 = starting up
func _switch_monitor(i: int) -> void:
	var fx: Dictionary = desk_fx[i]
	if not fx["frozen"] or fx["screen"] == 2:
		return
	var state := 1 if fx["screen"] == 0 else 2
	_show_monitor(i, state)
	fx["mine"] = state == 2   # who switched it on reports the fix when it has started
	Net.send_desk_data("monitor", [i, state])

func _show_monitor(i: int, state: int) -> void:
	var fx: Dictionary = desk_fx[i]
	if not fx["frozen"]:
		return
	fx["screen"] = state
	fx["boot_t"] = 0.0
	fx["mine"] = false
	var boot: SubViewport = fx["boot_vp"]
	boot.render_target_update_mode = SubViewport.UPDATE_ALWAYS if state == 2 else SubViewport.UPDATE_DISABLED
	(fx["side_mat"] as StandardMaterial3D).albedo_texture = boot.get_texture() if state == 2 else fx["black"]

func _reset_monitor(i: int) -> void:
	var fx: Dictionary = desk_fx[i]
	fx["frozen"] = false
	fx["screen"] = 0
	(fx["boot_vp"] as SubViewport).render_target_update_mode = SubViewport.UPDATE_DISABLED
	(fx["side_mat"] as StandardMaterial3D).albedo_texture = fx["side_tex"]

func _update_monitors(delta: float) -> void:
	for i in desk_fx.size():
		var fx: Dictionary = desk_fx[i]
		if fx["screen"] != 2:
			continue
		fx["boot_t"] += delta
		(fx["boot_bar"] as ColorRect).size.x = 320.0 * minf(fx["boot_t"] / BOOT_TIME, 1.0)
		if fx["boot_t"] >= BOOT_TIME and fx["mine"]:
			fx["mine"] = false
			events.fix(Sab.FREEZE, i)
	if mode != Mode.WALK and desk_fx[desk]["screen"] < 2 and desk_fx[desk]["frozen"]:
		prompt.text = "Click the frozen monitor to turn it %s" % ("off" if desk_fx[desk]["screen"] == 0 else "on")

# ---------- shop items in hands ----------
func _update_held(delta: float) -> void:
	if _my_held == null:
		_my_held = HeldScript.new()
		add_child(_my_held)
	_my_held.show_mine(holding_item, me.camera, carry)
	_held_t += delta
	if holding_item != _held_sent or _held_t > 1.0:
		_held_t = 0.0
		_held_sent = holding_item
		Net.send_desk_data("held", [multiplayer.get_unique_id(), holding_item])
	_show_others_held.call_deferred()   # (after the characters have animated)

func _show_others_held() -> void:
	for id in others:
		var o: Dictionary = others[id]
		if not o.has("held_node"):
			o["held_node"] = HeldScript.new()
			add_child(o["held_node"])
		o["held_node"].show_theirs(o.get("held", ""), o["rig"])
