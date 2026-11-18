extends Node3D

enum State { PATROL, INVESTIGATE, CHASE }

const CELL := 2.0
const SPEED_PATROL := 1.8
const SPEED_INVESTIGATE := 2.6
const SPEED_CHASE := 3.4
const VIEW_RANGE := 10.0
const VIEW_RANGE_LIGHT := 16.0
const SEE_TIME := 0.6
const HEAR_RANGE := 12.0
const CATCH_DIST := 1.3
const VIEW_RANGE_DARK := 4.0

var authority := true
var building: Node = null
var map: Array = []
var door_cells: Dictionary = {}
var waypoints: Array = []
var state := State.PATROL
var path: Array = []
var wp_index := 0
var seen_time := 0.0
var lost_time := 0.0
var look_timer := 0.0
var repath_timer := 0.0
var last_known := Vector3.ZERO
var target_yaw := 0.0
var net_pos := Vector3.ZERO
var net_yaw := 0.0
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
	if authority:
		wp_index = 0
		_set_patrol_path()

func set_net_state(pos: Vector3, yaw: float) -> void:
	net_pos = pos
	net_yaw = yaw

# ---------- called from the building ----------
func hear(pos: Vector3) -> void:
	if not authority or state == State.CHASE:
		return
	if global_position.distance_to(pos) > HEAR_RANGE:
		return
	building.add_alarm(1)
	investigate(pos)

func investigate(pos: Vector3) -> void:
	state = State.INVESTIGATE
	path = _bfs(_cell_of(global_position), _cell_of(pos))
	look_timer = 3.0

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
	var rp: Vector3 = building.runner_pos
	var light: bool = building.runner_light
	var seen := _can_see(rp, light)
	if seen:
		seen_time += delta
		last_known = rp
		lost_time = 0.0
	else:
		seen_time = maxf(0.0, seen_time - delta)
		lost_time += delta

	match state:
		State.PATROL:
			if seen_time >= SEE_TIME:
				_start_chase()
			elif _follow_path(delta, SPEED_PATROL):
				_next_waypoint()
		State.INVESTIGATE:
			if seen_time >= SEE_TIME:
				_start_chase()
			elif not path.is_empty():
				_follow_path(delta, SPEED_INVESTIGATE)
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
			_follow_path(delta, SPEED_CHASE)
			if global_position.distance_to(rp) < CATCH_DIST:
				building.on_runner_caught()
			elif lost_time > 4.0:
				investigate(last_known)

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
func _can_see(runner_pos: Vector3, light_on: bool) -> bool:
	var eye := global_position + Vector3(0, 1.6, 0)
	var target := runner_pos + Vector3(0, 1.2, 0)
	var to := target - eye
	var dist := to.length()
	var view_range := VIEW_RANGE
	if not building.lights_on:
		view_range = VIEW_RANGE_LIGHT if light_on else VIEW_RANGE_DARK
	if dist > view_range or dist < 0.01:
		return false
	var forward := -global_transform.basis.z
	var flat := Vector3(to.x, 0.0, to.z).normalized()
	if forward.dot(flat) < 0.3:
		return false
	# stop the ray just short of the Runner so his own body doesn't block it
	var end := target - to.normalized() * 0.5
	var q := PhysicsRayQueryParameters3D.create(eye, end)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

# ---------- moving ----------
func _follow_path(delta: float, speed: float) -> bool:
	if path.is_empty():
		return true
	var next: Vector2i = path[0]
	if door_cells.has(next):
		var door = door_cells[next]
		if not door.is_open:
			door.interact(global_position, true)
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

func _cell_of(p: Vector3) -> Vector2i:
	return Vector2i(int(floor(p.x / CELL)), int(floor(p.z / CELL)))

func _cell_pos(c: Vector2i) -> Vector3:
	return Vector3((c.x + 0.5) * CELL, 0.0, (c.y + 0.5) * CELL)

func _walkable(c: Vector2i) -> bool:
	if c.y < 0 or c.y >= map.size():
		return false
	var row: String = map[c.y]
	if c.x < 0 or c.x >= row.length():
		return false
	return row[c.x] != "#"

func _bfs(start: Vector2i, goal: Vector2i) -> Array:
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

func rush(pos: Vector3) -> void:
	if authority and state != State.CHASE:
		investigate(pos)
