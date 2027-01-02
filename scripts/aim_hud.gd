extends Control
# The dot in the middle of the screen, and the mouse picture next to whatever can be clicked.

const KeyPrompts := preload("res://scripts/key_prompts.gd")
const CarryScript := preload("res://scripts/carry.gd")
const REACH := 2.6

var me: CharacterBody3D
var target: Object

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _shown() -> bool:
	return me.can_process() and me.camera.is_inside_tree() and get_viewport().get_camera_3d() == me.camera and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED

func _physics_process(_delta: float) -> void:
	target = null
	if not _shown() or me.input_locked or me.hiding_box != null:
		return
	var cam: Camera3D = me.camera
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position - cam.global_transform.basis.z * REACH, 1 | CarryScript.ITEM_LAYER)
	q.exclude = [me.get_rid()]
	var hit: Object = me.get_world_3d().direct_space_state.intersect_ray(q).get("collider")
	if hit == null:
		return
	var usable := false
	if me.aim_check.is_valid():
		usable = me.aim_check.call(hit)
	else:
		usable = hit is CarryScript.Item or hit.has_method("interact") or hit.is_in_group("hiding_box")
		for m in ["usable", "item", "pay", "exit"]:
			usable = usable or hit.has_meta(m)
	if usable:
		target = hit

func _process(_delta: float) -> void:
	queue_redraw()

func _draw() -> void:
	if not _shown():
		return
	var mid := size / 2.0
	if me.show_dot:
		draw_circle(mid, 4.0, Color(0, 0, 0, 0.25))
		draw_circle(mid, 2.5, Color(1, 1, 1, 0.6))
	if is_instance_valid(target):
		var cam: Camera3D = me.camera
		var at := (target as Node3D).global_position
		# beside the thing, but never far from the middle (a door's own position is down at its hinge)
		var spot := mid + Vector2(46, -12)
		if not cam.is_position_behind(at) and cam.unproject_position(at).distance_to(mid) < 140.0:
			spot = cam.unproject_position(at) + Vector2(34, -30)
		KeyPrompts.draw_icon(self, "L", spot)
