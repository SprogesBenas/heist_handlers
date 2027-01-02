class_name Door
extends AnimatableBody3D

signal state_changed(id: int, open: bool, side: float)
signal locked_attempt(id: int)

# office_door.glb, in metres: the leaf is 1.2 wide (along the model's Z axis, hinge at -Z),
# 2.0 tall and 0.15 thick, centred on the door plane. The handle sits at z = 0.36, far from the hinge.
const MODEL_W := 1.2
const MODEL_H := 2.0
const MODEL_THICK := 0.15

@export var door_width := 2.0
@export var door_height := 3.0
@export var locked := false

var door_id := -1
var door_color := Color(0.75, 0.45, 0.15)
var material: Material = null
var model_scene: PackedScene = null
var room_dir := Vector3.ZERO   # points from the door into its room
var is_open := false
var closed_y := 0.0
var angle := 0.0
var tween: Tween
var hold_left := 0.0   # while above zero the door is held shut by the Hacker: nobody can open it, guards wait

# height of the door leaf when the model is scaled to fill the opening's width
static func leaf_height(width: float) -> float:
	return MODEL_H * width / MODEL_W

# the Hacker holds this door shut for a few seconds (the host closes it first if it was open)
func hold(seconds: float) -> void:
	hold_left = seconds

func _process(delta: float) -> void:
	if hold_left > 0.0:
		hold_left = maxf(hold_left - delta, 0.0)

func _ready() -> void:
	closed_y = rotation_degrees.y
	var leaf_h := door_height
	var thick := 0.15
	if model_scene != null:
		leaf_h = leaf_height(door_width)
		thick = MODEL_THICK * door_width / MODEL_W
		_add_model()
	else:
		_add_box()
	var shape := BoxShape3D.new()
	shape.size = Vector3(door_width, leaf_h, thick)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = Vector3(door_width / 2.0, leaf_h / 2.0, 0)
	add_child(cs)

func _add_box() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = door_color
	var mesh := BoxMesh.new()
	mesh.size = Vector3(door_width, door_height, 0.15)
	mesh.material = material if material != null else mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = Vector3(door_width / 2.0, door_height / 2.0, 0)
	add_child(mi)

func _add_model() -> void:
	# the door node's origin is the hinge and the door extends along +X;
	# the model's width runs along Z, so turn it 90 degrees and put its hinge edge at x = 0
	var s := door_width / MODEL_W
	var model: Node3D = model_scene.instantiate()
	model.scale = Vector3(s, s, s)
	model.rotation_degrees.y = 90.0
	model.position = Vector3(0.6 * s, 0.0, 0.0)
	add_child(model)
	# the model only has a handle on one face: add a mirrored copy for the other face
	# (turning it 180 degrees flips the knob to the other side of the door)
	var handle := model.find_child("Sphere", true, false)
	if handle is Node3D:
		var other: Node3D = handle.duplicate()
		handle.get_parent().add_child(other)
		other.rotation_degrees.y = handle.rotation_degrees.y + 180.0

# Called by the local player pressing E. A locked door asks for a code instead.
func interact(from_pos: Vector3 = Vector3.ZERO, force := false) -> void:
	if hold_left > 0.0:
		return   # held shut
	if locked and not is_open and not force:
		# a locked door still opens freely from the room side
		var inside := room_dir != Vector3.ZERO and (from_pos - global_position).dot(room_dir) > 0.0
		if not inside:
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
	set_meta("by_guard", false)   # (guard.gd sets it again when a guard did it)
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
