extends Node3D

const DoorScript := preload("res://scripts/door.gd")
const TargetScript := preload("res://scripts/target.gd")
const PlayerScene := preload("res://scenes/player.tscn")

const CELL := 2.0
const WALL_HEIGHT := 3.0

# Legend: # wall   . floor   D door   P player start / escape   T target
# Every row MUST have the same length.
const MAP := [
	"################################",
	"#...........#...################",
	"#...........#..................#",
	"#...........#................P.#",
	"#...........#..................#",
	"#...........D...################",
	"#...........#...#..........#####",
	"#...........#...#..........#####",
	"#...........#...#..........#####",
	"#...........#...D..........#####",
	"#############...#..........#####",
	"#...............#..........#####",
	"#...............################",
	"#...............#..............#",
	"#############...#..............#",
	"#...........#...#..............#",
	"#...........#...#..............#",
	"#...........#...#..............#",
	"#...........#...#..............#",
	"#...........D...D..............#",
	"#...........#...#..............#",
	"#...........#...#...........T..#",
	"#...........#...#..............#",
	"#...........#...#..............#",
	"#############...################",
	"################################",
]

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

var has_target := false
var won := false
var elapsed := 0.0
var objective_label := Label.new()
var win_label := Label.new()

func _ready() -> void:
	my_role = Net.roles.get(multiplayer.get_unique_id(), "Runner")
	is_runner = my_role == "Runner"

	var wall_mat := StandardMaterial3D.new()
	wall_mat.albedo_color = Color(0.55, 0.55, 0.6)
	floor_mat.albedo_color = Color(0.25, 0.25, 0.28)
	wall_mesh.size = Vector3(CELL, WALL_HEIGHT, CELL)
	wall_mesh.material = wall_mat
	wall_shape.size = wall_mesh.size
	_build()
	_build_hud()
	
	if is_runner:
		var mic_hud := preload("res://scripts/mic_hud.gd").new()
		add_child(mic_hud)
	
	if not is_runner and ghost != null:
		var feed := preload("res://scripts/feed_view.gd").new()
		add_child(feed)
		feed.setup(ghost.get_node("Head/Camera3D"))

	Net.door_state.connect(_on_remote_door)
	Net.runner_state.connect(_on_runner_state)
	Net.event_received.connect(_on_event)

func _process(delta: float) -> void:
	if not won and is_runner:
		elapsed += delta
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
	for r in rows:
		var row: String = MAP[r]
		for c in cols:
			var pos := Vector3((c + 0.5) * CELL, 0.0, (r + 0.5) * CELL)
			match row[c]:
				"#": _make_wall(pos)
				"D": _make_door(c, r, pos)
				"P":
					_spawn_player(pos)
					_make_escape(pos)
				"T": _make_target(pos)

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
	door.door_id = door_count
	doors[door_count] = door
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

func _spawn_player(pos: Vector3) -> void:
	var p = PlayerScene.instantiate()
	p.is_remote = not is_runner
	p.position = pos + Vector3(0, 0.05, 0)
	p.rotation_degrees.y = 90.0
	add_child(p)
	if not is_runner:
		ghost = p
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

func _make_escape(pos: Vector3) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.1, 0.8, 0.3)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(CELL * 0.9, 0.02, CELL * 0.9)
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos + Vector3(0, 0.01, 0)
	add_child(mi)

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
	layer.add_child(win_label)
	win_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	win_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	win_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	win_label.add_theme_font_size_override("font_size", 48)
	win_label.visible = false
	_update_objective()

func _update_objective() -> void:
	if not is_runner:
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
	win_label.text = "HEIST COMPLETE!\nTime: %.1f s\n\n%s" % [time_taken, hint]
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
	if ghost == null:
		return
	ghost_pos = pos
	ghost_yaw = yaw
	ghost_pitch = pitch
	ghost.get_node("Head/Camera3D/Flashlight").visible = light

func _on_event(kind: String, value: float) -> void:
	match kind:
		"grabbed":
			has_target = true
			if is_instance_valid(target_body):
				target_body.queue_free()
			_update_objective()
		"won":
			_show_win(value)
