extends Node3D

enum State { PATROL, INVESTIGATE, CHASE, ARREST }

const CELL := 2.0
const SPEED_PATROL := 1.8
const SPEED_INVESTIGATE := 2.6
const SPEED_CHASE := 3.4
const FAST_MULT := 1.5          # all his speeds are multiplied by this while the alarm is at its maximum
const VIEW_RANGE := 20.0        # lights on
const VIEW_RANGE_LIGHT := 16.0  # blackout, Runner's flashlight on
const VIEW_RANGE_DARK := 4.0    # blackout, flashlight off
const NEAR_DIST := 3.0          # closer than this his suspicion fills at the full rate
const SEE_TIME := 1.0           # seconds to fill his hidden suspicion meter at the full rate
const SUSPICION_DECAY := 2.0    # seconds to drain it when he can't see the Runner
const HEAR_RANGE := 12.0
const CATCH_DIST := 1.3
const LOOK_TIME := 2.5
const PULL_DIST := 1.7          # how close he gets to a hiding box before he pulls the Runner out
const PULL_TIME := 0.8          # seconds he spends pulling the Runner out of the box

var authority := true
var building: Node = null
var map: Array = []
var door_cells: Dictionary = {}
var waypoints: Array = []
var state := State.PATROL
var path: Array = []
var wp_index := 0
var suspicion := 0.0            # hidden meter, 0..1; full = he starts a chase
var lost_time := 0.0
var look_timer := 0.0
var repath_timer := 0.0
var pause_timer := 0.0
var prev_cell := Vector2i.ZERO
var last_known := Vector3.ZERO
var target_yaw := 0.0
var net_pos := Vector3.ZERO
var net_yaw := 0.0
var arrest_pos := Vector3.ZERO  # the box he saw the Runner hide in
var arrest_timer := 0.0
var _send_timer := 0.0

func setup(b: Node, m: Array, doors: Dictionary, wps: Array, is_auth: bool) -> void:
	building = b
	map = m
	door_cells = doors
	waypoints = wps
	authority = is_auth

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.1, 0.15, 0.4)
	var cap := CapsuleMesh.new()
	cap.radius = 0.35
	cap.height = 1.8
	cap.material = body_mat
	var body := MeshInstance3D.new()
	body.mesh = cap
	body.position.y = 0.9
	add_child(body)

	var eye_mat := StandardMaterial3D.new()
	eye_mat.albedo_color = Color(0.9, 0.1, 0.1)
	var box := BoxMesh.new()
	box.size = Vector3(0.3, 0.12, 0.2)
	box.material = eye_mat
	var eye := MeshInstance3D.new()
	eye.mesh = box
	eye.position = Vector3(0, 1.55, -0.3)
	add_child(eye)

	position = _cell_pos(waypoints[0])
	net_pos = position
	prev_cell = _cell_of(position)
	if authority:
		wp_index = 0
		_set_patrol_path()

func set_net_state(pos: Vector3, yaw: float) -> void:
	net_pos = pos
	net_yaw = yaw

# ---------- called from the building ----------
func hear(pos: Vector3) -> void:
	if not authority or state == State.ARREST:
		return
	if state == State.CHASE and not building.runner_hidden:
		return
	if global_position.distance_to(pos) > HEAR_RANGE:
		return
	building.add_alarm(1)
	if building.runner_hidden:
		arrest(building.nearest_box_pos(pos))   # the noise came from inside a box: he knows where
	else:
		investigate(pos)

func investigate(pos: Vector3) -> void:
	pause_timer = 0.0
	state = State.INVESTIGATE
	path = _bfs(_cell_of(global_position), _cell_of(pos))
	look_timer = 3.0

func rush(pos: Vector3) -> void:
	if authority and state != State.CHASE and state != State.ARREST:
		investigate(pos)

# can he see the Runner right now, even if the Runner is in a box? (used the moment the Runner hides)
func sees_runner_now() -> bool:
	return _visibility(building.runner_pos, building.runner_light, true) > 0.0

# he knows the Runner is in this box: go there, pull him out, and catch him
func arrest(box_pos: Vector3) -> void:
	if not authority or state == State.ARREST:
		return
	state = State.ARREST
	arrest_pos = box_pos
	arrest_timer = 0.0
	pause_timer = 0.0
	path = _bfs(_cell_of(global_position), _cell_of(box_pos))

# ---------- update ----------
func _process(delta: float) -> void:
	if authority:
		rotation.y = lerp_angle(rotation.y, target_yaw, clampf(delta * 8.0, 0.0, 1.0))
		_send_timer += delta
		if _send_timer >= 1.0 / 15.0:
			_send_timer = 0.0
			Net.send_guard(global_position, rotation.y)
	else:
		var t := clampf(delta * 15.0, 0.0, 1.0)
		global_position = global_position.lerp(net_pos, t)
		rotation.y = lerp_angle(rotation.y, net_yaw, t)

func _physics_process(delta: float) -> void:
	if not authority or building == null or building.won:
		return

	# did he just step out of a doorway?
	var cell := _cell_of(global_position)
	if cell != prev_cell:
		if door_cells.has(prev_cell):
			_left_door(prev_cell, cell)
		prev_cell = cell

	var rp: Vector3 = building.runner_pos
	var light: bool = building.runner_light
	var vis := _visibility(rp, light)
	if vis > 0.0:
		# faster when the Runner is close, and up to 2x faster as the alarm rises
		var alarm_mult: float = 1.0 + building.alarm_fraction()
		suspicion = minf(suspicion + delta / SEE_TIME * vis * alarm_mult, 1.0)
		last_known = rp
		lost_time = 0.0
	else:
		suspicion = maxf(suspicion - delta / SUSPICION_DECAY, 0.0)
		lost_time += delta

	var speed_mult := _speed_mult()
	match state:
		State.PATROL:
			if suspicion >= 1.0:
				_start_chase()
			elif pause_timer > 0.0:
				# at a waypoint: look around (this is how he "checks the room")
				pause_timer -= delta
				target_yaw += delta * 1.5
				if pause_timer <= 0.0:
					_next_waypoint()
			elif _follow_path(delta, SPEED_PATROL * speed_mult):
				pause_timer = LOOK_TIME
		State.INVESTIGATE:
			if suspicion >= 1.0:
				_start_chase()
			elif not path.is_empty():
				_follow_path(delta, SPEED_INVESTIGATE * speed_mult)
			else:
				look_timer -= delta
				target_yaw += delta * 1.5
				if look_timer <= 0.0:
					state = State.PATROL
					_set_patrol_path()
		State.CHASE:
			repath_timer -= delta
			if repath_timer <= 0.0:
				repath_timer = 0.4
				path = _bfs(_cell_of(global_position), _cell_of(last_known))
			_follow_path(delta, SPEED_CHASE * speed_mult)
			if not building.runner_hidden and global_position.distance_to(rp) < CATCH_DIST:
				building.on_runner_caught()
			elif lost_time > 4.0:
				investigate(last_known)
		State.ARREST:
			if not building.runner_hidden:
				# he climbed out before the guard got there
				if vis > 0.0:
					_start_chase()
				else:
					investigate(rp)
			else:
				var flat := arrest_pos - global_position
				flat.y = 0.0
				var d := flat.length()
				if d > PULL_DIST:
					if not path.is_empty():
						_follow_path(delta, SPEED_CHASE * speed_mult)
					elif d < 3.5:
						# last bit: step straight up to the box
						global_position += flat / d * minf(SPEED_CHASE * speed_mult * delta, d)
						target_yaw = atan2(-flat.x, -flat.z)
					else:
						investigate(arrest_pos)   # can't get there
				else:
					# at the box: pull him out
					target_yaw = atan2(-flat.x, -flat.z)
					arrest_timer += delta
					if arrest_timer >= PULL_TIME:
						building.on_runner_caught()

func _speed_mult() -> float:
	return FAST_MULT if building.alarm_maxed() else 1.0

func _start_chase() -> void:
	building.add_alarm(2)
	state = State.CHASE
	repath_timer = 0.0

func _next_waypoint() -> void:
	wp_index = (wp_index + 1) % waypoints.size()
	_set_patrol_path()

func _set_patrol_path() -> void:
	path = _bfs(_cell_of(global_position), waypoints[wp_index])

# ---------- seeing ----------
# 0 = he can't see the Runner, otherwise 0..1: the closer the Runner, the bigger the number
func _visibility(runner_pos: Vector3, light_on: bool, ignore_hidden := false) -> float:
	if building.runner_hidden and not ignore_hidden:
		return 0.0   # hiding in a box
	var eye := global_position + Vector3(0, 1.6, 0)
	var target := runner_pos + Vector3(0, 1.2, 0)
	var to := target - eye
	var dist := to.length()
	var view_range := VIEW_RANGE
	if not building.lights_on:
		view_range = VIEW_RANGE_LIGHT if light_on else VIEW_RANGE_DARK
	if dist >= view_range or dist < 0.01:
		return 0.0
	var forward := -global_transform.basis.z
	var flat := Vector3(to.x, 0.0, to.z).normalized()
	if forward.dot(flat) < 0.3:
		return 0.0
	# stop the ray just short of the Runner so his own body doesn't block it
	var end := target - to.normalized() * 0.5
	var q := PhysicsRayQueryParameters3D.create(eye, end)
	if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
		return 0.0
	return clampf((view_range - dist) / (view_range - NEAR_DIST), 0.0, 1.0)

# ---------- moving ----------
func _follow_path(delta: float, speed: float) -> bool:
	if path.is_empty():
		return true
	var next: Vector2i = path[0]
	if door_cells.has(next):
		var door = door_cells[next]
		if not door.is_open:
			door.interact(global_position, true)   # guards have keys
	var target := _cell_pos(next)
	var to := target - global_position
	to.y = 0.0
	var dist := to.length()
	var step := speed * delta
	if dist <= step:
		global_position = target
		path.pop_front()
	else:
		global_position += to / dist * step
		target_yaw = atan2(-to.x, -to.z)
	return path.is_empty()

# he just stepped out of a doorway: if that put him back in the hall, lock up behind him
func _left_door(door_cell: Vector2i, new_cell: Vector2i) -> void:
	var door = door_cells[door_cell]
	var side: float = (_cell_pos(new_cell) - _cell_pos(door_cell)).dot(door.room_dir)
	if side < 0.0:
		building.secure_door(door.door_id)

func _cell_of(p: Vector3) -> Vector2i:
	return Vector2i(int(floor(p.x / CELL)), int(floor(p.z / CELL)))

func _cell_pos(c: Vector2i) -> Vector3:
	return Vector3((c.x + 0.5) * CELL, 0.0, (c.y + 0.5) * CELL)

func _walkable(c: Vector2i) -> bool:
	if building != null and building.blocked_cells.has(c):
		return false   # a hiding box stands there
	if c.y < 0 or c.y >= map.size():
		return false
	var row: String = map[c.y]
	if c.x < 0 or c.x >= row.length():
		return false
	return row[c.x] != "#"

func _bfs(start: Vector2i, goal: Vector2i) -> Array:
	if building != null and building.blocked_cells.has(goal):
		# the goal is inside a box: walk up to the box instead (the free neighbour nearest to him)
		var best := goal
		var best_d := 1 << 30
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = goal + d
			if _walkable(n):
				var dist := absi(n.x - start.x) + absi(n.y - start.y)
				if dist < best_d:
					best_d = dist
					best = n
		goal = best
	if start == goal:
		return []
	var prev := {}
	prev[start] = start
	var queue: Array = [start]
	var head := 0
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		if cur == goal:
			break
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = cur + d
			if prev.has(n) or not _walkable(n):
				continue
			prev[n] = cur
			queue.append(n)
	if not prev.has(goal):
		return []
	var result: Array = []
	var c: Vector2i = goal
	while c != start:
		result.push_front(c)
		c = prev[c]
	return result
