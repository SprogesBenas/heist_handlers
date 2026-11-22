class_name KeypadPanel
extends StaticBody3D
# The keypad that is screwed to the wall next to a locked door. The Runner looks at it and presses E.
# Keys whose digit is part of the door's code are WORN OUT (darker, with a faded number).
# Local axes: +Z points out of the wall (same as the plaques), the keypad is built facing +Z.

signal used(door_id: int)

const CLEAN_KEY := Color(0.86, 0.86, 0.9)
const WORN_KEY := Color(0.4, 0.34, 0.28)
const CLEAN_TEXT := Color(0.05, 0.05, 0.08)
const WORN_TEXT := Color(0.62, 0.56, 0.48, 0.45)

const PITCH_X := 0.14
const PITCH_Y := 0.14
const KEY_W := 0.11
const KEY_H := 0.1

var door_id := -1
var worn: Array = []          # digits (ints) whose keys are worn out
var led_mat := StandardMaterial3D.new()

func build(id: int, worn_digits: Array, locked: bool) -> void:
	door_id = id
	worn = worn_digits

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.16, 0.17, 0.2)
	var body_mesh := BoxMesh.new()
	body_mesh.size = Vector3(0.5, 0.82, 0.05)
	body_mesh.material = body_mat
	var body := MeshInstance3D.new()
	body.mesh = body_mesh
	body.position = Vector3(0, 0, 0.025)
	add_child(body)

	# status light on top: red = locked, green = open
	led_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var led_mesh := BoxMesh.new()
	led_mesh.size = Vector3(0.3, 0.05, 0.02)
	led_mesh.material = led_mat
	var led := MeshInstance3D.new()
	led.mesh = led_mesh
	led.position = Vector3(0, 0.36, 0.06)
	add_child(led)
	set_locked(locked)

	var key_mesh := BoxMesh.new()
	key_mesh.size = Vector3(KEY_W, KEY_H, 0.025)
	var labels := ["1", "2", "3", "4", "5", "6", "7", "8", "9", "DEL", "0", "OK"]
	for i in labels.size():
		var col := i % 3
		var row := i / 3
		var text: String = labels[i]
		var is_worn: bool = text.is_valid_int() and worn.has(int(text))
		var mat := StandardMaterial3D.new()
		mat.albedo_color = WORN_KEY if is_worn else CLEAN_KEY
		var mi := MeshInstance3D.new()
		mi.mesh = key_mesh
		mi.material_override = mat
		mi.position = Vector3((col - 1) * PITCH_X, 0.2 - row * PITCH_Y, 0.0625)
		add_child(mi)
		var label := Label3D.new()
		label.text = text
		label.font_size = 64 if text.length() == 1 else 40
		label.pixel_size = 0.0022
		label.modulate = WORN_TEXT if is_worn else CLEAN_TEXT
		label.position = Vector3(0, 0, 0.0135)
		label.double_sided = false
		mi.add_child(label)

	var shape := BoxShape3D.new()
	shape.size = Vector3(0.5, 0.82, 0.14)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = Vector3(0, 0, 0.07)
	add_child(cs)

func set_locked(locked: bool) -> void:
	led_mat.albedo_color = Color(0.95, 0.15, 0.15) if locked else Color(0.2, 0.9, 0.3)

# the Runner pressed E while looking at the keypad
func interact(_from_pos: Vector3 = Vector3.ZERO) -> void:
	used.emit(door_id)
