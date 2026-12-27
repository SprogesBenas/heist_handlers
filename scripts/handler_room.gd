extends Node3D
# The Handlers' room: ONE shared room with four computers (Navigator, Eyes, Locksmith, Hacker) and an empty wall kept for later.
# Every Handler can use any computer, one person per computer. You see the others walking about and sitting at their desks.
#
# SEATED  in a chair, looking around. Click a monitor (or press the monitor keys) to use it. The stand key gets you up.
# MAIN / SIDE  leaning in on the role screen / the Runner feed. Mouse and keys work on that screen.
# WALK    walking about. Look at a free chair and press use to sit down.
#
# A role screen only RUNS for you while you sit at its computer (the others show a picture that is refreshed once a second):
# that keeps four screens cheap, and held keys (camera aiming) can't reach a computer you are not at.
# The random home events (sabotage.gd) are switched off; the old bedroom code is in the main branch.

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
const STAND_AT := Vector3(0.05, 0.0, 1.05)    # where he stands up
const CHAIR_AT := Vector3(0.05, 0.0, 0.40)
const AVATAR_SEAT := Vector3(0.05, -0.32, 0.40)   # a seated colleague (sunk into the chair)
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
const RigScript := preload("res://scripts/character_rig.gd")
# the computers: two against the back wall, one on each side wall. The front wall stays empty.
const DESKS := [
	{"name": "Navigator", "pos": Vector3(-1.9, 0.0, -2.45), "yaw": 0.0, "color": Color(0.35, 0.6, 1.0)},
	{"name": "Eyes", "pos": Vector3(1.5, 0.0, -2.45), "yaw": 0.0, "color": Color(0.3, 0.9, 0.45)},
	{"name": "Locksmith", "pos": Vector3(-3.45, 0.0, 0.6), "yaw": 90.0, "color": Color(1.0, 0.85, 0.2)},
	{"name": "Hacker", "pos": Vector3(3.45, 0.0, -0.2), "yaw": -90.0, "color": Color(0.8, 0.45, 1.0)},
]

signal sab_ended(type: int, failed: bool)   # (kept for sabotage.gd, which is switched off)

var desk_vp := {}            # desk name -> the role screen's SubViewport
var right_vp := SubViewport.new()       # the Runner feed: rendered ONCE, shown on the second monitor of every desk but the Hacker's
var nosignal_vp := SubViewport.new()
var camera := Camera3D.new()
var walker := CharacterBody3D.new()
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
var stamina := PlayerScript.STAMINA_MAX
var exhausted := false
var crouching := false
var stamina_bar := ProgressBar.new()
var phone: Node3D
var clock_digits: Array = []
var clock_colon: Array = []
var clock_on_mat := StandardMaterial3D.new()
var clock_off_mat := StandardMaterial3D.new()
var clock_shown := -1
var _send_t := 0.0
var _refresh_t := 0.0
var _age := 0.0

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
	_build_no_signal()
	_build_room()
	for i in DESKS.size():
		_build_desk(i)
	_build_walker()
	_build_overlay()
	phone = PhoneScript.new()
	camera.add_child(phone)
	phone.build()
	# everybody starts at a computer of his own (the same order on every machine)
	var ids := _handler_ids()
	desk = maxi(ids.find(multiplayer.get_unique_id()), 0) % DESKS.size()
	_build_camera()
	for id in ids:
		if id != multiplayer.get_unique_id():
			_add_other(id, ids.find(id) % DESKS.size())
	Net.handler_pose.connect(_on_pose)
	_set_mode(Mode.SEATED)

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

func _build_no_signal() -> void:
	nosignal_vp.size = Vector2i(480, 270)
	nosignal_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(nosignal_vp)
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.07)
	bg.size = Vector2(nosignal_vp.size)
	nosignal_vp.add_child(bg)
	var l := Label.new()
	l.text = "NO SIGNAL"
	l.add_theme_font_size_override("font_size", 40)
	l.size = Vector2(nosignal_vp.size)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nosignal_vp.add_child(l)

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
	_wall(Vector3(w * 2.0, 2.7, 0.1), Vector3(0, 1.35, d + 0.05), wall)     # the empty wall
	_wall(Vector3(0.1, 2.7, d * 2.0), Vector3(-w - 0.05, 1.35, 0), wall)
	_wall(Vector3(0.1, 2.7, d * 2.0), Vector3(w + 0.05, 1.35, 0), wall)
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
	_prop(asm, "pc_chair", Vector3(0.40, 0.0, -0.05), Vector3.ONE * 0.55, 0.0)
	_prop(asm, "pc_keyboard", Vector3(0.216, DESK_TOP, -0.065), Vector3.ONE * 0.318, 0.0)
	_prop(asm, "pc_mouse", Vector3(0.20, DESK_TOP, -0.41), Vector3.ONE * 0.38, 180.0)
	_prop(asm, "pc_mic", Vector3(0.02, DESK_TOP - MIC_FOOT * MIC_SCALE, 0.38), Vector3.ONE * MIC_SCALE, 135.0)
	if i == 0:   # one countdown clock for the room, on the first desk
		var clock := _prop(asm, "pc_clock", Vector3(0.20, DESK_TOP, -0.72), Vector3.ONE * CLOCK_SCALE, -45.0)
		if clock != null:
			_build_clock_digits(clock)
	var side_vp: SubViewport = nosignal_vp if info["name"] == "Hacker" else right_vp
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
	var chair := _solid(station, Vector3(0.55, 0.95, 0.55), Vector3(0.05, 0.475, 0.40))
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

func _build_walker() -> void:
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.28
	cap.height = 1.7
	cs.shape = cap
	cs.position.y = 0.85
	walker.add_child(cs)
	add_child(walker)

# ---------- camera ----------
func _desk_yaw(i: int) -> float:
	return deg_to_rad(DESKS[i]["yaw"])

func _at_desk(i: int, local: Vector3) -> Vector3:
	return (stations[i] as Node3D).transform * local

func _build_camera() -> void:
	camera.near = 0.05
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	add_child(camera)
	walker.position = _at_desk(desk, STAND_AT)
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
		Mode.WALK:
			tpos = walker.position + Vector3(0, PlayerScript.CROUCH_HEAD + PlayerScript.EYE_OFFSET if crouching else PlayerScript.STAND_EYE, 0)
			tq = Quaternion(Basis.from_euler(Vector3(pitch, yaw, 0.0)))
			rate_pos = 20.0
		_:
			tpos = _at_desk(desk, EYE)
			tq = Quaternion(Basis.from_euler(Vector3(pitch, _desk_yaw(desk) + yaw, 0.0)))
	camera.position = camera.position.lerp(tpos, 1.0 - exp(-rate_pos * delta))
	camera.quaternion = camera.quaternion.slerp(tq, 1.0 - exp(-rate_rot * delta))
	camera.fov = lerpf(camera.fov, tfov, 1.0 - exp(-10.0 * delta))
	_update_screens(delta)
	_update_others(delta)
	_update_prompt(delta)
	_send_t += delta
	if _send_t >= SEND_INTERVAL:
		_send_t = 0.0
		Net.send_handler_pose(walker.position, yaw, pitch, mode, crouching, desk)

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
func _add_other(id: int, start_desk: int) -> void:
	var rig := RigScript.new()
	add_child(rig)
	if not rig.build():
		rig.queue_free()
		return
	rig.set_shirt_color(Net.shirt_of(id))
	rig.set_face_owner(id)
	var label := Label3D.new()
	label.text = str(Net.players.get(id, "?"))
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = 0.003
	label.font_size = 48
	label.outline_size = 12
	add_child(label)
	others[id] = {"rig": rig, "label": label, "desk": start_desk, "mode": Mode.SEATED, "crouch": false, "pos": _at_desk(start_desk, AVATAR_SEAT), "yaw": _desk_yaw(start_desk), "look": -0.1}
	rig.position = others[id]["pos"]
	rig.rotation.y = others[id]["yaw"]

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
		o["yaw"] = _desk_yaw(o["desk"]) + (their_yaw if their_mode == Mode.SEATED else (-0.5 if their_mode == Mode.SIDE else 0.0))
		o["look"] = their_pitch if their_mode == Mode.SEATED else -0.25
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
			rig.queue_free()
			(o["label"] as Node).queue_free()
			others.erase(id)
			continue
		rig.position = (rig.position as Vector3).lerp(o["pos"], k)
		rig.rotation.y = lerp_angle(rig.rotation.y, o["yaw"], k)
		rig.look_pitch = o["look"]
		rig.set_stance(1 if (o["crouch"] and o["mode"] == Mode.WALK) else 0)
		(o["label"] as Node3D).position = (rig.position as Vector3) + Vector3(0, 2.05, 0)

func _physics_process(delta: float) -> void:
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
	if message_time > 0.0:
		prompt.text = message
		return
	var center := get_viewport().get_visible_rect().size / 2.0
	match mode:
		Mode.SEATED:
			if _aimed_monitor(center) != -1:
				prompt.text = "Click: use this monitor   |   %s: stand up   |   %s: menu" % [Keys.label("stand"), Keys.label("back")]
			else:
				prompt.text = "%s computer   |   %s / %s: use a monitor   |   %s: stand up" % [DESKS[desk]["name"], Keys.label("monitor1"), Keys.label("monitor2"), Keys.label("stand")]
		Mode.WALK:
			var target = _look_target()
			if target != null and target.has_meta("desk"):
				var i: int = target.get_meta("desk")
				var who := _taken_by(i)
				prompt.text = "%s computer is taken by %s" % [DESKS[i]["name"], Net.players.get(who, "?")] if who != 0 else "%s: sit at the %s computer" % [Keys.label("interact"), DESKS[i]["name"]]
			else:
				prompt.text = "%s: walk   |   look at a free chair and press %s to sit   |   %s: menu" % [Keys.group(["forward", "left", "back_move", "right"], "WASD"), Keys.label("interact"), Keys.label("back")]
		_:
			prompt.text = "%s: other monitor   |   Esc: lean back" % Keys.label("other_monitor")

func _say(text: String) -> void:
	message = text
	message_time = 2.5

# ---------- modes ----------
func _set_mode(m: int) -> void:
	mode = m
	if phone != null and (m == Mode.MAIN or m == Mode.SIDE):
		phone.close()
	cursor_free = false
	_apply_mouse()

func _apply_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if (mode == Mode.MAIN or mode == Mode.SIDE or cursor_free) else Input.MOUSE_MODE_CAPTURED

func _sit(i: int) -> void:
	if _taken_by(i) != 0:
		_say("That computer is taken.")
		return
	desk = i
	yaw = 0.0
	pitch = -0.1
	_set_mode(Mode.SEATED)

func _stand() -> void:
	walker.position = _at_desk(desk, STAND_AT)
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
	if event is InputEventKey and event.pressed and not event.echo and (mode == Mode.SEATED or mode == Mode.WALK) and not cursor_free:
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
		elif Keys.pressed(event, "monitor1"):
			_set_mode(Mode.MAIN)
		elif Keys.pressed(event, "monitor2"):
			_set_mode(Mode.SIDE)
		else:
			return
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var m := _aimed_monitor(get_viewport().get_visible_rect().size / 2.0)
		if m != -1:
			_set_mode(m)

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
		if target != null and target.has_meta("desk"):
			_sit(target.get_meta("desk"))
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
	return nosignal_vp if DESKS[desk]["name"] == "Hacker" else right_vp

func _aimed_monitor(screen_pos: Vector2) -> int:
	for m in [Mode.MAIN, Mode.SIDE]:
		if _hit(quads[desk][m], _screen_vp(m), screen_pos).x >= 0.0:
			return m
	return -1

func _look_target() -> Object:
	var from := camera.global_position
	var query := PhysicsRayQueryParameters3D.create(from, from - camera.global_transform.basis.z * 2.2)
	query.exclude = [walker.get_rid()]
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

# ---------- kept for sabotage.gd (the events are switched off) ----------
func sab_start(_type: int) -> void:
	pass

func sab_clear_all() -> void:
	pass

func warn(text: String, secs: float) -> void:
	message = text
	message_time = secs
