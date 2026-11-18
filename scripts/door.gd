class_name Door
extends AnimatableBody3D

signal state_changed(id: int, open: bool, side: float)
signal locked_attempt(id: int)

@export var door_width := 2.0
@export var door_height := 3.0
@export var locked := false

var door_id := -1
var door_color := Color(0.75, 0.45, 0.15)
var material: Material = null
var is_open := false
var closed_y := 0.0
var angle := 0.0
var tween: Tween

func _ready() -> void:
	closed_y = rotation_degrees.y
	var size := Vector3(door_width, door_height, 0.15)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = door_color
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material if material != null else mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = Vector3(door_width / 2.0, door_height / 2.0, 0)
	add_child(mi)

	var shape := BoxShape3D.new()
	shape.size = size
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = mi.position
	add_child(cs)

# Called by the local player pressing E. A locked door asks for a code instead.
func interact(from_pos: Vector3 = Vector3.ZERO, force := false) -> void:
	if locked and not is_open and not force:
		locked_attempt.emit(door_id)
		return
	var side := 1.0
	if not is_open:
		# which side of the closed door is the player on? swing away from them
		var normal := Basis(Vector3.UP, deg_to_rad(closed_y)) * Vector3.BACK
		side = signf((from_pos - global_position).dot(normal))
		if side == 0.0:
			side = 1.0
	set_state(not is_open, side)
	state_changed.emit(door_id, is_open, side)

# Used both locally and when a remote update arrives.
func set_state(open: bool, side: float) -> void:
	is_open = open
	if tween:
		tween.kill()
	tween = create_tween()
	tween.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	var target := 90.0 * side if open else 0.0
	tween.tween_method(_set_angle, angle, target, 0.4)

func _set_angle(a: float) -> void:
	angle = a
	rotation_degrees.y = closed_y + a
