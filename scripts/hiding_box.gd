extends StaticBody3D
# A box the Runner can hide in. Walk up to it and press E to climb in, E again to climb out.
# While he is inside, the guard and the cameras can't see him (see building.runner_hidden).
# The box model (assets/box.glb) is 2 m wide at full size; MODEL_SCALE shrinks it (0.5 = 1 m wide).
# Its two peek holes are in the east and west sides, at eye height.

const MODEL_PATH := "res://assets/box.glb"
const MODEL_SCALE := 0.5                        # <- change this to resize the box (1.0 = the size from Blender)
const SIZE := Vector3(2.0, 2.05, 2.0) * MODEL_SCALE
const PEEK_HEIGHT := 1.76 * MODEL_SCALE - 0.1  # where the Runner's eyes go: the peek-hole height, a bit lower so he doesn't clip the roof
const EXIT_DIST := 1.2   # how far from the box's centre the Runner steps out
const EXIT_CLEARANCE := 0.4

func _ready() -> void:
	add_to_group("hiding_box")
	if ResourceLoader.exists(MODEL_PATH):
		var model: Node3D = (load(MODEL_PATH) as PackedScene).instantiate()
		model.scale = Vector3.ONE * MODEL_SCALE
		add_child(model)
	else:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = SIZE
		mi.mesh = bm
		mi.position.y = SIZE.y / 2.0
		add_child(mi)
	var shape := BoxShape3D.new()
	shape.size = SIZE
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position.y = SIZE.y / 2.0
	add_child(cs)

# where the Runner stands when he climbs out: the side he is facing, or the next free side
func exit_position(facing: Vector3) -> Vector3:
	var dirs: Array[Vector3] = [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]
	dirs.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.dot(facing) > b.dot(facing))
	var space := get_world_3d().direct_space_state
	for d in dirs:
		var from := global_position + Vector3(0, 0.9, 0)
		var to := global_position + d * (EXIT_DIST + EXIT_CLEARANCE) + Vector3(0, 0.9, 0)
		var q := PhysicsRayQueryParameters3D.create(from, to)
		q.exclude = [get_rid()]
		if space.intersect_ray(q).is_empty():
			return global_position + d * EXIT_DIST + Vector3(0, 0.05, 0)
	return global_position + Vector3(0, 0.05, 0) + facing * 0.0   # boxed in on all sides: stay put
