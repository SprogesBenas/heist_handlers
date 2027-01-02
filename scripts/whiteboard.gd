extends Node3D
# The big whiteboard on the empty wall of the Handlers' room, with crayons and a sponge on the tray.
# Walk up, look at a crayon and press use (or click), then hold the mouse on the board: your hand shoots to the spot you
# look at and draws while you move. The line comes from where you AIM, never from a head or a hand, so nothing can make it shake.
# Hands float free, like the rest of the characters': there are no arms.
# What is drawn, who holds which crayon and where each hand is is sent to the other Handlers (Net desk_data).

const WIDTH := 4.4
const HEIGHT := 1.8
const CENTRE_Y := 1.45
const PX := 240.0               # canvas pixels per metre
const REACH := 2.8              # you can draw from this far away (metres)
const LINE := 8.0               # crayon line, canvas pixels
const RUBBER := 52.0            # the sponge wipes this wide
const SEND_EVERY := 0.05
const WHITE := Color(0.95, 0.95, 0.93)
const NAMES := ["red", "orange", "green", "blue", "purple", "black", "sponge"]
const COLORS := [Color(0.9, 0.1, 0.1), Color(1.0, 0.55, 0.05), Color(0.1, 0.65, 0.2), Color(0.1, 0.3, 0.9), Color(0.55, 0.15, 0.75), Color(0.08, 0.08, 0.08), Color(0.25, 0.6, 0.85)]
const SPONGE := 6

var front_z := 0.0              # the surface you draw on (the room's z)
var held := -1                  # the crayon colour in my hand (-1 = none)
var carry: Node                  # carry.gd: the crayons are things you can pick up and throw
var drawing := false
var canvas := SubViewport.new()
var paper := Node2D.new()
var strokes: Array = []         # [colour index, PackedVector2Array]
var _last := Vector2(-1, -1)    # where my line is now (canvas pixels), -1 = not on the board
var _unsent := PackedVector2Array()
var _send_t := 0.0
var _sent_point := Vector3.ZERO

func build(wall_z: float, carry_system: Node) -> void:
	carry = carry_system
	front_z = wall_z - 0.04
	canvas.size = Vector2i(int(WIDTH * PX), int(HEIGHT * PX))
	canvas.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(canvas)
	canvas.add_child(paper)
	paper.draw.connect(_draw_paper)
	var quad := QuadMesh.new()
	quad.size = Vector2(WIDTH, HEIGHT)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = canvas.get_texture()
	var face := MeshInstance3D.new()
	face.mesh = quad
	face.material_override = mat
	face.position = Vector3(0, CENTRE_Y, front_z)
	face.rotation.y = PI            # faces into the room
	add_child(face)
	var frame := Color(0.45, 0.47, 0.5)
	for side in [-1.0, 1.0]:
		_box(Vector3(WIDTH + 0.12, 0.06, 0.05), Vector3(0, CENTRE_Y + side * (HEIGHT / 2.0 + 0.03), front_z + 0.01), frame)
		_box(Vector3(0.06, HEIGHT, 0.05), Vector3(side * (WIDTH / 2.0 + 0.03), CENTRE_Y, front_z + 0.01), frame)
	var shelf_y := CENTRE_Y - HEIGHT / 2.0 - 0.08
	_box(Vector3(1.9, 0.04, 0.16), Vector3(0, shelf_y, front_z - 0.06), frame)
	for i in NAMES.size():
		var at := Transform3D(Basis(Vector3(0, 0, 1), PI / 2.0) if i != SPONGE else Basis.IDENTITY,
			position + Vector3(0.75 - i * 0.25, shelf_y + 0.06, front_z - 0.07))   # (left to right as you face the board)
		var size := Vector3(0.05, 0.2, 0.05) if i != SPONGE else Vector3(0.16, 0.08, 0.1)
		carry.add_item("crayon", _make_tool(i), size, at, i)
	Net.desk_data.connect(_on_desk_data)

func _flat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	return m

func _box(size: Vector3, at: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = _flat(color)
	mi.position = at
	add_child(mi)
	return mi

func _cylinder(radius: float, length: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = length
	mi.mesh = mesh
	mi.material_override = _flat(color)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

# a crayon (lying along its Y axis, tip up) or the sponge
func _make_tool(i: int) -> Node3D:
	var root := Node3D.new()
	if i == SPONGE:
		var block := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.16, 0.08, 0.1)
		block.mesh = mesh
		block.material_override = _flat(COLORS[i])
		root.add_child(block)
		return root
	root.add_child(_cylinder(0.024, 0.16, COLORS[i]))
	var tip := _cylinder(0.024, 0.04, COLORS[i])
	(tip.mesh as CylinderMesh).top_radius = 0.004
	tip.position.y = 0.1
	root.add_child(tip)
	return root

# ---------- drawing ----------
# where a look from "eye" along "dir" meets the board: the canvas pixel, or (-1, -1)
func aim(eye: Vector3, dir: Vector3) -> Vector2:
	var local_eye := to_local(eye)
	var local_dir := global_transform.basis.inverse() * dir
	if local_dir.z < 0.05:
		return Vector2(-1, -1)
	var k := (front_z - local_eye.z) / local_dir.z
	if k <= 0.0 or k > REACH:
		return Vector2(-1, -1)
	var hit := local_eye + local_dir * k
	if absf(hit.x) > WIDTH / 2.0 or absf(hit.y - CENTRE_Y) > HEIGHT / 2.0:
		return Vector2(-1, -1)
	return Vector2((WIDTH / 2.0 - hit.x) * PX, (CENTRE_Y + HEIGHT / 2.0 - hit.y) * PX)

# a canvas pixel back to a point in the world, on the surface
func spot(px: Vector2) -> Vector3:
	return to_global(Vector3(WIDTH / 2.0 - px.x / PX, CENTRE_Y + HEIGHT / 2.0 - px.y / PX, front_z - 0.01))

func press() -> void:
	drawing = held >= 0

func _stop() -> void:
	_flush()
	drawing = false
	_last = Vector2(-1, -1)

# every frame from the room. look = the camera transform built from the player's aim alone
func update(delta: float, look: Transform3D, walking: bool) -> void:
	var i: int = carry.mine()
	var colour: int = carry.items[i].data if i >= 0 and carry.items[i].kind == "crayon" else -1
	if colour != held:
		_stop()
		held = colour
	if not walking and held >= 0:
		carry.put_back()   # sitting down: the crayon goes back
		held = -1
	if drawing and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_stop()
	var at := Vector2(-1, -1)
	if drawing:
		at = aim(look.origin, -look.basis.z)
		if at.x < 0.0:
			_flush()
			_last = at
		elif _last.x < 0.0:
			_last = at
			_add_ink(held, PackedVector2Array([at]))
			_unsent = PackedVector2Array([at])
		elif at.distance_to(_last) > 2.0:
			_add_ink(held, PackedVector2Array([_last, at]))
			if _unsent.is_empty():
				_unsent.append(_last)
			_unsent.append(at)
			_last = at
	carry.my_point = spot(at) - global_transform.basis.z * 0.1 if at.x >= 0.0 else null   # (the hand, just behind the tip)
	_send_t += delta
	if _send_t >= SEND_EVERY:
		_send_t = 0.0
		_flush()
		var point: Vector3 = to_local(carry.my_point) if carry.my_point != null else Vector3.ZERO
		if point != _sent_point:
			_sent_point = point
			Net.send_desk_data("arm", [multiplayer.get_unique_id(), point])

# ---------- ink ----------
func _add_ink(colour: int, points: PackedVector2Array) -> void:
	# carry on the last stroke when this piece starts where it ended
	if not strokes.is_empty() and strokes[-1][0] == colour and points.size() > 1 and (strokes[-1][1] as PackedVector2Array)[-1].is_equal_approx(points[0]):
		var line: PackedVector2Array = strokes[-1][1]
		line.append_array(points.slice(1))
		strokes[-1][1] = line
	else:
		strokes.append([colour, points])
	paper.queue_redraw()
	canvas.render_target_update_mode = SubViewport.UPDATE_ONCE

func _draw_paper() -> void:
	paper.draw_rect(Rect2(Vector2.ZERO, Vector2(canvas.size)), WHITE)
	for s in strokes:
		var col: Color = WHITE if s[0] == SPONGE else COLORS[s[0]]
		var width: float = RUBBER if s[0] == SPONGE else LINE
		var line: PackedVector2Array = s[1]
		if line.size() > 1:
			paper.draw_polyline(line, col, width, true)
		paper.draw_circle(line[0], width / 2.0, col)     # round ends
		paper.draw_circle(line[-1], width / 2.0, col)

# ---------- the others ----------
func _flush() -> void:
	if _unsent.size() > 0 and held >= 0:
		Net.send_desk_data("ink", [held, _unsent])
	_unsent = PackedVector2Array()

func _on_desk_data(kind: String, data: Variant) -> void:
	if kind == "ink" and data is Array and data.size() == 2 and int(data[0]) >= 0 and int(data[0]) < NAMES.size() and (data[1] as PackedVector2Array).size() > 0:
		_add_ink(int(data[0]), data[1])
	elif kind == "arm" and data is Array and data.size() == 2:
		if data[1] == Vector3.ZERO:
			carry.their_points.erase(int(data[0]))
		else:
			carry.their_points[int(data[0])] = to_global(data[1])
