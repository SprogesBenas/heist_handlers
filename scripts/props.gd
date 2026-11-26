extends RefCounted
# Furniture and clutter: wardrobe, water dispenser, mop, water bucket, trash bin.
#
# None of these models had a real-world scale in Blender, so this script measures each model when
# the game loads it and fits it to the size in TYPES below (in metres). Change a "size" here and every
# placement in every level follows. Re-exporting a model from Blender (even at a different size)
# needs no code change either: the script measures it again.
#
# Every prop is made so that its origin is the middle of its footprint on the floor, and its BACK
# faces -Z. The back is the side that goes against a wall (see "back" in TYPES for how each model
# was built in Blender).
#
# Levels place props with a PROPS list (see levels/level_01.gd):
#   {"type": "mop", "cell": Vector2i(15, 24), "wall": "S", "along": 0.5}
#   type  = one of the names in TYPES
#   cell  = the map cell (column, row) the prop stands in. It must be a floor cell
#   wall  = which side of that cell the prop's back is against: "N", "E", "S" or "W". That side of the
#           cell must be a wall, otherwise the prop is skipped with a warning (so nothing floats in the room)
#   along = optional, metres to slide the prop along that wall. 0 = the middle of the cell. For a north
#           or south wall + means east; for an east or west wall + means south. A cell is 2 m wide.
# tools/check_levels.py checks all of this (plus doors, guard routes and so on) before you start the game.

const MODEL_DIR := "res://assets/"
const WALL_GAP := 0.02       # how far a prop stands from the wall (so it doesn't flicker with the wall)
const GROUP := "prop"
const PROP_SCALE := 1.3      # <- makes EVERY prop below this much bigger (the sizes in TYPES are the old ones). 1.0 = old size

# "model"   = file name in assets/ (without .glb)
# "size"    = final size in metres: x = width, y = height, z = depth (the side that touches the wall).
# "uniform" = true: only the height counts and the model keeps its proportions.
#             false: width, height and depth are all forced to "size" (used for the wardrobe).
# "back"    = which side of the model, in Blender's own axes, is its back (the side against the wall).
# "enabled" = false: this type is skipped everywhere (see the trash bin).
const TYPES := {
	# 1.15 x 1.95 x 0.55 m. Its doors and handles are on the -Z side in the model.
	"wardrobe": {"model": "wardrobe", "size": Vector3(1.15, 1.95, 0.55), "uniform": false, "back": Vector3(0, 0, 1), "enabled": true},
	# a water cooler with the bottle on top: 1.5 m tall and about 0.54 m wide. The taps are on the +X side.
	"water_dispenser": {"model": "water_dispenser", "size": Vector3(0.0, 1.5, 0.0), "uniform": true, "back": Vector3(-1, 0, 0), "enabled": true},
	# a flat mop that leans on the wall with its handle: 1.35 m tall, head about 0.6 m wide.
	"mop": {"model": "mop", "size": Vector3(0.0, 1.35, 0.0), "uniform": true, "back": Vector3(0, 0, -1), "enabled": true},
	# the bucket stands next to the mop: 0.32 m tall, about 0.4 m across.
	"water_bucket": {"model": "water_bucket", "size": Vector3(0.0, 0.32, 0.0), "uniform": true, "back": Vector3(0, 0, -1), "enabled": true},
	# TODO: assets/trash_bin.glb is currently the same file as water_bucket.glb (the bucket was exported
	# over it), so trash bins are switched off. Export the real trash bin to assets/trash_bin.glb,
	# then change "enabled" to true and every trash bin in the levels appears.
	"trash_bin": {"model": "trash_bin", "size": Vector3(0.0, 0.6, 0.0), "uniform": true, "back": Vector3(0, 0, -1), "enabled": false},
}

# yaw (degrees) that turns a prop made by create() (back towards -Z) so that its back faces each wall
const WALL_YAW := {"N": 0.0, "E": -90.0, "S": 180.0, "W": 90.0}
const WALL_DIR := {"N": Vector3(0, 0, -1), "E": Vector3(1, 0, 0), "S": Vector3(0, 0, 1), "W": Vector3(-1, 0, 0)}
const WALL_STEP := {"N": Vector2i(0, -1), "E": Vector2i(1, 0), "S": Vector2i(0, 1), "W": Vector2i(-1, 0)}

static var _scene_cache := {}

# the angle of a flat direction, in the same sense as a Y rotation
static func _angle(v: Vector3) -> float:
	return atan2(-v.z, v.x)

# the bounding box of every mesh in the model, in the model's parent's space (so the model's own turn counts)
static func _bounds(model: Node3D) -> AABB:
	var box := AABB()
	var first := true
	var meshes: Array = model.find_children("*", "MeshInstance3D", true, false)
	if model is MeshInstance3D:
		meshes.append(model)
	for node in meshes:
		var mi := node as MeshInstance3D
		var t := Transform3D.IDENTITY
		var n: Node = mi
		while n != null and n != model.get_parent():
			t = (n as Node3D).transform * t
			n = n.get_parent()
		var b: AABB = t * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box

# Builds one prop (visible model + a solid box so nobody walks through it). Returns null if the type or the
# model file is missing. The node's meta "dims" holds its final size (Vector3: width, height, depth).
static func create(type: String) -> Node3D:
	var def: Dictionary = TYPES.get(type, {})
	if def.is_empty():
		push_warning("Props: unknown prop type '%s'" % type)
		return null
	if not bool(def.get("enabled", true)):
		return null
	var path: String = MODEL_DIR + String(def["model"]) + ".glb"
	if not _scene_cache.has(path):
		_scene_cache[path] = load(path) if ResourceLoader.exists(path) else null
	var scene: PackedScene = _scene_cache[path]
	if scene == null:
		push_warning("Props: missing model " + path)
		return null

	var model: Node3D = scene.instantiate()
	# 1) turn the model so that its back faces -Z
	var back: Vector3 = def["back"]
	model.rotation.y = _angle(Vector3(0, 0, -1)) - _angle(back)
	# 2) measure it and work out the scale
	var bb := _bounds(model)
	if bb.size.y <= 0.0001:
		push_warning("Props: %s has no mesh" % path)
		model.queue_free()
		return null
	var size: Vector3 = (def["size"] as Vector3) * PROP_SCALE
	var s: Vector3
	if bool(def.get("uniform", true)):
		s = Vector3.ONE * (size.y / bb.size.y)
	else:
		s = Vector3(size.x / bb.size.x, size.y / bb.size.y, size.z / bb.size.z)
	# 3) a holder that scales the model and moves it so the middle of its footprint is the origin and its bottom is on the floor
	var holder := Node3D.new()
	holder.scale = s
	holder.position = Vector3(-(bb.position.x + bb.size.x / 2.0) * s.x, -bb.position.y * s.y, -(bb.position.z + bb.size.z / 2.0) * s.z)
	holder.add_child(model)
	var dims := bb.size * s

	var root := StaticBody3D.new()
	root.name = type
	root.add_to_group(GROUP)
	root.set_meta("dims", dims)
	root.add_child(holder)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = dims
	cs.shape = shape
	cs.position.y = dims.y / 2.0
	root.add_child(cs)
	return root

# map cell (column, row) -> is it a wall? (outside the map counts as wall)
static func _is_wall(map: Array, c: int, r: int) -> bool:
	if r < 0 or r >= map.size():
		return true
	var row: String = map[r]
	if c < 0 or c >= row.length():
		return true
	return row[c] == "#"

# Puts every prop of a level's PROPS list into the building.
static func build_level(parent: Node3D, props: Array, map: Array, cell_size: float) -> void:
	for spec in props:
		var type: String = spec.get("type", "")
		var def: Dictionary = TYPES.get(type, {})
		if not def.is_empty() and not bool(def.get("enabled", true)):
			continue   # switched off (see TYPES)
		var cell: Vector2i = spec["cell"]
		var wall: String = spec.get("wall", "N")
		if not WALL_DIR.has(wall):
			push_warning("Props: %s at %s has no valid wall (N, E, S or W)" % [type, cell])
			continue
		if _is_wall(map, cell.x, cell.y):
			push_warning("Props: %s at %s is inside a wall, skipped" % [type, cell])
			continue
		var step: Vector2i = WALL_STEP[wall]
		if not _is_wall(map, cell.x + step.x, cell.y + step.y):
			push_warning("Props: %s at %s has no wall on its %s side, skipped" % [type, cell, wall])
			continue
		var node := create(type)
		if node == null:
			continue
		var dims: Vector3 = node.get_meta("dims")
		var dir: Vector3 = WALL_DIR[wall]
		var center := Vector3((cell.x + 0.5) * cell_size, 0.0, (cell.y + 0.5) * cell_size)
		var slide_axis := Vector3(1, 0, 0) if (wall == "N" or wall == "S") else Vector3(0, 0, 1)
		var width_along: float = dims.x   # after the turn, the width runs along the wall
		var limit: float = maxf(cell_size / 2.0 - width_along / 2.0 - 0.02, 0.0)
		var along: float = clampf(float(spec.get("along", 0.0)), -limit, limit)
		node.position = center + dir * (cell_size / 2.0 - dims.z / 2.0 - WALL_GAP) + slide_axis * along
		node.rotation_degrees.y = WALL_YAW[wall]
		parent.add_child(node)
