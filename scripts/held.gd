extends Node3D
# An item (items.gd) in somebody's hand: in my own view, or in the floating hand of another player.

const Items := preload("res://scripts/items.gd")
const AT := Vector3(0.3, -0.26, -0.6)   # my hand, seen from my eyes

var id := ""
var _visual: Node3D
var _hand: Node3D

func _set_item(item: String) -> void:
	if item == id:
		return
	id = item
	if _visual != null:
		_visual.queue_free()
		_visual = null
	if item != "":
		_visual = Items.visual(item)
		add_child(_visual)

# my own view; "carry" makes the hand
func show_mine(item: String, camera: Camera3D, carry: Node3D) -> void:
	_set_item(item)
	if _hand == null and item != "":
		_hand = carry._model_hand()
		add_child(_hand)
	if _hand != null:
		_hand.visible = item != ""
	if item == "":
		return
	var view := camera.global_transform.orthonormalized()
	var at: Vector3 = view * AT
	_hand.global_transform = Transform3D(view.basis, at)
	_visual.global_transform = Transform3D(view.basis, at + view.basis.y * 0.1)

# somebody else: call after his character has animated
func show_theirs(item: String, rig: Node3D) -> void:
	_set_item(item)
	if item == "":
		return
	var face := rig.global_transform.basis.orthonormalized()
	var at: Vector3 = (rig.parts["Hand_R"] as Node3D).global_position
	_visual.global_transform = Transform3D(face, at + face.y * 0.12)
