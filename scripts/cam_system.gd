extends Node3D
# The security cameras. They are the Eyes' windows into the building (where are the guards? what is lying in that room?).
# They do NOT watch the Runner any more: no suspicion, no alarms. Eyes can aim each one a little and zoom it (eyes_view.gd).
# The first ones hang in the corridors (digits in the level's MAP), then come the ones inside rooms (ROOM_CAMS).

const CELL := 2.0
const ROCKS_WITH_EYES := 1
const ROCKS_START := 3        # the Runner has this many rocks (G throws one, at a guard)
const ROCK_RANGE := 24.0      # metres
const ROCK_CONE_COS := 0.97
const ROCK_SPEED := 22.0
const AIM_STEP := 2.0        # one arrow press turns a camera this many degrees
const AIM_MAX_STEPS := 15    # at most this many steps each way (30 degrees)
const AIM_SPEED := 25.0      # how fast the camera really turns, degrees per second
const DIRS := {"E": Vector3(1, 0, 0), "W": Vector3(-1, 0, 0), "S": Vector3(0, 0, 1), "N": Vector3(0, 0, -1),
	"SE": Vector3(1, 0, 1), "SW": Vector3(-1, 0, 1), "NE": Vector3(1, 0, -1), "NW": Vector3(-1, 0, -1)}

var building: Node = null
var authority := true
var mounts: Array = []
var base_yaw: Array = []    # the direction each camera was built to face (radians)
var base_pitch: Array = []
var aim_pan: Array = []     # wanted turn in steps: + is right, - is left
var aim_tilt: Array = []    # wanted tilt in steps: + is up, - is down
var cur_pan: Array = []     # the turn the camera really has right now, in degrees
var cur_tilt: Array = []

func setup(b: Node, cells: Dictionary, facing: Array, is_auth: bool, wall_h: float) -> void:
	building = b
	authority = is_auth

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.15, 0.15, 0.17)
	var lens_mat := StandardMaterial3D.new()
	lens_mat.albedo_color = Color(0.9, 0.1, 0.1)
	lens_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var body_mesh := BoxMesh.new()
	body_mesh.size = Vector3(0.3, 0.25, 0.5)
	body_mesh.material = body_mat
	var lens_mesh := BoxMesh.new()
	lens_mesh.size = Vector3(0.12, 0.12, 0.05)
	lens_mesh.material = lens_mat

	var n := 1
	while cells.has(n):
		var cell: Vector2i = cells[n]
		var f: String = facing[n - 1] if n - 1 < facing.size() else "S"
		var d: Vector3 = DIRS[f]
		var m := Node3D.new()
		add_child(m)
		m.position = Vector3((cell.x + 0.5) * CELL, wall_h - 0.4, (cell.y + 0.5) * CELL)
		base_pitch.append(deg_to_rad(-20.0 if f.length() == 1 else -26.0))
		base_yaw.append(atan2(-d.x, -d.z))
		aim_pan.append(0)
		aim_tilt.append(0)
		cur_pan.append(0.0)
		cur_tilt.append(0.0)
		m.rotation = Vector3(base_pitch[n - 1], base_yaw[n - 1], 0.0)
		# visibility layer 2: hidden from the camera tiles so they don't film themselves
		var body := MeshInstance3D.new()
		body.mesh = body_mesh
		body.position = Vector3(0, 0, -0.1)
		body.layers = 2
		m.add_child(body)
		var lens := MeshInstance3D.new()
		lens.mesh = lens_mesh
		lens.position = Vector3(0, 0, -0.37)
		lens.layers = 2
		m.add_child(lens)
		var label := Label3D.new()
		label.text = str(n)
		label.font_size = 96
		label.pixel_size = 0.006
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.modulate = Color(1.0, 0.9, 0.3)
		label.position = Vector3(0, -0.4, 0)
		label.layers = 2
		m.add_child(label)
		mounts.append(m)
		n += 1

func _process(delta: float) -> void:
	for i in mounts.size():
		_turn_towards_aim(i, delta)

# the camera really turns slowly towards the aimed direction (runs on every player's copy)
func _turn_towards_aim(i: int, delta: float) -> void:
	var want_pan: float = aim_pan[i] * AIM_STEP
	var want_tilt: float = aim_tilt[i] * AIM_STEP
	if is_equal_approx(cur_pan[i], want_pan) and is_equal_approx(cur_tilt[i], want_tilt):
		return
	cur_pan[i] = move_toward(cur_pan[i], want_pan, AIM_SPEED * delta)
	cur_tilt[i] = move_toward(cur_tilt[i], want_tilt, AIM_SPEED * delta)
	# turning right means a smaller yaw angle
	mounts[i].rotation = Vector3(base_pitch[i] + deg_to_rad(cur_tilt[i]), base_yaw[i] - deg_to_rad(cur_pan[i]), 0.0)

# ---------- aiming (Eyes) ----------
# dpan and dtilt are -1, 0 or 1 (one step)
func request_aim(i: int, dpan: int, dtilt: int) -> void:
	if authority:
		_handle_aim(i, dpan, dtilt)
	else:
		Net.send_event("aimreq", float(i + 1) + float((dpan + 1) * 3 + (dtilt + 1)) / 10.0)

func handle_aim_request(value: float) -> void:
	if not authority:
		return
	var idx := int(value)
	var code := roundi((value - idx) * 10.0)
	_handle_aim(idx - 1, code / 3 - 1, code % 3 - 1)

func _handle_aim(i: int, dpan: int, dtilt: int) -> void:
	if i < 0 or i >= mounts.size() or building.won:
		return
	var p := clampi(aim_pan[i] + dpan, -AIM_MAX_STEPS, AIM_MAX_STEPS)
	var t := clampi(aim_tilt[i] + dtilt, -AIM_MAX_STEPS, AIM_MAX_STEPS)
	if p == aim_pan[i] and t == aim_tilt[i]:
		return
	aim_pan[i] = p
	aim_tilt[i] = t
	Net.send_event("aim", float(i + 1) + float((p + 20) * 41 + (t + 20)) / 1681.0)

func apply_aim(value: float) -> void:
	if authority:
		return
	var idx := int(value)
	var code := roundi((value - idx) * 1681.0)
	if idx < 1 or idx > mounts.size():
		return
	aim_pan[idx - 1] = code / 41 - 20
	aim_tilt[idx - 1] = code % 41 - 20
