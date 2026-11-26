extends Node3D

const DoorScript := preload("res://scripts/door.gd")
const DOOR_MODEL_PATH := "res://assets/office_door.glb"
const TargetScript := preload("res://scripts/target.gd")
const HidingBoxScript := preload("res://scripts/hiding_box.gd")
const PropsScript := preload("res://scripts/props.gd")
const PlayerScene := preload("res://scenes/player.tscn")

const CELL := 2.0
const WALL_HEIGHT := 4.0

# everything level-specific comes from the level file (see _load_level and levels/level_01.gd)
var level: Dictionary = {}
var MAP: Array = []
var DOOR_INFO: Dictionary = {}
var CAM_FACING: Array = []
var HEIST_TIME := 900.0


var wall_mesh := BoxMesh.new()
var wall_shape := BoxShape3D.new()
var floor_mat := StandardMaterial3D.new()

var my_role: String = "Runner"
var is_runner := true
var doors := {}
var door_count := 0
var target_body: Node = null
var ghost = null
var ghost_pos := Vector3.ZERO
var ghost_yaw := 0.0
var ghost_pitch := 0.0

var guards: Array = []              # every guard in the level (the first is number 0)
const ALERT_RANGE := 25.0           # when one guard starts a chase, the other guards this close come to the spot (0 = off)
var player_node = null
var door_cells := {}
var runner_pos := Vector3.ZERO
var runner_light := true
var runner_hidden := false          # true while the Runner is inside a hiding box
var runner_stance := 0               # 0 stand, 1 crouch, 2 roll, 3 stumble (kept up to date for every player)
var runner_sprinting := false       # true while the Runner is sprinting (the guard can hear it)
var sprint_alarmed := false         # this sprint already cost an alarm point
var blocked_cells := {}             # cells (Vector2i) where a hiding box stands: the guard walks around them

var has_target := false
var won := false
var sabotage: Node
var traps: Node          # lasers and tripwires (traps.gd)
var elapsed := 0.0
var objective_label := Label.new()
var win_label := Label.new()
var clock := 0.0
var blueprint = null
const ALARM_MAX := 10
var alarm := 0
var alarm_label := Label.new()
const LIGHT_AMBIENT := 0.6
const ROOM_ORIGIN := Vector3(300.0, 0.0, 300.0)   # the Handler's bedroom, far from the building
const BLACKOUT_TIME := 5.0    # how long the Hacker's Lights Out lasts
const HOLD_TIME := 3.0        # how long the Hacker can hold a door shut (needs the door's code)
const RADIO_COOLDOWN := 4.0   # the same guard doesn't repeat the same radio message more often than this (seconds)

signal radio_message(text: String, at: float)   # a line on the guard radio (the Hacker's log listens to this)
signal hack_result(ok: bool)                    # the Hacker typed a door code: right or wrong

const LIGHT_SUN := 0.7
var lights_on := true
var env: Environment
var sun: DirectionalLight3D
var panel_mat := StandardMaterial3D.new()

var cam_cells := {}
var cam_system = null

var locksmith = null
var hacker_view = null
var radio_last := {}
var ring_stream: AudioStreamWAV = null
var keypad = null
var door_rooms := {}
var keypad_panels := {}   # door id -> the keypad on the wall next to it
var lock_hint := Label.new()
var _hint_tween: Tween = null
var door_locked := {}   # door id -> true if it needs a code (level file: "locked": false makes a plain door)
var room = null
var door_centers := {}
var has_locksmith := false

func _ready() -> void:
	_load_level()
	my_role = Net.roles.get(multiplayer.get_unique_id(), "Runner")
	is_runner = my_role == "Runner"

	var wall_mat := StandardMaterial3D.new()
	wall_mat.albedo_color = Color(0.738, 0.738, 0.738, 1.0)
	floor_mat.albedo_color = Color(0.25, 0.25, 0.28)
	wall_mesh.size = Vector3(CELL, WALL_HEIGHT, CELL)
	wall_mesh.material = wall_mat
	wall_shape.size = wall_mesh.size
	_build()
	_setup_lighting()
	_build_hud()

	if not is_runner:
		room = preload("res://scripts/handler_room.gd").new()
		room.position = ROOM_ORIGIN
		add_child(room)
		room.setup(my_role)

	if is_runner:
		var mic_hud := preload("res://scripts/mic_hud.gd").new()
		add_child(mic_hud)
	
	if not is_runner and ghost != null:
		if my_role == "Hacker":
			room.show_no_signal()
		else:
			# the right monitor: the Runner's grainy feed
			var feed := preload("res://scripts/feed_view.gd").new()
			room.right_vp.add_child(feed)
			feed.setup(ghost.get_node("Head/Camera3D"))
	
	if my_role == "Hacker":
		var rooms_list: Array = []
		for id in door_rooms:
			if door_locked.get(id, true):   # only the doors that have a keypad
				rooms_list.append({"id": id, "name": door_rooms[id]})
		var hv := preload("res://scripts/hacker_view.gd").new()
		room.left_vp.add_child(hv)
		hv.setup(self, rooms_list)
		hacker_view = hv

	if my_role == "Navigator":
		var bp_layer := CanvasLayer.new()
		room.left_vp.add_child(bp_layer)
		blueprint = preload("res://scripts/blueprint.gd").new()
		bp_layer.add_child(blueprint)
		blueprint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		blueprint.setup(MAP, randi() % 4, randi() % 2 == 0, _find_cell("T"))
		blueprint.set_cameras(cam_cells, CAM_FACING)   # the Navigator sees where the numbered cameras are
	
	_spawn_guard()
	_setup_locks()
	cam_system = preload("res://scripts/cam_system.gd").new()
	add_child(cam_system)
	cam_system.setup(self, cam_cells, CAM_FACING, multiplayer.is_server(), WALL_HEIGHT)
	traps = preload("res://scripts/traps.gd").new()   # lasers and tripwires, only visible to Eyes in infrared
	add_child(traps)
	traps.setup(self, int(level.get("TRAPS", -1)))
	if my_role == "Eyes":
		var eyes := preload("res://scripts/eyes_view.gd").new()
		room.left_vp.add_child(eyes)
		eyes.setup(cam_system)
	Net.guard_state.connect(_on_guard_state)
	if is_runner:
		Mic.loud_started.connect(_on_loud)
	Net.door_state.connect(_on_remote_door)
	Net.runner_state.connect(_on_runner_state)
	Net.event_received.connect(_on_event)
	sabotage = preload("res://scripts/sabotage.gd").new()   # random sabotage events + the replay log (phase 9)
	add_child(sabotage)
	sabotage.setup(self, room, my_role, float(level.get("EVENT_RATE", 1.0)))

func _process(delta: float) -> void:
	if not won:
		if is_runner and player_node != null:
			runner_pos = player_node.global_position
			runner_light = player_node.flashlight.visible
		clock += delta
		if is_runner:
			elapsed += delta
		if room != null:
			room.set_time_left(maxf(HEIST_TIME - clock, 0.0))   # the clock on the desk
		if clock >= HEIST_TIME and Net.is_online() and multiplayer.is_server():
			_show_lose("Time ran out!")
			Net.send_event("timeout", 0.0)
			
	if ghost != null:
		var t := clampf(delta * 25.0, 0.0, 1.0)
		ghost.position = ghost.position.lerp(ghost_pos, t)
		ghost.rotation.y = lerp_angle(ghost.rotation.y, ghost_yaw, t)
		var head: Node3D = ghost.get_node("Head")
		head.rotation.x = lerpf(head.rotation.x, ghost_pitch, t)
		
func _unhandled_input(event: InputEvent) -> void:
	if won and event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_R:
			if Net.is_online():
				Net.return_to_lobby()
			else:
				get_tree().reload_current_scene()

# ---------- building ----------
func _build() -> void:
	var first: String = MAP[0]
	var cols := first.length()
	var rows := MAP.size()
	for r in rows:
		var row: String = MAP[r]
		if row.length() != cols:
			push_error("Map row %d has length %d, expected %d" % [r, row.length(), cols])
			return
	_make_floor(cols, rows)
	_make_ceiling(cols, rows)
	for r in rows:
		var row: String = MAP[r]
		for c in cols:
			var pos := Vector3((c + 0.5) * CELL, 0.0, (r + 0.5) * CELL)
			match row[c]:
				"#": _make_wall(pos)
				"D": _make_door(c, r, pos)
				"P":
					_spawn_player(pos, c, r)
					_make_escape(pos)
				"E": _make_elevator_tile(pos)   # fake elevator: looks like the start, does nothing
				"T": _make_target(pos)
				"l": _make_light_panel(pos)
				"1", "2", "3", "4", "5", "6", "7", "8": cam_cells[int(row[c])] = Vector2i(c, r)
	_make_hiding_boxes()
	PropsScript.build_level(self, level.get("PROPS", []), MAP, CELL)   # wardrobes, water dispensers, mops... (see props.gd)

# ---------- hiding boxes ----------
func _make_hiding_boxes() -> void:
	for spot in level.get("HIDING_SPOTS", []):
		var cell: Vector2i = spot["cell"]
		var box := HidingBoxScript.new()
		box.position = Vector3((cell.x + 0.5) * CELL, 0.0, (cell.y + 0.5) * CELL)
		# push the box against the wall next to it (both walls, in a corner)
		var gap: float = CELL / 2.0 - HidingBoxScript.SIZE.x / 2.0
		var west := _is_wall(cell.x - 1, cell.y)
		var east := _is_wall(cell.x + 1, cell.y)
		var north := _is_wall(cell.x, cell.y - 1)
		var south := _is_wall(cell.x, cell.y + 1)
		if west and not east:
			box.position.x -= gap
		elif east and not west:
			box.position.x += gap
		if north and not south:
			box.position.z -= gap
		elif south and not north:
			box.position.z += gap
		box.rotation_degrees.y = float(spot.get("yaw", 0.0))
		add_child(box)
		blocked_cells[cell] = true

# called by the Runner's player when he gets into / out of a box
func set_runner_sprinting(s: bool) -> void:
	runner_sprinting = s
	if not s:
		sprint_alarmed = false
	Net.send_event("sprint", 1.0 if s else 0.0)

# crouching / rolling / lying on the floor: 0 stand, 1 crouch, 2 roll, 3 stumble (the Handlers' copy of the Runner copies it)
func set_runner_stance(st: int) -> void:
	Net.send_event("stance", float(st))

func set_runner_hidden(h: bool) -> void:
	var was := runner_hidden
	runner_hidden = h
	Net.send_event("hide", 1.0 if h else 0.0)
	if h and not was:
		_check_seen_hiding()

# Host only, the moment the Runner gets into a box: did the guard or a live camera see it?
# If so, the guard knows which box and goes to arrest him. If not, nothing happens here: the guard just
# keeps doing what he was doing (going to where the Runner was spotted, looking around, going back to patrol).
func _check_seen_hiding() -> void:
	if guards.is_empty() or not guards[0].authority:
		return
	var cam := -1
	if cam_system != null:
		cam = cam_system.camera_seeing_runner()
	if cam >= 0:
		cam_system.flash(cam)
		Net.send_event("spotted", float(cam + 1))
	# a guard who saw it arrests him; otherwise (a camera saw it) the nearest guard goes
	var seer: Node = null
	var seer_d := INF
	for g in guards:
		var d: float = g.global_position.distance_to(runner_pos)
		if g.sees_runner_now() and d < seer_d:
			seer = g
			seer_d = d
	if seer == null and cam >= 0:
		seer = nearest_guard(runner_pos, false)
	if seer != null:
		seer.arrest(nearest_box_pos(runner_pos))

# the guard nearest to a point; with free_only, guards already chasing / arresting are skipped
func nearest_guard(pos: Vector3, free_only: bool) -> Node:
	var best: Node = null
	var best_d := INF
	for g in guards:
		if free_only and g.is_busy():
			continue
		var d: float = g.global_position.distance_to(pos)
		if d < best_d:
			best_d = d
			best = g
	return best

# send the nearest free guard to a spot (camera alerts, the Hacker's phone, tampering)
func rush_nearest(pos: Vector3) -> void:
	var g := nearest_guard(pos, true)
	if g != null:
		g.rush(pos)

# does any guard hear a noise here? (the alarm point is added once)
func guards_hear(pos: Vector3) -> bool:
	var heard := false
	for g in guards:
		if g.hear(pos):
			heard = true
	return heard

# a guard started chasing: the others close enough come to where the Runner is
func alert_guards(source: Node) -> void:
	if ALERT_RANGE <= 0.0:
		return
	for g in guards:
		if g != source and not g.is_busy() and g.global_position.distance_to(source.global_position) <= ALERT_RANGE:
			g.rush(runner_pos)

func nearest_box_pos(pos: Vector3) -> Vector3:
	var best := pos
	var best_d := INF
	for b in get_tree().get_nodes_in_group("hiding_box"):
		var d := (b as Node3D).global_position.distance_to(pos)
		if d < best_d:
			best_d = d
			best = (b as Node3D).global_position
	return best

func _is_wall(c: int, r: int) -> bool:
	if r < 0 or r >= MAP.size():
		return false
	var row: String = MAP[r]
	if c < 0 or c >= row.length():
		return false
	return row[c] == "#"

func _make_floor(cols: int, rows: int) -> void:
	var size := Vector3(cols * CELL, 0.2, rows * CELL)
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = floor_mat
	var shape := BoxShape3D.new()
	shape.size = size
	var body := StaticBody3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(mi)
	body.add_child(cs)
	body.position = Vector3(cols * CELL / 2.0, -0.1, rows * CELL / 2.0)
	add_child(body)

func _make_wall(pos: Vector3) -> void:
	var body := StaticBody3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = wall_mesh
	var cs := CollisionShape3D.new()
	cs.shape = wall_shape
	body.add_child(mi)
	body.add_child(cs)
	body.position = pos + Vector3(0, WALL_HEIGHT / 2.0, 0)
	add_child(body)

func _make_door(c: int, r: int, pos: Vector3) -> void:
	var door = DoorScript.new()
	door.door_width = CELL
	door.door_height = WALL_HEIGHT
	if ResourceLoader.exists(DOOR_MODEL_PATH):
		door.model_scene = load(DOOR_MODEL_PATH)
		_make_lintel(pos, DoorScript.leaf_height(CELL))
	var info: Dictionary = DOOR_INFO.get(Vector2i(c, r), {"room": "STORAGE", "color": Color(0.6, 0.6, 0.6)})
	door.door_color = info["color"]
	door.room_dir = info.get("dir", Vector3.ZERO)
	door_rooms[door_count] = info["room"]
	door_locked[door_count] = bool(info.get("locked", true))
	door_centers[door_count] = pos
	_make_plaques(pos, info["room"], info["color"], not (_is_wall(c - 1, r) and _is_wall(c + 1, r)))
	door.door_id = door_count
	doors[door_count] = door
	door_cells[Vector2i(c, r)] = door
	door_count += 1
	door.state_changed.connect(_on_door_changed)
	if _is_wall(c - 1, r) and _is_wall(c + 1, r):
		# wall runs left-right: hinge on the left edge
		door.position = pos + Vector3(-CELL / 2.0, 0, 0)
		door.rotation_degrees.y = 0.0
	else:
		# wall runs up-down: hinge on the top edge
		door.position = pos + Vector3(0, 0, -CELL / 2.0)
		door.rotation_degrees.y = -90.0
	add_child(door)

# the Runner starts out facing the open side of his elevator (the old levels always had it to the west)
func _start_yaw(c: int, r: int) -> float:
	if not _is_wall(c - 1, r) and c > 0: return 90.0
	if not _is_wall(c, r + 1) and r < MAP.size() - 1: return 180.0
	if not _is_wall(c + 1, r): return -90.0
	return 0.0

func _spawn_player(pos: Vector3, c: int, r: int) -> void:
	var p = PlayerScene.instantiate()
	p.is_remote = not is_runner
	p.position = pos + Vector3(0, 0.05, 0)
	p.rotation_degrees.y = _start_yaw(c, r)
	add_child(p)
	player_node = p
	p.flashlight.visible = false
	runner_light = false
	runner_pos = pos
	if not is_runner:
		ghost = p
		var runner_id := 0
		for id in Net.roles:
			if Net.roles[id] == "Runner":
				runner_id = id
		if p.rig != null:
			p.rig.set_shirt_color(Net.shirt_of(runner_id))   # the Handlers see the Runner in the shirt he picked in the lobby
		ghost_pos = p.position
		ghost_yaw = p.rotation.y
		ghost_pitch = 0.0

func _make_target(pos: Vector3) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.85, 0.1)
	var size := Vector3(0.5, 0.5, 0.5)
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var shape := BoxShape3D.new()
	shape.size = size
	var cs := CollisionShape3D.new()
	cs.shape = shape
	var body = TargetScript.new()
	body.position = pos + Vector3(0, 0.25, 0)
	body.add_child(mi)
	body.add_child(cs)
	body.grabbed.connect(_on_target_grabbed)
	target_body = body
	add_child(body)

func _make_elevator_tile(pos: Vector3) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.1, 0.8, 0.3)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(CELL * 0.9, 0.02, CELL * 0.9)
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos + Vector3(0, 0.01, 0)
	add_child(mi)

func _make_escape(pos: Vector3) -> void:
	_make_elevator_tile(pos)
	var shape := BoxShape3D.new()
	shape.size = Vector3(CELL, 2.0, CELL)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	var area := Area3D.new()
	area.add_child(cs)
	area.position = pos + Vector3(0, 1.0, 0)
	area.body_entered.connect(_on_escape_entered)
	add_child(area)

# ---------- HUD ----------
func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	objective_label.position = Vector2(20, 16)
	objective_label.add_theme_font_size_override("font_size", 24)
	layer.add_child(objective_label)

	alarm_label.anchor_left = 1.0
	alarm_label.anchor_right = 1.0
	alarm_label.offset_left = -320.0
	alarm_label.offset_right = -20.0
	alarm_label.offset_top = 16.0
	alarm_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	alarm_label.add_theme_font_size_override("font_size", 30)
	alarm_label.visible = not is_runner
	layer.add_child(alarm_label)

	layer.add_child(win_label)
	win_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	win_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	win_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	win_label.add_theme_font_size_override("font_size", 48)
	win_label.visible = false
	_update_objective()
	_update_alarm()

func _update_objective() -> void:
	if not is_runner:
		match my_role:
			"Eyes":
				objective_label.text = "You are the Eyes. Watch the cameras."
			"Hacker":
				objective_label.text = "You are the Hacker. You can't see anything: trust your team."
			_:
				objective_label.text = "You are the %s.\nYou are watching the Runner's view." % my_role
	elif has_target:
		objective_label.text = "Got it! Get back to the green tile."
	else:
		objective_label.text = "Find the yellow cube. Press E to grab."

func _show_win(time_taken: float) -> void:
	won = true
	objective_label.visible = false
	var hint := "Press R to play again"
	if Net.is_online():
		hint = "Host: press R to return to the lobby" if multiplayer.is_server() else "Waiting for the host..."
	win_label.text = "HEIST COMPLETE!\nTime: %.1f s   Alarms: %d/%d\n\n%s" % [time_taken, alarm, ALARM_MAX, hint]
	if sabotage != null:
		win_label.text += sabotage.replay_text()
	win_label.visible = true

# ---------- local events (Runner) ----------
func _on_door_changed(id: int, open: bool, side: float) -> void:
	Net.send_door(id, open, side)

func _on_target_grabbed() -> void:
	has_target = true
	_update_objective()
	Net.send_event("grabbed", 0.0)

func _on_escape_entered(body: Node3D) -> void:
	if is_runner and has_target and not won and body is CharacterBody3D:
		_show_win(elapsed)
		Net.send_event("won", elapsed)

# ---------- remote events (everyone else) ----------
func _on_remote_door(id: int, open: bool, side: float) -> void:
	if doors.has(id):
		doors[id].set_state(open, side)

func _on_runner_state(pos: Vector3, yaw: float, pitch: float, light: bool) -> void:
	runner_pos = pos
	runner_light = light
	if ghost == null:
		return
	ghost_pos = pos
	ghost_yaw = yaw
	ghost_pitch = pitch
	ghost.set_flash_visible(light)   # (the light is on the back of his phone)

func _on_event(kind: String, value: float) -> void:
	if kind.begins_with("phone:"):   # the Runner raised / put away his phone (only the Runner sends this in a heist)
		if ghost != null:
			ghost.set_phone_visible(value > 0.5)
		return
	match kind:
		"grabbed":
			has_target = true
			if is_instance_valid(target_body):
				target_body.queue_free()
			_update_objective()
		"won":
			_show_win(value)
		"timeout":
			_show_lose("Time ran out!")
		"loud":
			if guards_hear(runner_pos):
				add_alarm(1)
		"sprint":
			runner_sprinting = value > 0.5
			if not runner_sprinting:
				sprint_alarmed = false
		"stance":
			runner_stance = int(value)
			if ghost != null:
				ghost.set_stance_visual(int(value))
		"hide":
			var was_hidden := runner_hidden
			runner_hidden = value > 0.5
			if ghost != null:
				ghost.set_hidden_visual(runner_hidden)
			if runner_hidden and not was_hidden:
				_check_seen_hiding()
		"caught":
			_show_lose("Caught by the guard!")
		"alarm":
			alarm = int(value)
			_update_alarm()
		"lights":
			set_lights(value > 0.5)
		"cam":
			if cam_system != null:
				cam_system.apply_sync(value)
		"trap":
			if traps != null:
				traps.flash(int(value) - 1)
		"spotted":
			if cam_system != null:
				cam_system.flash(int(value) - 1)
		"tool":
			if cam_system != null:
				cam_system.handle_request_value(value)
		"camstate":
			if cam_system != null:
				cam_system.apply_state(value)
		"aimreq":
			if cam_system != null:
				cam_system.handle_aim_request(value)
		"aim":
			if cam_system != null:
				cam_system.apply_aim(value)
		"guess":
			if multiplayer.is_server():
				_check_guess(floori(value / 10000.0), "%04d" % (int(value) % 10000))
		"unlock":
			_unlock_door(int(value))
		"hack":
			if multiplayer.is_server():
				_do_hack(floori(value / 100.0), int(value) % 100)
		"doorcode":
			if multiplayer.is_server():
				var n := int(value)
				_do_door_code(n / 1000000, (n / 10000) % 100, "%04d" % (n % 10000))
		"hackres":
			hack_result.emit(value > 0.5)
		"radio":
			_on_radio(int(value))
		"hold":
			if doors.has(int(value)) and not multiplayer.is_server():
				doors[int(value)].hold(HOLD_TIME)
		"ring":
			if not multiplayer.is_server():
				_ring_sound(int(value))
		"relock":
			_relock(int(value))
		"badcode":
			if keypad != null:
				keypad.show_wrong()

func _find_cell(ch: String) -> Vector2i:
	for r in MAP.size():
		var row: String = MAP[r]
		var c := row.find(ch)
		if c != -1:
			return Vector2i(c, r)
	return Vector2i(-1, -1)

func _show_lose(reason: String) -> void:
	if won:
		return
	won = true
	objective_label.visible = false
	var hint := "Press R to play again"
	if Net.is_online():
		hint = "Host: press R to return to the lobby" if multiplayer.is_server() else "Waiting for the host..."
	win_label.text = "HEIST FAILED\n%s\n\n%s" % [reason, hint]
	if sabotage != null:
		win_label.text += sabotage.replay_text()
	win_label.visible = true

# every guard has his own patrol route. A level lists them in GUARD_ROUTES (an array of routes, one per guard);
# a level with only GUARD_WAYPOINTS has a single guard.
func _spawn_guard() -> void:
	var routes: Array = level.get("GUARD_ROUTES", [])
	if routes.is_empty():
		routes = [level["GUARD_WAYPOINTS"]]
	for i in routes.size():
		var g = preload("res://scripts/guard.gd").new()
		add_child(g)
		g.setup(self, MAP, door_cells, routes[i], multiplayer.is_server(), i)
		guards.append(g)

func _on_guard_state(id: int, pos: Vector3, yaw: float, state: int) -> void:
	if id >= 0 and id < guards.size():
		guards[id].set_net_state(pos, yaw, state)

func _on_loud() -> void:
	if multiplayer.is_server():
		if guards_hear(runner_pos):
			add_alarm(1)
	else:
		Net.send_event("loud", 0.0)

func on_runner_caught() -> void:
	if won:
		return
	_show_lose("Caught by the guard!")
	Net.send_event("caught", 0.0)

func add_alarm(n: int) -> void:
	if not multiplayer.is_server() or won:
		return
	# capped at ALARM_MAX: reaching it does NOT end the heist, the guard just gets
	# more suspicious and faster (see guard.gd)
	alarm = mini(alarm + n, ALARM_MAX)
	_update_alarm()
	Net.send_event("alarm", float(alarm))

func _update_alarm() -> void:
	alarm_label.text = "ALARM  %d / %d%s" % [alarm, ALARM_MAX, "  MAX" if alarm >= ALARM_MAX else ""]
	alarm_label.add_theme_color_override("font_color", Color(1.0, 1.0 - alarm / float(ALARM_MAX), 0.2))

func _setup_lighting() -> void:
	sun = get_node_or_null("DirectionalLight3D") as DirectionalLight3D
	if sun == null:
		sun = DirectionalLight3D.new()
		sun.rotation_degrees = Vector3(-60, 30, 0)
		add_child(sun)
	sun.shadow_enabled = false
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	panel_mat.albedo_color = Color(1.0, 1.0, 0.9)
	panel_mat.emission = Color(1.0, 1.0, 0.9)
	panel_mat.emission_energy_multiplier = 1.5
	set_lights(true)

func set_lights(on: bool) -> void:
	lights_on = on
	env.ambient_light_energy = LIGHT_AMBIENT if on else 0.0
	sun.light_energy = LIGHT_SUN if on else 0.0
	panel_mat.emission_enabled = on

func _make_ceiling(cols: int, rows: int) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.8, 0.8, 0.82)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(cols * CELL, 0.2, rows * CELL)
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = Vector3(cols * CELL / 2.0, WALL_HEIGHT + 0.1, rows * CELL / 2.0)
	add_child(mi)

func _make_light_panel(pos: Vector3) -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(1.2, 0.06, 1.2)
	mesh.material = panel_mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos + Vector3(0, WALL_HEIGHT - 0.03, 0)
	add_child(mi)

func alarm_maxed() -> bool:
	return alarm >= ALARM_MAX

func alarm_fraction() -> float:
	return float(alarm) / ALARM_MAX 

func _setup_locks() -> void:
	has_locksmith = Net.roles.values().has("Locksmith")
	locksmith = preload("res://scripts/locksmith_data.gd").new()
	var coded_rooms := {}   # only the doors that really have a code
	for id in door_rooms:
		if door_locked.get(id, true):
			coded_rooms[id] = door_rooms[id]
	locksmith.generate(Net.heist_seed, coded_rooms, level)
	for id in coded_rooms:
		locksmith.colors[id] = doors[id].door_color
	for id in doors:
		doors[id].locked = door_locked.get(id, true)
		doors[id].locked_attempt.connect(_on_locked_attempt)
	_make_keypad_panels()
	if hacker_view != null:
		var numbers: Array = []
		for ph in locksmith.phones:
			numbers.append(ph["number"])
		hacker_view.set_phones(numbers)
	if is_runner:
		keypad = preload("res://scripts/keypad.gd").new()
		add_child(keypad)
		keypad.submitted.connect(_on_keypad_submitted)
		keypad.closed.connect(_on_keypad_closed)
		if not has_locksmith:
			keypad.notes = locksmith.notebook_text()
		var hint_layer := CanvasLayer.new()
		add_child(hint_layer)
		lock_hint.text = "Locked. Use the keypad next to the door."
		lock_hint.add_theme_font_size_override("font_size", 24)
		lock_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		lock_hint.offset_top = -130.0
		lock_hint.offset_bottom = -90.0
		lock_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lock_hint.modulate.a = 0.0
		hint_layer.add_child(lock_hint)
	if my_role == "Locksmith":
		var view := preload("res://scripts/locksmith_view.gd").new()
		room.left_vp.add_child(view)
		view.setup(locksmith)

# E on a locked door from the hall side: the code goes in at the keypad on the wall, not at the door
func _on_locked_attempt(_id: int) -> void:
	if not is_runner or won:
		return
	if _hint_tween != null:
		_hint_tween.kill()
	lock_hint.modulate.a = 1.0
	_hint_tween = create_tween()
	_hint_tween.tween_interval(1.5)
	_hint_tween.tween_property(lock_hint, "modulate:a", 0.0, 0.5)

# E on a wall keypad: opens the keypad screen
func _on_keypad_panel_used(id: int) -> void:
	if not is_runner or keypad == null or won or keypad.visible:
		return
	if not doors.has(id) or not doors[id].locked:
		return
	player_node.input_locked = true
	keypad.open(id, locksmith.worn.get(id, []))

# puts a keypad on the wall next to every locked door, on the hall side
func _make_keypad_panels() -> void:
	var PanelScript := preload("res://scripts/keypad_panel.gd")
	for cell in door_cells:
		var door = door_cells[cell]
		var id: int = door.door_id
		if not door_locked.get(id, true):
			continue
		var c: int = cell.x
		var r: int = cell.y
		var center: Vector3 = door_centers[id]
		var rd: Vector3 = door.room_dir
		var ns_wall: bool = not (_is_wall(c - 1, r) and _is_wall(c + 1, r))   # the wall runs north-south
		# the hall faces of the wall: [the step from the door cell into the hall, yaw of the keypad]
		var faces: Array = []
		if ns_wall:
			if rd.x >= 0.0:
				faces.append([Vector2i(-1, 0), -90.0])
			if rd.x <= 0.0:
				faces.append([Vector2i(1, 0), 90.0])
		else:
			if rd.z <= 0.0:
				faces.append([Vector2i(0, 1), 0.0])
			if rd.z >= 0.0:
				faces.append([Vector2i(0, -1), 180.0])
		for f in faces:
			var step: Vector2i = f[0]
			# the plaques hang on the south side of a north-south wall and the east side of an east-west wall,
			# so the keypad prefers the other side. It needs wall behind it and free floor in front of it.
			var pref := 1 if ns_wall else -1
			var chosen := 0
			for side in [pref, -pref]:
				var lat := Vector2i(0, side) if ns_wall else Vector2i(side, 0)
				if _is_wall(c + lat.x, r + lat.y) and not _is_wall(c + lat.x + step.x, r + lat.y + step.y):
					chosen = side
					break
			if chosen == 0:
				chosen = pref   # nothing fits, use the normal spot anyway
			var by_plaque := chosen != pref   # then it hangs lower and closer, under the plaque
			var off: float = (1.45 if by_plaque else 1.55) * chosen
			var lateral := Vector3(0, 0, off) if ns_wall else Vector3(off, 0, 0)
			var panel = PanelScript.new()
			panel.position = center + Vector3(step.x, 0, step.y) + lateral + Vector3(0, 0.85 if by_plaque else 1.2, 0)
			panel.rotation_degrees.y = f[1]
			add_child(panel)
			panel.build(id, locksmith.worn.get(id, []), true)
			panel.used.connect(_on_keypad_panel_used)
			if not keypad_panels.has(id):
				keypad_panels[id] = []
			keypad_panels[id].append(panel)

func _set_panel_lights(id: int, locked: bool) -> void:
	for p in keypad_panels.get(id, []):
		p.set_locked(locked)

func _on_keypad_closed() -> void:
	if player_node != null:
		player_node.input_locked = false

func _on_keypad_submitted(id: int, code: String) -> void:
	if multiplayer.is_server():
		_check_guess(id, code)
	else:
		Net.send_event("guess", float(id * 10000 + int(code)))

# host only: validates a code the Runner typed
func _check_guess(id: int, code: String) -> void:
	if won or not locksmith.codes.has(id):
		return
	if code == locksmith.codes[id]:
		_unlock_door(id)
		Net.send_event("unlock", float(id))
	else:
		add_alarm(1)
		if keypad != null:
			keypad.show_wrong()
		Net.send_event("badcode", float(id))

func _unlock_door(id: int) -> void:
	if doors.has(id):
		doors[id].locked = false
	_set_panel_lights(id, false)
	if is_runner and keypad != null and keypad.visible and keypad.door_id == id:
		keypad.close()
		if not doors[id].is_open:
			doors[id].interact(player_node.global_position)

func _make_plaques(pos: Vector3, room_name: String, color: Color, vertical_wall: bool) -> void:
	var text := room_name.replace(" ", "\n")
	if vertical_wall:
		_make_plaque(pos + Vector3(1.0, 1.7, -1.9), 90.0, text, color)
		_make_plaque(pos + Vector3(-1.0, 1.7, -1.9), -90.0, text, color)
	else:
		_make_plaque(pos + Vector3(1.9, 1.7, 1.0), 0.0, text, color)
		_make_plaque(pos + Vector3(1.9, 1.7, -1.0), 180.0, text, color)

func _make_plaque(p: Vector3, yaw: float, text: String, color: Color) -> void:
	var root := Node3D.new()
	root.position = p
	root.rotation_degrees.y = yaw
	add_child(root)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	var mesh := BoxMesh.new()
	mesh.size = Vector3(1.4, 0.8, 0.05)
	mesh.material = mat
	var plate := MeshInstance3D.new()
	plate.mesh = mesh
	plate.position.z = 0.025
	root.add_child(plate)
	var label := Label3D.new()
	label.text = text
	label.font_size = 56
	label.pixel_size = 0.005
	label.position.z = 0.06
	root.add_child(label)

# host only: the guard walked out of a room. Close the door and lock it again.
func secure_door(id: int) -> void:
	if not doors.has(id):
		return
	var door = doors[id]
	if door.is_open:
		door.interact(door.global_position, true)   # swings it shut and syncs to everyone
	_relock(id)
	Net.send_event("relock", float(id))

func _relock(id: int) -> void:
	if doors.has(id):
		doors[id].locked = door_locked.get(id, true)
	_set_panel_lights(id, door_locked.get(id, true))

# the door model is shorter than the wall: fill the space above it with a solid block
func _make_lintel(pos: Vector3, leaf_h: float) -> void:
	var h := WALL_HEIGHT - leaf_h
	if h <= 0.01:
		return
	var mesh := BoxMesh.new()
	mesh.size = Vector3(CELL, h, CELL)
	mesh.material = wall_mesh.material
	var shape := BoxShape3D.new()
	shape.size = mesh.size
	var body := StaticBody3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(mi)
	body.add_child(cs)
	body.position = pos + Vector3(0, leaf_h + h / 2.0, 0)
	add_child(body)

# reads the level file: the map, doors, cameras, guard route, time limit and documents
func _load_level() -> void:
	var path: String = Net.LEVEL_FILES[Net.level_index % Net.LEVEL_FILES.size()]
	var script: Script = load(path)
	level = script.get_script_constant_map()
	MAP = level["MAP"]
	DOOR_INFO = level["DOORS"]
	CAM_FACING = level["CAM_FACING"]
	HEIST_TIME = level["TIME_LIMIT"]

# ---------- the Hacker's abilities (the host does the work) ----------
# ability 1 = Lights Out (5 s), 3 = Ring Phone (target = the number's place in the phone list).
# Opening or holding a door needs the door's code: see request_door_code.
func request_hack(ability: int, target: int) -> void:
	if multiplayer.is_server():
		_do_hack(ability, target)
	else:
		Net.send_event("hack", float(ability * 100 + target))

func _do_hack(ability: int, target: int) -> void:
	if won:
		return
	match ability:
		1:
			if lights_on:
				set_lights(false)
				Net.send_event("lights", 0.0)
				get_tree().create_timer(BLACKOUT_TIME).timeout.connect(_end_blackout)
		3:
			if target >= 0 and target < locksmith.phones.size():
				var rid: int = locksmith.phones[target]["room"]
				if door_centers.has(rid):
					_ring_sound(rid)
					Net.send_event("ring", float(rid))
					rush_nearest(door_centers[rid] + doors[rid].room_dir * 6.0)   # the nearest free guard goes to check the room

# mode 1 = open the door, 2 = hold it shut. A wrong code adds an alarm point, like at the keypad.
func request_door_code(mode: int, door_id: int, code: String) -> void:
	if multiplayer.is_server():
		_do_door_code(mode, door_id, code)
	else:
		Net.send_event("doorcode", float((mode * 100 + door_id) * 10000 + int(code)))

func _do_door_code(mode: int, id: int, code: String) -> void:
	if won or not doors.has(id) or not locksmith.codes.has(id):
		hack_result.emit(false)
		Net.send_event("hackres", 0.0)
		return
	var ok: bool = code == locksmith.codes[id]
	hack_result.emit(ok)
	Net.send_event("hackres", 1.0 if ok else 0.0)
	if not ok:
		add_alarm(1)
		return
	var door = doors[id]
	if mode == 1:
		door.locked = false
		if not door.is_open:
			# from the hall side, so it swings into the room
			door.interact(door_centers[id] - door.room_dir * 2.0, true)
		_unlock_door(id)
		Net.send_event("unlock", float(id))
	else:
		if door.is_open:
			door.interact(door_centers[id] - door.room_dir * 2.0, true)   # swing it shut first
		door.hold(HOLD_TIME)
		Net.send_event("hold", float(id))

# ---------- the phone: it rings in a room (everybody hears it in 3D, the Runner too) ----------
func _ring_sound(room_id: int) -> void:
	if not door_centers.has(room_id):
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = _ring_stream()
	p.unit_size = 6.0
	p.max_distance = 40.0
	add_child(p)
	p.global_position = door_centers[room_id] + doors[room_id].room_dir * 4.0 + Vector3(0, 1.0, 0)
	p.play()
	get_tree().create_timer(6.2).timeout.connect(p.queue_free)

# builds the ring tone in code: two tones, ring-ring, a pause, three times
func _ring_stream() -> AudioStreamWAV:
	if ring_stream != null:
		return ring_stream
	var rate := 16000
	var cycle := [[0.4, true], [0.2, false], [0.4, true], [1.0, false]]
	var total := 0
	for seg in cycle:
		total += int(seg[0] * rate)
	var data := PackedByteArray()
	data.resize(total * 3 * 2)
	var idx := 0
	for rep in 3:
		for seg in cycle:
			var n := int(seg[0] * rate)
			for i in n:
				var v := 0.0
				if seg[1]:
					var t := float(i) / rate
					var fade := minf(minf(i / 200.0, (n - i) / 200.0), 1.0)
					v = (sin(TAU * 440.0 * t) + sin(TAU * 480.0 * t)) * 0.2 * fade
				data.encode_s16(idx * 2, int(v * 32767.0))
				idx += 1
	var st := AudioStreamWAV.new()
	st.format = AudioStreamWAV.FORMAT_16_BITS
	st.mix_rate = rate
	st.stereo = false
	st.data = data
	ring_stream = st
	return st

# ---------- the guard radio ----------
# kind 1 camera spotted him, 2 camera tampered, 3 a guard sees him, 4 a guard heard a noise, 5 a guard lost him, 6 a guard saw him hide
func radio(kind: int, who: int, param: int) -> void:
	if not multiplayer.is_server() or won:
		return
	var key := kind * 1000 + who
	var now := Time.get_ticks_msec() / 1000.0
	if radio_last.has(key) and now - radio_last[key] < RADIO_COOLDOWN:
		return
	radio_last[key] = now
	var code := kind * 10000 + clampi(who, 0, 99) * 100 + clampi(param, 0, 99)
	Net.send_event("radio", float(code))
	_on_radio(code)

func _on_radio(code: int) -> void:
	radio_message.emit(radio_text(code / 10000, (code / 100) % 100, code % 100), clock)

func radio_text(kind: int, who: int, param: int) -> String:
	var where := "the " + _room_label(param)
	match kind:
		1: return "Control: intruder spotted on cam %d!" % who
		2: return "Control: cam %d feed looks wrong, somebody has tampered with it." % who
		3: return "Guard %d: I think I see someone near %s!" % [who, where]
		4: return "Guard %d: heard something near %s, going to check." % [who, where]
		5: return "Guard %d: lost him! Searching near %s." % [who, where]
		6: return "Guard %d: someone is hiding near %s, checking the boxes." % [who, where]
	return "Guard %d: ..." % who

func _room_label(door_id: int) -> String:
	var n: String = door_rooms.get(door_id, "hallway")
	return n if n.length() <= 3 else n.to_lower()

# the door nearest to a spot: "near the HR"
func nearest_door_id(pos: Vector3) -> int:
	var best := -1
	var best_d := INF
	for id in door_rooms:
		if door_centers.has(id):
			var d: float = door_centers[id].distance_to(Vector3(pos.x, 0.0, pos.z))
			if d < best_d:
				best_d = d
				best = id
	return best

func _end_blackout() -> void:
	if won or lights_on:
		return
	set_lights(true)
	Net.send_event("lights", 1.0)
