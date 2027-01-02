extends Node3D

const DoorScript := preload("res://scripts/door.gd")
const DOOR_MODEL_PATH := "res://assets/office_door.glb"
const TargetScript := preload("res://scripts/target.gd")
const Outline := preload("res://scripts/outline.gd")
const Prox := preload("res://scripts/proximity.gd")
const RoomScript := preload("res://scripts/handler_room.gd")
const CarryScript := preload("res://scripts/carry.gd")
const CARD_AIM_RANGE := 3.0     # a keycard gets its outline when you look at it from this close
const HidingBoxScript := preload("res://scripts/hiding_box.gd")
const PropsScript := preload("res://scripts/props.gd")
const ScalingScript := preload("res://scripts/heist_scaling.gd")
const SessionScript := preload("res://scripts/session.gd")
const ElevatorScript := preload("res://scripts/elevator.gd")
# Preparation time: the Runner starts inside the elevator with the doors closed, the Handlers study their maps, cameras and documents.
# Nothing moves (clock, guards, events) until the doors open. A level can set its own  const PREP_TIME := 45.0
const PREP_TIME := 30.0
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
const OfficeStyle := preload("res://scripts/office_style.gd")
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
var has_decoy := false                 # the Runner carries a fake treasure (escaping with only that fails the heist)
var decoys: Array = []                 # the fake treasures lying about in some rooms (nodes, same index on every machine)
var prepping := true                   # the doors are closed, nothing has started yet
var prep_left := PREP_TIME
var elevator: Node3D = null
var _prep_shown := -1
var _props_used: Array = []
var won := false
var sabotage: Node
const AUTO_SHOP := 10.0      # seconds after the heist ends before everybody is taken to the shop (the host can skip with R)
var _shop_timer: Timer
const Items := preload("res://scripts/items.gd")
const InventoryHud := preload("res://scripts/inventory_hud.gd")
var inventory: Control       # (Runner) the three item slots
var smoke_left := 0.0        # > 0: the guards can't see him
var lozenge_left := 0.0      # (Runner) > 0: his voice doesn't alert them
const HELD_AT := Vector3(0.3, -0.26, -0.6)   # where the hand is, seen from his eyes
var held_item := -1          # Items.LIST index in the Runner's hand, -1 = nothing
var _held_node: Node3D
var _held_shown := -1
var _held_hand: Node3D       # (Runner) the hand he sees
var _outlined: Variant    # the pickup with the white outline
var _at_handler := {}     # (Runner) peer id -> {"pos", "desk"}: where each Handler is, for the desk mics
var _dead_mics := {}      # (Runner) sabotaged Handler number -> the desk whose mic is unplugged
var gates: Node          # the laser gates (gates.gd)
var carry: Node3D        # things to pick up and throw (carry.gd). None are placed yet: carry.add_item(...) adds one
var door_lock := {}      # door id -> "green" / "blue" (only the locked doors)
var cards := {}          # lock colour -> the keycard lying in the building (gone once picked up)
var held_cards := {}     # lock colour -> true: the Runner carries it
var card_label: Label = null
var _card_asked := {}
var elapsed := 0.0
var objective_label := Label.new()
var win_label := Label.new()
var clock := 0.0
var blueprint = null
const ALARM_MAX := 10
var alarm := 0
var alarm_label := Label.new()
const LIGHT_AMBIENT := 0.85
const ROOM_ORIGIN := Vector3(300.0, 0.0, 300.0)   # the Handlers' room, far from the building
const BLACKOUT_TIME := 5.0    # how long the Hacker's Lights Out lasts
const HOLD_TIME := 3.0        # how long the Hacker can hold a door shut (needs the door's code)
const RADIO_COOLDOWN := 4.0   # the same guard doesn't repeat the same radio message more often than this (seconds)

signal radio_message(text: String, at: float)   # a line on the guard radio (the Hacker's log listens to this)
signal hack_result(ok: bool)                    # the Hacker typed a door code: right or wrong

const LIGHT_SUN := 0.3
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
var rocks_left := 0                   # the Runner's throwable rocks (only without an Eyes player): G throws one at the camera he looks at
var rock_label: Label = null
var _rock_msg_t := 0.0
var notebook_panel: Control = null   # the Runner's notebook (only without a Locksmith): N opens and closes it, any time
var door_rooms := {}
var keypad_panels := {}   # door id -> the keypad on the wall next to it
var lock_hint := Label.new()
var _hint_tween: Tween = null
var door_locked := {}   # door id -> true if it needs a code (level file: "locked": false makes a plain door)
var room = null
var door_centers := {}
var has_locksmith := false
var has_eyes := false
var heist_rng := RandomNumberGenerator.new()   # the random parts of a heist (which boxes and furniture, the guards' routes): same on every machine
var player_count := 1
var guard_speed_mult := 1.0

func _ready() -> void:
	_load_level()
	if Net.heist_seed == 0:
		heist_rng.randomize()
	else:
		heist_rng.seed = Net.heist_seed + 1313
	player_count = maxi(Net.roles.size(), 1)
	prep_left = float(level.get("PREP_TIME", PREP_TIME))
	has_eyes = Net.roles.values().has(Net.HANDLER)   # (every Handler can sit at the Eyes computer)
	my_role = Net.roles.get(multiplayer.get_unique_id(), "Runner")
	is_runner = my_role == "Runner"

	var wall_mat := OfficeStyle.wall_material()   # the look of the buildings: scripts/office_style.gd
	floor_mat = OfficeStyle.floor_material()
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
		room.setup()

	if is_runner:
		var mic_hud := preload("res://scripts/mic_hud.gd").new()
		add_child(mic_hud)
	
	if not is_runner and ghost != null:
		# the Runner's grainy feed: one picture, shown on the second monitor of the desks
		var feed := preload("res://scripts/feed_view.gd").new()
		room.right_vp.add_child(feed)
		if SessionScript.is_active(Net.session):
			feed.level = SessionScript.feed_quality(Net.session)   # the bodycam the team bought in the shop
		feed.setup(ghost.camera)

	if not is_runner:
		var rooms_list: Array = []
		for id in door_rooms:
			if door_locked.get(id, true):   # only the doors that have a keypad
				rooms_list.append({"id": id, "name": door_rooms[id]})
		var hv := preload("res://scripts/hacker_view.gd").new()
		room.desk_vp["Hacker"].add_child(hv)
		hv.setup(self, rooms_list)
		hacker_view = hv
		room.add_view("Hacker", hv)


	_spawn_guard()
	_setup_locks()
	cam_system = preload("res://scripts/cam_system.gd").new()
	add_child(cam_system)
	var facing: Array = CAM_FACING.duplicate()
	facing.resize(cam_cells.size())
	for rc in level.get("ROOM_CAMS", []):
		facing.append(rc["facing"])
		cam_cells[cam_cells.size() + 1] = rc["cell"]
	cam_system.setup(self, cam_cells, facing, multiplayer.is_server(), WALL_HEIGHT)
	gates = preload("res://scripts/gates.gd").new()
	add_child(gates)
	gates.setup(self)
	_make_cards()
	carry = preload("res://scripts/carry.gd").new()
	add_child(carry)
	carry.setup("world")
	if not is_runner:
		var bp_layer := CanvasLayer.new()
		room.desk_vp["Navigator"].add_child(bp_layer)
		blueprint = preload("res://scripts/blueprint.gd").new()
		bp_layer.add_child(blueprint)
		blueprint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var plan_rng := RandomNumberGenerator.new()   # the same turn and mirroring on every Handler's machine
		plan_rng.seed = Net.heist_seed + 71
		blueprint.setup(MAP, plan_rng.randi() % 4, plan_rng.randi() % 2 == 0, _find_cell("T"), plan_rng.randi())
		blueprint.set_cameras(cam_cells, facing)   # where the numbered cameras are
		var locks := {}
		for cell in DOOR_INFO:
			if DOOR_INFO[cell].has("lock"):
				locks[cell] = DOOR_INFO[cell]["lock"]
		blueprint.set_marks(level.get("GATES", []), locks)
		room.add_view("Navigator", bp_layer)
	if not is_runner:
		var eyes := preload("res://scripts/eyes_view.gd").new()
		room.desk_vp["Eyes"].add_child(eyes)
		eyes.setup(cam_system, gates)
		room.add_view("Eyes", eyes)
	Net.guard_state.connect(_on_guard_state)
	if is_runner:
		Mic.loud_started.connect(_on_loud)
	Net.door_state.connect(_on_remote_door)
	Net.runner_state.connect(_on_runner_state)
	Net.event_received.connect(_on_event)
	Net.session_changed.connect(_refresh_end_label)
	Net.phone_frame.connect(_on_phone_frame)
	if player_node != null or room != null:
		var layer := CanvasLayer.new()
		add_child(layer)
		inventory = InventoryHud.new()
		layer.add_child(inventory)
		if is_runner:
			player_node.click_hook = use_click
		else:
			room.item_click = use_handler
	var voice := get_node_or_null("/root/Net/Voice")
	if is_runner and voice != null:
		voice.placer = _voice_gain
		Net.handler_pose.connect(_on_handler_at)
	sabotage = preload("res://scripts/sabotage.gd").new()   # random sabotage events + the replay log (phase 9)
	add_child(sabotage)
	sabotage.setup(self, room, my_role, float(level.get("EVENT_RATE", 1.0)) * SessionScript.event_rate_factor(Net.session))

func _process(delta: float) -> void:
	_show_held.call_deferred()   # (after the character has animated its hands)
	_process_cards()
	_process_carry(delta)
	_outlined = Outline.move(_outlined, _aimed_pickup())
	_update_items(delta)
	if _rock_msg_t > 0.0:
		_rock_msg_t -= delta
		if _rock_msg_t <= 0.0:
			_update_rock_label()
	if not won:
		if is_runner and player_node != null:
			runner_pos = player_node.global_position
			runner_light = player_node.flashlight.visible
		if prepping:
			_update_prep(delta)   # nothing runs before the doors open: no clock, no guards, no events
		else:
			clock += delta
			if is_runner:
				elapsed += delta
		if room != null:
			room.set_time_left(maxf(HEIST_TIME - clock, 0.0))   # the clock on the desk
		if not prepping and clock >= HEIST_TIME and Net.is_online() and multiplayer.is_server():
			_show_lose("Time ran out!")
			Net.send_event("timeout", 0.0)
			
	if ghost != null:
		var t := clampf(delta * 25.0, 0.0, 1.0)
		ghost.position = ghost.position.lerp(ghost_pos, t)
		ghost.rotation.y = lerp_angle(ghost.rotation.y, ghost_yaw, t)
		var head: Node3D = ghost.get_node("Head")
		head.rotation.x = lerpf(head.rotation.x, ghost_pitch, t)
		
func _unhandled_input(event: InputEvent) -> void:
	# right click = throw, the same as the throw key
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if is_runner and player_node != null and not player_node.input_locked and player_node.stance != player_node.Stance.STUMBLE:
			if carry != null and carry.mine() >= 0:
				carry.throw(player_node.camera)
			elif rock_label != null and not won and not prepping and rocks_left > 0:
				_throw_rock()
		return
	if is_runner and carry != null and carry.mine() >= 0 and Keys.pressed(event, "rock") and not event.is_echo() and event.is_pressed():
		carry.throw(player_node.camera)
		return
	# G: throw a rock (it knocks the guard you are looking at out for a few seconds)
	if event is InputEventKey and event.pressed and not event.echo and Keys.pressed(event, "rock"):
		if is_runner and rock_label != null and not won and not prepping and rocks_left > 0 and not (keypad != null and keypad.visible):
			_throw_rock()
	# the notebook: N opens / closes it whenever the Runner wants (not only at a keypad)
	if notebook_panel != null and event is InputEventKey and event.pressed and not event.echo and Keys.pressed(event, "notebook"):
		if not won and not (keypad != null and keypad.visible):
			notebook_panel.visible = not notebook_panel.visible
	if won and event is InputEventKey and event.pressed and not event.echo:
		if Keys.pressed(event, "again"):
			if Net.is_online():
				if SessionScript.is_active(Net.session):
					if _shop_timer != null:
						_shop_timer.stop()
					Net.goto_shop()   # the shop, then back to the waiting room
				else:
					Net.return_to_lobby()
			else:
				Net.goto_scene(get_tree().current_scene.scene_file_path)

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
					_make_elevator_room(c, r, pos)
				"E": _make_elevator_tile(pos)   # fake elevator: looks like the start, does nothing
				"T": _make_target(pos)
				"l": _make_light_panel(pos)
				"1", "2", "3", "4", "5", "6", "7", "8": cam_cells[int(row[c])] = Vector2i(c, r)
	_make_hiding_boxes()
	_props_used = ScalingScript.pick_props(level.get("PROPS", []), float(level.get("PROPS_KEEP", ScalingScript.PROPS_KEEP)), heist_rng)
	PropsScript.build_level(self, _props_used, MAP, CELL)   # wardrobes, water dispensers, mops... (see props.gd)
	_make_decoys()

# ---------- hiding boxes ----------
func _make_hiding_boxes() -> void:
	var spots := ScalingScript.pick_subset(level.get("HIDING_SPOTS", []), float(level.get("HIDING_KEEP", ScalingScript.HIDING_KEEP)), ScalingScript.HIDING_MIN, heist_rng)
	for spot in spots:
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
	# a guard who saw it arrests him; otherwise (a camera saw it) the nearest guard goes
	var seer: Node = null
	var seer_d := INF
	for g in guards:
		var d: float = g.global_position.distance_to(runner_pos)
		if g.sees_runner_now() and d < seer_d:
			seer = g
			seer_d = d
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
	var sign_text: String = info["room"]
	if info.has("lock"):
		sign_text += " " + ("■GREEN" if info["lock"] == "green" else "▲BLUE")
	_make_plaques(pos, sign_text, info["color"], not (_is_wall(c - 1, r) and _is_wall(c + 1, r)))
	door.door_id = door_count
	doors[door_count] = door
	if door_locked[door_count] and info.has("lock"):
		door_lock[door_count] = info["lock"]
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
			p.rig.set_face_owner(runner_id)                  # ...with his own face (the mouth moves when he whispers, red when he is loud)
		ghost_pos = p.position
		ghost_yaw = p.rotation.y
		ghost_pitch = 0.0

# the Runner's elevator: a little room with doors that stay closed during the preparation time
func _make_elevator_room(c: int, r: int, pos: Vector3) -> void:
	var yaw := deg_to_rad(_start_yaw(c, r))
	elevator = ElevatorScript.new()
	add_child(elevator)
	elevator.setup(pos, Vector3(-sin(yaw), 0.0, -cos(yaw)), CELL, WALL_HEIGHT)

func _end_prep() -> void:
	if not prepping:
		return
	prepping = false
	if elevator != null:
		elevator.open_doors()
	_update_objective()

func _update_prep(delta: float) -> void:
	prep_left -= delta
	if elevator != null:
		elevator.set_countdown(prep_left)
	var shown := ceili(maxf(prep_left, 0.0))
	if shown != _prep_shown:
		_prep_shown = shown
		_update_objective()
	if prep_left <= 0.0 and multiplayer.is_server():
		Net.send_event("doors_open", 0.0)
		_end_prep()
	elif prep_left < -4.0:
		_end_prep()   # (the host's message got lost)

# ---------- the fake treasures ----------
# Some rooms get a fake treasure that looks exactly like the real one. Picking one up changes nothing you can see, but escaping with
# only fakes fails the heist. The plan (the Navigator) is the only thing that says where the real one is.
func _make_decoys() -> void:
	var rows := MAP.size()
	var cols: int = MAP[0].length()
	var comp := {}
	var comps: Array = []
	for r in rows:
		for c in cols:
			var cell := Vector2i(c, r)
			if comp.has(cell) or _is_wall_or_door(c, r):
				continue
			var id := comps.size()
			var cells: Array = []
			var stack: Array = [cell]
			comp[cell] = id
			while not stack.is_empty():
				var cur: Vector2i = stack.pop_back()
				cells.append(cur)
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var n: Vector2i = cur + d
					if n.x < 0 or n.y < 0 or n.x >= cols or n.y >= rows or comp.has(n) or _is_wall_or_door(n.x, n.y):
						continue
					comp[n] = id
					stack.append(n)
			comps.append(cells)
	var skip := {}
	for ch in ["P", "T"]:
		var cc := _find_cell(ch)
		if comp.has(cc):
			skip[comp[cc]] = true
	var rooms: Array = []
	for i in comps.size():
		if skip.has(i):
			continue
		var minx := 9999
		var maxx := -1
		var miny := 9999
		var maxy := -1
		for cell in comps[i]:
			minx = mini(minx, cell.x)
			maxx = maxi(maxx, cell.x)
			miny = mini(miny, cell.y)
			maxy = maxi(maxy, cell.y)
		if comps[i].size() >= 4 and mini(maxx - minx + 1, maxy - miny + 1) >= 2:   # a room, not a hallway
			rooms.append(i)
	var want := mini(int(level.get("DECOY_COUNT", clampi(rooms.size() / 2, 2, 4))), rooms.size())
	ScalingScript._shuffle(rooms, heist_rng)
	var taken: Array = []   # cells where something already stands
	for spot in level.get("HIDING_SPOTS", []):
		taken.append(spot["cell"])
	for spec in _props_used:
		if spec.has("cell"):
			taken.append(spec["cell"])
	for r in rows:
		for c in cols:
			if MAP[r][c] == "D":
				taken.append(Vector2i(c, r))
	for k in want:
		var cands: Array = []
		for cell in comps[rooms[k]]:
			if MAP[cell.y][cell.x] != ".":
				continue
			var ok := true
			for t in taken:
				if maxi(absi(t.x - cell.x), absi(t.y - cell.y)) < 2:
					ok = false
					break
			if ok:
				cands.append(cell)
		if cands.is_empty():
			continue
		var cell: Vector2i = cands[heist_rng.randi_range(0, cands.size() - 1)]
		var body = _make_treasure(Vector3((cell.x + 0.5) * CELL, 0.0, (cell.y + 0.5) * CELL))
		var idx := decoys.size()
		body.grabbed.connect(_on_decoy_grabbed.bind(idx))
		decoys.append(body)
		add_child(body)

func _is_wall_or_door(c: int, r: int) -> bool:
	return MAP[r][c] == "#" or MAP[r][c] == "D"

func _on_decoy_grabbed(idx: int) -> void:
	has_decoy = true
	_update_objective()
	Net.send_event("decoy", float(idx))   # the others only see it disappear: they cannot tell it was a fake

func _make_target(pos: Vector3) -> void:
	var body = _make_treasure(pos)
	body.grabbed.connect(_on_target_grabbed)
	target_body = body
	add_child(body)

# the yellow cube (the real treasure and the fakes look exactly the same)
func _make_treasure(pos: Vector3) -> Node:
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
	return body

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
	if room != null:   # out of the way while a Handler is using a screen
		objective_label.visible = not won and (room.mode == room.Mode.SEATED or room.mode == room.Mode.WALK)
	if prepping:
		var secs := ceili(maxf(prep_left, 0.0))
		if is_runner:
			objective_label.text = "Wait in the elevator: the doors open in %d s.\nYour team is studying the building." % secs
		else:
			objective_label.text = "Doors open in %d s. Study your screens and make a plan!\nYou are the %s." % [secs, my_role]
		return
	if not is_runner:
		objective_label.text = "You are a Handler. Use whichever computer your Runner needs."
	elif has_target or has_decoy:
		objective_label.text = "Got it! Get back to the green tile."
	else:
		objective_label.text = "Find the yellow cube. Click it to grab."

var _end_head := ""   # the title of the end screen (the hint, the session money and the replay are added by _refresh_end_label)

func _show_win(time_taken: float) -> void:
	won = true
	objective_label.visible = false
	_end_head = "HEIST COMPLETE!\nTime: %.1f s   Alarms: %d/%d" % [time_taken, alarm, ALARM_MAX]
	if multiplayer.is_server():
		Net.session_settle(true, HEIST_TIME - clock, alarm)   # phase 11: pay the team
	_refresh_end_label()
	win_label.visible = true

# the end screen: title, (in a session: the money), what to press, and the replay of the sabotage events
func _refresh_end_label() -> void:
	if not won or _end_head == "":
		return
	var hint := "Press %s to play again" % Keys.label("again")
	if Net.is_online():
		if SessionScript.is_active(Net.session):
			hint = "Off to the shop...  (host: %s to go now)" % Keys.label("again") if multiplayer.is_server() else "Off to the shop..."
			if multiplayer.is_server() and _shop_timer == null:
				_shop_timer = Timer.new()
				_shop_timer.one_shot = true
				add_child(_shop_timer)
				_shop_timer.timeout.connect(Net.goto_shop)
				_shop_timer.start(AUTO_SHOP)
		else:
			hint = "Host: press %s to return to the lobby" % Keys.label("again") if multiplayer.is_server() else "Waiting for the host..."
	win_label.text = "%s%s\n\n%s" % [_end_head, SessionScript.result_text(Net.session), hint]
	if sabotage != null:
		win_label.text += sabotage.replay_text()

# ---------- local events (Runner) ----------
func _on_door_changed(id: int, open: bool, side: float) -> void:
	Net.send_door(id, open, side)

func _on_target_grabbed() -> void:
	has_target = true
	_update_objective()
	Net.send_event("grabbed", 0.0)

func _on_escape_entered(body: Node3D) -> void:
	if not is_runner or won or prepping or not body is CharacterBody3D:
		return
	if has_target:
		_show_win(elapsed)
		Net.send_event("won", elapsed)
	elif has_decoy:
		_show_lose("It was a fake! You escaped without the real treasure.")
		Net.send_event("fake", 0.0)

# ---------- remote events (everyone else) ----------
func _on_remote_door(id: int, open: bool, side: float) -> void:
	if doors.has(id):
		doors[id].set_state(open, side)

# a picture of somebody's phone screen arrived: if it is the Runner's, his copy shows it
func _on_phone_frame(id: int, bytes: PackedByteArray) -> void:
	if ghost == null or Net.roles.get(id, "") != "Runner":
		return
	var img := Image.new()
	if img.load_jpg_from_buffer(bytes) == OK:
		ghost.set_phone_screen(img)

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
		"doors_open":
			_end_prep()
		"decoy":
			var di := int(value)
			if di >= 0 and di < decoys.size() and is_instance_valid(decoys[di]):
				decoys[di].queue_free()
		"hold_item":
			held_item = int(value)
		"use_item":
			_item_effect(int(value))
		"dartguard":
			var dg := int(value)
			if multiplayer.is_server() and dg >= 0 and dg < guards.size():
				guards[dg].knock_out(guards[dg].DART_TIME)
		"rockguard":
			var rg := int(value)
			if multiplayer.is_server() and rg >= 0 and rg < guards.size():
				guards[rg].knock_out()
		"fake":
			_show_lose("It was a fake! The Runner escaped without the real treasure.")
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
		"gate":
			if gates != null:
				gates.apply_state(value)
		"gatereq":
			if gates != null:
				gates.handle_request(int(value))
		"gatehit":
			_noise_at_gate(int(value))
		"card":
			if multiplayer.is_server():
				_take_card(int(value))
		"gotcard":
			_card_taken(int(value))
		"cardopen":
			if multiplayer.is_server():
				_open_with_card(int(value))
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
			_wrong_beep(int(value))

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
	_end_head = "HEIST FAILED\n%s" % reason
	if multiplayer.is_server():
		Net.session_settle(false, 0.0, alarm)   # phase 11: a failed heist still pays a little
	_refresh_end_label()
	win_label.visible = true

# every guard has his own patrol route. A level lists them in GUARD_ROUTES (an array of routes, one per guard);
# a level with only GUARD_WAYPOINTS has a single guard.
func _spawn_guard() -> void:
	# phase 10: how many guards and how fast depends on the number of players; their routes change every heist
	var base_routes: Array = level.get("GUARD_ROUTES", [])
	if base_routes.is_empty():
		base_routes = [level["GUARD_WAYPOINTS"]]
	var sc := ScalingScript.settings(player_count, level)
	guard_speed_mult = float(sc["speed"]) * SessionScript.guard_speed_factor(Net.session)
	var routes := ScalingScript.make_routes(base_routes, int(sc["guards"]), _find_cell("P"), heist_rng)
	for i in routes.size():
		var g = preload("res://scripts/guard.gd").new()
		add_child(g)
		g.speed_mult = guard_speed_mult
		g.setup(self, MAP, door_cells, routes[i], multiplayer.is_server(), i)
		guards.append(g)
	print("Heist: %d player(s) -> %d guard(s), speed x%.2f, Eyes %s" % [player_count, guards.size(), guard_speed_mult, "present" if has_eyes else "missing (the Runner sees nearby lasers himself)"])

func _on_guard_state(id: int, pos: Vector3, yaw: float, state: int) -> void:
	if id >= 0 and id < guards.size():
		guards[id].set_net_state(pos, yaw, state)

func _on_loud() -> void:
	if lozenge_left > 0.0:
		return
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
	Net.session_lose_runner()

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
	env.ambient_light_color = OfficeStyle.AMBIENT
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
	var mat := OfficeStyle.ceiling_material()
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
	has_locksmith = true   # (no notebook any more: a Runner on his own finds the keycards)
	locksmith = preload("res://scripts/locksmith_data.gd").new()
	var coded_rooms := {}   # only the doors that really have a code
	for id in door_rooms:
		if door_locked.get(id, true):
			coded_rooms[id] = door_rooms[id]
	locksmith.generate(Net.heist_seed, coded_rooms, level, door_lock)
	for id in coded_rooms:
		locksmith.colors[id] = doors[id].door_color
	for id in coded_rooms:
		doors[id].locked_attempt.connect(_try_card)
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
			_make_notebook()
		var cs = preload("res://scripts/cam_system.gd")
		rocks_left = cs.ROCKS_WITH_EYES if has_eyes else cs.ROCKS_START
		_make_rock_hud()
		var hint_layer := CanvasLayer.new()
		add_child(hint_layer)
		lock_hint.text = "Locked. Find a keycard of this colour, or enter the code at the keypad."
		lock_hint.add_theme_font_size_override("font_size", 24)
		lock_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		lock_hint.offset_top = -130.0
		lock_hint.offset_bottom = -90.0
		lock_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lock_hint.modulate.a = 0.0
		hint_layer.add_child(lock_hint)
	if not is_runner:
		var view := preload("res://scripts/locksmith_view.gd").new()
		room.desk_vp["Locksmith"].add_child(view)
		view.setup(locksmith)
		room.add_view("Locksmith", view)

# The Runner's notebook (when nobody plays the Locksmith): the door codes with half of every number smudged. It opens with N at any time,
# and also shows at the keypad as before.
func _make_notebook() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 15
	add_child(layer)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1.0, 0.96, 0.8, 0.94)
	style.border_color = Color(0.55, 0.35, 0.15)
	style.set_border_width_all(3)
	style.set_corner_radius_all(0)
	style.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", style)
	panel.position = Vector2(24, 110)
	panel.custom_minimum_size = Vector2(420, 0)
	var lbl := Label.new()
	lbl.text = locksmith.notebook_text()
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_font_size_override("font_size", 18)
	lbl.add_theme_color_override("font_color", Color(0.2, 0.12, 0.05))
	panel.add_child(lbl)
	panel.visible = false
	layer.add_child(panel)
	notebook_panel = panel
	var hint := Label.new()
	Keys.live(hint, func(): return "%s: notebook" % Keys.label("notebook"))
	hint.add_theme_font_size_override("font_size", 16)
	hint.modulate = Color(1, 1, 1, 0.6)
	hint.position = Vector2(24, 80)
	layer.add_child(hint)

# ---------- rocks ----------
func _make_rock_hud() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 15
	add_child(layer)
	rock_label = Label.new()
	rock_label.add_theme_font_size_override("font_size", 16)
	rock_label.modulate = Color(1, 1, 1, 0.7)
	rock_label.position = Vector2(24, 54)
	layer.add_child(rock_label)
	_update_rock_label()

func _update_rock_label(msg := "") -> void:
	if rock_label == null:
		return
	rock_label.text = msg if msg != "" else "Right click: throw a rock at a guard (%d left)" % rocks_left
	rock_label.modulate = Color(1.0, 0.8, 0.3, 1.0) if msg != "" else Color(1, 1, 1, 0.7)
	_rock_msg_t = 2.5 if msg != "" else 0.0

# The rock flies at the camera nearest to the middle of the screen (a wide cone, so it is easy to hit), if nothing is in the way.
func _throw_rock() -> void:
	rocks_left -= 1
	var cam: Camera3D = player_node.camera
	var origin := cam.global_position
	var fwd := -cam.global_transform.basis.z
	var space := get_world_3d().direct_space_state
	var best_guard := -1
	var best_dot: float = cam_system.ROCK_CONE_COS
	for gi in guards.size():   # guards are targets too: the one nearest to the middle of the screen
		var g = guards[gi]
		if g.state == g.State.KNOCKED:
			continue
		var gp: Vector3 = g.global_position + Vector3(0, 1.4, 0)
		var gto := gp - origin
		var gd := gto.length()
		if gd > cam_system.ROCK_RANGE or gd < 0.5:
			continue
		var gdot := fwd.dot(gto / gd)
		if gdot < best_dot:
			continue
		var gq := PhysicsRayQueryParameters3D.create(origin, gp - gto / gd * 0.3, 1, [player_node.get_rid()])
		if not space.intersect_ray(gq).is_empty():
			continue
		best_guard = gi
		best_dot = gdot
	var target: Vector3
	if best_guard >= 0:
		target = guards[best_guard].global_position + Vector3(0, 1.4, 0)
	else:
		var q2 := PhysicsRayQueryParameters3D.create(origin, origin + fwd * 14.0, 1, [player_node.get_rid()])
		var hit := space.intersect_ray(q2)
		target = hit["position"] if not hit.is_empty() else origin + fwd * 14.0
	var rock := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.07
	sm.height = 0.14
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.45, 0.43, 0.4)
	sm.material = mat
	rock.mesh = sm
	add_child(rock)
	rock.global_position = origin + fwd * 0.5 + Vector3(0, -0.25, 0)
	var flight := maxf(origin.distance_to(target) / cam_system.ROCK_SPEED, 0.15)
	var tw := create_tween()
	tw.tween_property(rock, "global_position", target, flight)
	tw.tween_callback(func():
		rock.queue_free()
		if best_guard >= 0:
			if multiplayer.is_server():
				guards[best_guard].knock_out()
			else:
				Net.send_event("rockguard", float(best_guard))
			_update_rock_label("Hit guard %d! He is out cold for %d s." % [best_guard + 1, int(guards[best_guard].KNOCK_TIME)])
		else:
			_update_rock_label("Missed. %d rock(s) left." % rocks_left))
	if best_guard < 0:
		_update_rock_label()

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
	if held_cards.has(door_lock.get(id, "")):
		_try_card(id)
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
		if keypad != null:
			keypad.show_wrong()
		_wrong_beep(id)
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
	HEIST_TIME = float(level["TIME_LIMIT"]) * SessionScript.time_factor(Net.session)   # (later heists of a session are shorter)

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
		_wrong_beep(id)
		Net.send_event("badcode", float(id))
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
		7: return "Control: guard %d is not answering the radio!" % who
		8: return "Guard %d: ...what happened? Back to my round." % who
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

# ---------- keycards ----------
const LOCK_COLORS := {"green": Color(0.15, 0.95, 0.3), "blue": Color(0.2, 0.55, 1.0)}
const CARD_REACH := 1.2   # walking this close picks it up

func _make_cards() -> void:
	var spots: Dictionary = level.get("CARDS", {})
	for colour in spots:
		var cell: Vector2i = spots[colour]
		var root := Node3D.new()
		root.position = Vector3((cell.x + 0.5) * CELL, 0.0, (cell.y + 0.5) * CELL)
		add_child(root)
		var stand := StandardMaterial3D.new()
		stand.albedo_color = Color(0.35, 0.24, 0.15)
		var table := MeshInstance3D.new()
		var tm := BoxMesh.new()
		tm.size = Vector3(0.6, 0.55, 0.45)
		tm.material = stand
		table.mesh = tm
		table.position.y = 0.275
		root.add_child(table)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = LOCK_COLORS.get(colour, Color.WHITE)
		mat.emission_enabled = true
		mat.emission = mat.albedo_color
		mat.emission_energy_multiplier = 0.6
		var card := MeshInstance3D.new()
		var cm := BoxMesh.new()
		cm.size = Vector3(0.42, 0.03, 0.27)
		cm.material = mat
		card.mesh = cm
		card.position.y = 0.57
		card.rotation.y = 0.4
		var holder := Node3D.new()
		root.add_child(holder)
		holder.add_child(card)
		root.set_meta("card_holder", holder)
		var stripe := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.42, 0.032, 0.06)
		var dark := StandardMaterial3D.new()
		dark.albedo_color = Color(0.05, 0.05, 0.05)
		sm.material = dark
		stripe.mesh = sm
		stripe.position = Vector3(0.0, 0.57, 0.0)
		stripe.rotation.y = 0.4
		root.add_child(stripe)
		cards[colour] = {"root": root, "card": card, "stripe": stripe}

func _process_cards() -> void:
	if not is_runner or won or player_node == null:
		return
	var i := 0
	for colour in cards:
		var c: Dictionary = cards[colour]
		var at: Vector3 = (c["root"] as Node3D).position
		var flat := Vector2(player_node.global_position.x - at.x, player_node.global_position.z - at.z)
		if not held_cards.has(colour) and not _card_asked.has(colour) and flat.length() < CARD_REACH:
			_card_asked[colour] = true
			if multiplayer.is_server():
				_take_card(i)
			else:
				Net.send_event("card", float(i))
		i += 1

# host
func _take_card(i: int) -> void:
	_card_taken(i)
	Net.send_event("gotcard", float(i))

func _card_taken(i: int) -> void:
	if i < 0 or i >= cards.size():
		return
	var colour: String = cards.keys()[i]
	held_cards[colour] = true
	(cards[colour]["card"] as Node3D).visible = false
	(cards[colour]["stripe"] as Node3D).visible = false
	if card_label == null:
		var layer := CanvasLayer.new()
		layer.layer = 15
		add_child(layer)
		card_label = Label.new()
		card_label.add_theme_font_size_override("font_size", 18)
		card_label.position = Vector2(24, 80)
		layer.add_child(card_label)
	card_label.text = "Keycards: " + ", ".join(PackedStringArray(held_cards.keys().map(func(k): return str(k).to_upper())))

# the Runner used a locked door or its keypad while carrying a card of its colour
func _try_card(id: int) -> void:
	if not is_runner or won or not held_cards.has(door_lock.get(id, "")):
		return
	if multiplayer.is_server():
		_open_with_card(id)
	else:
		Net.send_event("cardopen", float(id))

func _open_with_card(id: int) -> void:
	if not doors.has(id) or not doors[id].locked or not held_cards.has(door_lock.get(id, "")):
		return
	_unlock_door(id)
	Net.send_event("unlock", float(id))
	doors[id].interact(door_centers[id] - doors[id].room_dir * 2.0, true)

# ---------- noises ----------
func _beep(at: Vector3, pitch: float, times: int) -> void:
	var rate := 22050
	var data := PackedByteArray()
	var n := int(rate * 0.16) * times
	data.resize(n * 2)
	for s in n:
		var on := (s % int(rate * 0.16)) < int(rate * 0.11)
		data.encode_s16(s * 2, int(sin(TAU * pitch * s / rate) * 11000.0) if on else 0)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	var p := AudioStreamPlayer3D.new()
	p.stream = wav
	p.position = at + Vector3(0, 1.4, 0)
	p.max_distance = 30.0
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()

# wrong code: it beeps, and a guard who is close enough to hear it may come and look
func _wrong_beep(id: int) -> void:
	if not door_centers.has(id):
		return
	_beep(door_centers[id], 220.0, 2)
	if multiplayer.is_server():
		var at: Vector3 = door_centers[id] - doors[id].room_dir * 1.5
		var g: Node = nearest_guard(at, false)
		if g != null and not g.is_busy() and g.global_position.distance_to(at) < 14.0:
			g.rush(at)

# a laser gate was tripped: everybody hears it
func alert_noise(at: Vector3, event: String) -> void:
	for i in gates.gates.size():
		if gates.gates[i]["pos"] == at:
			_noise_at_gate(i)
			Net.send_event(event, float(i))

func _noise_at_gate(i: int) -> void:
	if gates != null and i >= 0 and i < gates.gates.size():
		_beep(gates.gates[i]["pos"], 880.0, 4)

# ---------- throwing ----------
func _process_carry(delta: float) -> void:
	if carry == null or carry.items.is_empty():
		return
	if player_node != null:
		carry.show_mine(delta, player_node.camera)
	elif ghost != null and ghost.rig != null:
		for id in Net.roles:
			if Net.roles[id] == "Runner":
				carry.show_theirs(id, ghost.rig, delta)
	if multiplayer.is_server():   # a thrown thing knocks a guard out, like a rock
		for g in guards:
			if carry.hit_on(g.global_position, 0) != Vector3.ZERO:
				g.knock_out()

# ---------- pickup outline ----------
func _aimed_pickup() -> Variant:
	if not is_runner or won or player_node == null or player_node.hiding_box != null:
		return null
	var ray: RayCast3D = player_node.interact_ray
	if ray.is_colliding():
		var hit = ray.get_collider()
		if hit is TargetScript:
			return hit
	if inventory != null and inventory.selected < 0 and _aimed_item() != null:
		return _aimed_item()
	var cam: Camera3D = player_node.camera
	for colour in cards:   # keycards have no body: go by where he looks
		var card: Node3D = cards[colour]["card"]
		var to := card.global_position - cam.global_position
		if card.visible and to.length() < CARD_AIM_RANGE and to.normalized().dot(-cam.global_transform.basis.z) > 0.97:
			var q := PhysicsRayQueryParameters3D.create(cam.global_position, card.global_position, 1)
			q.exclude = [player_node.get_rid()]
			if get_world_3d().direct_space_state.intersect_ray(q).is_empty():
				return cards[colour]["root"].get_meta("card_holder")
	return null

# ---------- the Runner hears the Handlers only through their desk mics ----------
func _on_handler_at(id: int, pos: Vector3, _yaw: float, _pitch: float, mode: int, _crouch: bool, desk: int) -> void:
	var d := clampi(desk, 0, RoomScript.DESKS.size() - 1)
	var info: Dictionary = RoomScript.DESKS[d]
	if mode != RoomScript.Mode.WALK:   # seated: he is in that desk's chair
		pos = (info["pos"] as Vector3) + Basis(Vector3.UP, deg_to_rad(info["yaw"])) * RoomScript.AVATAR_SEAT
	_at_handler[id] = {"pos": pos, "desk": d}

func _voice_gain(id: int) -> Variant:
	if won or not _at_handler.has(id):   # the heist is over: everybody is heard again
		return null if won else 0.0
	var ids: Array = sabotage.handlers()
	for n in ids.size():
		if sabotage.active(sabotage.MIC, n) == null:
			_dead_mics.erase(n)
		elif not _dead_mics.has(n) and _at_handler.has(ids[n]):
			_dead_mics[n] = _at_handler[ids[n]]["desk"]
	return Prox.heard(_at_handler[id]["pos"], RoomScript.DESKS, _dead_mics.values())

# ---------- the Runner's items ----------
# a throwable thing he is looking at
func _aimed_item() -> Variant:
	if carry == null or player_node == null:
		return null
	var cam: Camera3D = player_node.camera
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position - cam.global_transform.basis.z * 2.5, 1 | CarryScript.ITEM_LAYER)
	q.exclude = [player_node.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit["collider"] if not hit.is_empty() and hit["collider"] is CarryScript.Item else null

func _unhandled_key_input(event: InputEvent) -> void:
	if inventory == null or won or Net.menu_open or not event.pressed or event.echo:
		return
	if (is_runner and player_node.input_locked) or (not is_runner and room.mode != room.Mode.WALK):
		return
	for i in Items.BAG_SIZE:
		if Keys.pressed(event, "item%d" % (i + 1)) and inventory.bag[i] != "":
			inventory.selected = -1 if inventory.selected == i else i
			if inventory.selected >= 0 and carry != null and carry.mine() >= 0:
				carry.put_back()
			get_viewport().set_input_as_handled()

# a left click (player.gd asks first). Doors, boxes and the treasure come before whatever is in his hand.
func use_click() -> bool:
	if inventory == null or won:
		return false
	var ray: RayCast3D = player_node.interact_ray
	ray.force_raycast_update()
	var hit = ray.get_collider()
	if hit != null and (hit.has_method("interact") or hit.is_in_group("hiding_box")):
		return false
	if inventory.selected >= 0:
		_use_selected()
		return true
	if carry == null:
		return false
	var thing = _aimed_item()
	if thing != null and thing.holder == 0:
		carry.take(carry.items.find(thing))
		return true
	if carry.mine() >= 0:
		carry.put_back()
		return true
	return false

# a Handler's click while walking (handler_room.gd); true = the item was used
func use_handler() -> bool:
	if inventory == null or won or inventory.selected < 0:
		return false
	_use_selected()
	return true

func _use_selected() -> void:
	var slot: int = inventory.selected
	var id: String = inventory.bag[slot]
	if id == "" or prepping:   # (not wasted while he waits in the elevator)
		return
	if Items.get_item(id)["who"] != ("Runner" if is_runner else "Handler"):
		return
	var index := 0
	for i in Items.LIST.size():
		if Items.LIST[i]["id"] == id:
			index = i
	if id == "dart":
		var target := _aimed_guard()
		if target < 0:
			return   # (not wasted on a wall)
		_item_effect_dart(target)
	inventory.bag[slot] = ""
	inventory.selected = -1
	Net.session_use_item(slot)
	_item_effect(index)
	Net.send_event("use_item", float(index))

func _item_effect_dart(target: int) -> void:
	if multiplayer.is_server():
		guards[target].knock_out(guards[target].DART_TIME)
	else:
		Net.send_event("dartguard", float(target))

# runs on every machine
func _item_effect(index: int) -> void:
	if index < 0 or index >= Items.LIST.size():
		return
	var spot: Vector3 = runner_pos if not is_runner else player_node.global_position
	match str(Items.LIST[index]["id"]):
		"energy":
			if is_runner:
				player_node.boost_left = Items.ENERGY_TIME
		"smoke":
			smoke_left = Items.SMOKE_TIME
			Items.puff(self, spot, Color(0.7, 0.72, 0.75, 0.55), 0.7, 9, Items.SMOKE_TIME)
		"lozenge":
			lozenge_left = Items.LOZENGE_TIME
		"chicken":
			Items.puff(self, spot, Color(1.0, 0.85, 0.15), 0.14, 1, Items.CHICKEN_DELAY + 2.0)
			if multiplayer.is_server():
				get_tree().create_timer(Items.CHICKEN_DELAY).timeout.connect(func():
					if is_inside_tree() and not won:
						rush_nearest(spot))
		"bribe":
			if multiplayer.is_server():
				add_alarm(-mini(1, alarm))
		"fixkit":
			if multiplayer.is_server():
				sabotage.fix_all()
		"skipper":
			if hacker_view != null:
				for i in hacker_view.charged.size():
					hacker_view.charged[i] = true
				hacker_view._refresh()
		"minutes":
			clock -= Items.EXTRA_TIME
		"jammer":
			if multiplayer.is_server():
				for g in gates.gates.size():
					gates.request_off(g)

# the guard nearest to the middle of the screen that can be seen, -1 = none
func _aimed_guard() -> int:
	var cam: Camera3D = player_node.camera
	var origin := cam.global_position
	var fwd := -cam.global_transform.basis.z
	var best := -1
	var best_dot: float = cam_system.ROCK_CONE_COS
	for i in guards.size():
		var g = guards[i]
		var to: Vector3 = g.global_position + Vector3(0, 1.4, 0) - origin
		var dist := to.length()
		if g.state == g.State.KNOCKED or dist > cam_system.ROCK_RANGE or dist < 0.5 or fwd.dot(to / dist) < best_dot:
			continue
		var q := PhysicsRayQueryParameters3D.create(origin, origin + to - to / dist * 0.3, 1, [player_node.get_rid()])
		if get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			best = i
			best_dot = fwd.dot(to / dist)
	return best

func _update_items(delta: float) -> void:
	smoke_left = maxf(smoke_left - delta, 0.0)
	lozenge_left = maxf(lozenge_left - delta, 0.0)
	if inventory == null:
		return
	var bag: Array = SessionScript.hands(Net.session, multiplayer.get_unique_id())
	inventory.bag = bag.duplicate()
	if inventory.selected >= 0 and bag[inventory.selected] == "":
		inventory.selected = -1
	var parts: Array = []
	var role := "Runner" if is_runner else "Handler"
	if inventory.selected >= 0:
		var it := Items.get_item(bag[inventory.selected])
		parts.append("Click to use the %s" % it["name"] if it["who"] == role else "%s: only the %s can use it" % [it["name"], it["who"]])
	for t in [["Energy", player_node.boost_left if is_runner else 0.0], ["Smoke", smoke_left], ["Lozenge", lozenge_left]]:
		if t[1] > 0.0:
			parts.append("%s %d s" % [t[0], ceili(t[1])])
	inventory.status = "   |   ".join(PackedStringArray(parts))
	if not is_runner:
		inventory.visible = room.mode == room.Mode.WALK and not won
		room.holding_item = bag[inventory.selected] if inventory.selected >= 0 and inventory.visible else ""
		if inventory.selected >= 0 and carry != null and room.carry.mine() >= 0:
			room.carry.put_back()
		return
	var want := -1
	if inventory.selected >= 0 and not player_node.phone.is_open and player_node.hiding_box == null:
		for i in Items.LIST.size():
			if Items.LIST[i]["id"] == bag[inventory.selected]:
				want = i
	if want != held_item:
		held_item = want
		Net.send_event("hold_item", float(want))

# the item in the Runner's hand: in his own view, and on the Handlers' copy of him (feed and cameras)
func _show_held() -> void:
	if held_item != _held_shown:
		_held_shown = held_item
		if _held_node != null:
			_held_node.queue_free()
			_held_node = null
		if held_item >= 0 and held_item < Items.LIST.size():
			_held_node = Items.visual(Items.LIST[held_item]["id"])
			add_child(_held_node)
	var cam: Camera3D = null
	if player_node != null:
		cam = player_node.camera
	elif ghost != null:
		cam = ghost.camera
	if _held_hand != null:
		_held_hand.visible = _held_node != null
	if _held_node == null or cam == null:
		return
	var view := cam.global_transform.orthonormalized()
	var at: Vector3 = view * HELD_AT
	_held_node.global_transform = Transform3D(view.basis, at + view.basis.y * 0.1)
	if player_node != null:
		if _held_hand == null:
			_held_hand = carry._model_hand()
			add_child(_held_hand)
		_held_hand.global_transform = Transform3D(view.basis, at)
	elif ghost.rig != null:
		(ghost.rig.parts["Hand_R"] as Node3D).global_position = at
