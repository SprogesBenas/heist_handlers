extends Node3D

signal mode_changed(i: int, new_mode: int)

enum Mode { LIVE, FROZEN, SWAPPED, RECHARGE, DOWN }   # DOWN: knocked offline by a thrown rock

const CELL := 2.0
const RANGE := 40.0          # beyond this distance a camera gains no suspicion at all
const NEAR_DIST := 4.0       # closer than this a camera charges at its full rate
const FOV_COS := 0.77        # about 40 degrees to each side
const SPOT_TIME := 5.0       # seconds to spot the Runner at the full rate
const SPOT_LOCK := 8.0
# No Eyes in the team (fewer than 3 players): the Runner has to manage the cameras alone, with weaker tools.
const SOLO_SPOT_MULT := 1.6   # a camera needs this many times longer to spot him
const ROCKS_WITH_EYES := 1   # with an Eyes player he gets this many (guards only, Eyes handles the cameras)
const ROCKS_START := 3        # he has this many rocks; G throws one
const ROCK_DOWN_TIME := 8.0   # a camera hit by a rock loses its signal for this long
const ROCK_RANGE := 24.0      # metres
const ROCK_CONE_COS := 0.97   # how close to the middle of the screen a camera must be to be hit (0.97 = about 14 degrees: generous)
const ROCK_SPEED := 22.0      # metres per second, only for how long the rock flies
const FREEZE_TIME := 8.0
const RECHARGE_TIME := 15.0
const SWAP_TIME := 50.0      # a swapped camera slowly fills; full = tampering alarm
const SWAP_COOLDOWN := 3.0   # after turning a swap off, this long before ANY camera can be swapped again
const SUSPICION_HOLD := 3.0  # when the bar stops rising it stays put this long...
const SUSPICION_DRAIN := 6.0 # ...and then takes this many seconds to drain from full
const AIM_STEP := 2.0        # one arrow press turns a camera this many degrees
const AIM_MAX_STEPS := 5     # at most this many steps each way (5 x 2 = 10 degrees). Keep this at 10 or less.
const AIM_SPEED := 25.0      # how fast the camera really turns, degrees per second

var building: Node = null
var authority := true
var mounts: Array = []
var suspicion: Array = []
var spot_lock: Array = []
var last_sent: Array = []
var flash_t: Array = []
var mode: Array = []
var mode_t: Array = []
var frozen_empty: Array = []
var sees_now: Array = []
var hold_t: Array = []      # while > 0 the bar is held still before it drains
var base_yaw: Array = []    # the direction each camera was built to face (radians)
var base_pitch: Array = []
var aim_pan: Array = []     # wanted turn in steps: + is right, - is left
var aim_tilt: Array = []    # wanted tilt in steps: + is up, - is down
var cur_pan: Array = []     # the turn the camera really has right now, in degrees
var cur_tilt: Array = []
var swap_cd := 0.0          # the one swap cooldown for all cameras (kept on every player's copy, so Eyes can show it)

func setup(b: Node, cells: Dictionary, facing: Array, is_auth: bool, wall_h: float) -> void:
	building = b
	authority = is_auth
	var dirs := {"E": Vector3(1, 0, 0), "W": Vector3(-1, 0, 0), "S": Vector3(0, 0, 1), "N": Vector3(0, 0, -1)}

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
		var d: Vector3 = dirs[f]
		var m := Node3D.new()
		add_child(m)
		m.position = Vector3((cell.x + 0.5) * CELL, wall_h - 0.4, (cell.y + 0.5) * CELL)
		base_pitch.append(deg_to_rad(-20.0))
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
		suspicion.append(0.0)
		spot_lock.append(0.0)
		last_sent.append(-1.0)
		flash_t.append(0.0)
		mode.append(Mode.LIVE)
		mode_t.append(0.0)
		frozen_empty.append(false)
		sees_now.append(false)
		hold_t.append(0.0)
		n += 1

func _process(delta: float) -> void:
	swap_cd = maxf(0.0, swap_cd - delta)
	for i in mounts.size():
		flash_t[i] = maxf(0.0, flash_t[i] - delta)
		mode_t[i] = maxf(0.0, mode_t[i] - delta)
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
	Net.send_event("aim", float(i + 1) + float((p + 10) * 21 + (t + 10)) / 441.0)

func apply_aim(value: float) -> void:
	if authority:
		return
	var idx := int(value)
	var code := roundi((value - idx) * 441.0)
	if idx < 1 or idx > mounts.size():
		return
	aim_pan[idx - 1] = code / 21 - 10
	aim_tilt[idx - 1] = code % 21 - 10

func _physics_process(delta: float) -> void:
	if not authority or building == null or building.won:
		return
	var rp: Vector3 = building.runner_pos
	var alarm_mult: float = 1.0 + building.alarm_fraction()   # 1x with no alarms, 2x at the maximum
	for i in mounts.size():
		spot_lock[i] = maxf(0.0, spot_lock[i] - delta)
		var vis: float = _view_factor(mounts[i], rp)
		sees_now[i] = vis > 0.0

		if mode[i] == Mode.FROZEN and mode_t[i] <= 0.0:
			_change_mode(i, Mode.RECHARGE, RECHARGE_TIME)
		elif mode[i] == Mode.RECHARGE and mode_t[i] <= 0.0:
			_change_mode(i, Mode.LIVE, 0.0)
		elif mode[i] == Mode.DOWN and mode_t[i] <= 0.0:
			_change_mode(i, Mode.LIVE, 0.0)

		if mode[i] == Mode.SWAPPED:
			suspicion[i] = minf(suspicion[i] + delta / SWAP_TIME, 1.0)
			hold_t[i] = SUSPICION_HOLD   # it was rising, so it will hold when the swap ends
			if suspicion[i] >= 1.0:
				_tampering(i)
		elif mode[i] == Mode.FROZEN and frozen_empty[i]:
			pass   # frozen on an empty frame: suspicion holds still
		elif mode[i] == Mode.DOWN:
			pass   # no signal: it sees nothing
		else:
			_live_suspicion(i, vis, delta, alarm_mult, rp)
		_sync(i)

func _live_suspicion(i: int, vis: float, delta: float, alarm_mult: float, rp: Vector3) -> void:
	if spot_lock[i] <= 0.0 and vis > 0.0:
		suspicion[i] = minf(suspicion[i] + delta / _spot_time() * vis * alarm_mult, 1.0)
		hold_t[i] = SUSPICION_HOLD
	elif hold_t[i] > 0.0:
		hold_t[i] -= delta   # it stopped rising: the bar stays where it is for a moment
	else:
		suspicion[i] = maxf(suspicion[i] - delta / SUSPICION_DRAIN, 0.0)
	if suspicion[i] >= 1.0:
		_spotted(i, rp)

# how long a camera needs to spot the Runner at the full rate (longer when there is no Eyes player)
func _spot_time() -> float:
	return SPOT_TIME * (1.0 if building.has_eyes else SOLO_SPOT_MULT)

# 0 = the camera can't see the Runner, otherwise 0..1: the closer he is, the bigger
func _view_factor(m: Node3D, rp: Vector3, ignore_hidden := false) -> float:
	if building.runner_hidden and not ignore_hidden:
		return 0.0   # hiding in a box
	var origin := m.global_position
	var target := rp + Vector3(0, 1.2, 0)
	var to := target - origin
	var dist := to.length()
	if dist >= RANGE or dist < 0.5:
		return 0.0
	var dir := to / dist
	if (-m.global_transform.basis.z).dot(dir) < FOV_COS:
		return 0.0
	var q := PhysicsRayQueryParameters3D.create(origin, target - dir * 0.5)
	if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
		return 0.0
	return clampf((RANGE - dist) / (RANGE - NEAR_DIST), 0.0, 1.0)

# the moment the Runner hides in a box: did a camera notice it? Returns its index, or -1.
# - a frozen or swapped camera (Eyes did their job) doesn't see it
# - the camera must have a clear view of him AND its bar must be filled enough. How much is enough depends on
#   the alarm: 0 alarms = the bar must be full, 5 of 10 = half full, 10 of 10 = any bar at all.
#   A camera that has just spotted him (bar full, it is locked for a while) counts as full.
func camera_seeing_runner() -> int:
	var rp: Vector3 = building.runner_pos
	var needed: float = clampf(1.0 - building.alarm_fraction(), 0.0, 1.0)
	for i in mounts.size():
		if mode[i] != Mode.LIVE and mode[i] != Mode.RECHARGE:
			continue
		if _view_factor(mounts[i], rp, true) <= 0.0:
			continue
		var bar: float = 1.0 if spot_lock[i] > 0.0 else suspicion[i]
		if bar > 0.0 and bar >= needed - 0.001:
			return i
	return -1

func _spotted(i: int, rp: Vector3) -> void:
	suspicion[i] = 0.0
	hold_t[i] = 0.0
	spot_lock[i] = SPOT_LOCK
	flash_t[i] = 2.0
	_sync(i)
	building.add_alarm(2)
	building.rush_nearest(rp)   # the nearest guard goes to check
	building.radio(1, i + 1, 0)   # over the guard radio: "intruder spotted on cam N"
	Net.send_event("spotted", float(i + 1))

func _tampering(i: int) -> void:
	suspicion[i] = 0.0
	hold_t[i] = 0.0
	flash_t[i] = 2.0
	building.add_alarm(2)
	var p: Vector3 = mounts[i].global_position
	building.rush_nearest(Vector3(p.x, 0.0, p.z))
	building.radio(2, i + 1, 0)   # "camera N feed looks wrong"
	_change_mode(i, Mode.RECHARGE, RECHARGE_TIME)
	Net.send_event("spotted", float(i + 1))

# ---------- a thrown rock (the Runner's own tool when there is no Eyes) ----------
func request_rock(i: int) -> void:
	if authority:
		_handle_rock(i)
	else:
		Net.send_event("rock", float(i + 1))

func handle_rock_value(value: float) -> void:
	if authority:
		_handle_rock(int(value) - 1)

func _handle_rock(i: int) -> void:
	if i < 0 or i >= mounts.size() or building.won:
		return
	if mode[i] == Mode.LIVE or mode[i] == Mode.RECHARGE or mode[i] == Mode.DOWN:
		_change_mode(i, Mode.DOWN, ROCK_DOWN_TIME)

# the red lens goes dark while a camera has no signal
func _set_lens(i: int, m: int) -> void:
	if i >= 0 and i < mounts.size() and mounts[i].get_child_count() > 1:
		(mounts[i].get_child(1) as Node3D).visible = (m != Mode.DOWN)

# ---------- tools ----------
func request_tool(i: int, code: int) -> void:   # code 1 = freeze, 2 = swap
	if authority:
		_handle_request(i, code)
	else:
		Net.send_event("tool", float(i + 1) + code / 10.0)

func handle_request_value(value: float) -> void:
	if not authority:
		return
	var idx := int(value)
	_handle_request(idx - 1, roundi((value - idx) * 10.0))

func _handle_request(i: int, code: int) -> void:
	if i < 0 or i >= mounts.size() or building.won:
		return
	if code == 1 and mode[i] == Mode.LIVE:
		_change_mode(i, Mode.FROZEN, FREEZE_TIME)
	elif code == 2:
		if mode[i] == Mode.LIVE:
			# only one camera can be swapped at a time, and not right after a swap was switched off
			if swap_cd <= 0.0 and not mode.has(Mode.SWAPPED):
				_change_mode(i, Mode.SWAPPED, 0.0)
		elif mode[i] == Mode.SWAPPED:
			_change_mode(i, Mode.LIVE, 0.0)

func _change_mode(i: int, m: int, t: float) -> void:
	if mode[i] == Mode.SWAPPED and m == Mode.LIVE:
		swap_cd = SWAP_COOLDOWN
		hold_t[i] = SUSPICION_HOLD
	mode[i] = m
	mode_t[i] = t
	_set_lens(i, m)
	if m == Mode.FROZEN:
		frozen_empty[i] = not sees_now[i]
	mode_changed.emit(i, m)
	if authority:
		Net.send_event("camstate", float(i + 1) + m / 10.0)

func apply_state(value: float) -> void:
	if authority:
		return
	var idx := int(value)
	var m := roundi((value - idx) * 10.0)
	if idx < 1 or idx > mounts.size():
		return
	var t := 0.0
	if m == Mode.FROZEN:
		t = FREEZE_TIME
	elif m == Mode.RECHARGE:
		t = RECHARGE_TIME
	elif m == Mode.DOWN:
		t = ROCK_DOWN_TIME
	_set_lens(idx - 1, m)
	if mode[idx - 1] == Mode.SWAPPED and m == Mode.LIVE:
		swap_cd = SWAP_COOLDOWN
	mode[idx - 1] = m
	mode_t[idx - 1] = t
	mode_changed.emit(idx - 1, m)

# ---------- suspicion sync (host to everyone) ----------
func _sync(i: int) -> void:
	var q := roundf(suspicion[i] * 20.0)
	if q != last_sent[i]:
		last_sent[i] = q
		Net.send_event("cam", float(i + 1) + q / 21.0)

func apply_sync(value: float) -> void:
	var idx := int(value)
	var q := roundi((value - idx) * 21.0)
	if idx >= 1 and idx <= suspicion.size():
		suspicion[idx - 1] = q / 20.0

func flash(i: int) -> void:
	if i >= 0 and i < flash_t.size():
		flash_t[i] = 2.0
