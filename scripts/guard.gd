extends Node3D

enum State { PATROL, INVESTIGATE, CHASE, ARREST, KNOCKED }   # KNOCKED: a thrown rock hit him

const CELL := 2.0
const PlayerScript := preload("res://scripts/player.gd")
# His speeds are fractions of the Runner's walking speed (sprinting is faster than all of them):
const WANDER_FACTOR := 0.5       # patrolling: just strolling around
const INVESTIGATE_FACTOR := 1.0  # going to check a noise or a camera alert: the Runner's walking speed
const CHASE_FACTOR := 1.1        # he saw the Runner himself (chasing / arresting): a bit faster than walking
const ALARM_MAXED_MULT := 1.3    # all of his speeds are multiplied by this while the alarm is at its maximum
# checking a room: he steps in past the door (the first cell inside plus this many more = about 4 m), looks around once, and comes back out
const PEEK_DEPTH := 1
const PEEK_LOOK_TIME := 1.6
const VIEW_RANGE := 20.0        # lights on
const VIEW_RANGE_LIGHT := 16.0  # blackout, Runner's flashlight on
const VIEW_RANGE_DARK := 4.0    # blackout, flashlight off
const NEAR_DIST := 3.0          # closer than this his suspicion fills at the full rate
const SEE_TIME := 1.0           # seconds to fill his hidden suspicion meter at the full rate
const SUSPICION_DECAY := 2.0    # seconds to drain it when he can't see the Runner
const HEAR_RANGE := 12.0
const SPRINT_HEAR_RANGE := 8.0  # he hears the Runner sprinting this close (through walls too, like the voice)
const SPRINT_REPATH := 0.5      # while he hears sprinting he re-aims at the noise this often
const CATCH_DIST := 1.3
const LOOK_TIME := 2.5
const PULL_DIST := 1.7          # how close he gets to a hiding box before he pulls the Runner out
const PULL_TIME := 0.8          # seconds he spends pulling the Runner out of the box
const KNOCK_TIME := 1.5         # seconds he lies on the floor after a rock or a thrown thing: he is up at once
const DART_TIME := 14.0         # ... after a sleep dart
const ALERT_MAX := 3            # every knock-down makes him more wary, up to this many times
const ALERT_SEE := 0.35         # per level: suspicion fills this much faster
const ALERT_FLOOR := 0.15       # per level: his suspicion never drains below this
const CHASE_MEMORY := 2.5       # seconds after losing sight that he still knows where the Runner went
const CHASE_GIVE_UP := 6.0      # seconds without sight before he stops chasing
const DOOR_SIGHT := 14.0        # he notices an open door this far away
const DOOR_SEARCH_TIME := 6.0   # seconds he searches the room behind it
const EYE_HEIGHT := 2.0         # where his eyes are (the model is 1.5x the Runner: his head is about 2 m up)

var authority := true
var guard_id := 0               # which guard this is (his number in the level's GUARD_ROUTES)
var building: Node = null
var map: Array = []
var door_cells: Dictionary = {}
var waypoints: Array = []
var state := State.PATROL
var alert := 0                  # how many times he has been knocked down (capped)
var _checked := {}              # door cell -> time until he ignores it again
var _door_search := false       # on his way to search behind an open door
var path: Array = []
var wp_index := 0
var knock_timer := 0.0          # while > 0 he is knocked out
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
var net_state := 0              # his State as the host sent it (for the animations on the other players' screens)
var rig: GuardRig = null
var arrest_pos := Vector3.ZERO  # the box he saw the Runner hide in
var arrest_timer := 0.0
var heard_sprint := false       # already alarmed by this sprint?
var room_of := {}               # cell -> room number, for every cell inside a room (the side of a door the level calls the room)
var peek_room := -1             # the room he is on his way to peek into (-1 = none)
var peek_base_yaw := 0.0
var sprint_timer := 0.0
var speed_mult := 1.0           # all of his speeds are multiplied by this (more players = faster guards, see heist_scaling.gd)
var _send_timer := 0.0

func setup(b: Node, m: Array, doors: Dictionary, wps: Array, is_auth: bool, id := 0) -> void:
	building = b
	guard_id = id
	map = m
	door_cells = doors
	waypoints = wps
	authority = is_auth

	rig = GuardRig.new()
	add_child(rig)
	if not rig.build():   # the model is missing: the old capsule with a red box on the front (his face), so the game still works
		rig.queue_free()
		rig = null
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
	_find_rooms()
	if authority:
		wp_index = 0
		_set_patrol_path()

func set_net_state(pos: Vector3, yaw: float, state_id := 0) -> void:
	net_pos = pos
	net_yaw = yaw
	net_state = state_id

# ---------- called from the building ----------
# returns true if he heard it (the building adds the alarm point once, however many guards heard)
func hear(pos: Vector3) -> bool:
	if not authority or state == State.ARREST or state == State.KNOCKED:
		return false
	if state == State.CHASE and not building.runner_hidden:
		return false
	if global_position.distance_to(pos) > HEAR_RANGE:
		return false
	if building.runner_hidden:
		arrest(building.nearest_box_pos(pos))   # the noise came from inside a box: he knows where
	else:
		investigate(pos)
		building.radio(4, guard_id + 1, building.nearest_door_id(pos))   # "heard something near ..."
	return true

# is he busy with the Runner already (chasing or arresting)?
func is_busy() -> bool:
	return state == State.CHASE or state == State.ARREST or state == State.KNOCKED   # (a guard on the floor can't go anywhere)

# a rock hit him: he collapses and can't see, hear or move for a while (host only)
func knock_out(seconds := KNOCK_TIME) -> void:
	if not authority or state == State.KNOCKED:
		return
	state = State.KNOCKED
	alert = mini(alert + 1, ALERT_MAX)
	_door_search = false
	knock_timer = seconds
	path = []
	suspicion = 0.0
	building.radio(7, guard_id + 1, 0)   # over the guard radio: "guard N is down"

func investigate(pos: Vector3) -> void:
	if state == State.KNOCKED:
		return
	pause_timer = 0.0
	_door_search = false
	state = State.INVESTIGATE
	path = _bfs(_cell_of(global_position), _cell_of(pos))
	look_timer = 3.0

func rush(pos: Vector3) -> void:
	if authority and state != State.CHASE and state != State.ARREST and state != State.KNOCKED:
		investigate(pos)

# can he see the Runner right now, even if the Runner is in a box? (used the moment the Runner hides)
func sees_runner_now() -> bool:
	if state == State.KNOCKED:
		return false
	return _visibility(building.runner_pos, building.runner_light, true) > 0.0

# he knows the Runner is in this box: go there, pull him out, and catch him
func arrest(box_pos: Vector3) -> void:
	if not authority or state == State.ARREST or state == State.KNOCKED:
		return
	building.radio(6, guard_id + 1, building.nearest_door_id(box_pos))   # "somebody is hiding"
	state = State.ARREST
	arrest_pos = box_pos
	arrest_timer = 0.0
	pause_timer = 0.0
	path = _bfs(_cell_of(global_position), _cell_of(box_pos))

# The rock throws him: his spot follows his body, so he gets up where he landed (never into a wall or a hiding box).
func _follow_ragdoll(delta: float) -> void:
	if rig == null or not rig.ragdoll:
		return
	var to: Vector3 = rig.down_spot()
	var next := global_position.lerp(Vector3(to.x, global_position.y, to.z), minf(delta * 12.0, 1.0))
	var cell := _cell_of(next)
	if building.MAP[cell.y][cell.x] != "#" and not building.blocked_cells.has(cell):
		global_position = next

# ---------- update ----------
func _process(delta: float) -> void:
	if authority:
		rotation.y = lerp_angle(rotation.y, target_yaw, clampf(delta * 8.0, 0.0, 1.0))
		_send_timer += delta
		if _send_timer >= 1.0 / 15.0:
			_send_timer = 0.0
			Net.send_guard(guard_id, global_position, rotation.y, int(state))
	else:
		var t := clampf(delta * 15.0, 0.0, 1.0)
		global_position = global_position.lerp(net_pos, t)
		rotation.y = lerp_angle(rotation.y, net_yaw, t)
	if rig != null:
		var m := int(state) if authority else net_state
		if m == State.KNOCKED and rig.mode != GuardRig.Mode.KNOCKED and building != null:
			rig.throw_dir = global_position - (building.runner_pos as Vector3)   # thrown away from whoever threw the rock
		rig.set_mode(m)   # (the animations follow what he is doing)

func _physics_process(delta: float) -> void:
	if not authority or building == null or building.won:
		return
	# Before the elevator doors open he already walks his patrol (so Eyes can learn the pattern), but he can't see or hear anyone yet.
	var calm: bool = building.prepping

	if state == State.KNOCKED:   # lying on the floor: no seeing, no hearing, no moving
		knock_timer -= delta
		_follow_ragdoll(delta)
		if knock_timer <= 0.0:
			# back on his feet, on edge: he looks around before going on
			suspicion = ALERT_FLOOR * alert + 0.15
			lost_time = 0.0
			path = []
			state = State.INVESTIGATE
			look_timer = 3.0
			building.radio(8, guard_id + 1, 0)   # "what happened?"
		return

	# did he just step out of a doorway?
	var cell := _cell_of(global_position)
	if cell != prev_cell:
		if door_cells.has(prev_cell):
			_left_door(prev_cell, cell)
		prev_cell = cell

	var rp: Vector3 = building.runner_pos
	var light: bool = building.runner_light
	var vis := 0.0 if calm or building.smoke_left > 0.0 else _visibility(rp, light)
	if vis > 0.0:
		# faster when the Runner is close, and up to 2x faster as the alarm rises
		var alarm_mult: float = 1.0 + building.alarm_fraction()
		suspicion = minf(suspicion + delta / SEE_TIME * vis * alarm_mult * (1.0 + ALERT_SEE * alert), 1.0)
		last_known = rp
		lost_time = 0.0
	else:
		suspicion = maxf(suspicion - delta / SUSPICION_DECAY, ALERT_FLOOR * alert)
		lost_time += delta

	if not calm:
		_listen_for_sprint(delta, rp)

	var speed := _speed()
	match state:
		State.PATROL:
			if suspicion >= 1.0:
				_start_chase()
			elif not calm and _spot_open_door():
				pass
			elif pause_timer > 0.0:
				pause_timer -= delta
				if peek_room >= 0:
					# a quick look around inside the room: left, right, once
					var progress := 1.0 - pause_timer / PEEK_LOOK_TIME
					target_yaw = peek_base_yaw + sin(progress * TAU) * 1.2
				else:
					target_yaw += delta * 1.5   # at a hallway waypoint: look around
				if pause_timer <= 0.0:
					peek_room = -1
					_next_waypoint()
			elif _follow_path(delta, speed):
				if peek_room >= 0:
					pause_timer = PEEK_LOOK_TIME
					peek_base_yaw = target_yaw
				else:
					pause_timer = LOOK_TIME
		State.INVESTIGATE:
			if suspicion >= 1.0:
				_start_chase()
			elif not path.is_empty():
				_follow_path(delta, speed)
			else:
				look_timer -= delta
				target_yaw += delta * 1.5
				if look_timer <= 0.0:
					_door_search = false
					state = State.PATROL
					_set_patrol_path()
		State.CHASE:
			if building.runner_hidden:   # into a box out of his sight: he does not know which
				_give_up_in_the_open()
				return
			if lost_time > 0.0 and lost_time < CHASE_MEMORY:
				last_known = rp   # he heard which way the steps went
			if _clear_line(global_position, last_known):
				# straight at him (or at the spot he was last seen)
				path.clear()
				_walk_straight(delta, last_known, speed)
			else:
				# no straight way: go around the corners
				repath_timer -= delta
				if repath_timer <= 0.0:
					repath_timer = 0.25
					path = _bfs(_cell_of(global_position), _cell_of(last_known))
				_follow_path(delta, speed)
			if not building.runner_hidden and global_position.distance_to(rp) < CATCH_DIST:
				building.on_runner_caught()
			elif lost_time > CHASE_GIVE_UP:
				building.radio(5, guard_id + 1, building.nearest_door_id(last_known))   # "lost him"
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
						_follow_path(delta, speed)
					elif d < 3.5:
						# last bit: step straight up to the box
						global_position += flat / d * minf(speed * delta, d)
						target_yaw = atan2(-flat.x, -flat.z)
					else:
						investigate(arrest_pos)   # can't get there
				else:
					# at the box: pull him out
					target_yaw = atan2(-flat.x, -flat.z)
					arrest_timer += delta
					if arrest_timer >= PULL_TIME:
						building.on_runner_caught()

# lost him into a hiding place: walk to the middle of the room (or stop short in the hall), look around, go back
func _give_up_in_the_open() -> void:
	var goal := _cell_of(last_known)
	var room: int = room_of.get(goal, -1)
	if room >= 0:
		var middle := Vector2.ZERO
		var cells: Array = []
		for c in room_of:
			if room_of[c] == room and _walkable(c):
				cells.append(c)
				middle += Vector2(c)
		middle /= maxf(cells.size(), 1.0)
		for c in cells:
			if Vector2(c).distance_to(middle) < Vector2(goal).distance_to(middle):
				goal = c
	building.radio(5, guard_id + 1, building.nearest_door_id(last_known))   # "lost him"
	investigate(_cell_pos(goal))
	if room < 0 and path.size() > 2:
		path = path.slice(0, path.size() - 2)
	look_timer = 4.0

# patrolling, he sees a door standing open: search the room behind it (leaving it, he shuts it: _left_door)
func _spot_open_door() -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	var here := _cell_of(global_position)
	var eye := global_position + Vector3(0, EYE_HEIGHT, 0)
	for dc in door_cells:
		var door = door_cells[dc]
		if not door.is_open or door.get_meta("by_guard", false) or now < float(_checked.get(dc, 0.0)):
			continue
		var at := _cell_pos(dc) + Vector3(0, 1.4, 0)
		var to := at - eye
		var flat := Vector3(to.x, 0.0, to.z)
		if flat.length() > DOOR_SIGHT or flat.length() < 0.1 or (-global_transform.basis.z).dot(flat.normalized()) < 0.4:
			continue
		var q := PhysicsRayQueryParameters3D.create(eye, at)
		q.exclude = [door.get_rid()]
		if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			continue
		var side := Vector2i(signi(int(round(door.room_dir.x))), signi(int(round(door.room_dir.z))))
		var inside: Vector2i = dc + side
		if side == Vector2i.ZERO or not _walkable(inside) or room_of.get(here, -1) == room_of.get(inside, -2):
			continue
		if _walkable(inside + side) and not door_cells.has(inside + side):
			inside += side
		_checked[dc] = now + 40.0
		investigate(_cell_pos(inside))
		_door_search = true
		look_timer = DOOR_SEARCH_TIME
		return true
	return false

func _speed() -> float:
	var f := WANDER_FACTOR
	match state:
		State.INVESTIGATE:
			f = INVESTIGATE_FACTOR
		State.CHASE, State.ARREST:
			f = CHASE_FACTOR
	if building.alarm_maxed():
		f *= ALARM_MAXED_MULT
	return PlayerScript.SPEED * f * speed_mult

# he hears the Runner sprinting close by: the first time per sprint it adds an alarm point, and he goes to the noise
func _listen_for_sprint(delta: float, rp: Vector3) -> void:
	if not building.runner_sprinting or building.runner_hidden:
		heard_sprint = false
		return
	if state == State.CHASE or state == State.ARREST:
		return
	if global_position.distance_to(rp) > SPRINT_HEAR_RANGE:
		return
	sprint_timer -= delta
	if not heard_sprint:
		heard_sprint = true
		sprint_timer = 0.0
		if not building.sprint_alarmed:   # one alarm point per sprint, however many guards hear it
			building.sprint_alarmed = true
			building.add_alarm(1)
	if sprint_timer <= 0.0:
		sprint_timer = SPRINT_REPATH
		investigate(rp)

func _start_chase() -> void:
	building.radio(3, guard_id + 1, building.nearest_door_id(building.runner_pos))   # "I see someone near ..."
	building.add_alarm(2)
	state = State.CHASE
	repath_timer = 0.0
	building.alert_guards(self)   # the other guards come to help

func _next_waypoint() -> void:
	wp_index = (wp_index + 1) % waypoints.size()
	_set_patrol_path()

# The patrol follows the hallways. A waypoint inside a room only makes him step a couple of cells past the door,
# look around once and turn back out (see PEEK_DEPTH).
func _set_patrol_path() -> void:
	var start := _cell_of(global_position)
	peek_room = -1
	for attempt in waypoints.size():
		var wp: Vector2i = waypoints[wp_index]
		var room: int = room_of.get(wp, -1)
		if room >= 0 and room_of.get(start, -1) == room:
			wp_index = (wp_index + 1) % waypoints.size()   # he is already in that room: on to the next one
			continue
		path = _bfs(start, wp)
		if room >= 0:
			for i in path.size():
				if room_of.get(path[i], -1) == room:
					path = path.slice(0, mini(i + PEEK_DEPTH, path.size() - 1) + 1)
					peek_room = room
					break
		return
	path = []

# which cells are inside rooms: the side of each door that the level says the room is on (the door's room_dir)
func _find_rooms() -> void:
	room_of.clear()
	var floor_cells := 0
	for row in map:
		for ch in row:
			if ch != "#":
				floor_cells += 1
	var next_room := 0
	for dc in door_cells:
		var d = door_cells[dc]
		var side := Vector2i(signi(int(round(d.room_dir.x))), signi(int(round(d.room_dir.z))))
		var first: Vector2i = dc + side
		if room_of.has(first) or not _walkable(first) or door_cells.has(first):
			continue
		var region := {first: true}
		var stack := [first]
		while not stack.is_empty():
			var c: Vector2i = stack.pop_back()
			for n in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nc: Vector2i = c + n
				if region.has(nc) or door_cells.has(nc) or not _walkable(nc):
					continue
				region[nc] = true
				stack.append(nc)
		if region.size() > floor_cells * 0.35:
			continue   # that "room" is most of the building: it is really a hall, don't treat it as a room
		for c in region:
			room_of[c] = next_room
		next_room += 1

# ---------- seeing ----------
# 0 = he can't see the Runner, otherwise 0..1: the closer the Runner, the bigger the number
func _visibility(runner_pos: Vector3, light_on: bool, ignore_hidden := false) -> float:
	if building.runner_hidden and not ignore_hidden:
		return 0.0   # hiding in a box
	var eye := global_position + Vector3(0, EYE_HEIGHT, 0)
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
# is the straight line from a to b free? Checked along the centre and 0.4 m to each side, so he doesn't clip corners.
# Walls, hiding boxes and closed doors count as in the way (the path following opens doors).
func _clear_line(a: Vector3, b: Vector3) -> bool:
	var flat := b - a
	flat.y = 0.0
	var dist := flat.length()
	if dist < 0.01:
		return true
	var dir := flat / dist
	var side := Vector3(-dir.z, 0.0, dir.x) * 0.4
	for off in [Vector3.ZERO, side, -side]:
		var steps := int(dist / 0.4) + 1
		for k in range(steps + 1):
			var p: Vector3 = a + off + dir * minf(float(k) * 0.4, dist)
			var c := _cell_of(p)
			if not _walkable(c):
				return false
			if door_cells.has(c) and not door_cells[c].is_open:
				return false
	return true

func _walk_straight(delta: float, target: Vector3, speed: float) -> void:
	var to := target - global_position
	to.y = 0.0
	var dist := to.length()
	if dist < 0.05:
		return
	global_position += to / dist * minf(speed * delta, dist)
	target_yaw = atan2(-to.x, -to.z)

func _follow_path(delta: float, speed: float) -> bool:
	if path.is_empty():
		return true
	var next: Vector2i = path[0]
	if door_cells.has(next):
		var door = door_cells[next]
		if door.hold_left > 0.0:
			return false   # the Hacker is holding this door shut: wait for it
		if not door.is_open:
			door.interact(global_position, true)   # guards have keys
			door.set_meta("by_guard", true)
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
