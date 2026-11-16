extends Node3D

const DoorScript := preload("res://scripts/door.gd")
const TargetScript := preload("res://scripts/target.gd")

const CELL := 2.0
const WALL_HEIGHT := 3.0

# Legend: # wall   . floor   D door   P player start / escape   T target
# Every row MUST have the same length.
const MAP := [
	"#########################",
	"#......#.......#........#",
	"#......#.......#........#",
	"#......#.......D........#",
	"#......#.......#........#",
	"#......#.......#........#",
	"###D#######D#######D#####",
	"#P......................#",
	"####D#########D######D###",
	"#.........#.......#.....#",
	"#.........#.......#.....#",
	"#.........#.......D.....#",
	"#.........#.......#...T.#",
	"#.........#.......#.....#",
	"#########################",
]

var wall_mesh := BoxMesh.new()
var wall_shape := BoxShape3D.new()
var floor_mat := StandardMaterial3D.new()

var has_target := false
var won := false
var elapsed := 0.0
var objective_label := Label.new()
var win_label := Label.new()

func _ready() -> void:
	var wall_mat := StandardMaterial3D.new()
	wall_mat.albedo_color = Color(0.55, 0.55, 0.6)
	floor_mat.albedo_color = Color(0.25, 0.25, 0.28)
	wall_mesh.size = Vector3(CELL, WALL_HEIGHT, CELL)
	wall_mesh.material = wall_mat
	wall_shape.size = wall_mesh.size
	_build()
	_build_hud()

func _process(delta: float) -> void:
	if not won:
		elapsed += delta

func _unhandled_input(event: InputEvent) -> void:
	if won and event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_R:
			get_tree().reload_current_scene()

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
	var player := preload("res://scenes/player.tscn").instantiate()
	player.position = pos + Vector3(0, 0.05, 0)
	player.rotation_degrees.y = -90.0
	add_child(player)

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
	if has_target:
		objective_label.text = "Got it! Get back to the green tile."
	else:
		objective_label.text = "Find the yellow cube. Press E to grab."

func _on_target_grabbed() -> void:
	has_target = true
	_update_objective()

func _on_escape_entered(body: Node3D) -> void:
	if has_target and not won and body is CharacterBody3D:
		won = true
		objective_label.visible = false
		win_label.text = "HEIST COMPLETE!\nTime: %.1f s\n\nPress R to play again" % elapsed
		win_label.visible = true
