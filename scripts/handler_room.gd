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
const LEFT_SIZE := Vector2i(1280, 720)
const RIGHT_SIZE := Vector2i(960, 540)
const FOCUS_DIST := 0.55                   # how close the camera gets to a monitor
const EYE := Vector3(0.85, 1.18, -0.80)    # his head when seated
const STAND_POS := Vector3(0.85, 0.0, -0.15)   # where he ends up when he stands up
const WALK_SPEED := 2.2
const LOOK_SENS := 0.0025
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
	_build_door()
	_build_desk()
	_build_walker()
	_build_camera()
	_build_overlay()
	_set_mode(Mode.SEATED)

# the Hacker's second monitor has nothing to show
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
	# fuse box on the back wall
	_box(self, Vector3(0.4, 0.5, 0.15), Vector3(-0.9, 1.5, -1.67), Color(0.35, 0.37, 0.4))
	var fuse_label := Label3D.new()
	fuse_label.text = "FUSES"
	fuse_label.font_size = 48
	fuse_label.pixel_size = 0.004
	fuse_label.position = Vector3(-0.9, 1.5, -1.59)
	add_child(fuse_label)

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

func _build_door() -> void:
	door_pivot = Node3D.new()
	door_pivot.position = Vector3(-4.0, 0.0, 0.0)   # the hinge
	add_child(door_pivot)
	# for now the door can't be opened: a solid block in the doorway
	door_body = _solid(door_pivot, Vector3(0.1, 2.1, 0.9), Vector3(0.0, 1.05, 0.45))
	var scene := _load_scene("office_door")
	if scene == null:
		_box(door_pivot, Vector3(0.06, 2.1, 0.9), Vector3(0.0, 1.05, 0.45), Color(0.3, 0.17, 0.08))
		return
	# the model: width along Z (hinge at -0.6), height along Y (2.0), thickness along X (0.15)
	var model: Node3D = scene.instantiate()
	model.scale = Vector3(0.4, 1.05, 0.75)       # 6 cm thick, 2.1 m tall, 0.9 m wide
	model.position = Vector3(0.0, 0.0, 0.45)
	door_pivot.add_child(model)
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
	camera.fov = 80.0
	camera.make_current()

func _process(delta: float) -> void:
	var tpos: Vector3
	var tq: Quaternion
	var tfov := 80.0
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
			tpos = walker.position + Vector3(0, 1.6, 0)
			tq = Quaternion(Basis.from_euler(Vector3(pitch, yaw, 0.0)))
			rate_pos = 20.0
		_:
			tpos = EYE
			tq = Quaternion(Basis.from_euler(Vector3(pitch, yaw, 0.0)))
	camera.position = camera.position.lerp(tpos, 1.0 - exp(-rate_pos * delta))
	camera.quaternion = camera.quaternion.slerp(tq, 1.0 - exp(-rate_rot * delta))
	camera.fov = lerpf(camera.fov, tfov, 1.0 - exp(-10.0 * delta))
	_update_prompt(delta)

func _physics_process(delta: float) -> void:
	if mode != Mode.WALK or cursor_free:
		walker.velocity = Vector3.ZERO
		return
	var dir := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W): dir.y -= 1
	if Input.is_physical_key_pressed(KEY_S): dir.y += 1
	if Input.is_physical_key_pressed(KEY_A): dir.x -= 1
	if Input.is_physical_key_pressed(KEY_D): dir.x += 1
	var move := (Basis(Vector3.UP, yaw) * Vector3(dir.x, 0.0, dir.y)).normalized()
	walker.velocity = Vector3(move.x * WALK_SPEED, 0.0, move.z * WALK_SPEED)
	walker.move_and_slide()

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

func _update_prompt(delta: float) -> void:
	message_time = maxf(0.0, message_time - delta)
	var looking := mode == Mode.SEATED or mode == Mode.WALK
	crosshair.visible = looking and not cursor_free
	if looking and cursor_free:
		prompt.text = "Mouse is free: click in the game to go back   |   Esc: free / take the mouse"
		return
	if message_time > 0.0:
		prompt.text = message
		return
	var center := get_viewport().get_visible_rect().size / 2.0
	match mode:
		Mode.SEATED:
			if _aimed_monitor(center) != -1:
				prompt.text = "Click: use this monitor   |   Space: stand up   |   Esc: free the mouse"
			else:
				prompt.text = "Look around   |   1 / 2: use a monitor   |   Space: stand up   |   Esc: free the mouse"
		Mode.WALK:
			var target = _look_target()
			if target == chair_body:
				prompt.text = "E: sit down"
			elif target == door_body:
				prompt.text = "E: open the door"
			else:
				prompt.text = "WASD: walk   |   look at your chair and press E to sit   |   Esc: free the mouse"
		_:
			prompt.text = "Tab: other monitor   |   Esc: lean back"

func _say(text: String) -> void:
	message = text
	message_time = 2.0

# ---------- modes ----------
func _set_mode(m: int) -> void:
	mode = m
	cursor_free = false
	_apply_mouse()

func _apply_mouse() -> void:
	if mode == Mode.MAIN or mode == Mode.SIDE or cursor_free:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _sit() -> void:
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
	_set_mode(m)

func _leave_monitor() -> void:
	var e := camera.basis.get_euler()
	pitch = clampf(e.x, -1.2, 1.2)
	yaw = clampf(e.y, -SIT_LIMIT, SIT_LIMIT)
	_set_mode(Mode.SEATED)

# ---------- input ----------
func _input(event: InputEvent) -> void:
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
		match event.physical_keycode:
			KEY_SPACE:
				_stand()
				get_viewport().set_input_as_handled()
			KEY_1:
				_enter_monitor(Mode.MAIN)
				get_viewport().set_input_as_handled()
			KEY_2:
				_enter_monitor(Mode.SIDE)
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var center := get_viewport().get_visible_rect().size / 2.0
		var m := _aimed_monitor(center)
		if m != -1:
			_enter_monitor(m)

# Esc frees the mouse so the window can be closed; the next click in the game takes it back.
# Returns true when the event was used up (or while the mouse is free).
func _handle_cursor(event: InputEvent) -> bool:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_ESCAPE:
		cursor_free = not cursor_free
		_apply_mouse()
		get_viewport().set_input_as_handled()
		return true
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
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_E:
		var target = _look_target()
		if target == chair_body:
			_sit()
		elif target == door_body:
			_say("The door is locked.")
		get_viewport().set_input_as_handled()

func _input_monitor(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ESCAPE:
			_leave_monitor()
			get_viewport().set_input_as_handled()
			return
		if event.physical_keycode == KEY_TAB:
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
