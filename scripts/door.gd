class_name Door
extends AnimatableBody3D

@export var door_width := 2.0
@export var door_height := 3.0
@export var locked := false

var is_open := false
var closed_y := 0.0
var tween: Tween

func _ready() -> void:
	closed_y = rotation_degrees.y
	var size := Vector3(door_width, door_height, 0.15)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.75, 0.45, 0.15)
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat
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

func interact(from_pos: Vector3 = Vector3.ZERO) -> void:
	if locked:
		return
	if tween:
		tween.kill()
	tween = create_tween()
	tween.set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)

	if is_open:
		is_open = false
		tween.tween_property(self, "rotation_degrees:y", closed_y, 0.4)
	else:
		is_open = true
		# which side of the closed door is the player on?
		var normal := Basis(Vector3.UP, deg_to_rad(closed_y)) * Vector3.BACK
		var side := signf((from_pos - global_position).dot(normal))
		if side == 0.0:
			side = 1.0
		tween.tween_property(self, "rotation_degrees:y", closed_y + 90.0 * side, 0.4)
